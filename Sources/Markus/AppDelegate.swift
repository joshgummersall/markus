import AppKit
import MarkusCore
import UniformTypeIdentifiers

/// Remembers more files than the macOS default of 10. The first document controller becomes the shared one.
private final class RecentFiles: NSDocumentController {
    // AppKit also reads this on a background thread.
    nonisolated override var maximumRecentDocumentCount: Int { 50 }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    static let markdownTypes = [UTType(importedAs: "net.daringfireball.markdown")]

    let settings = Settings()
    private var tabs: [Tab] = []
    private var closedTabs: [Session.Tab] = []
    private var openAtLaunch: [URL] = []
    private var hasLaunched = false
    private var isQuitting = false
    private var panel: FloatingPanel?
    private var saving: Task<Void, Never>?

    private static let frameName = "document"

    // MARK: Launch and quit

    func applicationWillFinishLaunching(_ notification: Notification) {
        _ = RecentFiles()
        Page.prepareSpare(css: settings.themeCSS, remoteImages: settings.config.remoteImages)
        applyAppearance()
        watchMouseButtons()
        watchKeys()
        NSApp.mainMenu = makeMenu()
        settings.onChange = { [weak self] in
            self?.applyAppearance()
            self?.tabs.forEach { $0.settingsChanged() }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        hasLaunched = true
        FolderAccess.forgetEarlierBuild()
        restore(Session.load(from: Paths.session))
        open(openAtLaunch)
        if tabs.isEmpty { show(Tab(app: self, place: nil)) }
        NSApp.activate()
        Benchmark.startIfRequested(app: self)
    }

    /// macOS sends files before launch finishes when it starts the app to open them.
    func application(_ application: NSApplication, open urls: [URL]) {
        if hasLaunched {
            open(urls)
        } else {
            openAtLaunch += urls
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        tabs.forEach { $0.retryIfBlocked() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows, tabs.isEmpty { show(Tab(app: self, place: nil)) }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        saveSession()
        isQuitting = true
        return .terminateNow
    }

    private func applyAppearance() {
        NSApp.appearance = switch settings.config.appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    // MARK: Tabs

    private var currentTab: Tab? {
        let window = NSApp.keyWindow ?? NSApp.mainWindow
        return tabs.first { $0.window === window }
            ?? NSApp.orderedWindows.lazy.compactMap { window in self.tabs.first { $0.window === window } }.first
            ?? tabs.last
    }

    func open(_ urls: [URL]) {
        for url in urls {
            if url.scheme == "markus" {
                // `markus file:42` asks for markus://open?path=file&line=42, and `markus file#name` for &anchor=name.
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                guard let path = items.first(where: { $0.name == "path" })?.value, path.hasPrefix("/") else { continue }
                let file = URL(fileURLWithPath: path)
                guard !file.hasDirectoryPath else { continue }
                let line = items.first(where: { $0.name == "line" })?.value.flatMap { Int($0) }
                open(file, anchor: line.map { "L\($0)" } ?? items.first(where: { $0.name == "anchor" })?.value)
            } else if url.isFileURL && !url.hasDirectoryPath {
                open(url)
            }
        }
    }

    /// `.sameTab` starts a new history in the current tab.
    @discardableResult
    func open(
        _ url: URL, anchor: String? = nil, scroll: Double = 0, in destination: Destination = .front,
        from source: Tab? = nil
    ) -> Tab {
        let background = destination == .backgroundTab
        let target = url.resolvingSymlinksInPath()
        if let tab = tabs.first(where: { $0.place?.url.resolvingSymlinksInPath() == target }) {
            if let anchor { tab.jump(to: anchor) }
            if !background { select(tab) }
            return tab
        }
        let place = Place(url: url.standardizedFileURL, scroll: scroll)
        let neighbor = source ?? currentTab
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        if let neighbor, destination == .sameTab || (destination == .front && neighbor.place == nil) {
            neighbor.fill(with: place, anchor: anchor)
            select(neighbor)
            return neighbor
        }
        let tab = Tab(app: self, place: place, anchor: anchor)
        show(tab, beside: neighbor, background: background)
        return tab
    }

    private func show(_ tab: Tab, beside neighbor: Tab? = nil, background: Bool = false) {
        tabs.append(tab)
        if let neighbor {
            neighbor.window.addTabbedWindow(tab.window, ordered: .above)
        } else {
            placeNewWindow(tab.window)
            showSeparately(tab.window)
        }
        background ? saveSessionSoon() : select(tab)
    }

    private func placeNewWindow(_ window: NSWindow) {
        if let front = currentTab?.window, front !== window {
            window.setFrame(front.frame.offsetBy(dx: 28, dy: -28), display: false)
        } else if !window.setFrameUsingName(Self.frameName) {
            window.center()
        }
    }

    /// Shows a window on its own. Otherwise macOS adds it to the front window as a tab.
    private func showSeparately(_ window: NSWindow) {
        window.tabbingMode = .disallowed
        window.makeKeyAndOrderFront(nil)
        window.tabbingMode = .preferred
    }

    private func select(_ tab: Tab) {
        tab.window.tabGroup?.selectedWindow = tab.window
        tab.window.makeKeyAndOrderFront(nil)
        saveSessionSoon()
    }

    /// Closing the last file shows the home page in the same window, because a new window would flash.
    /// Closing the home page itself closes the window.
    func keepsWindow(for tab: Tab) -> Bool {
        guard !isQuitting, tabs.count == 1, let place = tab.place else { return false }
        closedTabs.append(Session.Tab(path: place.url.path, scroll: place.scroll))
        tab.showHome()
        saveSessionSoon()
        return true
    }

    func closed(_ tab: Tab) {
        guard !isQuitting else { return }
        if let place = tab.place { closedTabs.append(Session.Tab(path: place.url.path, scroll: place.scroll)) }
        tab.window.saveFrame(usingName: Self.frameName)
        // The window is still closing, so release it afterwards.
        DispatchQueue.main.async {
            self.tabs.removeAll { $0 === tab }
            self.saveSessionSoon()
        }
    }

    // MARK: Session

    private func windowGroups() -> [(selected: NSWindow, tabs: [Tab])] {
        var seen: Set<ObjectIdentifier> = []
        return tabs.compactMap { tab in
            guard !seen.contains(ObjectIdentifier(tab.window)) else { return nil }
            let windows = tab.window.tabbedWindows ?? [tab.window]
            seen.formUnion(windows.map(ObjectIdentifier.init))
            let members = windows.compactMap { window in tabs.first { $0.window === window } }
            return (tab.window.tabGroup?.selectedWindow ?? tab.window, members)
        }
    }

    func saveSessionSoon() {
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.saveSession() }
        }
    }

    private func saveSession() {
        guard hasLaunched, !isQuitting else { return }
        let front = currentTab?.window
        let groups = windowGroups().sorted { left, _ in !left.tabs.contains { $0.window === front } }
        let windows = groups.compactMap { group -> Session.Window? in
            let files = group.tabs.filter { $0.place != nil }
            guard !files.isEmpty else { return nil }
            return Session.Window(
                frame: group.selected.frameDescriptor,
                selected: files.firstIndex { $0.window === group.selected } ?? 0,
                tabs: files.compactMap(\.place).map { Session.Tab(path: $0.url.path, scroll: $0.scroll) })
        }
        do {
            try Session(windows: windows).save(to: Paths.session)
        } catch {
            NSLog("Could not save the session: \(error)")
        }
    }

    private func restore(_ session: Session) {
        for saved in session.windows {
            let restored = saved.tabs.map { Tab(app: self, place: Place(url: URL(filePath: $0.path), scroll: $0.scroll)) }
            guard !restored.isEmpty else { continue }
            tabs += restored
            let index = restored.indices.contains(saved.selected) ? saved.selected : 0
            let selected = restored[index].window
            selected.setFrame(from: saved.frame)
            // Show the window before adding tabs. macOS never shows a tab group that was
            // put together off screen.
            showSeparately(selected)
            for tab in restored[..<index] { selected.addTabbedWindow(tab.window, ordered: .below) }
            for tab in restored[(index + 1)...].reversed() { selected.addTabbedWindow(tab.window, ordered: .above) }
            selected.tabGroup?.selectedWindow = selected
        }
    }

    // MARK: Menu commands

    /// Lists recent files, the latest first. The current file comes last.
    @objc func showRecentFiles(_ sender: Any?) {
        let current = currentTab?.place?.url.resolvingSymlinksInPath()
        let recent = NSDocumentController.shared.recentDocumentURLs
        let files = recent.filter { $0.resolvingSymlinksInPath() != current }
            + recent.filter { $0.resolvingSymlinksInPath() == current }
        guard !files.isEmpty, currentTab != nil else { return openDocument(sender) }
        let browse = { [weak self] in self?.openDocument(nil) ?? () }
        show(FinderPanel(title: "Open recent file", choices: files.map(Finder.Choice.init(file:)), onBrowse: browse) { [weak self] index, inNewTab in
            self?.open(files[index], in: inNewTab ? .newTab : .sameTab)
        })
    }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = Self.markdownTypes
        if panel.runModal() == .OK { openChosen(panel.urls) }
    }

    /// Files chosen in the app open in this tab, or in a new tab with Shift. Any others get new tabs.
    /// Files from outside, such as Finder, go through `open(_:)`, which does not replace a document.
    private func openChosen(_ urls: [URL]) {
        let hasShift = NSEvent.modifierFlags.contains(.shift)
        for (index, url) in urls.enumerated() { open(url, in: index == 0 && !hasShift ? .sameTab : .newTab) }
    }

    @objc func newTab(_ sender: Any?) { show(Tab(app: self, place: nil), beside: currentTab) }

    @objc func newWindow(_ sender: Any?) { show(Tab(app: self, place: nil)) }

    @objc func openRecent(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { openChosen([url]) }
    }

    @objc func reopenClosedTab(_ sender: Any?) {
        if let tab = closedTabs.popLast() { open(URL(filePath: tab.path), scroll: tab.scroll) }
    }

    @objc func openInEditor(_ sender: Any?) {
        if let url = currentTab?.place?.url { edit(url) }
    }

    @objc func saveCopy(_ sender: Any?) { currentTab?.saveCopy() }
    @objc func printPage(_ sender: Any?) { currentTab?.printPage() }
    @objc func copyPath(_ sender: Any?) { currentTab?.copyPath() }

    @objc func showInFinder(_ sender: Any?) {
        if let url = currentTab?.place?.url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    @objc func openSettings(_ sender: Any?) {
        do {
            if !FileManager.default.fileExists(atPath: Paths.settings.path) {
                try FileManager.default.createDirectory(at: Paths.userThemes, withIntermediateDirectories: true)
                try Config.template.write(to: Paths.settings, atomically: true, encoding: .utf8)
            }
            edit(Paths.settings)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func edit(_ url: URL) {
        guard let editor = editorURL() else {
            let alert = NSAlert()
            alert.messageText = "Markus can’t find the editor “\(settings.config.editor)”."
            alert.informativeText = "Set “editor” in \(Paths.settings.path) to the name of an app."
            alert.runModal()
            return
        }
        NSWorkspace.shared.open([url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }

    private func editorURL() -> URL? {
        let workspace = NSWorkspace.shared
        let name = settings.config.editor
        if name == "default" {
            let app = workspace.urlForApplication(toOpen: .plainText)
            return app == Bundle.main.bundleURL
                ? workspace.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") : app
        }
        let folders = ["/Applications", "\(NSHomeDirectory())/Applications", "/System/Applications"]
        let candidates = name.hasPrefix("/") ? [name] : folders.map { "\($0)/\(name).app" }
        return candidates.first(where: FileManager.default.fileExists).map { URL(filePath: $0) }
            ?? workspace.urlForApplication(withBundleIdentifier: name)
    }

    @objc func showFind(_ sender: Any?) { currentTab?.showFind() }
    @objc func findNext(_ sender: Any?) { currentTab?.findNext(1) }
    @objc func findPrevious(_ sender: Any?) { currentTab?.findNext(-1) }
    @objc func goBack(_ sender: Any?) { currentTab?.goBack() }
    @objc func goForward(_ sender: Any?) { currentTab?.goForward() }

    /// Mouse utilities send the back and forward buttons either as they are or as swipes.
    private func watchMouseButtons() {
        NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .otherMouseUp, .swipe]) { [weak self] event in
            let isBack: Bool
            switch event.type {
            case .swipe where event.deltaX != 0: isBack = event.deltaX > 0
            case .otherMouseDown where [3, 4].contains(event.buttonNumber): return nil
            case .otherMouseUp where [3, 4].contains(event.buttonNumber): isBack = event.buttonNumber == 3
            default: return event
            }
            let tab = self?.tabs.first { $0.window === event.window } ?? self?.currentTab
            isBack ? tab?.goBack() : tab?.goForward()
            return nil
        }
    }

    /// Reads Vim-style keys before the page does, unless the user is typing in a text field.
    private func watchKeys() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let event = Self.escape(from: event) ?? event
            guard let tab = self?.tabs.first(where: { $0.window === event.window }),
                  !(tab.window.firstResponder is NSText),
                  event.modifierFlags.isDisjoint(with: [.command, .option]), !Self.isSystemKey(event),
                  var key = event.charactersIgnoringModifiers, !key.isEmpty
            else { return event }
            if event.modifierFlags.contains(.control) { key = "ctrl+" + key.lowercased() }
            if event.keyCode == 53 { key = "escape" }
            if event.keyCode == 125 { key = "down" }
            if event.keyCode == 126 { key = "up" }
            if event.keyCode == 36 || event.keyCode == 76 { key = event.modifierFlags.contains(.shift) ? "shift+return" : "return" }
            // Control-Tab is already a macOS shortcut for the same thing.
            if event.keyCode == 48, !event.modifierFlags.contains(.control) {
                key = event.modifierFlags.contains(.shift) ? "shift+tab" : "tab"
            }
            return tab.press(key, isRepeat: event.isARepeat) ? nil : event
        }
    }

    /// macOS has shortcuts with Fn (Globe), such as Fn-Control-F to fill the screen. The arrows and Enter
    /// always say that Fn is down, so without Control it counts only with a letter.
    private static func isSystemKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.function) else { return false }
        return event.modifierFlags.contains(.control) || event.charactersIgnoringModifiers?.first?.isLetter == true
    }

