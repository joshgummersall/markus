/// What a key sequence does.
public enum KeyCommand: Equatable, Sendable {
    case scroll(Int), halfPage(Int), heading(Int)
    case top, bottom
    case history(Int)
    case switchTab(Int), goToTab(Int), closeTab, reopenTab
    case find, findNext(Int)
    case hints(background: Bool)
    case showOutline, hideOutline, copyPath, help

    /// Whether holding the key down may repeat the command.
    public var repeats: Bool {
        switch self {
        case .scroll, .halfPage, .heading, .findNext, .switchTab: true
        default: false
        }
    }
}

/// Reads Vim-style keys one at a time: an optional count, then one or two keys.
public struct KeyReader {
    public enum Result: Equatable, Sendable {
        case run(KeyCommand)
        /// The key is part of an unfinished sequence.
        case waiting
        /// Markus does not use the key.
        case unused
    }

    /// The keys that `?` lists.
    public static let help: [(keys: String, action: String)] = [
        ("j  k", "Scroll down, up"),
        ("ctrl+d  ctrl+u", "Half a page down, up"),
        ("gg  G", "Top, bottom"),
        ("]]  [[", "Next, previous heading"),
        ("H  L", "Back, forward"),
        ("f  F", "Follow a link, in a background tab (or f, then shift)"),
        ("/  n  N", "Find, next match, previous match"),
        ("esc", "Clear the search highlight"),
        ("gt  gT", "Next, previous tab"),
        ("j  k  tab  return", "On a new tab: choose a recent file (tab wraps, j and k stop), open it (shift for a background tab)"),
        ("3gt", "Go to tab 3"),
        ("x  X", "Close tab, reopen closed tab"),
        ("go  gO", "Show the outline and move into it, hide the outline"),
        ("f  tab  return", "In the outline: jump by letters, move (tab wraps, j and k stop), jump (esc to leave)"),
        ("yy", "Copy the file’s path"),
        ("?", "Show this list"),
    ]

    /// The menu shortcuts that `?` lists. Menu.swift defines them.
    public static let menuHelp: [(keys: String, action: String)] = [
        ("⌘O  ⇧⌘O", "Open a recent file, any file"),
        ("⌘P", "Find an open file"),
        ("⌘E", "Open in your editor"),
        ("⌘W  ⇧⌘T", "Close tab, reopen closed tab"),
        ("⌘T  ⌘N", "New tab, new window"),
        ("⇧⌘[  ⇧⌘]", "Previous tab, next tab"),
        ("⌘1 … ⌘8  ⌘9", "Go to a tab, the last tab"),
        ("⌘[  ⌘]", "Back, forward"),
        ("⌘-click", "Open a link in a background tab"),
        ("⌘F  ⌘G  ⇧⌘G", "Find, next match, previous match"),
        ("⌘B", "Show the outline and move into it, or hide it"),
        ("⌘+  ⌘-  ⌘0", "Zoom in, zoom out, actual size"),
        ("⇧⌘C  ⇧⌘A", "Choose a theme, change the appearance"),
        ("⌃⌘F", "Full screen"),
        ("⌘,", "Settings"),
    ]

    private var count: Int?
    private var prefix = ""

    public init() {}

    public mutating func reset() {
        self = KeyReader()
    }

    /// `key` is the typed character, with "ctrl+" in front if Control is down.
    public mutating func press(_ key: String) -> Result {
        if prefix.isEmpty, let digit = key.count == 1 ? Int(key) : nil, digit > 0 || count != nil {
            count = min((count ?? 0) * 10 + digit, 9999)
            return .waiting
        }
        if prefix.isEmpty, ["g", "y", "]", "["].contains(key) {
            prefix = key
            return .waiting
        }
        let command = command(for: prefix + key)
        let wasWaiting = !prefix.isEmpty || count != nil
        reset()
        if let command { return .run(command) }
        // A wrong second key cancels the sequence instead of reaching the page.
        return wasWaiting ? .waiting : .unused
    }

    private func command(for keys: String) -> KeyCommand? {
        let times = count ?? 1
        return switch keys {
        case "j": .scroll(times)
        case "k": .scroll(-times)
        case "ctrl+d": .halfPage(times)
        case "ctrl+u": .halfPage(-times)
        case "gg": .top
        case "G": .bottom
        case "]]": .heading(times)
        case "[[": .heading(-times)
        case "H": .history(-times)
        case "L": .history(times)
        case "gt": count.map(KeyCommand.goToTab) ?? .switchTab(1)
        case "gT": .switchTab(-times)
        case "x": .closeTab
        case "X": .reopenTab
        case "/": .find
        case "n": .findNext(times)
        case "N": .findNext(-times)
        case "f": .hints(background: false)
        case "F": .hints(background: true)
        case "go": .showOutline
        case "gO": .hideOutline
        case "yy": .copyPath
        case "?": .help
        default: nil
        }
    }
}
