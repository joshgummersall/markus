import Foundation
import PDFKit
import Testing
import WebKit
@testable import MarkusCore

/// Runs the app's real page and script in WebKit.
@MainActor
final class PageHarness: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    let webView: WKWebView
    private let world = PageWorld.shared
    private var loaded: CheckedContinuation<Void, Never>?
    private(set) var messages: [[String: Any]] = []
    let mermaid: MermaidLibrary

    /// With `styled`, the page has the app's styles and its default theme.
    init(width: Double = 800, remoteImages: Bool = true, styled: Bool = false) async throws {
        let web = URL(filePath: #filePath).appending(path: "../../../Resources/web").standardizedFileURL
        mermaid = MermaidLibrary(folder: web)
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let read = { (name: String) in try String(contentsOf: web.appending(path: name), encoding: .utf8) }
        let script = PageShell.script(
            page: try read("page.js"), worker: try read("highlight.js") + "\n" + read("highlight-worker.js"))
        configuration.userContentController.addUserScript(
            WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world))
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: width, height: 600), configuration: configuration)
        super.init()
        configuration.userContentController.add(self, contentWorld: world, name: "markus")
        configuration.userContentController.addScriptMessageHandler(mermaid, contentWorld: world, name: "mermaid")
        webView.navigationDelegate = self
        let shell = PageShell.html(
            try read("page.html").replacing("/*BASE*/", with: styled ? try read("base.css") : ""),
            css: styled ? try read("../themes/markus.css") : "", remoteImages: remoteImages)
        await withCheckedContinuation {
            loaded = $0
            webView.loadHTMLString(shell, baseURL: nil)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded?.resume()
        loaded = nil
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        messages.append(message.body as? [String: Any] ?? [:])
    }

    @discardableResult
    func run(_ script: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        try await webView.callAsyncJavaScript(script, arguments: arguments, contentWorld: world)
    }

    @discardableResult
    func render(_ markdown: String, remoteImages: Bool = true, isNew: Bool = false) async throws -> [[String: Any]] {
        try await run(
            "return markus.render(html, { base: 'file:///docs/guide/a.md', remoteImages, isNew })",
            ["html": Renderer.markdown(markdown), "remoteImages": remoteImages, "isNew": isNew]) as? [[String: Any]] ?? []
    }

    /// Ends a glide at once, since the hidden test page draws no frames.
    func settle() async throws {
        try await run("markus.finishGlide()")
    }

    /// Prints the page to a PDF, without the print dialog.
    func pdf() async throws -> PDFDocument {
        let file = FileManager.default.temporaryDirectory.appending(path: "markus-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        let window = NSWindow(contentRect: webView.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        let operation = await PagePrint.operation(for: webView)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        operation.printInfo.jobDisposition = .save
        operation.printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = file
        await PagePrint.run(operation, on: window)
        return try #require(PDFDocument(url: file))
    }

    @discardableResult
    func content() async throws -> String {
        try await run("return document.querySelector('article').innerHTML") as? String ?? ""
    }
}

@MainActor @Suite(.serialized) struct PageTests {
    @Test func removesAnythingThatCouldRunOrPhish() async throws {
        let page = try await PageHarness()
        try await page.render("""
            <script>document.body.id = "ran"</script>
            <img src="x.png" onerror="document.body.id = 'ran'">
            <iframe src="https://example.com"></iframe>
            <form action="https://example.com"><input type="password"><button>Send</button>kept</form>
            <svg><a xlink:href="javascript:1"><text>drawn</text></a></svg>
            <p style="position:fixed">styled</p>

            [bad](javascript:alert(1)) <a href="JaVaScRiPt:alert(1)">bad</a> <a href="data:text/html,x">bad</a>
            """)
        let html = try await page.content()
        for text in ["<script", "onerror", "iframe", "<form", "password", "<button", "<svg", "style=", "javascript", "data:"] {
            #expect(!html.localizedCaseInsensitiveContains(text), "\(text) survived")
        }
        #expect(html.contains("kept"))
        #expect(try await page.run("return document.body.id") as? String == "")
    }

    @Test func keepsSafeHTML() async throws {
        let page = try await PageHarness()
        try await page.render("<details open><summary>S</summary>\n\nText <kbd>K</kbd> H<sub>2</sub>O\n\n</details>\n\n<p align=\"center\">mid</p>")
        let html = try await page.content()
        for text in ["<details open", "<summary>", "<kbd>", "<sub>", "align=\"center\""] {
            #expect(html.contains(text), "\(text) was lost")
        }
    }