    /// Control-[ is Escape in Vim. As a real Escape it also works in text fields and pickers.
    private static func escape(from event: NSEvent) -> NSEvent? {
        guard event.modifierFlags.intersection([.command, .control, .option, .shift, .function]) == .control,
              event.charactersIgnoringModifiers == "["
        else { return nil }
        return NSEvent.keyEvent(
            with: .keyDown, location: event.locationInWindow, modifierFlags: [], timestamp: event.timestamp,
            windowNumber: event.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: event.isARepeat, keyCode: 53)
    }

    /// Lists the open files of every window, the last used first. The current file comes last,
    /// so Return goes back to the previous file.
    @objc func showOpenFiles(_ sender: Any?) {
        guard let current = currentTab else { return }
        let others = tabs.filter { $0 !== current }.sorted { $0.lastUsed > $1.lastUsed }
        let choices = (others + [current]).compactMap { tab in tab.place.map { (tab: tab, url: $0.url) } }
        guard !choices.isEmpty else { return }
        show(FinderPanel(title: "Go to open file", choices: choices.map { Finder.Choice(file: $0.url) }) { [weak self] index, _ in self?.select(choices[index].tab) })
    }

    @objc func showKeys(_ sender: Any?) { show(HelpPanel()) }

    private func show(_ panel: FloatingPanel) {
        guard let window = currentTab?.window else { return }
        self.panel = panel
        panel.show(over: window)
    }

