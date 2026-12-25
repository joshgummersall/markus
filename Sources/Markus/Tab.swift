import AppKit
import MarkusCore
import WebKit

/// A document and a position in it.
struct Place {
    var url: URL
    var scroll = 0.0
}

/// One tab and its history. macOS shows each tab as a window in a tab group, so a tab owns a window.
final class Tab: NSObject, NSWindowDelegate {
    let window: NSWindow
    /// The document on screen, or nil for an empty tab.
    private(set) var place: Place? {
        didSet {
            if place?.url != oldValue?.url { setOutline(visible: showsOutline && hasOutline) }
        }
    }
    /// Each tab has its own outline switch. A new tab starts with the `outline` setting.
    private(set) var showsOutline = false
    /// When this was last the front tab.
    private(set) var lastUsed = Date.distantPast
    private var backward: [Place] = []
    private var forward: [Place] = []

    private unowned let app: AppDelegate
    private let split = NSSplitViewController()
    /// True when settings changed while this tab was out of sight.
    private var hasOldSettings = false
    // Building these takes a third of the time to open a tab, so they wait until first use.
    private lazy var outlineItem = makeOutline()
    /// The share of the window's width that the outline takes. Dragging the divider changes it for this tab.
    private var outlineFraction: CGFloat = 0.25
    /// The window's width when the outline last took its share. A divider that moves at this width was dragged.
    /// Zero while the app itself moves the divider.
    private var fittedWidth: CGFloat = 0
    private lazy var findBar = makeFindBar()
    private let banner = Banner()
    private let toast = Toast()
    private let destination = NSTextField(labelWithString: "")
    private let stack = NSStackView()
    private let content = DropView()

    private weak var welcomeView: NSView?
    private weak var recentList: RecentList?
    private weak var welcomeLabel: NSTextField?
    private weak var unsupportedView: NSView?
    private weak var unsupportedLabel: NSTextField?
    private var appearanceObservation: NSKeyValueObservation?
    private var headings: [Heading] = [] {
        didSet { outline?.headings = headings }
    }
    private weak var outline: OutlineController?
    /// Kept here because the outline is built only when first shown, after the page has reported.
    private var section: String? {
        didSet { outline?.currentAnchor = section }
    }
    private var page: Page?
    private var watcher: FileWatcher?
    private var shownData: Data?
    private var fileProblem: Notice?
    private var isBlocked = false
    private var anchor: String?
    private var remoteImages: Bool
    private var loading: Task<Void, Never>?

    private var keys = KeyReader()
    private var showsHints = false
    private var showsMatches = false
    private var showsLine = false
    private var isPrinting = false

    /// Called after a render reaches the screen. Used only by the benchmark.
    var onPaint: (() -> Void)?

