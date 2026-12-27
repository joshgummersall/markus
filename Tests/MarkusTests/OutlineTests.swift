import AppKit
import Testing

@testable import Markus
@testable import MarkusCore

/// Stands in for the web view, which has the keys while someone reads.
private final class Page: NSView {
    override var acceptsFirstResponder: Bool { true }
}

/// These do not send mouse events: AppKit's loop for tracking the mouse ends the test process early, with success.
@MainActor
struct OutlineTests {
    let outline = OutlineController(colors: ThemeColors(css: "", dark: false))
    let window: NSWindow
    let table: NSTableView

    /// Shows 100 headings in a window with room for about 19, with the page at the first and the keys in the page.
    init() throws {
        _ = NSApplication.shared
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 500), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let page = Page(frame: NSRect(x: 240, y: 0, width: 260, height: 500))
        outline.view.frame = NSRect(x: 0, y: 0, width: 240, height: 500)
        window.contentView?.addSubview(outline.view)
        window.contentView?.addSubview(page)
        let tables = outline.view.subviews.compactMap { ($0 as? NSScrollView)?.documentView as? NSTableView }
        table = try #require(tables.first)
        window.makeFirstResponder(page)
        outline.headings = (0..<100).map { Heading(level: $0 % 5 == 0 ? 1 : 2, title: "Heading \($0)", anchor: "h\($0)") }
        outline.currentAnchor = "h0"
        window.layoutIfNeeded()
        table.scroll(NSPoint(x: 0, y: table.rect(ofRow: 40).minY))
        window.layoutIfNeeded()
    }

    /// On a click, the window gives the table the keys, and only then does the table look for the row under the pointer.
    @Test func aClickFindsTheRowThatWasUnderThePointer() {
        let pointer = table.convert(NSPoint(x: 100, y: table.rect(ofRow: 45).midY), to: nil)
        window.makeFirstResponder(table)
        #expect(outline.isFocused)
        #expect(table.row(at: table.convert(pointer, from: nil)) == 45)
    }

    @Test func theKeysStartAtTheCurrentHeading() {
        outline.focus()
        #expect(outline.isFocused)
        #expect(table.selectedRow == 0)
        #expect(table.rows(in: table.visibleRect).contains(0))
        // Asking for the keys again keeps the cursor.
        outline.move(by: 3)
        outline.focus()
        #expect(table.selectedRow == 3)
    }
}
