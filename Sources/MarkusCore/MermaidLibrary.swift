import WebKit

/// Sends the source of Mermaid to a page that asks for it. A page asks when a diagram first comes
/// near the screen, so a document without one never costs the time or the memory.
@MainActor
public final class MermaidLibrary: NSObject, WKScriptMessageHandlerWithReply {
    private let folder: URL
    /// How many times a page asked.
    public private(set) var requests = 0

    /// `folder` holds mermaid.js and mermaid-worker.js.
    public init(folder: URL) { self.folder = folder }

    public func userContentController(
        _ controller: WKUserContentController, didReceive message: WKScriptMessage
    ) async -> (Any?, String?) {
        requests += 1
        do {
            let parts = try ["mermaid.js", "mermaid-worker.js"].map {
                try String(contentsOf: folder.appending(path: $0), encoding: .utf8)
            }
            return (parts.joined(separator: "\n"), nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }
}