    @Test func resolvesImagesAndLinks() async throws {
        let page = try await PageHarness()
        try await page.render("![a](../img/a%20b.png) ![r](https://e.com/r.png) [other](b.md#part)")
        var html = try await page.content()
        #expect(html.contains("markus-file://local/docs/img/a%20b.png"))
        #expect(html.contains("src=\"https://e.com/r.png\""))
        #expect(html.contains("href=\"file:///docs/guide/b.md#part\""))

        try await page.render("![r](https://e.com/r.png) <img srcset=\"https://e.com/1.png 1x, l.png 2x\">", remoteImages: false)
        html = try await page.content()
        #expect(!html.contains("e.com"))
        #expect(html.contains("markus-file://local/docs/guide/l.png 2x"))
    }

    @Test func reportsHeadingsWithGitHubAnchors() async throws {
        let page = try await PageHarness()
        let headings = try await page.render("# Hello, World!\n## Setup\n## Setup\n### `code` & más")
        #expect(headings.map { $0["anchor"] as? String } == ["hello-world", "setup", "setup-1", "code--más"])
        #expect(headings.map { $0["level"] as? Int } == [1, 2, 2, 3])
    }

    @Test func highlightsCode() async throws {
        let page = try await PageHarness()
        try await page.render("```swift\nlet x = 1\n```\n\n```nope\n<b>\n```")
        for _ in 0..<100 where try await !page.content().contains("hljs-keyword") {
            try await Task.sleep(for: .milliseconds(10))
        }
        let html = try await page.content()
        #expect(html.contains("hljs-keyword"))
        #expect(html.contains("&lt;b&gt;"))
    }

    @Test func updatesOnlyChangedBlocksAndKeepsThePlace() async throws {
        let page = try await PageHarness()
        let paragraphs = (0..<200).map { "Paragraph \($0)" }
        try await page.render(paragraphs.joined(separator: "\n\n"))
        try await page.run("""
            window.kept = document.querySelectorAll("p")[100];
            window.scrollTo(0, kept.getBoundingClientRect().top - 50);
            """)
        let edited = ["New first", "New second"] + paragraphs.dropLast() + ["Changed last"]
        try await page.render(edited.joined(separator: "\n\n"))
        #expect(try await page.run("return kept.isConnected") as? Bool == true)
        let top = try await page.run("return kept.getBoundingClientRect().top") as? Double
        #expect(abs((top ?? 0) - 50) < 2)
        #expect(try await page.run("return [...document.querySelectorAll('p')].map((p) => p.textContent)") as? [String] == edited)
    }

    @Test func matchesAFullRenderAfterAnyEdit() async throws {
        let page = try await PageHarness()
        for text in ["a\n\nb\n\nc", "a\n\nc", "a\n\na\n\nc", "", "# x\n\n```\ncode\n```\n\nb", "b", "b\n\nb\n\nb"] {
            try await page.render(text)
            let clean = try await PageHarness()
            try await clean.render(text)
            #expect(try await page.content() == clean.content())
        }
    }

    @Test func reportsClicksAndScrollsToHeadings() async throws {
        let page = try await PageHarness()
        try await page.render("[web](https://e.com) [in](#far) [none](#gone)\n\n" + String(repeating: "x\n\n", count: 200) + "# Far\n\n" + String(repeating: "x\n\n", count: 200))
        try await page.run("for (const a of document.querySelectorAll('a')) a.click()")
        #expect(try await page.run("return markus.scrollToAnchor('gone')") as? String == "missing")
        #expect(try await page.run("return markus.scrollToAnchor('far')") as? String == "moved")
        #expect(try await page.run("return markus.scrollToAnchor('far')") as? String == "stayed")
        #expect(try await page.run("return window.scrollY") as? Double ?? 0 > 1000)
        try await page.render("# New", isNew: true)
        #expect(try await page.run("return window.scrollY") as? Double == 0)
        #expect(page.messages.contains { $0["type"] as? String == "link" && $0["href"] as? String == "https://e.com/" })
        #expect(page.messages.contains { $0["type"] as? String == "anchor" && $0["anchor"] as? String == "far" })
    }

