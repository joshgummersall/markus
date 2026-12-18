import AppKit
import MarkusCore

/// The list of headings beside the document.
final class OutlineController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    var onSelect: (Heading) -> Void = { _ in }
    var headings: [Heading] = [] {
        didSet {
            table.reloadData()
            empty.isHidden = !headings.isEmpty
        }
    }

    var colors: ThemeColors {
        didSet { applyColors() }
    }
    /// The zoom setting, which sizes the text and the space around it.
    var zoom = 1.0 {
        didSet { applyColors() }
    }

    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let empty = NSTextField(labelWithString: "No headings")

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
        table.intercellSpacing = .zero
        scroll.documentView = table
        scroll.hasVerticalScroller = true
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
        table.reloadData()
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        SelectedRow(colors: colors)
    }

    @objc private func clicked() {
        if headings.indices.contains(table.clickedRow) { onSelect(headings[table.clickedRow]) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { headings.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let heading = headings[row]
        let top = headings.map(\.level).min() ?? 1
        let label = NSTextField(labelWithString: heading.title)
        label.lineBreakMode = .byTruncatingTail
        label.toolTip = heading.title
        label.font = colors.font(size: 13 * zoom)
        label.textColor = heading.level == top ? colors.foreground : colors.muted
        label.translatesAutoresizingMaskIntoConstraints = false
        let cell = NSTableCellView()
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: (16 + CGFloat(heading.level - top) * 12) * zoom),
            label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -12 * zoom),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}

/// A selected heading has the border color behind it and the accent bar beside it, as on the home list.
private final class SelectedRow: NSTableRowView {
    private let colors: ThemeColors

    init(colors: ThemeColors) {
        self.colors = colors
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func drawSelection(in dirtyRect: NSRect) {
        colors.border.setFill()
        bounds.fill()
        colors.accent.setFill()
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
