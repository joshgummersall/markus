import AppKit
import WebKit

/// Prints the document in a page. The print dialog can also save it as a PDF.
public enum PagePrint {
    /// `@media print` in base.css sets how the document looks on paper.
    @MainActor
    public static func operation(for webView: WKWebView) async -> NSPrintOperation {
        // The page colors code and draws diagrams only near the screen, so the rest needs that now.
        _ = try? await webView.callAsyncJavaScript("await markus.finishBlocks()", contentWorld: PageWorld.shared)
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.leftMargin = 36
        info.rightMargin = 36
        info.topMargin = 54
        info.bottomMargin = 54
        let operation = webView.printOperation(with: info)
        // WebKit starts with an empty view, which prints nothing.
        operation.view?.frame = webView.bounds
        return operation
    }

    /// Shows the operation's dialog on a window, and returns when the user cancels or printing ends.
    @MainActor
    public static func run(_ operation: NSPrintOperation, on window: NSWindow) async {
        let end = End()
        await withCheckedContinuation {
            end.continuation = $0
            operation.runModal(
                for: window, delegate: end, didRun: #selector(End.didRun(_:success:context:)), contextInfo: nil)
        }
    }

    /// AppKit calls this on the thread that printed, which is not the main one.
    private final class End: NSObject {
        nonisolated(unsafe) var continuation: CheckedContinuation<Void, Never>?

        @objc func didRun(_ operation: NSPrintOperation, success: Bool, context: UnsafeMutableRawPointer?) {
            continuation?.resume()
            continuation = nil
        }
    }
}