    @Test func landsOnAFarHeadingWhenBlocksAreTall() async throws {
        let page = try await PageHarness()
        // Blocks far from the screen skip layout, so their heights are guesses until they come near.
        let tall = String(repeating: "several words that wrap ", count: 120)
        let text = (0..<80).map { "\($0) \(tall)" }.joined(separator: "\n\n") + "\n\n# Far\n\nend\n"
        try await page.render(text)
        #expect(try await page.run("return markus.scrollToAnchor('far')") as? String == "moved")
        try await Task.sleep(for: .milliseconds(600))
        let top = try await page.run("return document.querySelector('[data-anchor=far]').getBoundingClientRect().top") as? Double
        let height = try await page.run("return innerHeight") as? Double ?? 0
        #expect((top ?? -1) >= 0 && (top ?? height) < height)
    }

    @Test func scrollsToALineOfAMarkdownFile() async throws {
        let page = try await PageHarness()
        // Front matter takes four lines, so the last paragraph is on line 1004.
        let text = "---\ntitle: Hi\n---\n\n" + (1...500).map { "paragraph \($0)\n" }.joined(separator: "\n")
        try await page.run("markus.render(html, { base: 'file:///a.md', remoteImages: true, isNew: true })",
                           ["html": Renderer.markdown(text)])
        #expect(try await page.run("return markus.scrollToAnchor('L504')") as? String == "moved")
        #expect(try await page.run("return window.scrollY") as? Double ?? 0 > 1000)
        #expect(try await page.run("return document.querySelector('.markus-line') !== null") as? Bool == true)
        #expect(try await page.run("return markus.scrollToAnchor('L1')") as? String == "moved")
        #expect(try await page.run("return window.scrollY") as? Double == 0)
    }

    @Test func keepsLinesRightAfterAnEdit() async throws {
        let page = try await PageHarness()
        let paragraphs = (1...50).map { "Paragraph \($0)" }
        try await page.render(paragraphs.joined(separator: "\n\n"))
        try await page.run("window.kept = document.querySelectorAll('p')[40]")
        try await page.render((["Added"] + paragraphs).joined(separator: "\n\n"))
        #expect(try await page.run("return kept.isConnected") as? Bool == true)
        // Paragraph 41 is the 42nd after the new one, on line 83.
        #expect(try await page.run("return kept.dataset.sourcepos.split(':')[0]") as? String == "83")
    }

    @Test func movesByHeadingAndEdge() async throws {
        let page = try await PageHarness()
        let filler = String(repeating: "x\n\n", count: 60)
        try await page.run("const s = document.createElement('style'); s.textContent = 'h1 { scroll-margin-top: 16px }'; document.head.append(s)")
        try await page.render((1...4).map { "# H\($0)\n\n\(filler)" }.joined(separator: "\n"))
        func top() async throws -> String? {
            try await page.run("return [...document.querySelectorAll('h1')].find((h) => Math.abs(h.getBoundingClientRect().top - 16) < 3)?.textContent") as? String
        }
        #expect(try await page.run("return markus.scrollToHeading(1)") as? Bool == true)
        #expect(try await page.run("return markus.scrollToHeading(1)") as? Bool == true)
        let here = try await top()
        try await page.run("markus.scrollToHeading(-1)")
        let previous = try await top()
        #expect(here != nil && previous != nil && here! > previous!)
        try await page.run("markus.scrollToEdge(true)")
        try await page.settle()
        #expect(try await page.run("return Math.abs(scrollY + innerHeight - document.documentElement.scrollHeight) < 2") as? Bool == true)
        #expect(try await page.run("return markus.scrollToEdge(false)") as? Bool == true)
        try await page.settle()
        #expect(try await page.run("return markus.scrollToEdge(false)") as? Bool == false)
    }

