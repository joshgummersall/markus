import Foundation
import JavaScriptCore
import Testing
@testable import MarkusCore

/// A new folder that is removed when the test ends.
final class TemporaryFolder {
    let url = URL.temporaryDirectory.appending(path: "markus-\(UUID().uuidString)").resolvingSymlinksInPath()

    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func write(_ name: String, _ text: String = "x") throws -> URL {
        let file = url.appending(path: name)
        try text.write(to: file, atomically: false, encoding: .utf8)
        return file
    }
}

@Suite struct RendererTests {
    @Test func rendersGitHubMarkdown() {
        let html = Renderer.markdown("""
            | A | B |
            |---|--:|
            | 1 | 2 |

            - [x] done
            - [ ] todo

            ~~old~~ https://example.com
            """)
        #expect(html.contains("<table>"))
        #expect(html.contains("align=\"right\""))
        #expect(html.contains("type=\"checkbox\" checked"))
        #expect(html.contains("<del>old</del>"))
        #expect(html.contains("<a href=\"https://example.com\">"))
    }

    /// The footnote code in swift-cmark 0.9.0 can crash the app.
    @Test func leavesFootnotesAsText() {
        let html = Renderer.markdown("note[^1]\n\n[^1]: The footnote.")
        #expect(html.contains("note[^1]"))
        #expect(html.contains("[^1]: The footnote."))
    }

    @Test(arguments: ["---\ntitle: Hi\ntags: [a]\n---\n# Body", "---\r\ntitle: Hi\r\n---\r\n# Body", "\u{FEFF}---\na: b\n...\n# Body"])
    func hidesFrontMatter(_ text: String) {
        #expect(Renderer.withoutFrontMatter(text) == "# Body")
    }

    @Test(arguments: ["---\nJust a sentence.\n\n---\nMore", "---\ntitle: never closed\n", "# Body\n---\na: b\n---\n"])
    func keepsTextThatIsNotFrontMatter(_ text: String) {
        #expect(Renderer.withoutFrontMatter(text) == text)
    }

