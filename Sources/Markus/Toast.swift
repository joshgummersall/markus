import AppKit

/// A short message that floats over the document and fades away.
final class Toast: NSVisualEffectView {
    private let label = NSTextField(labelWithString: "")
    private var hiding: Task<Void, Never>?

    init() {
        super.init(frame: .zero)
        material = .popover
        state = .active
        blendingMode = .withinWindow
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.borderWidth = 1
        isHidden = true
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        ])
    }

    required init(coder: NSCoder) { fatalError("Not used") }

    override func updateLayer() {
        super.updateLayer()
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    /// Clicks go to the document below.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ message: String) {
        hiding?.cancel()
        // Parts of a message can come from a document. Very long text is slow to lay out.
        let message = String(message.unicodeScalars.prefix(300))
        label.stringValue = message
        isHidden = false
        fade(to: 1, duration: 0.12)
        NSAccessibility.post(
            element: NSApp.mainWindow ?? self, notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        hiding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            self?.fade(to: 0, duration: 0.25)
            try? await Task.sleep(for: .seconds(0.3))
            if !Task.isCancelled { self?.isHidden = true }
        }
    }

    private func fade(to alpha: Double, duration: Double) {
        NSAnimationContext.runAnimationGroup { animation in
            animation.duration = duration
            animator().alphaValue = alpha
        }
    }
}
