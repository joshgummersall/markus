import AppKit
import MarkusCore

/// The list of headings beside the document.
/// With keyboard focus, the active heading is marked, and the keys in `press` work, as on the home list.
final class OutlineController: NSViewController, KeyList, NSTableViewDataSource, NSTableViewDelegate {
    var onSelect: (Heading) -> Void = { _ in }
    /// The keys have no more use here: Escape, or a jump.
    var onLeave: () -> Void = {}
    var headings: [Heading] = [] {
        didSet {
            reload()
            empty.isHidden = !headings.isEmpty
        }
    }

    /// The heading that the document is scrolled to. Its row is marked, unless the keys are in the outline.
    var currentAnchor: String? {
        didSet { if !hasKeys { markCurrent() } }
    }

    var colors: ThemeColors {
        didSet { applyColors() }
    }
    /// The zoom setting, which sizes the text and the space around it.
    var zoom = 1.0 {
        didSet { applyColors() }
    }

    private let table = OutlineTable()
    private let scroll = NSScrollView()
    private let empty = NSTextField(labelWithString: "No headings")
    /// The letters on the rows that show, and the ones typed so far. Nil when `f` has not been pressed.
    private var hints: (labels: [Int: String], typed: String)?

    var isFocused: Bool { table.window?.firstResponder === table }
    /// Set as the table gains or loses the keys, which is a moment before `isFocused` says so.
    private var hasKeys = false
    /// The headings that show, as indexes into `headings`. Lower levels show only under the active top-level section.
    private var visible: [Int] = []