    @Test func refusesFilesOverTheSizeLimit() throws {
        let folder = try TemporaryFolder()
        let small = try folder.write("small.json")
        #expect(try Renderer.read(small) == Data("x".utf8))
        let large = try folder.write("large.json")
        try Data(count: Renderer.sizeLimit + 1).write(to: large)
        #expect(throws: Renderer.TooLarge.self) { try Renderer.read(large) }
        let link = folder.url.appending(path: "link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: large)
        #expect(throws: Renderer.TooLarge.self) { try Renderer.read(link) }
    }

    @Test func showsTextFilesLiterally() {
        let html = Renderer.html(for: Data("# <b>&".utf8), at: URL(filePath: "/a.txt"))
        #expect(html == "<pre class=\"plain\">\n# &lt;b&gt;&amp;</pre>")
    }

    @Test(arguments: [("a.JS", "javascript"), ("x/Makefile", "makefile"), (".zshrc", "bash"), ("b.tsx", "typescript")])
    func showsSourceFilesAsCode(_ name: String, _ language: String) {
        let html = Renderer.html(for: Data("\na <b>".utf8), at: URL(filePath: "/" + name))
        #expect(html == "<pre class=\"source\"><code class=\"language-\(language)\">\na &lt;b&gt;</code></pre>")
    }

    @Test(arguments: [("#!/bin/sh\necho", "bash"), ("#!/usr/bin/env python3", "python"),
                      ("#!/usr/bin/env -S node --flag\n", "javascript"), ("#!/usr/bin/zsh -f", "bash")])
    func readsTheLanguageOfAScript(_ text: String, _ language: String) {
        #expect(Renderer.language(forScript: text) == language)
        #expect(Renderer.html(for: Data(text.utf8), at: URL(filePath: "/bin/tool")).contains("language-\(language)"))
    }

    @Test(arguments: ["#!/usr/bin/env unknown", "#!", "no shebang"])
    func leavesOtherScriptsPlain(_ text: String) {
        #expect(Renderer.language(forScript: text) == nil)
    }

    /// Every language that the app names must be in the bundled highlight.js.
    @Test func namesOnlyBundledLanguages() throws {
        let web = URL(filePath: #filePath).appending(path: "../../../Resources/web").standardizedFileURL
        let context = JSContext()!
        context.evaluateScript(try String(contentsOf: web.appending(path: "highlight.js"), encoding: .utf8))
        let names = Set(Renderer.languagesByExtension.values).union(Renderer.languagesByName.values)
        for name in names {
            #expect(context.evaluateScript("!!hljs.getLanguage('\(name)')").toBool(), "\(name)")
        }
    }
}

@Suite struct ConfigTests {
    @Test func readsEverySetting() throws {
        let config = try Config(toml: """
            # comment
            editor = "VimR"
            remote_images = false
            unknown = [1, 2]

            [view]
            theme = "serif"
            appearance = "dark"
            zoom = 1.5
            outline = true
            smooth = false
            """)
        #expect(config.theme == "serif")
        #expect(config.appearance == .dark)
        #expect(config.zoom == 1.5)
        #expect(config.editor == "VimR")
        #expect(config.remoteImages == false)
        #expect(config.outline)
        #expect(!config.smooth)
    }

    @Test func readsFonts() throws {
        let config = try Config(toml: "[fonts]\nbase = \"Charter, 'Iowan Old Style', serif\"\nmono = \"Menlo, monospace\"")
        #expect(config.font == "Charter, 'Iowan Old Style', serif")
        #expect(config.monoFont == "Menlo, monospace")
        #expect(try Config(toml: "[fonts]\nbase = \"\"").font == nil)
    }

    @Test(arguments: ["a; b", "a } body { x", "url(x)", "a /* b", "a\\b", "<a>"])
    func refusesFontsThatCouldBreakTheStyle(_ value: String) {
        #expect(throws: Config.Invalid.self) { try Config(toml: "[fonts]\nbase = \"\(value.replacing("\\", with: "\\\\"))\"") }
    }

    @Test func templateMatchesDefaults() throws {
        #expect(try Config(toml: Config.template) == Config())
        #expect(try Config(toml: "") == Config())
    }

    @Test func showsThemeNamesAsTitles() {
        let css = ":root { --bg: #fff; /* --bg: #000; */ --fg: #111; }\n@media (prefers-color-scheme: dark) {\n :root { --bg: #101010; }\n}\n"
        #expect(Theme.variables(in: css, dark: false) == ["--bg": "#fff", "--fg": "#111"])
        #expect(Theme.variables(in: css, dark: true) == ["--bg": "#101010", "--fg": "#111"])
        #expect(Theme.rgb(hex: "#ff8000")?.green == 128.0 / 255)
        #expect(Theme.rgb(hex: "#f00")?.red == 1)
        #expect(Theme.rgb(hex: "red") == nil)
        #expect(Theme.fontFamilies(in: "\"iA Writer Quattro V\", 'IBM Plex Mono', ui-monospace, Menlo, monospace")
            == ["iA Writer Quattro V", "IBM Plex Mono", "Menlo"])
        #expect(Theme.title("writer") == "Writer")
        #expect(Theme.title("solarized-dark") == "Solarized Dark")
    }

    @Test func acceptsWholeNumberZoom() throws {
        #expect(try Config(toml: "[view]\nzoom = 2").zoom == 2)
    }

    @Test(arguments: [
        "[view]\ntheme = ", "[view]\ntheme = 3", "[view]\ntheme = \"../x\"", "[view]\nappearance = \"blue\"",
        "[view]\nzoom = 9", "remote_images = \"no\"", "[fonts]\nmono = 3",
    ])
    func rejectsBadValues(_ toml: String) {
        #expect(throws: Config.Invalid.self) { try Config(toml: toml) }
    }
}

@Suite struct LinkTests {
    let folder: TemporaryFolder
    init() throws { folder = try TemporaryFolder() }

    @Test(arguments: ["https://a.com", "http://a.com", "mailto:a@b.c"])
    func opensWebLinksInTheBrowser(_ text: String) {
        let url = URL(string: text)!
        #expect(LinkAction(url) == .browse(url))
    }

    @Test(arguments: ["javascript:alert(1)", "ssh://host", "x-apple.systempreferences:", "file://server/share/a.md"])
    func blocksOtherSchemes(_ text: String) {
        guard case .blocked = LinkAction(URL(string: text)!) else {
            Issue.record("\(text) was not blocked")
            return
        }
    }

    @Test func opensDocumentsInMarkus() throws {
        let file = try folder.write("a file.md")
        #expect(LinkAction(URL(string: file.absoluteString + "#the-part")!) == .openDocument(file, anchor: "the-part"))
        for name in ["a.txt", "a.swift", "a.sh", "a.py", "Makefile", ".zshrc"] {
            let file = try folder.write(name)
            #expect(LinkAction(file) == .openDocument(file, anchor: nil), "\(name)")
        }
    }

