import Foundation
import cmark_gfm
import cmark_gfm_extensions

/// Converts document text to HTML. The HTML is untrusted: the page sanitizes it before display.
public enum Renderer {
    public static func isMarkdown(_ url: URL) -> Bool {
        ["md", "markdown", "mdown", "mkd"].contains(url.pathExtension.lowercased())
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

    public static func html(for data: Data) -> String {
        markdown(String(decoding: data, as: UTF8.self))
    }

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
        // Front matter becomes a code block with as many lines, so the lines that cmark counts are
        // the file's lines.
        let stripped = withoutFrontMatter(text)
        var body = codeBlock(frontMatter: text[..<stripped.startIndex]) + stripped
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

    /// Front matter as a YAML code block on the same lines: the two `---` lines become the tags.
    static func codeBlock(frontMatter: Substring) -> String {
        var lines = frontMatter.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        let endsWithNewline = lines.last?.isEmpty == true
        if endsWithNewline { lines.removeLast() }
        // Empty front matter becomes blank lines, not an empty block.
        guard lines.dropFirst().dropLast().contains(where: { !$0.allSatisfy(\.isWhitespace) }) else {
            return String(repeating: "\n", count: frontMatter.filter(\.isNewline).count)
        }
        for index in lines.indices.dropFirst().dropLast() {
            lines[index] = lines[index].replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
        }
        // Themes can style the block by this class. The opening tag ends on the next line, so that
        // the code does not start with an empty line.
        lines[0] = "<pre class=\"front-matter\"><code class=\"language-yaml\""
        lines[lines.count - 1] = "</code></pre>"
        lines[1] = ">" + lines[1]
        return lines.joined(separator: "\n") + (endsWithNewline ? "\n" : "")
    }

    /// The text after a leading YAML block. Text that opens with `---` but never closes it is left alone.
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