    init(colors: ThemeColors) {
        self.colors = colors
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func loadView() {
        table.addTableColumn(NSTableColumn(identifier: .init("title")))
        table.headerView = nil
        table.style = .plain
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.allowsTypeSelect = false
        table.focusRingType = .none
        table.onFocus = { [weak self] focused in self?.focusChanged(focused) }
        table.intercellSpacing = .zero
        scroll.documentView = table
        scroll.hasVerticalScroller = false // With a mouse attached, macOS shows a legacy scroller even when nothing overflows.
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 10, left: 0, bottom: 10, right: 0)
        let box = NSView()
        for part in [scroll, empty] {
            part.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(part)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: box.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            empty.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            empty.topAnchor.constraint(equalTo: box.topAnchor, constant: 24),
        ])
        empty.isHidden = !headings.isEmpty
        view = box
        applyColors()
    }

    private func applyColors() {
        guard isViewLoaded else { return }
        table.backgroundColor = colors.codeBackground
        scroll.backgroundColor = colors.codeBackground
        empty.font = colors.font(size: 13 * zoom)
        empty.textColor = colors.muted
        table.rowHeight = 26 * zoom
        let inset = 10 * zoom
        scroll.contentInsets = NSEdgeInsets(top: inset, left: 0, bottom: inset, right: 0)
        reload()
    }

    private func reload() {
        // The cursor comes from the old headings, so it may point past the end of the new ones.
        let kept = cursor.flatMap { headings.indices.contains($0) ? $0 : nil }
        visible = visibleHeadings(active: hasKeys ? kept : currentIndex)
        table.reloadData()
        if hasKeys { select(cursor.flatMap(visible.firstIndex(of:)) ?? 0) } else { markCurrent() }
    }

    private var currentIndex: Int? { headings.firstIndex { $0.anchor == currentAnchor } }

    /// The heading under the cursor while the outline has the keys.
    private var cursor: Int? {
        visible.indices.contains(table.selectedRow) ? visible[table.selectedRow] : nil
    }

    /// The top two levels always show. A deeper heading shows only while the heading above it at those levels is
    /// active, or holds the active heading, so the list stays short.
    private func visibleHeadings(active: Int?) -> [Int] {
        let cutoff = (headings.map(\.level).min() ?? 1) + 1
        let owner = active.flatMap { (0...$0).reversed().first { headings[$0].level <= cutoff } }
        var section: Int?
        return headings.indices.filter { index in
            if headings[index].level <= cutoff {
                section = index
                return true
            }
            return section == nil || section == owner
        }
    }

    /// Shows the headings that go with `active`, and marks it.
    private func show(active: Int?) {
        let next = visibleHeadings(active: active)
        if next != visible {
            visible = next
            table.reloadData()
        }
        if let active, let row = visible.firstIndex(of: active) { select(row) } else { table.deselectAll(nil) }
    }

    /// Marks the row of the current heading, and keeps it in view.
    private func markCurrent() { show(active: currentIndex) }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        SelectedRow(colors: colors) { [weak self] in self?.hasKeys ?? false }
    }

    @objc private func clicked() {
        guard visible.indices.contains(table.clickedRow) else { return }
        // The first click of a double click may open or close a section, so the second may be on another heading.
        if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount > 1 { return onLeave() }
        let heading = headings[visible[table.clickedRow]]
        // The page reports its new place a moment later. Without this, the list goes back to the old place until then.
        currentAnchor = heading.anchor
        onSelect(heading)
    }

    /// Takes the keyboard from the page, and starts at the current heading.
    func focus() {
        guard !isFocused else { return }
        view.window?.makeFirstResponder(table)
        show(active: currentIndex ?? visible.first)
    }

    private func focusChanged(_ focused: Bool) {
        hasKeys = focused
        // A click gives the table the keys before the table looks for the row under the pointer.
        // So the rows must not move here, or the click goes to another heading.
        if !focused {
            hints = nil
            table.reloadData()
            markCurrent()
        }
        table.enumerateAvailableRowViews { row, _ in row.needsDisplay = true }
    }

    private func select(_ row: Int) {
        guard visible.indices.contains(row) else { return }
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    private func jump(to row: Int) {
        guard visible.indices.contains(row) else { return }
        select(row)
        onSelect(headings[visible[row]])
        onLeave()
    }

    /// Moves the cursor, which opens the section it enters and closes the one it leaves.
    private func move(to row: Int) {
        guard visible.indices.contains(row) else { return }
        show(active: visible[row])
    }

    func move(by count: Int) {
        move(to: min(max(max(table.selectedRow, 0) + count, 0), visible.count - 1))
    }

    /// Moves to the first or last heading of the document, even if its section is closed.
    func moveToEdge(bottom: Bool) {
        if !headings.isEmpty { show(active: bottom ? headings.count - 1 : 0) }
    }

    /// Handles a key while the outline has focus. `Tab` reads j, k, gg and G, which take a count. Returns false if the outline does not use it.
    func press(_ key: String) -> Bool {
        if hints != nil {
            typeHint(key)
            return true
        }
        let row = max(table.selectedRow, 0)
        let last = visible.count - 1
        switch key {
        case "escape": onLeave()
        case "f": showHints()
        // Tab cycles and the other keys stop at the ends, as in the home list.
        case "tab": move(to: last < 0 ? 0 : (row + 1) % visible.count)
        case "shift+tab": move(to: last < 0 ? 0 : (row + last) % visible.count)
        case "down": move(by: 1)
        case "up": move(by: -1)
        case "return", "shift+return": jump(to: row)
        default: return false
        }
        return true
    }

    /// Marks each row that shows. Typing a label jumps to its heading, and any other key cancels.
    private func showHints() {
        let shown = table.rows(in: table.visibleRect)
        let rows = Array(shown.location..<(shown.location + shown.length)).filter(visible.indices.contains)
        guard !rows.isEmpty else { return }
        hints = (Dictionary(uniqueKeysWithValues: zip(rows, HintLabels.make(count: rows.count))), "")
        redrawHints()
    }

    private func typeHint(_ key: String) {
        guard var current = hints else { return }
        current.typed += key.lowercased()
        if let row = current.labels.first(where: { $0.value == current.typed })?.key {
            hints = nil
            redrawHints()
            jump(to: row)
        } else if current.labels.values.contains(where: { $0.hasPrefix(current.typed) }) {
            hints = current
            redrawHints()
        } else {
            hints = nil
            redrawHints()
        }
    }

    private func redrawHints() {
        let selected = table.selectedRow
        table.reloadData()
        select(selected)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { visible.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let heading = headings[visible[row]]
        let top = headings.map(\.level).min() ?? 1
        let label = NSTextField(labelWithString: heading.title)
        label.lineBreakMode = .byTruncatingTail
        label.toolTip = heading.title
        label.font = colors.font(size: 13 * zoom)
        label.textColor = heading.level == top ? colors.foreground : colors.muted
        label.translatesAutoresizingMaskIntoConstraints = false
        let cell = NSTableCellView()
        cell.addSubview(label)
        var constraints = [
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: (16 + CGFloat(heading.level - top) * 12) * zoom),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ]
        if let hints, let text = hints.labels[row], text.hasPrefix(hints.typed) {
            let tag = hintTag(text.uppercased())
            cell.addSubview(tag)
            constraints += [
                tag.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8 * zoom),
                tag.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                label.trailingAnchor.constraint(lessThanOrEqualTo: tag.leadingAnchor, constant: -6 * zoom),
            ]
        } else {
            constraints.append(label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -12 * zoom))
        }
        NSLayoutConstraint.activate(constraints)
        return cell
    }

    /// Like a link label on the page: the text color as background.
    private func hintTag(_ text: String) -> NSView {
        let tag = NSTextField(labelWithString: " \(text) ")
        tag.font = colors.font(size: 11 * zoom, weight: 6)
        tag.textColor = colors.codeBackground
        tag.drawsBackground = true
        tag.backgroundColor = colors.foreground
        tag.wantsLayer = true
        tag.layer?.cornerRadius = 4 * zoom
        tag.translatesAutoresizingMaskIntoConstraints = false
        return tag
    }
}

