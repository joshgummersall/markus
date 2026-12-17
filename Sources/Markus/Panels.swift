import AppKit
import MarkusCore

/// The list of headings beside the document.
final class OutlineController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    var onSelect: (Heading) -> Void = { _ in }
    var headings: [Heading] = [] {
        didSet { table.reloadData() }
    }

    private let table = NSTableView()

    override func loadView() {
        table.addTableColumn(NSTableColumn(identifier: .init("title")))
        table.headerView = nil
        table.style = .sourceList
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        view = scroll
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
        label.textColor = heading.level == top ? .labelColor : .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        let cell = NSTableCellView()
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: CGFloat(heading.level - top) * 12),
            label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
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

/// A one-line notice above the document. A lasting notice stays until its cause is gone.
final class Banner: NSStackView {
    var lasting: Notice? {
        didSet { refresh() }
    }

    private let label = NSTextField(labelWithString: "")
    private let button = NSButton(title: "", target: nil, action: #selector(pressed))
    private var brief: Task<Void, Never>?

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

    func flash(_ message: String) {
        brief?.cancel()
        label.stringValue = message
        button.isHidden = true
        isHidden = false
        brief = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.brief = nil
            self?.refresh()
        }
    }

    @objc private func pressed() { lasting?.button?.action() }

    private func refresh() {
        guard brief == nil else { return }
        label.stringValue = lasting?.text ?? ""
        button.title = lasting?.button?.title ?? ""
        button.isHidden = lasting?.button == nil
        isHidden = lasting == nil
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
