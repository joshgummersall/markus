import Foundation

/// Searches a list of files.
public enum Finder {
    /// Returns the indices of the files that match, best first. Files that match equally well keep their order.
    ///
    /// Each word of the query must match the file's name or folder. Case does not matter.
    public static func search(_ query: String, in files: [URL]) -> [Int] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        let ranked = files.enumerated().compactMap { index, file -> (rank: Int, index: Int)? in
            var total = 0
            for word in words {
                guard let rank = rank(word, in: file) else { return nil }
                total += rank
            }
            return (total, index)
        }
        return ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.map(\.index)
    }

    /// The folder as shown to the user, with "~" for the home folder.
    public static func folder(of file: URL) -> String {
        (file.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }

    /// Lower is better.
    private static func rank(_ word: String, in file: URL) -> Int? {
        let name = file.lastPathComponent.lowercased()
        if name.hasPrefix(word) { return 0 }
        if name.contains(word) { return 1 }
        if folder(of: file).lowercased().contains(word) { return 2 }
        // The letters appear in order, as in "rdm" for "README.md".
        var rest = name[...]
        for letter in word {
            guard let found = rest.firstIndex(of: letter) else { return nil }
            rest = rest[rest.index(after: found)...]
        }
        return 3
    }
}
