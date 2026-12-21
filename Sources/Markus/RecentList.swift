import AppKit
import MarkusCore

/// A list in the window that the keys can move through. Unlike Tab, these moves stop at the ends.
protocol KeyList {
    func move(by count: Int)
    func moveToEdge(bottom: Bool)
}

/// Recent files in a bordered group, like a Bootstrap list group, in the colors of a code block.
/// One row is active.
final class RecentList: NSStackView, KeyList {
    /// The second value is true to open the file in a new tab, which leaves this tab empty.
    var onOpen: (URL, Bool) -> Void = { _, _ in }
    var colors: ThemeColors {
        didSet { applyStyle() }
    }
    /// The zoom setting, which sizes the text and the space around it.
    var zoom = 1.0 {
        didSet { applyStyle() }
    }

    private var width = NSLayoutConstraint()
    private let files: [URL]
    private let rows: [Row]
    private var active = 0 {
        didSet { for (index, row) in rows.enumerated() { row.isActive = index == active } }
    }

    var isEmpty: Bool { files.isEmpty }

    init(files: [URL], colors: ThemeColors) {
        self.files = files
        self.colors = colors
        rows = files.map { Row(Finder.Choice(file: $0)) }
        super.init(frame: .zero)
        width = widthAnchor.constraint(equalToConstant: 520)
        orientation = .vertical
        spacing = 1 // The group's background shows through as the lines between rows.
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        for (index, row) in rows.enumerated() {
            row.onClick = { [weak self] inNewTab in
                guard let self else { return }
                active = index
                onOpen(files[index], inNewTab)
            }
            addView(row, in: .top)
            row.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        }
        rows.first?.isActive = true
        width.priority = .defaultHigh
        width.isActive = true
        applyStyle()
    }

    required init(coder: NSCoder) { fatalError("Not used") }

    func move(by count: Int) { active = min(max(active + count, 0), rows.count - 1) }

    func moveToEdge(bottom: Bool) { active = bottom ? rows.count - 1 : 0 }

    /// Handles a key. `Tab` reads j, k, gg and G, which take a count. Returns false if the list does not use it.
    func press(_ key: String) -> Bool {
        switch key {
        // Tab cycles, as it does in any Mac window. The other keys stop at the ends.
        case "tab": active = (active + 1) % rows.count
        case "shift+tab": active = (active + rows.count - 1) % rows.count
        case "down": move(by: 1)
        case "up": move(by: -1)
        case "return", "shift+return": onOpen(files[active], key == "shift+return")
        default: return false
        }
        return true
    }

    private func applyStyle() {
        layer?.cornerRadius = 8 * zoom
        layer?.borderColor = colors.border.cgColor
        layer?.backgroundColor = colors.border.cgColor
        width.constant = 520 * zoom
        for row in rows { row.style(colors: colors, zoom: zoom) }
    }

    private final class Row: NSView {
        var onClick: (Bool) -> Void = { _ in }
        private var colors: ThemeColors?
        private let column: NSStackView
        var isActive = false {
            didSet { refresh() }
        }

        private let name: NSTextField
        private let detail: NSTextField
        private let bar = NSView()

        init(_ choice: Finder.Choice) {
            name = NSTextField(labelWithString: choice.name)
            detail = NSTextField(labelWithString: choice.detail)
            column = NSStackView(views: [name, detail])
            super.init(frame: .zero)
            for label in [name, detail] {
                label.lineBreakMode = .byTruncatingMiddle
                label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            }
            column.orientation = .vertical
            column.alignment = .leading
            column.spacing = 2
            bar.wantsLayer = true
            for view in [column, bar] {
                view.translatesAutoresizingMaskIntoConstraints = false
                addSubview(view)
            }
            NSLayoutConstraint.activate([
                column.topAnchor.constraint(equalTo: topAnchor),
                column.bottomAnchor.constraint(equalTo: bottomAnchor),
                column.leadingAnchor.constraint(equalTo: leadingAnchor),
                column.trailingAnchor.constraint(equalTo: trailingAnchor),
                bar.topAnchor.constraint(equalTo: topAnchor),
                bar.bottomAnchor.constraint(equalTo: bottomAnchor),
                bar.leadingAnchor.constraint(equalTo: leadingAnchor),
                bar.widthAnchor.constraint(equalToConstant: 3),
            ])
            wantsLayer = true
        }

        required init(coder: NSCoder) { fatalError("Not used") }

        func style(colors: ThemeColors, zoom: Double) {
            self.colors = colors
            name.font = colors.font(size: 13 * zoom, weight: 6)
            detail.font = colors.font(size: 11 * zoom)
            column.spacing = 2 * zoom
            column.edgeInsets = NSEdgeInsets(top: 8 * zoom, left: 14 * zoom, bottom: 8 * zoom, right: 14 * zoom)
            refresh()
        }

        /// The active row is marked by the accent bar and the border color, as a quote is by its bar.
        private func refresh() {
            guard let colors else { return }
            layer?.backgroundColor = (isActive ? colors.border : colors.codeBackground).cgColor
            name.textColor = colors.foreground
            detail.textColor = colors.muted
            bar.layer?.backgroundColor = colors.accent.cgColor
            bar.isHidden = !isActive
        }

        override func mouseDown(with event: NSEvent) { onClick(!event.modifierFlags.isDisjoint(with: [.shift, .command])) }
    }
}
