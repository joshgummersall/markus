import AppKit
import MarkusCore

/// Finds something in a list by name. It closes when the user chooses or goes elsewhere.
final class FinderPanel: FloatingPanel, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    /// Gets the index of each choice that the user moves to.
    var onPreview: (Int) -> Void = { _ in }
    /// Runs if the panel closes without a choice.
    var onCancel: () -> Void = {}

    private let choices: [Finder.Choice]
    private let onChoose: (Int, Bool) -> Void
    private let onBrowse: (() -> Void)?
    private var matches: [Int]
    private var isDone = false
    private let field = NSSearchField()
    private let table = NSTableView()

    private static let visibleRows = 8

    /// `onChoose` gets the index of the choice, and true if Shift or Command was down, to open it in a new tab. With `onBrowse`, the panel has a Browse button.
    init(
        title: String, choices: [Finder.Choice], selected: Int = 0, onBrowse: (() -> Void)? = nil,
        onChoose: @escaping (Int, Bool) -> Void
    ) {
        self.choices = choices
        self.onChoose = onChoose
        self.onBrowse = onBrowse
        matches = Array(choices.indices)
        super.init(title: title)

        field.placeholderString = title
        field.font = .systemFont(ofSize: 16)
        field.controlSize = .large
        field.delegate = self
        table.addTableColumn(NSTableColumn(identifier: .init("file")))
        table.headerView = nil
        table.style = .inset
        table.backgroundColor = .clear
        table.rowHeight = choices.allSatisfy(\.detail.isEmpty) ? 30 : 40
        table.intercellSpacing.height = 0
        table.refusesFirstResponder = true
        table.allowsEmptySelection = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.automaticallyAdjustsContentInsets = false

        let content = NSView()
        for view in [field, scroll] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        let rows = min(choices.count, Self.visibleRows)
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalToConstant: 560),
            field.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            field.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            field.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            scroll.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            // The inset style adds space above and below the rows.
            scroll.heightAnchor.constraint(equalToConstant: Double(rows) * table.rowHeight + 20),
        ])
        if onBrowse != nil {
            let browse = NSButton(title: "Browse…  ⇧⌘O", target: self, action: #selector(browse))
            browse.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(browse)
            NSLayoutConstraint.activate([
                browse.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 4),
                browse.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
                browse.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
            ])
        } else {
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -6).isActive = true
        }
        contentView = content
        setContentSize(content.fittingSize)
        select(selected)
    }

    override func show(over window: NSWindow) {
        super.show(over: window)
        makeFirstResponder(field)
    }

    override func close() {
        if !isDone {
            isDone = true
            onCancel()
        }
        super.close()
    }

    private func select(_ row: Int) {
        guard matches.indices.contains(row) else { return }
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    /// Moves the selection. At the ends it wraps around or stops.
    private func step(_ count: Int, wraps: Bool = true) {
        guard !matches.isEmpty else { return }
        let row = table.selectedRow + count
        guard wraps || matches.indices.contains(row) else { return }
        select((row + matches.count) % matches.count)
        preview()
    }

    private func preview() {
        if matches.indices.contains(table.selectedRow) { onPreview(matches[table.selectedRow]) }
    }

    @objc private func browse() {
        close()
        onBrowse?()
    }

    @objc private func clicked() { choose(table.clickedRow) }

    private func choose(_ row: Int) {
        guard matches.indices.contains(row) else { return }
        let inNewTab = !(NSApp.currentEvent?.modifierFlags ?? []).isDisjoint(with: [.shift, .command])
        isDone = true
        close()
        onChoose(matches[row], inNewTab)
    }

    // MARK: Search field

    /// Control-J and Control-K move the selection and stop at the ends, as j and k do in the page lists. The field would use Control-K to delete text.
    override func sendEvent(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift, .function])
        // While an input method composes text, these keys belong to it.
        let isComposing = (field.currentEditor() as? NSTextView)?.hasMarkedText() ?? false
        if event.type == .keyDown, modifiers == .control, !isComposing {
            switch event.charactersIgnoringModifiers {
            case "j": return step(1, wraps: false)
            case "k": return step(-1, wraps: false)
            default: break
            }
        }
        super.sendEvent(event)
    }

    func controlTextDidChange(_ notification: Notification) {
        matches = Finder.search(field.stringValue, in: choices)
        table.reloadData()
        select(0)
        preview()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        // Control-N and Control-P also send the two move commands.
        switch selector {
        case #selector(NSResponder.moveDown), #selector(NSResponder.insertTab): step(1)
        case #selector(NSResponder.moveUp), #selector(NSResponder.insertBacktab): step(-1)
        case #selector(NSResponder.insertNewline): choose(table.selectedRow)
        case #selector(NSResponder.cancelOperation): close()
        default: return false
        }
        return true
    }

    // MARK: List

    func numberOfRows(in tableView: NSTableView) -> Int { matches.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let choice = choices[matches[row]]
        let name = NSTextField(labelWithString: choice.name)
        name.font = .systemFont(ofSize: 13, weight: .medium)
        name.lineBreakMode = .byTruncatingTail
        let detail = NSTextField(labelWithString: choice.detail)
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingMiddle
        let stack = NSStackView(views: choice.detail.isEmpty ? [name] : [name, detail])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 1
        stack.translatesAutoresizingMaskIntoConstraints = false
        for label in [name, detail] { label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
        let cell = NSTableCellView()
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