    @Test func namesTheSectionAtTheTopOfTheWindow() async throws {
        let page = try await PageHarness()
        let filler = String(repeating: "x\n\n", count: 60)
        try await page.render("# One\n\n\(filler)## Two\n\n\(filler)### Three\n\n\(filler)## Four\n\nend\n")
        func section() async throws -> String? { try await page.run("return markus.currentHeading()") as? String }
        #expect(try await section() == "one")
        // Text above the first heading, or a bounce past the top, still marks the first heading.
        try await page.render("intro\n\n\(filler)# One\n\n\(filler)## Two\n")
        #expect(try await section() == "one")
        try await page.run("window.scrollTo(0, -50)")
        #expect(try await section() == "one")
        try await page.render("# One\n\n\(filler)## Two\n\n\(filler)### Three\n\n\(filler)## Four\n\nend\n")
        try await page.run("markus.scrollToAnchor('three')")
        #expect(try await section() == "three")
        // A section counts once its heading is in the top third of the window.
        try await page.run("markus.scrollToAnchor('two')")
        let two = try await page.run("return scrollY") as? Double ?? 0
        let third = try await page.run("return innerHeight / 3") as? Double ?? 0
        try await page.run("window.scrollTo(0, y)", ["y": two - third * 0.8])
        #expect(try await section() == "two")
        try await page.run("window.scrollTo(0, y)", ["y": two - third * 1.5])
        #expect(try await section() == "one")
        // Text after the last subsection still belongs to it, and a short last section counts at the bottom.
        try await page.run("markus.scrollToEdge(true)")
        try await page.settle()
        #expect(try await section() == "four")
    }

    @Test func marksTheHeadingThatAJumpWentTo() async throws {
        let page = try await PageHarness()
        let filler = String(repeating: "x\n\n", count: 60)
        try await page.render("# One\n\n\(filler)## Short\n\nx\n\n## Next\n\n\(filler)## Develop\n\nx\n\n## License\n\nend\n")
        func section() async throws -> String? { try await page.run("return markus.currentHeading()") as? String }
        // Neither of the last two headings can reach the top of the window.
        try await page.run("markus.scrollToAnchor('develop')")
        #expect(try await section() == "develop")
        try await page.run("markus.scrollToAnchor('license')")
        #expect(try await section() == "license")
        // This jump does not move the page.
        #expect(try await page.run("return markus.scrollToAnchor('develop')") as? String == "stayed")
        #expect(try await section() == "develop")
        // The next heading is also in the top third.
        try await page.run("markus.scrollToAnchor('short')")
        #expect(try await section() == "short")
        // Moving away forgets the jump, so coming back marks the usual heading.
        try await page.run("markus.scrollToAnchor('develop')")
        try await page.run("window.scrollBy(0, -20)")
        _ = try await section()
        try await page.run("window.scrollBy(0, 20)")
        #expect(try await section() == "license")
        try await page.run("markus.scrollToAnchor('develop'); markus.scrollToEdge(true)")
        try await page.settle()
        #expect(try await section() == "license")
    }

    @Test func jumpsWhenSmoothIsOff() async throws {
        let page = try await PageHarness()
        try await page.render(String(repeating: "x\n\n", count: 200))
        try await page.run("markus.setSmooth(false); markus.scrollToEdge(true); markus.scrollLines(-1)")
        #expect(try await page.run("return Math.abs(scrollY + innerHeight + 60 - document.documentElement.scrollHeight) < 2") as? Bool == true)
    }

