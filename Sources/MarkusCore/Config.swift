import Foundation
import TOMLDecoder

public enum Appearance: String, Codable, CaseIterable, Sendable {
    case system, light, dark
}

/// The user's settings. Markus reads this file and never changes it.
public struct Config: Equatable, Sendable {
    public var theme = "writer"
    public var appearance = Appearance.system
    public var zoom = 1.0
    public var editor = "default"
    public var remoteImages = true
    public var outline = false
    public var smooth = true
    /// A CSS font list for text and headings, or nil for the theme's. `monoFont` is the same for code.
    public var font: String?
    public var monoFont: String?

    public static let zoomRange = 0.5...3.0

    public init() {}

    public struct Invalid: Error, CustomStringConvertible {
        public let description: String
    }

    /// The settings file. Settings about the page are under [view], and fonts are under [fonts].
    private struct File: Decodable {
        var editor: String?
        var remote_images: Bool?
        var view: View?
        var fonts: Fonts?

        struct View: Decodable {
            var theme: String?
            var appearance: String?
            var zoom: Double?
            var outline: Bool?
            var smooth: Bool?
        }

        struct Fonts: Decodable {
            var base: String?
            var mono: String?
        }
    }

    public init(toml: String) throws {
        let file: File
        do {
            file = try TOMLDecoder().decode(File.self, from: toml)
        } catch let DecodingError.typeMismatch(_, context) {
            let key = context.codingPath.map(\.stringValue).joined(separator: ".")
            throw Invalid(description: "\(key) has the wrong type of value")
        } catch {
            throw Invalid(description: "\(error)")
        }
        editor = file.editor ?? editor
        remoteImages = file.remote_images ?? remoteImages
        let view = file.view ?? File.View()
        if let name = view.theme {
            guard Theme.isValidName(name) else { throw Invalid(description: "view.theme must be a name, not a path") }
            theme = name
        }
        if let value = view.appearance {
            guard let parsed = Appearance(rawValue: value) else {
                throw Invalid(description: "view.appearance must be \"system\", \"light\" or \"dark\"")
            }
            appearance = parsed
        }
        if let value = view.zoom {
            guard Self.zoomRange.contains(value) else {
                throw Invalid(description: "view.zoom must be from 0.5 to 3.0")
            }
            zoom = value
        }
        outline = view.outline ?? outline
        smooth = view.smooth ?? smooth
        font = try Self.fontList(file.fonts?.base, key: "fonts.base")
        monoFont = try Self.fontList(file.fonts?.mono, key: "fonts.mono")
    }

    private static func fontList(_ value: String?, key: String) throws -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        guard Theme.isValidFontList(value) else {
            throw Invalid(description: "\(key) must be font names separated by commas, such as \"Menlo, monospace\"")
        }
        return value
    }

    /// Written only when the user opens settings and has no file yet.
    public static let template = """
        # Markus settings. Saved changes apply immediately.
        # Markus never edits this file. Menu choices last until you quit.
        # Keys before the first [table] header are general. Keys after a header belong to that table.

        # App that "Open in Editor" uses, such as "VimR".
        # "default" uses your default app for plain text.
        editor = "default"

        # Load images from the web. Their servers can see when you open a document.
        remote_images = true

        [view]
        # "writer", "tokyo-night",
        # or the name of a file in themes/ without ".css"
        theme = "writer"

        # "system", "light" or "dark"
        appearance = "system"

        # Text size, from 0.5 to 3.0
        zoom = 1.0

        # Show the outline beside the document. Command-B shows or hides it.
        outline = false

        # Glide when keys move the page. false jumps instead.
        smooth = true

        # Fonts, as lists of names. They replace the theme's fonts.
        [fonts]
        # base = "Charter, Georgia, serif"
        # mono = "JetBrains Mono, Menlo, monospace"
        """
}

