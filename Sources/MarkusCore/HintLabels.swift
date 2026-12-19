/// The letters that mark links on the page and headings in the outline.
/// `HINT_KEYS` in `page.js` must stay the same.
public enum HintLabels {
    static let alphabet = Array("sadfjklewcmpgh")

    /// `count` labels of equal length, so that no label starts another.
    public static func make(count: Int) -> [String] {
        var length = 1
        var capacity = alphabet.count
        while capacity < count {
            length += 1
            capacity *= alphabet.count
        }
        return (0..<count).map { index in
            var rest = index
            var label = ""
            for _ in 0..<length {
                label.append(alphabet[rest % alphabet.count])
                rest /= alphabet.count
            }
            return label
        }
    }
}