/// A table that says when it gains or loses the keyboard.
private final class OutlineTable: NSTableView {
    var onFocus: (Bool) -> Void = { _ in }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onFocus(true) }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { onFocus(false) }
        return accepted
    }
}

/// A selected heading has the border color behind it and a bar beside it, as on the home list.
/// The bar is the accent color while the outline has the keys, and muted while it only shows the place.
private final class SelectedRow: NSTableRowView {
    private let colors: ThemeColors
    private let hasKeys: () -> Bool

    init(colors: ThemeColors, hasKeys: @escaping () -> Bool) {
        self.colors = colors
        self.hasKeys = hasKeys
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func drawSelection(in dirtyRect: NSRect) {
        colors.border.setFill()
        bounds.fill()
        (hasKeys() ? colors.accent : colors.muted).setFill()
        NSRect(x: 0, y: 0, width: 3, height: bounds.height).fill()
    }

    override var isEmphasized: Bool {
        get { false }
        set {}
    }
}

/// The bar that appears for Find.
final class FindBar: NSStackView, NSSearchFieldDelegate {
    var onFind: (_ text: String, _ step: Int) -> Void = { _, _ in }
    var onClose: (_ keepsMatches: Bool) -> Void = { _ in }
    /// Vim style: Return accepts the search and goes back to the document.
    private var closesOnReturn = false
    let field = NSSearchField()
    private let status = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        field.placeholderString = "Find"
        field.delegate = self
        field.widthAnchor.constraint(equalToConstant: 260).isActive = true
        status.textColor = .secondaryLabelColor
        let done = NSButton(title: "Done", target: self, action: #selector(close as () -> Void))
        edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        setViews([field], in: .leading)
        setViews([status, done], in: .trailing)
        isHidden = true
    }

    required init(coder: NSCoder) { fatalError("Not used") }

    func show(closesOnReturn: Bool) {
        self.closesOnReturn = closesOnReturn
        isHidden = false
        window?.makeFirstResponder(field)
    }