    init(app: AppDelegate, place: Place?, anchor: String? = nil) {
        self.app = app
        self.place = place
        self.anchor = anchor
        remoteImages = app.settings.config.remoteImages
        showsOutline = app.settings.config.outline
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 1000),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        super.init()
        buildWindow()
        settingsChanged()
    }

    private func buildWindow() {
        window.isReleasedWhenClosed = false
        window.isRestorable = false // Session.swift restores windows.
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "document"
        showTitle()
        window.delegate = self

        stack.orientation = .vertical
        stack.spacing = 0
        stack.setViews([banner], in: .top)
        banner.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        content.onDrop = { [weak self] urls in self?.app.open(urls) }
        destination.font = .systemFont(ofSize: 11)
        destination.lineBreakMode = .byTruncatingMiddle
        destination.drawsBackground = true
        destination.backgroundColor = .windowBackgroundColor
        destination.isHidden = true
        destination.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [stack, destination, toast] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            toast.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            toast.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -40),
            toast.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -40),
            destination.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 6),
            destination.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -6),
            destination.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -6),
        ])
        let main = NSViewController()
        main.view = content
        split.addSplitViewItem(NSSplitViewItem(viewController: main))
        window.contentViewController = split
        window.contentMinSize = NSSize(width: 360, height: 240)
        window.setContentSize(NSSize(width: 960, height: 1000))

        appearanceObservation = window.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.restyle() }
        }
        if place == nil {
            let view = welcome()
            welcomeView = view
            showInStack(view)
        }
    }

    private func makeOutline() -> NSSplitViewItem {
        let outline = OutlineController(colors: themeColors())
        outline.zoom = app.settings.config.zoom
        outline.headings = headings
        outline.currentAnchor = section
        outline.onSelect = { [weak self] heading in
            self?.jump(to: heading.anchor)
            self?.focusPage()
        }
        outline.onLeave = { [weak self] in self?.focusPage() }
        self.outline = outline
        let item = NSSplitViewItem(sidebarWithViewController: outline)
        item.minimumThickness = 192
        item.maximumThickness = 400
        outline.view.setFrameSize(NSSize(width: outlineWidth, height: 0))
        split.insertSplitViewItem(item, at: 0)
        NotificationCenter.default.addObserver(
            self, selector: #selector(outlineResized), name: NSSplitView.didResizeSubviewsNotification, object: split.splitView)
        return item
    }

    /// The outline's share of the window's width, held within the outline's limits.
    private var outlineWidth: CGFloat {
        min(max((window.frame.width * outlineFraction).rounded(), 192), 400)
    }

    /// Gives the outline its share of the window again, after the window changed size.
    private func fitOutline() {
        guard outline != nil, !outlineItem.isCollapsed else { return }
        fittedWidth = 0
        split.splitView.setPosition(outlineWidth, ofDividerAt: 0)
        fittedWidth = window.frame.width
    }

    /// A drag of the divider sets the share that the outline keeps from then on.
    @objc private func outlineResized(_ notification: Notification) {
        guard notification.userInfo?["NSSplitViewDividerIndex"] != nil, window.frame.width == fittedWidth,
              let outline, !outlineItem.isCollapsed, outline.view.frame.width != outlineWidth else { return }
        outlineFraction = outline.view.frame.width / window.frame.width
    }

    private func makeFindBar() -> FindBar {
        let bar = FindBar()
        bar.onFind = { [weak self] text, step in self?.find(text, step: step) }
        bar.onClose = { [weak self] keepsMatches in
            if !keepsMatches { self?.clearFind() }
            self?.focusPage()
        }
        stack.insertView(bar, at: 0, in: .top)
        bar.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return bar
    }

    private func showTitle() {
        window.title = place?.url.lastPathComponent ?? "Markus"
        window.representedURL = place?.url
        window.tab.toolTip = place?.url.path
        // The tab bar is hidden while the window has one tab, so the title bar shows the path too.
        titleField?.toolTip = place?.url.path
    }

    /// The text field that draws the window's title. AppKit owns it, so it is found by its place in the title bar.
    private var titleField: NSTextField? {
        func search(_ view: NSView) -> NSTextField? {
            (view as? NSTextField) ?? view.subviews.lazy.compactMap(search).first
        }
        return window.standardWindowButton(.closeButton)?.superview.flatMap(search)
    }

    private func themeColors() -> ThemeColors {
        let isDark = window.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return ThemeColors(css: app.settings.themeCSS, dark: isDark)
    }

    private func welcome() -> NSView {
        let colors = themeColors()
        let label = NSTextField(labelWithString: "Drop a Markdown file here, or press ⌘O")
        label.textColor = colors.muted
        label.font = colors.font(size: 15 * app.settings.config.zoom)
        welcomeLabel = label
        content.background = colors.background
        let list = RecentList(
            files: Finder.top(NSDocumentController.shared.recentDocumentURLs, limit: 8), colors: colors)
        list.zoom = app.settings.config.zoom
        list.onOpen = { [weak self] url, inNewTab in
            guard let self else { return }
            app.open(url, in: inNewTab ? .newTab : .sameTab, from: self)
        }
        recentList = list
        let column = NSStackView(views: list.isEmpty ? [label] : [label, list])
        column.orientation = .vertical
        column.spacing = 16
        column.translatesAutoresizingMaskIntoConstraints = false
        let box = NSView()
        box.addSubview(column)
        NSLayoutConstraint.activate([
            column.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            column.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            column.widthAnchor.constraint(lessThanOrEqualTo: box.widthAnchor, constant: -40),
        ])
        return box
    }

    /// The notice for a file that is not Markdown, centered like the home page.
    private func unsupported() -> NSView {
        let label = NSTextField(wrappingLabelWithString: "Markus shows Markdown files only.\nPress ⌘E to open it in your editor.")
        label.alignment = .center
        unsupportedLabel = label
        let column = NSStackView(views: [label])
        column.translatesAutoresizingMaskIntoConstraints = false
        let box = NSView()
        box.addSubview(column)
        NSLayoutConstraint.activate([
            column.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            column.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            column.widthAnchor.constraint(lessThanOrEqualTo: box.widthAnchor, constant: -40),
        ])
        styleUnsupported()
        return box
    }

    private func styleUnsupported() {
        guard let label = unsupportedLabel else { return }
        let colors = themeColors()
        label.font = colors.font(size: 15 * app.settings.config.zoom)
        label.textColor = colors.muted
        content.background = colors.background
    }

    private func showInStack(_ view: NSView) {
        stack.addView(view, in: .top)
        view.setContentHuggingPriority(.init(1), for: .vertical)
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    // MARK: Loading

    var hasPage: Bool { page != nil }

    /// Drops the web view of a tab that is out of sight, to free its memory. The tab keeps its place,
    /// and `activate()` renders it again, at the same place, when it is shown.
    func releasePage() {
        guard let page, !isPrinting, !window.isKeyWindow, !window.occlusionState.contains(.visible) else { return }
        loading?.cancel()
        watcher = nil
        shownData = nil
        page.onEvent = { _ in }
        page.webView.removeFromSuperview()
        self.page = nil
        showsHints = false
        showsMatches = false
        showsLine = false
        keys.reset()
    }

    /// Starts the web view. Restored tabs wait for this until they are first shown.
    private func activate() {
        guard page == nil, unsupportedView == nil, let place else { return }
        guard Renderer.isMarkdown(place.url) else {
            let view = unsupported()
            unsupportedView = view
            showInStack(view)
            settingsChanged()
            return
        }
        let page = Page.take(css: app.settings.themeCSS, remoteImages: remoteImages)
        self.page = page
        page.onEvent = { [weak self] event in self?.handle(event) }
        showInStack(page.webView)
        settingsChanged()
        focusPage()
        startDocument()
    }

    /// Shows a document as if the tab were new, with no history.
    func fill(with place: Place, anchor: String?) {
        backward = []
        forward = []
        self.anchor = anchor
        welcomeView?.removeFromSuperview()
        show(place)
    }

    private func startDocument() {
        guard let place else { return }
        shownData = nil
        watcher = FileWatcher(place.url) { [weak self] in self?.load() }
        load()
    }

    private func load() {
        guard let url = place?.url, let page else { return }
        loading?.cancel()
        loading = Task {
            let result = await Self.read(url, unless: shownData)
            guard !Task.isCancelled else { return }
            switch result {
            case .failure(let error):
                // The last content stays on screen, and the watcher notices if the file returns.
                let isMissing = (error as? CocoaError)?.code == .fileReadNoSuchFile
                isBlocked = FolderAccess.isBlocked(error)
                fileProblem = if isBlocked {
                    Notice(
                        text: "macOS blocked access to \(url.lastPathComponent). Allow Markus in Files & Folders.",
                        button: ("Open Settings", FolderAccess.openSettings))
                } else if error is Renderer.TooLarge {
                    Notice(
                        text: error.localizedDescription,
                        button: ("Open in Editor", { [app] in app.edit(url) }))
                } else {
                    Notice(text: isMissing ? "File missing: \(url.path)" : error.localizedDescription)
                }
                refreshBanner()
                if shownData == nil {
                    headings = await page.render("", base: url, remoteImages: remoteImages, isNew: true)
                }
            case .success(let content):
                isBlocked = false
                fileProblem = nil
                refreshBanner()
                guard let content else { return }
                let isFirst = shownData == nil
                shownData = content.data
                let headings = await page.render(
                    content.html, base: url, remoteImages: remoteImages, isNew: isFirst)
                guard !Task.isCancelled else { return }
                self.headings = headings
                if let anchor {
                    self.anchor = nil
                    await scroll(toAnchor: anchor)
                } else if isFirst, let scroll = place?.scroll, scroll > 0 {
                    await page.scroll(to: scroll)
                }
                if let onPaint {
                    await page.painted()
                    onPaint()
                }
            }
        }
    }

    /// Returns nil when the file has the content that is already on screen.
    @concurrent
    private nonisolated static func read(
        _ url: URL, unless shown: Data?
    ) async -> Result<(data: Data, html: String)?, any Error> {
        Result {
            let data = try Renderer.read(url)
            return data == shown ? nil : (data, Renderer.html(for: data))
        }
    }

    /// Colors the empty tab again, after a new theme or appearance.
    func restyle() {
        let colors = themeColors()
        outline?.colors = colors
        styleUnsupported()
        guard place == nil, let recentList else { return }
        let zoom = app.settings.config.zoom
        recentList.colors = colors
        recentList.zoom = zoom
        welcomeLabel?.textColor = colors.muted
        welcomeLabel?.font = colors.font(size: 15 * zoom)
        content.background = colors.background
    }

    /// A tab out of sight waits until it is shown. With many tabs open, changing every one at once
    /// makes each setting slow, and each page needs a new layout.
    func settingsChanged() {
        guard window.occlusionState.contains(.visible) || window.isKeyWindow else {
            hasOldSettings = true
            return
        }
        hasOldSettings = false
        applySettings()
    }

    private func applySettings() {
        outline?.zoom = app.settings.config.zoom
        restyle()
        refreshBanner()
        let config = app.settings.config
        setOutline(visible: showsOutline && hasOutline)
        guard let page else {
            remoteImages = config.remoteImages
            return
        }
        page.webView.pageZoom = config.zoom
        Task {
            await page.setTheme(app.settings.themeCSS)
            await page.setSmooth(config.smooth)
        }
        if remoteImages != config.remoteImages {
            remoteImages = config.remoteImages
            shownData = nil
            load()
        }
    }

    private func refreshBanner() {
        banner.notice = fileProblem ?? app.settings.problem.map { Notice(text: $0) }
    }

    func retryIfBlocked() {
        if isBlocked { load() }
    }

    // MARK: Page events

    private func handle(_ event: PageEvent) {
        switch event {
        case .link(let url, let destination):
            follow(url, in: destination)
        case .anchor(let anchor):
            jump(to: anchor)
        case .hover(let href):
            destination.stringValue = href.hasPrefix("file:") ? URL(string: href)?.path ?? href : href
            destination.isHidden = href.isEmpty
        case .scroll(let y):
            // A late event from the previous document says nothing about this one.
            guard shownData != nil else { return }
            place?.scroll = y
            app.saveSessionSoon()
        case .section(let anchor):
            section = anchor
        case .copy(let text):
            copy(text)
        case .background(let color):
            content.background = color
        case .crashed:
            shownData = nil
            settingsChanged()
            load()
        }
    }

    private func follow(_ url: URL, in destination: Destination) {
        switch LinkAction(url) {
        case .browse(let url): NSWorkspace.shared.open(url)
        case .openDefaultApp(let file): openInDefaultApp(file)
        case .openDocument(let file, let anchor):
            if destination == .sameTab {
                visit(file, anchor: anchor)
            } else {
                app.open(file, anchor: anchor, in: destination, from: self)
            }
        case .reveal(let file): NSWorkspace.shared.activateFileViewerSelecting([file])
        case .missing(let name): toast.show("File not found: \(name)")
        case .blocked(let scheme): toast.show("Markus does not open “\(scheme)” links")
        }
    }

    /// Uses the default app for the type of file. A file can name a different app for itself, and
    /// a downloaded file must not choose what opens it.
    private func openInDefaultApp(_ file: URL) {
        let type = try? file.resolvingSymlinksInPath().resourceValues(forKeys: [.contentTypeKey]).contentType
        if let app = type.flatMap({ NSWorkspace.shared.urlForApplication(toOpen: $0) }) {
            NSWorkspace.shared.open([file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
    }

    // MARK: History

    var canGoBack: Bool { !backward.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }

    /// Follows a link to another document in this tab.
    private func visit(_ url: URL, anchor: String?) {
        if url.resolvingSymlinksInPath() == place?.url.resolvingSymlinksInPath() {
            if let anchor { jump(to: anchor) }
            return
        }
        remember()
        self.anchor = anchor
        show(Place(url: url))
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }

    /// Moves to a heading in this document.
    func jump(to anchor: String) {
        guard shownData != nil else {
            self.anchor = anchor
            return
        }
        Task {
            let start = place
            // Clicking a link to the current position is not a step in the history.
            if await scroll(toAnchor: anchor) == .moved, let start { remember(start) }
        }
    }

    @discardableResult
    private func scroll(toAnchor anchor: String) async -> Page.AnchorResult {
        let result = await page?.scroll(toAnchor: anchor) ?? .missing
        showsLine = result != .missing && anchor.wholeMatch(of: /L[1-9]\d*/) != nil
        if result == .missing { toast.show("No heading named “\(anchor)”") }
        return result
    }

    private func remember(_ start: Place? = nil) {
        if let start = start ?? place { backward.append(start) }
        forward = []
    }

    func goBack() { step(from: \.backward, to: \.forward) }
    func goForward() { step(from: \.forward, to: \.backward) }

    private func step(
        from source: ReferenceWritableKeyPath<Tab, [Place]>, to other: ReferenceWritableKeyPath<Tab, [Place]>
    ) {
        guard let place, let next = self[keyPath: source].popLast() else { return }
        self[keyPath: other].append(place)
        anchor = nil
        show(next)
    }

    private func show(_ next: Place) {
        let isSameDocument = next.url == place?.url && shownData != nil
        place = next
        if isSameDocument {
            Task { await page?.scroll(to: next.scroll) }
        } else {
            destination.isHidden = true
            showTitle()
            if page != nil, Renderer.isMarkdown(next.url) {
                startDocument()
            } else {
                // The tab was empty, or one of the two files is not Markdown and shows a notice in place of a page.
                removeContent()
                activate()
            }
        }
        app.saveSessionSoon()
    }

    // MARK: Commands

    func showToast(_ message: String) { toast.show(message) }

    func showFind(closesOnReturn: Bool = false) {
        if page != nil { findBar.show(closesOnReturn: closesOnReturn) }
    }

    func findNext(_ count: Int) {
        findBar.field.stringValue.isEmpty ? showFind() : find(findBar.field.stringValue, step: count)
    }

    private func find(_ text: String, step: Int) {
        guard let page else { return }
        showsMatches = !text.isEmpty
        Task {
            let (number, total) = await page.find(text, step: step)
            findBar.report(number: number, total: total)
            if findBar.isHidden {
                toast.show(total == 0 ? "“\(text)” was not found" : "\(number) of \(total)")
            }
        }
    }

    private func clearFind() {
        showsMatches = false
        Task { await page?.clearFind() }
    }

    /// Saves the file as it is on disk under another name. The tab stays on the original.
    func saveCopy() {
        guard let source = place?.url else { return }
        let panel = NSSavePanel()
        panel.title = "Save a Copy"
        panel.nameFieldStringValue = source.lastPathComponent
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let copy = panel.url else { return }
        do {
            // Through the contents, so that a symbolic link becomes a real file.
            try Data(contentsOf: source).write(to: copy, options: .atomic)
            toast.show("Saved a copy to \((copy.path as NSString).abbreviatingWithTildeInPath)")
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    var canPrint: Bool { page != nil && shownData != nil && !isPrinting }

    func printPage() {
        guard canPrint, let page, let url = place?.url else { return }
        isPrinting = true
        Task {
            let operation = await PagePrint.operation(for: page.webView)
            // The dialog offers this as the name of a PDF.
            operation.jobTitle = url.deletingPathExtension().lastPathComponent
            await PagePrint.run(operation, on: window)
            isPrinting = false
        }
    }

    private func showPath() {
        if let path = place?.url.path { toast.show(path) }
    }

    func copyPath() {
        guard let path = place?.url.path else { return }
        copy(path)
        toast.show("Copied \(path)")
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Keys

    /// Handles a Vim-style key. Returns false if the key should reach the page as usual.
    func press(_ key: String, isRepeat: Bool) -> Bool {
        if showsHints {
            Task {
                if key == "escape" {
                    showsHints = false
                    await page?.hideHints()
                } else if await page?.typeHint(key) != true {
                    // Scrolling or clicking removed the hints, so the key has its usual meaning.
                    showsHints = false
                    _ = press(key, isRepeat: isRepeat)
                }
            }
            return true
        }
        if let outline, outline.isFocused, outline.press(key) {
            keys.reset()
            return true
        }
        if key == "escape" {
            keys.reset()
            if stack.views.contains(where: { $0 is FindBar && !$0.isHidden }) {
                findBar.close()
            } else if showsMatches {
                clearFind()
            } else if showsLine {
                showsLine = false
                Task { await page?.clearLine() }
            } else {
                return false
            }
            return true
        }
        if place == nil, let list = recentList, !list.isEmpty, list.press(key) {
            keys.reset()
            return true
        }
        switch keys.press(key) {
        case .unused: return false
        case .waiting: return true
        case .run(let command):
            if !isRepeat || command.repeats { run(command) }
            return true
        }
    }

    private func run(_ command: KeyCommand) {
        switch command {
        case .scroll(let lines):
            if let keyList { keyList.move(by: lines) } else { Task { await page?.scroll(lines: lines) } }
        case .halfPage(let count): Task { await page?.scroll(halfPages: count) }
        case .top: goToEdge(bottom: false)
        case .bottom: goToEdge(bottom: true)
        case .heading(let count): Task { await page?.scroll(headings: count) }
        case .history(let count):
            for _ in 0..<min(abs(count), backward.count + forward.count) { count < 0 ? goBack() : goForward() }
        case .find: showFind(closesOnReturn: true)
        case .findNext(let count):
            findNext(count)
        case .hints(let background):
            showsHints = page != nil
            Task {
                if await page?.showHints(background: background) != true {
                    showsHints = false
                    toast.show("No links on screen")
                }
            }
        case .showPath: showPath()
        case .copyPath: copyPath()
        case .help: app.showKeys(nil)
        case .showOutline: showOutline()
        case .closeTab: window.performClose(nil)
        case .reopenTab: app.reopenClosedTab(nil)
        case .switchTab(let count): app.switchTab(by: count)
        case .goToTab(let number): app.goToTab(number)
        }
    }

    /// The list that has the keys, if any: the outline, or the recent files on the home page.
    private var keyList: (any KeyList)? {
        if let outline, outline.isFocused { return outline }
        if place == nil, let recentList, !recentList.isEmpty { return recentList }
        return nil
    }

    /// Goes to the top or bottom of the list that has the keys, or else of the document.
    private func goToEdge(bottom: Bool) {
        if let keyList {
            keyList.moveToEdge(bottom: bottom)
        } else {
            Task { await page?.scrollToEdge(bottom: bottom) }
        }
    }

    /// Only a Markdown file has headings. The home page and the notice for other files have none.
    var hasOutline: Bool { place.map { Renderer.isMarkdown($0.url) } ?? false }

    /// Shows the outline and gives it the keys. If it is already open, only gives it the keys.
    private func showOutline() {
        guard hasOutline else {
            toast.show("Only Markdown files have an outline")
            return
        }
        if outline != nil, !outlineItem.isCollapsed { focusOutline() } else { toggleOutline() } // Showing it also gives it the keys.
    }

    /// Shows or hides the outline in this tab only. Showing it also gives it the keys.
    func toggleOutline() {
        showsOutline.toggle()
        setOutline(visible: showsOutline && hasOutline)
        if showsOutline { focusOutline() }
    }

    /// Gives the outline the keys. Esc gives them back to the document.
    func focusOutline() {
        guard hasOutline else { return }
        // The outline may still be sliding in.
        DispatchQueue.main.async { [weak self] in self?.outline?.focus() }
    }

    private func setOutline(visible: Bool) {
        let isVisible = outline != nil && !outlineItem.isCollapsed
        guard visible != isVisible else { return }
        if !visible, outline?.isFocused == true { focusPage() }
        // A new item starts collapsed, so that it can slide in.
        if outline == nil { outlineItem.isCollapsed = true }
        fittedWidth = 0
        let isOnScreen = window.occlusionState.contains(.visible)
        guard isOnScreen, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            outlineItem.isCollapsed = !visible
            fitOutline()
            return
        }
        if visible {
            // The window may have changed size while the outline was hidden, so the outline takes its share before it slides in.
            outlineItem.isCollapsed = false
            fitOutline()
            outlineItem.isCollapsed = true
        }
        window.layoutIfNeeded()
        NSAnimationContext.runAnimationGroup { animation in
            animation.duration = 0.2
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            outlineItem.animator().isCollapsed = !visible
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.fitOutline() }
        }
    }

    private func focusPage() {
        if let page { window.makeFirstResponder(page.webView) }
    }

    // MARK: Window

    func windowShouldClose(_ sender: NSWindow) -> Bool { !app.keepsWindow(for: self) }

    /// Empties the tab and shows the home page.
    func showHome() {
        removeContent()
        backward = []
        forward = []
        place = nil
        anchor = nil
        destination.isHidden = true
        showTitle()
        refreshBanner()
        let view = welcome()
        welcomeView = view
        showInStack(view)
    }

    /// Removes the page, or the notice for a file that is not Markdown.
    private func removeContent() {
        loading?.cancel()
        watcher = nil
        shownData = nil
        page?.onEvent = { _ in }
        page?.webView.removeFromSuperview()
        page = nil
        unsupportedView?.removeFromSuperview()
        unsupportedView = nil
        headings = []
        section = nil
        fileProblem = nil
        isBlocked = false
        showsHints = false
        showsMatches = false
        showsLine = false
        keys.reset()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        lastUsed = .now
        activate()
        if hasOldSettings { settingsChanged() }
        app.releaseOldPages()
        app.saveSessionSoon()
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        if window.occlusionState.contains(.visible) {
            activate()
            if hasOldSettings { settingsChanged() }
        }
    }

    func windowDidResize(_ notification: Notification) {
        fitOutline()
        app.saveSessionSoon()
    }
    func windowDidMove(_ notification: Notification) { app.saveSessionSoon() }

    func windowWillClose(_ notification: Notification) {
        loading?.cancel()
        watcher = nil
        app.closed(self)
    }
}