    /// A web view holds the whole document in memory, so only the tabs used last keep one.
    private static let livePages = 4

    func releaseOldPages() {
        let live = tabs.filter(\.hasPage).sorted { $0.lastUsed > $1.lastUsed }
        for tab in live.dropFirst(Self.livePages) { tab.releasePage() }
    }

    @objc func toggleOutline(_ sender: Any?) {
        currentTab?.toggleOutline()
    }

    @objc func zoomIn(_ sender: Any?) { zoom(by: 1.1) }
    @objc func zoomOut(_ sender: Any?) { zoom(by: 1 / 1.1) }
    @objc func zoomReset(_ sender: Any?) { settings.resetZoom() }

    private func zoom(by factor: Double) {
        let range = Config.zoomRange
        settings.override { $0.zoom = min(max($0.zoom * factor, range.lowerBound), range.upperBound) }
    }

    /// Shows each theme as the user moves through the list. Closing the list without a choice
    /// brings back the theme from before.
    @objc func showThemes(_ sender: Any?) {
        let names = settings.themeNames
        let original = settings.config.theme
        let use = { [weak self] (name: String) in
            if name != self?.settings.config.theme { self?.settings.override { $0.theme = name } }
        }
        let picker = FinderPanel(
            title: "Choose theme", choices: names.map { Finder.Choice(name: Theme.title($0)) },
            selected: names.firstIndex(of: original) ?? 0
        ) { index, _ in use(names[index]) }
        picker.onPreview = { use(names[$0]) }
        picker.onCancel = { use(original) }
        show(picker)
    }