public enum Theme {
    public static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/")
    }

    /// How a theme appears in the menu: "solarized-dark" becomes "Solarized Dark".
    public static func title(_ name: String) -> String {
        name.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// The `--name: value` settings of a theme. With `dark`, the dark block overrides the light settings.
    public static func variables(in css: String, dark: Bool) -> [String: String] {
        let css = css.replacing(/\/\*[\s\S]*?\*\//, with: "")
        var darkRange: Range<String.Index>?
        if let start = css.range(of: "@media (prefers-color-scheme: dark)"), let open = css[start.upperBound...].firstIndex(of: "{") {
            var depth = 0
            for index in css[open...].indices {
                if css[index] == "{" { depth += 1 }
                if css[index] == "}" { depth -= 1 }
                if depth == 0 { darkRange = start.lowerBound..<css.index(after: index); break }
            }
        }
        func settings(_ text: Substring) -> [String: String] {
            var result: [String: String] = [:]
            for match in text.matches(of: /(--[\w-]+)\s*:\s*([^;}]+)/) {
                result[String(match.1)] = match.2.trimmingCharacters(in: .whitespaces)
            }
            return result
        }
        guard let darkRange else { return settings(css[...]) }
        let light = settings(css[..<darkRange.lowerBound] + css[darkRange.upperBound...])
        return dark ? light.merging(settings(css[darkRange]), uniquingKeysWith: { $1 }) : light
    }

    /// Whether text is safe to use as a CSS font list: names, quotes and commas, and nothing that
    /// could end the rule or load a file.
    public static func isValidFontList(_ text: String) -> Bool {
        text.count <= 300 && !loadsResources(text) && text.allSatisfy { !"{}();<>\\/@\n\r".contains($0) }
    }

    /// The font names of a CSS font stack, in order, without quotes and without generic names such as "monospace".
    public static func fontFamilies(in stack: String) -> [String] {
        let generic: Set = ["serif", "sans-serif", "monospace", "cursive", "fantasy", "system-ui", "ui-serif",
                            "ui-sans-serif", "ui-monospace", "ui-rounded", "-apple-system", "emoji", "math"]
        return stack.split(separator: ",").compactMap { part in
            let name = part.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            return name.isEmpty || generic.contains(name.lowercased()) || name.hasPrefix("var(") ? nil : name
        }
    }

    /// The red, green and blue of "#rgb" or "#rrggbb", from 0 to 1. Other values give nil.
    public static func rgb(hex: String) -> (red: Double, green: Double, blue: Double)? {
        guard hex.hasPrefix("#") else { return nil }
        var digits = Array(hex.dropFirst())
        if digits.count == 3 { digits = digits.flatMap { [$0, $0] } }
        guard digits.count == 6, let value = Int(String(digits), radix: 16) else { return nil }
        return (Double(value >> 16 & 255) / 255, Double(value >> 8 & 255) / 255, Double(value & 255) / 255)
    }

    /// Whether a theme refers to anything outside its own file. Such a theme could report what is
    /// in a document, for example by loading a different address for each link.
    public static func loadsResources(_ css: String) -> Bool {
        // The name of a function can contain escapes, so "u\72l(" is also "url(".
        let text = withoutEscapes(css).lowercased()
        return text.contains(/url\((?!\s*["']?data:)|image-set\(|\b(?:src|image)\(/)
    }

    private static func withoutEscapes(_ css: String) -> String {
        var result = String.UnicodeScalarView()
        // CSS reads each of these as one line break, which matters after an escape.
        let css = css.replacing(/\r\n|\r|\f/.matchingSemantics(.unicodeScalar), with: "\n")
        var rest = css.unicodeScalars[...]
        while let scalar = rest.popFirst() {
            guard scalar == "\\" else {
                result.append(scalar)
                continue
            }
            let digits = rest.prefix(6).prefix { $0.properties.isASCIIHexDigit }
            if digits.isEmpty {
                if let next = rest.popFirst(), next != "\n" { result.append(next) }
            } else {
                rest = rest.dropFirst(digits.count)
                if let next = rest.first, next.properties.isWhitespace { rest.removeFirst() }
                let value = UInt32(String(String.UnicodeScalarView(digits)), radix: 16)
                result.append(value.flatMap(Unicode.Scalar.init) ?? "\u{FFFD}")
            }
        }
        return String(result)
    }

    /// Names of the `.css` files in a folder, sorted.
    public static func names(in folder: URL) -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "css" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .filter(isValidName)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
