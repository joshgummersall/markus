import AppKit
import MarkusCore

/// The colors of a theme that the empty tab uses. A color that the theme does not give is a system color.
struct ThemeColors {
    var background, foreground, muted, border, codeBackground, accent: NSColor

    init(css: String, dark: Bool) {
        let values = Theme.variables(in: css, dark: dark)
        func color(_ name: String, _ fallback: NSColor) -> NSColor {
            guard let rgb = values[name].flatMap(Theme.rgb(hex:)) else { return fallback }
            return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        }
        background = color("--bg", .windowBackgroundColor)
        foreground = color("--fg", .labelColor)
        muted = color("--muted", .secondaryLabelColor)
        border = color("--border", .separatorColor)
        codeBackground = color("--code-bg", .controlBackgroundColor)
        accent = color("--accent", .controlAccentColor)
    }
}

/// Recent files in a bordered group, like a Bootstrap list group, in the colors of a code block.
/// One row is active.
final class RecentList: NSStackView {
    /// The second value is true to open the file in a new tab, which leaves this tab empty.
    var onOpen: (URL, Bool) -> Void = { _, _ in }
    var colors: ThemeColors {
        didSet { applyColors() }
    }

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
        let width = widthAnchor.constraint(equalToConstant: 520)
        width.priority = .defaultHigh
        width.isActive = true
        applyColors()
    }

    required init(coder: NSCoder) { fatalError("Not used") }

    /// Handles a key. Returns false if the list does not use it.
    func press(_ key: String) -> Bool {
        switch key {
        // Tab cycles, as it does in any Mac window. The Vim and arrow keys stop at the ends.
        case "tab": active = (active + 1) % rows.count
        case "shift+tab": active = (active + rows.count - 1) % rows.count
        case "j", "down": active = min(active + 1, rows.count - 1)
        case "k", "up": active = max(active - 1, 0)
        case "return", "shift+return": onOpen(files[active], key == "shift+return")
        default: return false
        }
        return true
    }

    private func applyColors() {
        layer?.borderColor = colors.border.cgColor
        layer?.backgroundColor = colors.border.cgColor
        rows.forEach { $0.colors = colors }
    }

    private final class Row: NSView {
        var onClick: (Bool) -> Void = { _ in }
        var colors: ThemeColors? {
            didSet { refresh() }
        }
        var isActive = false {
            didSet { refresh() }
        }

        private let name: NSTextField
        private let detail: NSTextField
        private let bar = NSView()

        init(_ choice: Finder.Choice) {
            name = NSTextField(labelWithString: choice.name)
            detail = NSTextField(labelWithString: choice.detail)
            super.init(frame: .zero)
            name.font = .systemFont(ofSize: 13, weight: .medium)
            detail.font = .systemFont(ofSize: 11)
            for label in [name, detail] {
                label.lineBreakMode = .byTruncatingMiddle
                label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            }
            let column = NSStackView(views: [name, detail])
            column.orientation = .vertical
            column.alignment = .leading
            column.spacing = 2
            column.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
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

        /// The active row is marked by the accent bar and the border color, as a quote is by its bar.
        private func refresh() {
            guard let colors else { return }
            layer?.backgroundColor = (isActive ? colors.border : colors.codeBackground).cgColor
            name.textColor = colors.foreground
            detail.textColor = colors.muted
            bar.layer?.backgroundColor = colors.accent.cgColor
            bar.isHidden = !isActive
        }

        override func mouseDown(with event: NSEvent) { onClick(event.modifierFlags.contains(.shift)) }
    }
}