    @Test func opensSafeFilesInTheirDefaultApp() throws {
        for name in ["a.pdf", "a.png", "a.csv", "a.html", "a.svg"] {
            let file = try folder.write(name)
            #expect(LinkAction(file) == .openDefaultApp(file), "\(name)")
        }
    }

    @Test func revealsAnythingThatCouldRun() throws {
        for name in ["a.command", "a.terminal", "a.webloc", "a.fileloc", "a.pkg", "a.unknown",
                     "a.jnlp", "a.provisionprofile", "a.mobileconfig", "a.mobile", "a.configprofile", "a.m3u", "a.m3u8", "a.pls"] {
            let file = try folder.write(name)
            #expect(LinkAction(file) == .reveal(file), "\(name)")
        }
        let program = try folder.write("notes.csv")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        #expect(LinkAction(program) == .reveal(program))

        // A harmless name must not hide what a link points to.
        let disguise = folder.url.appending(path: "a-disguise.pdf")
        try FileManager.default.createSymbolicLink(
            at: disguise, withDestinationURL: folder.url.appending(path: "a.command"))
        #expect(LinkAction(disguise) == .reveal(disguise))
        guard case .reveal = LinkAction(folder.url) else {
            Issue.record("A folder was not revealed")
            return
        }
    }

    @Test func reportsMissingFiles() {
        #expect(LinkAction(folder.url.appending(path: "gone.md")) == .missing("gone.md"))
    }
}

@Suite struct SessionTests {
    @Test func survivesSavingAndLoading() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "new/session.json")
        let session = Session(windows: [.init(frame: "0 0 1 1", selected: 0, tabs: [.init(path: "/a.md", scroll: 12)])])
        try session.save(to: file)
        #expect(Session.load(from: file) == session)
    }

    @Test func treatsDamageAsEmpty() throws {
        let folder = try TemporaryFolder()
        #expect(Session.load(from: try folder.write("session.json", "{")) == Session())
    }
}

@MainActor @Suite(.serialized) struct FileWatcherTests {
    let folder: TemporaryFolder
    init() throws { folder = try TemporaryFolder() }

    /// Runs the change and reports whether the watcher noticed it.
    private func notices(_ url: URL, _ changes: [() throws -> Void]) async throws {
        var count = 0
        let watcher = FileWatcher(url) { count += 1 }
        for (index, change) in changes.enumerated() {
            let before = count
            try change()
            for _ in 0..<200 where count == before { try await Task.sleep(for: .milliseconds(10)) }
            #expect(count > before, "Change \(index) was missed")
            try await Task.sleep(for: .milliseconds(60))
        }
        withExtendedLifetime(watcher) {}
    }

    @Test func noticesWritesAndReplacement() async throws {
        let file = try folder.write("a.md")
        try await notices(file, [
            { try "two".write(to: file, atomically: false, encoding: .utf8) },
            { try "three".write(to: file, atomically: true, encoding: .utf8) },
            { try "four".write(to: file, atomically: false, encoding: .utf8) },
        ])
    }

    @Test func noticesDeletionAndReturn() async throws {
        let file = try folder.write("a.md")
        try await notices(file, [
            { try FileManager.default.removeItem(at: file) },
            { try "back".write(to: file, atomically: false, encoding: .utf8) },
            { try "again".write(to: file, atomically: false, encoding: .utf8) },
        ])
    }

    @Test func noticesAFileWhoseFolderDoesNotExistYet() async throws {
        let file = folder.url.appending(path: "x/y/a.toml")
        try await notices(file, [
            { try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true) },
            { try "here".write(to: file, atomically: false, encoding: .utf8) },
        ])
    }

    @Test func followsSymbolicLinks() async throws {
        let target = try folder.write("target.md")
        let links = folder.url.appending(path: "links")
        try FileManager.default.createDirectory(at: links, withIntermediateDirectories: true)
        let link = links.appending(path: "a.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        try await notices(link, [
            { try "two".write(to: target, atomically: true, encoding: .utf8) },
            { try "three".write(to: target, atomically: false, encoding: .utf8) },
        ])
    }
}

@Suite struct KeyTests {
    /// Types the keys and returns every command that ran.
    private func type(_ keys: String...) -> [KeyCommand] {
        var reader = KeyReader()
        return keys.compactMap { if case .run(let command) = reader.press($0) { command } else { nil } }
    }

