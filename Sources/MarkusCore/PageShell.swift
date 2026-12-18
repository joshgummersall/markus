import Foundation

/// The empty page that documents appear in.
public enum PageShell {
    private static let remote = " https: http:"

    /// Without remote images, the page itself refuses every web address. This also stops a theme or
    /// a document that gets past the other checks.
    public static func html(_ template: String, css: String, remoteImages: Bool) -> String {
        precondition(template.contains(remote), "page.html has no image policy")
        let page = remoteImages ? template : template.replacing(remote, with: "")
        // Keeps a theme from closing the <style> element early.
        return page.replacing("/*THEME*/", with: css.replacing("</", with: "<\\/"))
    }

    /// The app's page script. It starts the worker that highlights code from `worker`, the source of
    /// highlight.js followed by highlight-worker.js.
    public static func script(page: String, worker: String) -> String {
        let source = String(decoding: try! JSONEncoder().encode(worker), as: UTF8.self)
        return "const HIGHLIGHT_WORKER = \(source);\n\(page)"
    }
}