    @Test func followsLinkHints() async throws {
        let page = try await PageHarness()
        try await page.render("plain")
        #expect(try await page.run("return markus.showHints(false)") as? Bool == false)
        #expect(try await page.run("return markus.typeHint('s')") as? Bool == false)

        try await page.render((0..<20).map { "[l\($0)](https://e.com/\($0))" }.joined(separator: " ") + "\n\n" + String(repeating: "x\n\n", count: 200) + "[far](https://e.com/far)")
        #expect(try await page.run("return markus.showHints(true)") as? Bool == true)
        let labels = try await page.run("return [...document.querySelectorAll('.markus-hint')].map((h) => h.textContent)") as? [String] ?? []
        #expect(labels.count == 20)
        #expect(Set(labels).count == 20)
        for key in labels[17] { try await page.run("return markus.typeHint(key)", ["key": String(key)]) }
        #expect(page.messages.contains { $0["href"] as? String == "https://e.com/17" && $0["destination"] as? String == "backgroundTab" })
        #expect(try await page.run("return document.querySelectorAll('.markus-hint').length") as? Int == 0)

        // Without Shift the link opens here; with Shift on any letter it opens in a new tab in front.
        try await page.run("markus.showHints(false)")
        try await page.run("return markus.typeHint(key)", ["key": labels[5].prefix(1).uppercased()])
        try await page.run("return markus.typeHint(key)", ["key": String(labels[5].suffix(1))])
        #expect(page.messages.contains { $0["href"] as? String == "https://e.com/5" && $0["destination"] as? String == "newTab" })
        for (index, shift) in [(3, false), (4, true)] {
            try await page.run("markus.showHints(false)")
            for key in labels[index] {
                try await page.run("return markus.typeHint(key)", ["key": shift ? key.uppercased() : String(key)])
            }
            #expect(page.messages.contains {
                $0["href"] as? String == "https://e.com/\(index)" && $0["destination"] as? String == (shift ? "newTab" : "sameTab")
            })
        }

        // After `F`, Shift changes nothing.
        try await page.run("markus.showHints(true)")
        for key in labels[6] { try await page.run("return markus.typeHint(key)", ["key": key.uppercased()]) }
        #expect(page.messages.contains { $0["href"] as? String == "https://e.com/6" && $0["destination"] as? String == "backgroundTab" })
    }

    @Test(arguments: [("click", false, 0, "sameTab"), ("click", true, 0, "newTab"), ("auxclick", false, 1, "backgroundTab")])
    func choosesTheTabForAClick(type: String, command: Bool, button: Int, destination: String) async throws {
        let page = try await PageHarness()
        try await page.render("[a](https://e.com/a)")
        try await page.run(
            "document.querySelector('a').dispatchEvent(new MouseEvent(type, { bubbles: true, cancelable: true, metaKey: command, button }))",
            ["type": type, "command": command, "button": button])
        #expect(page.messages.contains { $0["href"] as? String == "https://e.com/a" && $0["destination"] as? String == destination })
    }

    @Test func findsTextAndClearsTheHighlight() async throws {
        let page = try await PageHarness()
        try await page.render("One **tw**o\n\nTWO\n\ntw\n\no\n\n```swift\nlet two = 2\n```\n\n" + String(repeating: "x\n\n", count: 200) + "last two")
        func find(_ text: String, _ step: Int) async throws -> [String: Int]? {
            try await page.run("return markus.find(text, step)", ["text": text, "step": step]) as? [String: Int]
        }
        // Matches cross formatting and ignore case, but do not join separate paragraphs.
        #expect(try await find("two", 0) == ["number": 1, "total": 4])
        #expect(try await find("two", 1) == ["number": 2, "total": 4])
        #expect(try await find("two", -2) == ["number": 4, "total": 4])
        #expect(try await page.run("return scrollY") as? Double ?? 0 > 500)
        #expect(try await find("two", 1) == ["number": 1, "total": 4])
        #expect(try await page.run("return CSS.highlights.get('markus-match').size") as? Int == 4)

        // A capital letter makes the search match case.
        #expect(try await find("TWO", 0)?["total"] == 1)
        #expect(try await find("Two", 0)?["total"] == 0)
        _ = try await find("two", 0)

        // An edit keeps the search and updates the matches.
        try await page.render("two two")
        #expect(try await page.run("return CSS.highlights.get('markus-match').size") as? Int == 2)
        #expect(try await find("absent", 0) == ["number": 0, "total": 0])
        _ = try await find("two", 0)
        try await page.run("document.body.dispatchEvent(new MouseEvent('mousedown', { bubbles: true }))")
        #expect(try await page.run("return CSS.highlights.size") as? Int == 0)
        // After clearing, the next match is the first one on screen.
        #expect(try await find("two", 1) == ["number": 1, "total": 2])
    }

    @Test func keepsThePlaceWhenTheWidthChanges() async throws {
        let page = try await PageHarness()
        let words = String(repeating: "several words that wrap ", count: 30)
        try await page.render((0..<60).map { "\($0) \(words)" }.joined(separator: "\n\n"))
        try await page.run("document.querySelectorAll('p')[30].scrollIntoView()")
        try await Task.sleep(for: .milliseconds(350))
        page.webView.setFrameSize(NSSize(width: 480, height: 600))
        for _ in 0..<100 where try await page.run("return innerWidth") as? Int != 480 {
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(100))
        let top = try await page.run("return document.querySelectorAll('p')[30].getBoundingClientRect().top") as? Double
        #expect(abs(top ?? 999) < 3)
    }

    // MARK: Attacks

    /// Named form controls once replaced `document.body` and its children, so that HTML skipped the sanitizer.
    @Test func namedElementsCannotSkipTheSanitizer() async throws {
        let page = try await PageHarness()
        try await page.render("""
            <form name="body" id="f"><p>hi</p></form>
            <fieldset form="f" name="childNodes"><style>p { color: red }</style><input type="password"><img src="https://e.com/a.png"></fieldset>
            <fieldset form="f" name="childNodes"><p>second</p></fieldset>
            """, remoteImages: false)
        let html = try await page.content()
        for text in ["<style", "password", "e.com", "<fieldset", "name="] {
            #expect(!html.contains(text), "\(text) survived")
        }
        #expect(html.contains("second"))
    }

    @Test(arguments: ["querySelector", "body", "getElementById", "documentElement", "createElement"])
    func namedElementsCannotBlockTheNextDocument(_ name: String) async throws {
        let page = try await PageHarness()
        try await page.render("<img name=\"\(name)\" src=\"x.png\">\n\nuntrusted")
        try await page.render("# Trusted", isNew: true)
        let html = try await page.content()
        #expect(html.contains("Trusted"))
        #expect(!html.contains("untrusted"))
    }

    @Test(arguments: [
        "x.png 1x,https://e.com/a.png 2x", "x.png 1x ,https://e.com/a.png 2x", "x.png,\thttps://e.com/a.png",
        "x.png 1x https://e.com/a.png", "x.png (,https://e.com/a.png 1x", "https://e.com/a.png",
    ])
    func imageSetsObeyTheRemoteImageSetting(_ set: String) async throws {
        let page = try await PageHarness()
        try await page.render("<img alt=\"a\" srcset=\"\(set)\">", remoteImages: false)
        // A file name may contain the text of an address, so look at what WebKit would load.
        let source = try await page.run("""
            const image = document.querySelector("img");
            await new Promise((done) => setTimeout(done, 50));
            return image.currentSrc + " " + (image.getAttribute("srcset") ?? "");
            """) as? String ?? "failed"
        #expect(source.firstMatch(of: /(^|[\s,])https?:/) == nil, "\(source)")
    }

    @Test func keepsEveryLocalImageInASet() async throws {
        let page = try await PageHarness()
        try await page.render("<img srcset=\"a.png 1x,b.png 2x, c.png 300w\">")
        let html = try await page.content()
        for name in ["a.png 1x", "b.png 2x", "c.png 300w"] { #expect(html.contains(name)) }
    }

    @Test func copiesOnlyVisibleText() async throws {
        let page = try await PageHarness()
        try await page.render("""
            <pre><code>one<br>two<ruby><rp>; hidden</rp></ruby><span class="markus-copy">; button</span></code></pre>

            <div><code>trap</code><a class="markus-copy other" href="https://e.com">link</a></div>
            """)
        #expect(try await page.run("return document.querySelectorAll('.markus-copy').length") as? Int == 1)
        let shown = try await page.run("""
            document.querySelector("button.markus-copy").click();
            document.querySelector("a.other").click();
            return document.querySelector("pre").innerText;
            """) as? String
        try await Task.sleep(for: .milliseconds(100))
        let copied = page.messages.filter { $0["type"] as? String == "copy" }.map { $0["text"] as? String }
        #expect(copied == [shown])
        #expect(shown?.hasPrefix("one\ntwo") == true)
    }

    @Test(arguments: ["<rp><code>hidden</code></rp>", "<details><summary></summary><code>hidden</code></details>"])
    func copiesTheBlockOnScreen(_ decoy: String) async throws {
        let page = try await PageHarness()
        try await page.render("<pre>\(decoy)<code>shown</code></pre>")
        try await page.run("document.querySelector('button.markus-copy').click()")
        try await Task.sleep(for: .milliseconds(100))
        #expect(page.messages.filter { $0["type"] as? String == "copy" }.map { $0["text"] as? String } == ["shown"])
    }

    @Test(arguments: [true, false])
    func refusesWebAddressesWithoutRemoteImages(_ remoteImages: Bool) async throws {
        let page = try await PageHarness(remoteImages: remoteImages)
        let refused = try await page.run("""
            let refused = false;
            document.addEventListener("securitypolicyviolation", () => { refused = true; });
            const style = document.createElement("style");
            style.textContent = "body { background: url(http://127.0.0.1:9/x) }";
            document.head.append(style);
            await new Promise((done) => setTimeout(done, 300));
            return refused;
            """) as? Bool
        #expect(refused == !remoteImages)
    }

    @Test func keepsLabelTextShort() async throws {
        let page = try await PageHarness()
        let long = String(repeating: "\u{202E}\u{0628}", count: 50_000)
        let headings = try await page.render("<h1>Notes<rp>\(long)</rp></h1>\n\n<a href=\"\(long)\" title=\"\(long)\">link</a>")
        let title = try #require(headings.first?["title"] as? String)
        let anchor = try #require(headings.first?["anchor"] as? String)
        #expect(title.hasPrefix("Notes") && title.utf16.count <= 300)
        #expect(anchor.hasPrefix("notes") && anchor.utf16.count <= 300)
        #expect(try await page.run("return document.querySelector('a').title.length") as? Int == 300)
        try await page.run("document.querySelector('a').dispatchEvent(new MouseEvent('mouseover', { bubbles: true }))")
        try await Task.sleep(for: .milliseconds(100))
        let address = try #require(page.messages.last { $0["type"] as? String == "hover" }?["href"] as? String)
        #expect(address.utf16.count == 2_000)
    }

    @Test func stopsHighlightingThatTakesTooLong() async throws {
        let page = try await PageHarness()
        let block = "```java\n" + String(repeating: "$", count: 9_990) + "\n```\n\n"
        let start = ContinuousClock.now
        try await page.render(String(repeating: block, count: 60))
        try await Task.sleep(for: .milliseconds(300))
        try await page.content() // Waits until the page is idle.
        #expect(ContinuousClock.now - start < .seconds(10))

        // The next render starts again.
        try await page.render("```swift\nlet a = 1\n```", isNew: true)
        for _ in 0..<100 where try await !page.content().contains("hljs-keyword") {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(try await page.content().contains("hljs-keyword"))
    }

    @Test func leavesASlowBlockPlainAndGoesOn() async throws {
        let page = try await PageHarness()
        try await page.render("```perl\n" + String(repeating: "m{", count: 60_000) + "\n```\n\n```swift\nlet a = 1\n```")
        for _ in 0..<300 where try await !page.content().contains("hljs-keyword") {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(try await page.run("return document.querySelector('code').children.length") as? Int == 0)
        #expect(try await page.content().contains("hljs-keyword"))
    }

    @Test func highlightsEveryBlockForPrinting() async throws {
        let page = try await PageHarness()
        let blocks = String(repeating: "```swift\nlet x = 1\n```\n\n" + String(repeating: "Text.\n\n", count: 60), count: 20)
        try await page.render(blocks + "```nope\nx\n```\n\n```\nplain\n```")
        try await page.run("await markus.finishBlocks()")
        #expect(try await page.run("return document.querySelectorAll('.hljs-keyword').length") as? Int == 20)
        // With nothing left to do, it finishes at once.
        let start = ContinuousClock.now
        try await page.run("await markus.finishBlocks()")
        #expect(ContinuousClock.now - start < .seconds(1))
    }

    @Test func printsWholeLinesAndKeepsHeadingsWithTheirText() async throws {
        let page = try await PageHarness(styled: true)
        let long = String(repeating: "word ", count: 40)
        var text = ""
        for number in 1...30 {
            text += "## Heading \(number)\n\n\(String(repeating: "Some plain words. ", count: 10 + number * 3))\n\n"
            text += "```\n\(long)END\n```\n\n| A | B |\n|---|---|\n| \(long)CELL | b |\n\n"
        }
        try await page.render(text + "LAST")
        let before = try await page.run("window.scrollTo(0, 1500); return window.scrollY") as? Double

        let pdf = try await page.pdf()
        let whole = try #require(pdf.string)
        #expect(whole.components(separatedBy: "END").count - 1 == 30)
        #expect(whole.components(separatedBy: "CELL").count - 1 == 30)
        #expect(whole.contains("LAST"))
        #expect(!whole.contains("Copy"))
        for index in 0..<pdf.pageCount {
            let sheet = try #require(pdf.page(at: index))
            let all = try #require(sheet.selection(for: sheet.bounds(for: .mediaBox)))
            let lines = all.selectionsByLine().filter { $0.string?.contains(/\w/) == true }
            let lowest = lines.min { $0.bounds(for: sheet).minY < $1.bounds(for: sheet).minY }
            #expect(lowest?.string?.contains("Heading") != true, "page \(index + 1) ends with a heading")
        }
        #expect(try await page.run("return window.scrollY") as? Double == before)
    }
}
