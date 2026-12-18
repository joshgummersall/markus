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

    public static let zoomRange = 0.5...3.0

    public init() {}

    public struct Invalid: Error, CustomStringConvertible {
        public let description: String
    }

    private struct File: Decodable {
        var theme: String?
        var appearance: String?
        var zoom: Double?
        var editor: String?
        var remote_images: Bool?
        var outline: Bool?
        var smooth: Bool?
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
        if let name = file.theme {
            guard Theme.isValidName(name) else { throw Invalid(description: "theme must be a name, not a path") }
            theme = name
        }
        if let value = file.appearance {
            guard let parsed = Appearance(rawValue: value) else {
                throw Invalid(description: "appearance must be \"system\", \"light\" or \"dark\"")
            }
            appearance = parsed
        }
        if let value = file.zoom {
            guard Self.zoomRange.contains(value) else {
                throw Invalid(description: "zoom must be from 0.5 to 3.0")
            }
            zoom = value
        }
        editor = file.editor ?? editor
        remoteImages = file.remote_images ?? remoteImages
        outline = file.outline ?? outline
        smooth = file.smooth ?? smooth
    }

    /// Written only when the user opens settings and has no file yet.
    public static let template = """
        # Markus settings. Saved changes apply immediately.
        # Markus never edits this file. Menu choices last until you quit.

        # "writer", "tokyo-night",
        # or the name of a file in themes/ without ".css"
        theme = "writer"

        # "system", "light" or "dark"
        appearance = "system"

        # Text size, from 0.5 to 3.0
        zoom = 1.0

        # App that "Open in Editor" uses, such as "VimR".
        # "default" uses your default app for plain text.
        editor = "default"

        # Load images from the web. Their servers can see when you open a document.
        remote_images = true

        # Show the outline beside the document. Command-B shows or hides it.
        outline = false

        # Glide when keys move the page. false jumps instead.
        smooth = true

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