    @Test func readsSequencesAndCounts() {
        #expect(type("j", "k", "ctrl+d", "ctrl+u") == [.scroll(1), .scroll(-1), .halfPage(1), .halfPage(-1)])
        #expect(type("g", "g", "G", "]", "]", "[", "[") == [.top, .bottom, .heading(1), .heading(-1)])
        #expect(type("1", "0", "j") == [.scroll(10)])
        #expect(type("g", "t", "g", "T") == [.switchTab(1), .switchTab(-1)])
        #expect(type("3", "g", "t", "2", "g", "T") == [.goToTab(3), .switchTab(-2)])
        #expect(type("H", "2", "L") == [.history(-1), .history(2)])
    }

    @Test func tabKeysAreLeftToTheWindow() {
        var keys = KeyReader()
        #expect(keys.press("tab") == .unused)
        #expect(keys.press("shift+tab") == .unused)
    }

    @Test func gCapitalOShowsTheOutline() {
        #expect(type("g", "O") == [.outline])
        #expect(type("o") == [])
    }

    @Test func aWrongKeyCancelsTheSequence() {
        #expect(type("g", "j", "j") == [.scroll(1)])
        #expect(type("5", "q", "j") == [.scroll(1)])
    }

    @Test func leavesOtherKeysAlone() {
        var reader = KeyReader()
        for key in [" ", "0", "q", "\u{F700}"] { #expect(reader.press(key) == .unused) }
    }

    @Test func limitsHugeCounts() {
        #expect(type("9", "9", "9", "9", "9", "9", "j") == [.scroll(9999)])
    }
}

@Suite struct FinderTests {
    @Test func topSkipsMissingFilesAndStopsAtLimit() {
        let files = ["/a", "/gone", "/b", "/c"].map { URL(filePath: $0) }
        let top = Finder.top(files, limit: 2) { $0.path != "/gone" }
        #expect(top.map(\.path) == ["/a", "/b"])
    }

    private let files = ["/work/api/README.md", "/work/notes/plan.md", "/work/web/README.md", "/work/plan/ideas.md"]
        .map { Finder.Choice(file: URL(filePath: $0)) }

    @Test func listsEverythingWithoutAQuery() {
        #expect(Finder.search("", in: files) == [0, 1, 2, 3])
    }

    @Test func ranksNamesAboveFolders() {
        #expect(Finder.search("PLAN", in: files) == [1, 3])
    }

    @Test func combinesNameAndFolder() {
        #expect(Finder.search("readme web", in: files) == [2])
    }

    @Test func matchesLettersInOrder() {
        #expect(Finder.search("rdm", in: files) == [0, 2])
        #expect(Finder.search("zzz", in: files).isEmpty)
    }
}

@Suite struct ThemeSafetyTests {
    @Test(arguments: [
        "a { background: url(https://e.com) }", "a { background: URL( 'x.png' ) }", "a { background: u\\72l(//e.com) }",
        "a { background: \\75 \\72 \\6c(//e.com) }", "a { background: -webkit-image-set('https://e.com' 1x) }",
        "a { background: im\\61ge-set('https://e.com' 1x) }", "@import url(https://e.com);",
        "a { background: url(data:image/png;base64,AA), url(https://e.com) }", "a { background: src('https://e.com') }",
        "a { background: u\\72\r\nl(//e.com) }", "a { background: u\\72\rl(//e.com) }", "a { background: u\\72\u{C}l(//e.com) }",
        "a { background: image-se\\74\r\n('https://e.com' 1x) }",
    ])
    func findsThemesThatLoadResources(_ css: String) {
        #expect(Theme.loadsResources(css))
    }

    @Test(arguments: [
        ":root { --bg: #fff }", "li::before { content: \"\\2192\" }", "a { background: url(\"data:image/png;base64,AA\") }",
    ])
    func allowsOtherThemes(_ css: String) {
        #expect(!Theme.loadsResources(css))
    }

    @Test func builtInThemesLoadNothing() throws {
        let folder = URL(filePath: #filePath).appending(path: "../../../Resources/themes").standardizedFileURL
        let names = Theme.names(in: folder)
        #expect(names == ["tokyo-night", "writer"])
        for name in names {
            let css = try String(contentsOf: folder.appending(path: name + ".css"), encoding: .utf8)
            #expect(!Theme.loadsResources(css), "\(name)")
        }
    }
}
