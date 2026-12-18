import Foundation

/// Searches a list of files or other choices.
public enum Finder {
    public struct Choice: Equatable, Sendable {
        public let name: String
        /// A second line, such as the file's folder.
        public let detail: String

        public init(name: String, detail: String = "") {
            self.name = name
            self.detail = detail
        }

        /// The folder has "~" for the home folder.
        public init(file: URL) {
            let folder = file.deletingLastPathComponent().path as NSString
            self.init(name: file.lastPathComponent, detail: folder.abbreviatingWithTildeInPath)
        }
    }

    /// The first `limit` files that still exist, in order.
    public static func top(_ files: [URL], limit: Int, exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> [URL] {
        Array(files.lazy.filter(exists).prefix(limit))
    }

    /// Returns the indices of the choices that match, best first. Equal matches keep their order.
    ///
    /// Each word of the query must match the name or the detail. Case does not matter.
    public static func search(_ query: String, in choices: [Choice]) -> [Int] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        let ranked = choices.enumerated().compactMap { index, choice -> (rank: Int, index: Int)? in
            var total = 0
            for word in words {
                guard let rank = rank(word, in: choice) else { return nil }
                total += rank
            }
            return (total, index)
        }
        return ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.map(\.index)
    }

    /// Lower is better.
    private static func rank(_ word: String, in choice: Choice) -> Int? {
        let name = choice.name.lowercased()
        if name.hasPrefix(word) { return 0 }
        if name.contains(word) { return 1 }
        if choice.detail.lowercased().contains(word) { return 2 }
        // The letters appear in order, as in "rdm" for "README.md".
        var rest = name[...]
        for letter in word {
            guard let found = rest.firstIndex(of: letter) else { return nil }
            rest = rest[rest.index(after: found)...]
        }
        return 3
    }
}
