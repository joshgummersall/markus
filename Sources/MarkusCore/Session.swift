import Foundation

/// The open windows and tabs, saved so that the next launch can restore them.
public struct Session: Codable, Equatable, Sendable {
    public struct Tab: Codable, Equatable, Sendable {
        public var path: String
        public var scroll: Double

        public init(path: String, scroll: Double) {
            self.path = path
            self.scroll = scroll
        }
    }

    public struct Window: Codable, Equatable, Sendable {
        public var frame: String
        public var selected: Int
        public var tabs: [Tab]

        public init(frame: String, selected: Int, tabs: [Tab]) {
            self.frame = frame
            self.selected = selected
            self.tabs = tabs
        }
    }

    public var windows: [Window]

    public init(windows: [Window] = []) {
        self.windows = windows
    }

    /// A missing or unreadable session is an empty one.
    public static func load(from file: URL) -> Session {
        guard let data = try? Data(contentsOf: file) else { return Session() }
        return (try? JSONDecoder().decode(Session.self, from: data)) ?? Session()
    }

    public func save(to file: URL) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}