    @objc func chooseTheme(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        settings.override { $0.theme = name }
    }

    /// Moves to the next choice in the Appearance menu.
    @objc func nextAppearance(_ sender: Any?) {
        let all = Appearance.allCases
        let index = all.firstIndex(of: settings.config.appearance) ?? 0
        use(all[(index + 1) % all.count])
    }

    private func use(_ appearance: Appearance) {
        settings.override { $0.appearance = appearance }
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let look = isDark ? "Dark" : "Light"
        currentTab?.showToast(appearance == .system ? "Match System (\(look))" : look)
    }

    @objc func chooseAppearance(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let choice = Appearance(rawValue: value) else { return }
        use(choice)
    }

    @objc func selectTab(_ sender: NSMenuItem) {
        // ⌘9 selects the last tab, as in Safari.
        goToTab(sender.tag == 9 ? currentTab?.window.tabbedWindows?.count ?? 1 : sender.tag)
    }

    func goToTab(_ number: Int) {
        guard let windows = currentTab?.window.tabbedWindows, windows.indices.contains(number - 1) else { return }
        windows[number - 1].makeKeyAndOrderFront(nil)
    }

    @objc func showPreviousTab(_ sender: Any?) { switchTab(by: -1) }
    @objc func showNextTab(_ sender: Any?) { switchTab(by: 1) }

    /// Moves right, or left if negative, and wraps around.
    func switchTab(by count: Int) {
        guard let window = currentTab?.window, let windows = window.tabbedWindows,
              let index = windows.firstIndex(of: window)
        else { return }
        let size = windows.count
        goToTab(((index + count) % size + size) % size + 1)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(reopenClosedTab):
            return !closedTabs.isEmpty
        case #selector(saveCopy), #selector(openInEditor), #selector(showInFinder), #selector(copyPath),
             #selector(showFind), #selector(findNext), #selector(findPrevious):
            return currentTab?.place != nil
        case #selector(printPage):
            return currentTab?.canPrint ?? false
        case #selector(showOpenFiles):
            return tabs.contains { $0.place != nil }
        case #selector(goBack):
            return currentTab?.canGoBack ?? false
        case #selector(goForward):
            return currentTab?.canGoForward ?? false
        case #selector(toggleOutline):
            item.state = currentTab?.showsOutline == true ? .on : .off
            return currentTab?.hasOutline ?? false
        case #selector(chooseAppearance):
            item.state = item.representedObject as? String == settings.config.appearance.rawValue ? .on : .off
        default:
            break
        }
        return true
    }
}
