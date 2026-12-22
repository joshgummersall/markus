/// What a key sequence does.
public enum KeyCommand: Equatable, Sendable {
    case scroll(Int), halfPage(Int), heading(Int)
    case top, bottom
    case history(Int)
    case switchTab(Int), goToTab(Int), closeTab, reopenTab
    case find, findNext(Int)
    case hints(background: Bool)
    case showOutline, showPath, copyPath, help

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
        ("ctrl+f  ctrl+b", "A page down, up"),
        ("gg  G", "Top, bottom"),
        ("]]  [[", "Next, previous heading"),
        ("H  L", "Back, forward"),
        ("f  F", "Follow a link (shift for a new tab), in a background tab"),
        ("/  n  N", "Find, next match, previous match"),
        ("esc", "Clear the search highlight (ctrl+[ is also esc)"),
        ("gt  gT", "Next, previous tab"),
        ("j  k  tab  gg  G  return", "On a new tab: choose a recent file (tab wraps, j and k stop), first, last, open it (shift for a new tab)"),
        ("ctrl+j  ctrl+k", "In a picker: move down, up (or ctrl+n, ctrl+p)"),
        ("3gt", "Go to tab 3"),
        ("x  X", "Close tab, reopen closed tab"),
        ("gO", "Show the outline and move into it (⌘B hides it)"),
        ("f  tab  gg  G  return", "In the outline: jump by letters, move (tab wraps, j and k stop), first, last, jump (esc to leave)"),
        ("ctrl+g  yy", "Show, copy the file’s full path"),
        ("?", "Show this list"),
    ]

    /// The menu shortcuts that `?` lists. Menu.swift defines them.
    public static let menuHelp: [(keys: String, action: String)] = [
        ("⌘O  ⇧⌘O", "Open a recent file (return for this tab, shift+return for a new tab), any file"),
        ("⌘P", "Find an open file"),
        ("⌘S", "Save a copy of the file somewhere else"),
        ("⌘E", "Open in your editor"),
        ("⌘W  ⇧⌘T", "Close tab, reopen closed tab"),
        ("⌘T  ⌘N", "New tab, new window"),
        ("⇧⌘[  ⇧⌘]", "Previous tab, next tab"),
        ("⌘1 … ⌘8  ⌘9", "Go to a tab, the last tab"),
        ("⌘[  ⌘]", "Back, forward"),
        ("⌘-click", "Open a link or a recent file in a new tab (middle-click a link for a background tab)"),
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
        case "ctrl+f": .halfPage(2 * times)
        case "ctrl+b": .halfPage(-2 * times)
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
        case "gO": .showOutline
        case "ctrl+g": .showPath
        case "yy": .copyPath
        case "?": .help
        default: nil
        }
    }
}
