import Foundation
import cmark_gfm
import cmark_gfm_extensions

/// Converts document text to HTML. The HTML is untrusted: the page sanitizes it before display.
public enum Renderer {
    public static func isMarkdown(_ url: URL) -> Bool {
        ["md", "markdown", "mdown", "mkd"].contains(url.pathExtension.lowercased())
    }

    /// Whether a link to the file opens it in Markus. A link to a web page opens the browser.
    public static func isViewable(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return isMarkdown(url) || ext == "txt" || (language(for: url) != nil && !["html", "htm", "xhtml"].contains(ext))
    }

    /// Markus reads the whole file and shows it in one page, so a larger file could hang the app.
    public static let sizeLimit = 10_000_000

    public struct TooLarge: LocalizedError {
        public let name: String
        public var errorDescription: String? { "\(name) is too large to show. Markus shows files up to 10 MB." }
    }

    /// Reads a document, or throws `TooLarge`.
    public static func read(_ url: URL) throws -> Data {
        let size = try url.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        if size > sizeLimit { throw TooLarge(name: url.lastPathComponent) }
        return try Data(contentsOf: url)
    }

    public static func html(for data: Data, at url: URL) -> String {
        let text = String(decoding: data, as: UTF8.self)
        if isMarkdown(url) { return markdown(text) }
        if let language = language(for: url) ?? language(forScript: text) { return code(text, language: language) }
        return plainText(text)
    }

    /// The highlight.js language for a source file, from its name.
    public static func language(for url: URL) -> String? {
        let name = url.lastPathComponent
        return languagesByName[name] ?? languagesByName[name.lowercased()]
            ?? languagesByExtension[url.pathExtension.lowercased()]
    }

    /// The language that a script's first line names, as in `#!/usr/bin/env python3`.
    static func language(forScript text: String) -> String? {
        guard text.hasPrefix("#!") else { return nil }
        let line = text.prefix { !$0.isNewline }.prefix(200)
        let words = line.dropFirst(2).split(separator: " ")
        // `/usr/bin/env -S node` names the program after any options.
        let program = (words.first?.hasSuffix("/env") == true ? words.dropFirst().first { !$0.hasPrefix("-") } : words.first)
            .map { String($0.split(separator: "/").last ?? $0) } ?? ""
        let languages = ["sh": "bash", "bash": "bash", "zsh": "bash", "ksh": "bash", "dash": "bash",
                         "node": "javascript", "deno": "typescript", "bun": "javascript",
                         "ruby": "ruby", "perl": "perl", "lua": "lua", "Rscript": "r", "swift": "swift",
                         "php": "php", "make": "makefile"]
        if program.hasPrefix("python") { return "python" }
        return languages[program]
    }

    public static let languagesByExtension: [String: String] = [
        "js": "javascript", "mjs": "javascript", "cjs": "javascript", "jsx": "javascript",
        "ts": "typescript", "mts": "typescript", "cts": "typescript", "tsx": "typescript",
        "sh": "bash", "bash": "bash", "zsh": "bash", "ksh": "bash",
        "py": "python", "pyi": "python", "rb": "ruby", "pl": "perl", "pm": "perl", "lua": "lua", "r": "r",
        "php": "php", "ex": "elixir", "exs": "elixir", "nix": "nix",
        "go": "go", "rs": "rust", "swift": "swift", "java": "java", "kt": "kotlin", "kts": "kotlin",
        "cs": "csharp", "vb": "vbnet", "c": "c", "h": "c", "cc": "cpp", "cpp": "cpp", "cxx": "cpp",
        "hpp": "cpp", "hh": "cpp", "hxx": "cpp", "m": "objectivec", "mm": "objectivec",
        "css": "css", "scss": "scss", "less": "less", "html": "xml", "htm": "xml", "xhtml": "xml", "xml": "xml",
        "json": "json", "jsonc": "json", "yaml": "yaml", "yml": "yaml", "toml": "ini", "ini": "ini",
        "cfg": "ini", "sql": "sql", "graphql": "graphql", "gql": "graphql",
        "diff": "diff", "patch": "diff", "mk": "makefile", "wat": "wasm",
    ]