    func report(number: Int, total: Int) {
        status.stringValue = if field.stringValue.isEmpty {
            ""
        } else {
            total == 0 ? "Not found" : "\(number) of \(total)"
        }
    }

    @objc func close() { close(keepsMatches: false) }

    private func close(keepsMatches: Bool) {
        isHidden = true
        onClose(keepsMatches)
    }

    func controlTextDidChange(_ notification: Notification) {
        onFind(field.stringValue, 0)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline):
            // Typing has already moved to the first match.
            if closesOnReturn {
                close(keepsMatches: true)
            } else {
                onFind(field.stringValue, NSEvent.modifierFlags.contains(.shift) ? -1 : 1)
            }
        case #selector(NSResponder.cancelOperation):
            close()
        default:
            return false
        }
        return true
    }
}

struct Notice {
    var text: String
    var button: (title: String, action: () -> Void)?
}

/// A one-line notice above the document. It stays until its cause is gone.
final class Banner: NSStackView {
    var notice: Notice? {
        didSet { refresh() }
    }

    private let label = NSTextField(labelWithString: "")
    private let button = NSButton(title: "", target: nil, action: #selector(pressed))

    init() {
        super.init(frame: .zero)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        button.target = self
        button.controlSize = .small
        setViews([label, button], in: .center)
        isHidden = true
    }

    required init(coder: NSCoder) { fatalError("Not used") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemYellow.withAlphaComponent(0.22).setFill()
        bounds.fill()
    }

    @objc private func pressed() { notice?.button?.action() }

    private func refresh() {
        label.stringValue = notice?.text ?? ""
        button.title = notice?.button?.title ?? ""
        button.isHidden = notice?.button == nil
        isHidden = notice == nil
    }
}

/// Lists the keys. Any key or click closes it.
final class HelpPanel: FloatingPanel {
    init() {
        super.init(title: "Keyboard Shortcuts")
        let heading = NSTextField(labelWithString: title)
        heading.font = .boldSystemFont(ofSize: 15)
        let lists = NSStackView(views: [Self.list(KeyReader.menuHelp), Self.list(KeyReader.help)])
        lists.alignment = .top
        lists.spacing = 44
        let note = NSTextField(labelWithString: "Type a number first to repeat: 5j scrolls five steps.")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [heading, lists, note])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 26, bottom: 20, right: 26)
        contentView = stack
        // The fitting size leaves out the right inset, because the rows align to the left.
        setContentSize(NSSize(width: stack.fittingSize.width + stack.edgeInsets.right, height: stack.fittingSize.height))
    }

    private static func list(_ rows: [(keys: String, action: String)]) -> NSView {
        let grid = NSGridView(views: rows.map { row in
            let keys = NSTextField(labelWithString: row.keys)
            keys.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
            let action = NSTextField(labelWithString: row.action)
            action.font = .systemFont(ofSize: 13)
            return [keys, action]
        })
        grid.rowSpacing = 7
        grid.columnSpacing = 22
        grid.rowAlignment = .firstBaseline
        // Without this, the shorter list stretches to the height of the other.
        grid.setContentHuggingPriority(.required, for: .vertical)
        return grid
    }

    override func keyDown(with event: NSEvent) { close() }
    override func cancelOperation(_ sender: Any?) { close() }
    override func mouseDown(with event: NSEvent) { close() }
}

/// Fills the window and accepts dropped files.
final class DropView: NSView {
    var onDrop: ([URL]) -> Void = { _ in }
    var background: NSColor? {
        didSet { needsDisplay = true }
    }

    init() {
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
    }

    required init(coder: NSCoder) { fatalError("Not used") }

    override func draw(_ dirtyRect: NSRect) {
        background?.setFill()
        if background != nil { dirtyRect.fill() }
    }

    private func files(_ info: any NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ info: any NSDraggingInfo) -> NSDragOperation {
        files(info).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ info: any NSDraggingInfo) -> Bool {
        let urls = files(info)
        onDrop(urls)
        return !urls.isEmpty
    }
}
