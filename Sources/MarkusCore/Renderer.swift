import Foundation
import cmark_gfm
import cmark_gfm_extensions

/// Converts document text to HTML. The HTML is untrusted: the page sanitizes it before display.
public enum Renderer {
    public static func isMarkdown(_ url: URL) -> Bool {
        ["md", "markdown", "mdown", "mkd"].contains(url.pathExtension.lowercased())
    }

    public static func html(for data: Data, at url: URL) -> String {
        let text = String(decoding: data, as: UTF8.self)
        return isMarkdown(url) ? markdown(text) : plainText(text)
    }

    public static func markdown(_ text: String) -> String {
        _ = registerExtensions
        // Footnotes stay off until swift-cmark fixes a crash in them. See ROADMAP.md.
        let options = CMARK_OPT_UNSAFE
        guard let parser = cmark_parser_new(options) else { return "" }
        defer { cmark_parser_free(parser) }
        for name in ["table", "strikethrough", "autolink", "tasklist"] {
            if let ext = cmark_find_syntax_extension(name) {
                cmark_parser_attach_syntax_extension(parser, ext)
            }
        }
        var body = String(withoutFrontMatter(text))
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
        let escaped = text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        // HTML drops a newline that directly follows <pre>.
        return "<pre class=\"plain\">\n\(escaped)</pre>"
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