    public static let languagesByName: [String: String] = [
        "Makefile": "makefile", "makefile": "makefile", "GNUmakefile": "makefile",
        "Dockerfile": "dockerfile", "Containerfile": "dockerfile",
        "Gemfile": "ruby", "Rakefile": "ruby", "Podfile": "ruby", "Brewfile": "ruby",
        ".bashrc": "bash", ".bash_profile": "bash", ".profile": "bash",
        ".zshrc": "bash", ".zshenv": "bash", ".zprofile": "bash",
        ".gitconfig": "ini", ".editorconfig": "ini",
    ]

    public static func markdown(_ text: String) -> String {
        _ = registerExtensions
        // Footnotes stay off until swift-cmark fixes a crash in them. See ROADMAP.md.
        // SOURCEPOS marks each block with its lines, so `file.md:42` can find one.
        let options = CMARK_OPT_UNSAFE | CMARK_OPT_SOURCEPOS
        guard let parser = cmark_parser_new(options) else { return "" }
        defer { cmark_parser_free(parser) }
        for name in ["table", "strikethrough", "autolink", "tasklist"] {
            if let ext = cmark_find_syntax_extension(name) {
                cmark_parser_attach_syntax_extension(parser, ext)
            }
        }
        // Front matter becomes blank lines, so the lines that cmark counts are the file's lines.
        let stripped = withoutFrontMatter(text)
        var body = String(repeating: "\n", count: text[..<stripped.startIndex].filter(\.isNewline).count) + stripped
        body.withUTF8 { bytes in
            bytes.withMemoryRebound(to: CChar.self) { chars in
                cmark_parser_feed(parser, chars.baseAddress, chars.count)
            }
        }
        guard let document = cmark_parser_finish(parser) else { return "" }
        defer { cmark_node_free(document) }
        guard let output = cmark_render_html(document, options, cmark_parser_get_syntax_extensions(parser))
        else { return "" }
        defer { free(output) }
        return String(cString: output)
    }

    public static func plainText(_ text: String) -> String {
        // HTML drops a newline that directly follows <pre>.
        "<pre class=\"plain\">\n\(escaped(text))</pre>"
    }

    /// A whole source file, as one code block that the page highlights.
    public static func code(_ text: String, language: String) -> String {
        "<pre class=\"source\"><code class=\"language-\(language)\">\(escaped(text))</code></pre>"
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// Drops a leading YAML block. Text that opens with `---` but never closes it is left alone.
    static func withoutFrontMatter(_ text: String) -> Substring {
        let text = text.hasPrefix("\u{FEFF}") ? text.dropFirst() : text[...]
        // Swift treats "\r\n" as one newline character, so this handles Windows files too.
        var rest = text
        func nextLine() -> Substring? {
            guard !rest.isEmpty else { return nil }
            let end = rest.firstIndex(where: \.isNewline) ?? rest.endIndex
            defer { rest = end == rest.endIndex ? rest[end...] : rest[rest.index(after: end)...] }
            return rest[..<end]
        }
        func isMarker(_ line: Substring, _ markers: Set<String>) -> Bool {
            markers.contains(line.trimmingCharacters(in: .whitespaces))
        }
        guard text.hasPrefix("---"), let opening = nextLine(), isMarker(opening, ["---"]) else { return text }
        var isFirst = true
        while let line = nextLine() {
            if !line.hasPrefix(" "), isMarker(line, ["---", "..."]) { return rest }
            if line.allSatisfy(\.isWhitespace) || line.hasPrefix("#") { continue }
            // A `---` pair around prose is two horizontal rules, not front matter.
            if isFirst, line.firstMatch(of: /^[^\s:][^:]*:(\s|$)/) == nil { return text }
            isFirst = false
        }
        return text
    }

    private static let registerExtensions: Void = cmark_gfm_core_extensions_ensure_registered()
}
