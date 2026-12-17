import AppKit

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
    var onFind: (_ text: String, _ backwards: Bool) -> Void = { _, _ in }
    var onClose: () -> Void = {}
    let field = NSSearchField()
    private let status = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        field.placeholderString = "Find"
        field.delegate = self
        field.widthAnchor.constraint(equalToConstant: 260).isActive = true
        status.textColor = .secondaryLabelColor
        let done = NSButton(title: "Done", target: self, action: #selector(close))
        edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        setViews([field], in: .leading)
        setViews([status, done], in: .trailing)
        isHidden = true
    }

    required init(coder: NSCoder) { fatalError("Not used") }

    func show() {
        isHidden = false
        window?.makeFirstResponder(field)
    }

    func report(found: Bool) {
        status.stringValue = found || field.stringValue.isEmpty ? "" : "Not found"
    }

    @objc private func close() {
        isHidden = true
        onClose()
    }

    func controlTextDidChange(_ notification: Notification) {
        onFind(field.stringValue, false)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline):
            onFind(field.stringValue, NSEvent.modifierFlags.contains(.shift))
        case #selector(NSResponder.cancelOperation):
            close()
        default:
            return false
        }
        return true
    }
}

/// A one-line notice above the document. A lasting notice stays until its cause is gone.
final class Banner: NSStackView {
    var lasting: String? {
        didSet { refresh() }
    }

    private let label = NSTextField(labelWithString: "")
    private var brief: Task<Void, Never>?

    init() {
        super.init(frame: .zero)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        setViews([label], in: .center)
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
        isHidden = false
        brief = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.brief = nil
            self?.refresh()
        }
    }

    private func refresh() {
        guard brief == nil else { return }
        label.stringValue = lasting ?? ""
        isHidden = lasting == nil
    }
}

/// Fills the window and accepts dropped files.
final class DropView: NSView {
    var onDrop: ([URL]) -> Void = { _ in }

    init() {
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
    }

    required init(coder: NSCoder) { fatalError("Not used") }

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
