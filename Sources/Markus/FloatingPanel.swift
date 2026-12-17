import AppKit

/// A panel over the document that closes when the user clicks or goes elsewhere.
class FloatingPanel: NSPanel {
    init(title: String) {
        super.init(
            contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
        self.title = title
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        tabbingMode = .disallowed
        collectionBehavior = .fullScreenAuxiliary
    }

    override var canBecomeKey: Bool { true }

    func show(over window: NSWindow) {
        setFrameOrigin(NSPoint(
            x: window.frame.midX - frame.width / 2,
            y: max(window.frame.maxY - 120 - frame.height, window.frame.minY)))
        makeKeyAndOrderFront(nil)
    }

    override func resignKey() {
        super.resignKey()
        close()
    }
}
