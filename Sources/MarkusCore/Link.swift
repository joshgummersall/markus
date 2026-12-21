import Foundation
import UniformTypeIdentifiers

/// Where a file opens, if no tab has it yet. `page.js` uses these names too.
public enum Destination: String, Sendable {
    /// The current tab if it is empty, or else a new tab in front.
    case front
    case sameTab
    /// A new tab in front.
    case newTab
    case backgroundTab
}

/// What a click on a link does. Documents are untrusted, so nothing here may run code.
public enum LinkAction: Equatable, Sendable {
    case browse(URL)
    case openDocument(URL, anchor: String?)
    case openDefaultApp(URL)
    case reveal(URL)
    case missing(String)
    case blocked(String)

    public init(_ url: URL) {
        switch url.scheme?.lowercased() {
        case "http", "https", "mailto":
            self = .browse(url)
        case "file" where ["", "localhost"].contains(url.host() ?? ""):
            self = Self.file(url)
        default:
            self = .blocked(url.scheme ?? url.absoluteString)
        }
    }

    private static func file(_ url: URL) -> LinkAction {
        let file = URL(filePath: url.path(percentEncoded: false)).standardizedFileURL
        let target = file.resolvingSymlinksInPath()
        guard let values = try? target.resourceValues(forKeys: [.isRegularFileKey, .contentTypeKey]) else {
            return .missing(file.lastPathComponent)
        }
        guard values.isRegularFile == true else { return .reveal(file) }
        if Renderer.isMarkdown(file) {
            return .openDocument(file, anchor: url.fragment(percentEncoded: false))
        }
        return isSafeToOpen(target, type: values.contentType) ? .openDefaultApp(file) : .reveal(file)
    }

    /// Allows only document types. Some files that look like documents make their app run a
    /// command or visit an address, so those are listed and refused.
    private static func isSafeToOpen(_ file: URL, type: UTType?) -> Bool {
        let refused: Set = [
            "command", "tool", "terminal", "webloc", "inetloc", "fileloc", "url", "workflow",
            "provisionprofile", "jnlp", "m3u", "m3u8", "pls", "asx", "wpl", "xspf",
        ]
        // Configuration profiles have several file extensions.
        let profiles: Set = ["com.apple.mobileconfig", "com.apple.configprofile"]
        guard let type, !refused.contains(file.pathExtension.lowercased()), !profiles.contains(type.identifier),
              !FileManager.default.isExecutableFile(atPath: file.path)
        else { return false }
        let runnable: [UTType] = [.executable, .script, .application, .propertyList, .playlist]
        let documents: [UTType] = [.text, .image, .pdf, .audiovisualContent, .spreadsheet, .presentation, .epub]
        return !runnable.contains(where: type.conforms) && documents.contains(where: type.conforms)
    }
}
