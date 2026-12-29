import MarkusCore
import UniformTypeIdentifiers
import WebKit

struct Heading {
    let level: Int
    let title: String
    let anchor: String
}

enum PageEvent {
    case link(URL, Destination)
    case anchor(String)
    case hover(String)
    case scroll(Double)
    /// The heading that the top of the window is under, or nil above the first one.
    case section(String?)
    case copy(String)
    case background(NSColor)
    case crashed
}

/// The web view that shows one document. It loads an empty page once, then replaces the content.
final class Page: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let webView: PageWebView
    var onEvent: (PageEvent) -> Void = { _ in } {
        // A spare page reports its color before it has a tab.
        didSet { if let color = webView.underPageBackgroundColor { onEvent(.background(color)) } }
    }

    private static let world = PageWorld.shared
    private static let shell = resource("page.html").replacing("/*BASE*/", with: resource("base.css"))
    private static let script = PageShell.script(
        page: resource("page.js"), worker: resource("highlight.js") + "\n" + resource("highlight-worker.js"))
    private static let mermaid = MermaidLibrary(folder: Paths.resources.appending(path: "web"))
    private var css: String
    private var remoteImages: Bool
    private var loading: WKNavigation?
    private var isLoaded = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    // Creating a web view is the slowest part of opening a tab, so one is always kept ready.
    private static var spare: Page?

    static func prepareSpare(css: String, remoteImages: Bool) {
        spare = spare ?? Page(css: css, remoteImages: remoteImages)
    }

    static func take(css: String, remoteImages: Bool) -> Page {
        let page = spare ?? Page(css: css, remoteImages: remoteImages)
        spare = nil
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            prepareSpare(css: css, remoteImages: remoteImages)
        }
        return page
    }

    private static func resource(_ name: String) -> String {
        let file = Paths.resources.appending(path: "web/\(name)")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            fatalError("Missing app resource: \(name)")
        }
        return text
    }

    private init(css: String, remoteImages: Bool) {
        self.css = css
        self.remoteImages = remoteImages
        let configuration = WKWebViewConfiguration()
        // Blocks every script in the document. The app's own scripts use a separate world.
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(LocalImages(), forURLScheme: "markus-file")
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.world))
        webView = PageWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 900), configuration: configuration)
        super.init()
        configuration.userContentController.add(WeakHandler(self), contentWorld: Self.world, name: "markus")
        configuration.userContentController.addScriptMessageHandler(
            Self.mermaid, contentWorld: Self.world, name: "mermaid")
        webView.navigationDelegate = self
        webView.underPageBackgroundColor = .clear
        load()
    }

    private func load() {
        isLoaded = false
        loading = webView.loadHTMLString(
            PageShell.html(Self.shell, css: css, remoteImages: remoteImages), baseURL: nil)
    }

    // MARK: Commands

    @discardableResult
    private func call(_ script: String, _ arguments: [String: Any] = [:]) async -> Any? {
        if !isLoaded {
            await withCheckedContinuation { waiting.append($0) }
        }
        do {
            return try await webView.callAsyncJavaScript(script, arguments: arguments, contentWorld: Self.world)
        } catch {
            NSLog("Page script failed: \(error)")
            return nil
        }
    }

    func render(_ html: String, base: URL, remoteImages: Bool, isNew: Bool) async -> [Heading] {
        if remoteImages != self.remoteImages {
            // A page cannot change its policy, so this needs a new one.
            self.remoteImages = remoteImages
            load()
        }
        let result = await call(
            "return markus.render(html, { base, remoteImages, isNew })",
            ["html": html, "base": base.absoluteString, "remoteImages": remoteImages, "isNew": isNew])
        return (result as? [[String: Any]] ?? []).compactMap { item in
            guard let level = item["level"] as? Int, let title = item["title"] as? String,
                  let anchor = item["anchor"] as? String
            else { return nil }
            return Heading(level: level, title: title, anchor: anchor)
        }
    }

    func setTheme(_ css: String) async {
        self.css = css
        await call("markus.setTheme(css)", ["css": css])
    }

    func setSmooth(_ smooth: Bool) async { await call("markus.setSmooth(smooth)", ["smooth": smooth]) }

    func scroll(to y: Double) async { await call("markus.scrollTo(y)", ["y": y]) }
    func painted() async { await call("await markus.painted()") }

    enum AnchorResult: String {
        case missing, stayed, moved
    }

    func scroll(toAnchor anchor: String) async -> AnchorResult {
        let result = await call("return markus.scrollToAnchor(anchor)", ["anchor": anchor]) as? String
        return result.flatMap(AnchorResult.init) ?? .missing
    }

    func scroll(lines: Int) async { await call("markus.scrollLines(count)", ["count": lines]) }
    func scroll(halfPages: Int) async { await call("markus.scrollHalfPages(count)", ["count": halfPages]) }
    func scroll(headings: Int) async { await call("markus.scrollToHeading(count)", ["count": headings]) }
    func scrollToEdge(bottom: Bool) async { await call("markus.scrollToEdge(bottom)", ["bottom": bottom]) }

    /// Finds text and moves by `step` matches. Returns the number of the current match and the total.
    func find(_ text: String, step: Int) async -> (number: Int, total: Int) {
        let result = await call("return markus.find(text, step)", ["text": text, "step": step]) as? [String: Int]
        return (result?["number"] ?? 0, result?["total"] ?? 0)
    }

    func clearLine() async { await call("markus.clearLine()") }
    func clearFind() async { await call("markus.clearFind()") }

    /// Returns false if no link is visible.
    func showHints(background: Bool) async -> Bool {
        await call("return markus.showHints(background)", ["background": background]) as? Bool ?? false
    }

    /// Returns false if no hints are on screen.
    func typeHint(_ key: String) async -> Bool {
        await call("return markus.typeHint(key)", ["key": key]) as? Bool ?? false
    }

    func hideHints() async { await call("markus.hideHints()") }

    // MARK: Events

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "link":
            guard let url = (body["href"] as? String).flatMap({ URL(string: $0) }) else { return }
            onEvent(.link(url, (body["destination"] as? String).flatMap(Destination.init) ?? .sameTab))
        case "anchor": onEvent(.anchor(body["anchor"] as? String ?? ""))
        case "hover": onEvent(.hover(body["href"] as? String ?? ""))
        case "scroll": onEvent(.scroll(body["y"] as? Double ?? 0))
        case "section": onEvent(.section(body["anchor"] as? String))
        case "copy": onEvent(.copy(body["text"] as? String ?? ""))
        case "background":
            if let color = Self.color(body["color"] as? String ?? "") {
                webView.underPageBackgroundColor = color
                onEvent(.background(color))
            }
        default: break
        }
    }

    /// Reads a CSS color in the form that WebKit reports: "rgb(26, 27, 38)".
    private static func color(_ css: String) -> NSColor? {
        guard let match = css.wholeMatch(of: /rgb\((\d+), (\d+), (\d+)\)/),
              let red = Double(match.1), let green = Double(match.2), let blue = Double(match.3)
        else { return nil }
        return NSColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
    }

    /// Only the empty page may load. Links arrive through `link` events instead.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        action.request.url?.absoluteString == "about:blank" ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard navigation === loading else { return }
        isLoaded = true
        waiting.forEach { $0.resume() }
        waiting = []
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        css = ""
        load()
        onEvent(.crashed)
    }
}

final class PageWebView: WKWebView {
    // The window accepts dropped files; the web view would try to navigate to them.
    override func registerForDraggedTypes(_ newTypes: [NSPasteboard.PasteboardType]) {}

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        let browserOnly = ["OpenLink", "Download", "OpenImage", "Reload", "GoBack", "GoForward"]
        menu.items.removeAll { item in
            let name = item.identifier?.rawValue ?? ""
            return browserOnly.contains { name.hasPrefix("WKMenuItemIdentifier" + $0) }
        }
    }
}

/// The content controller keeps its handler alive, so it must not own the page.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    private weak var page: Page?

    init(_ page: Page) { self.page = page }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        page?.userContentController(controller, didReceive: message)
    }
}

/// Serves image files, and nothing else, to the page.
private final class LocalImages: NSObject, WKURLSchemeHandler {
    private var active: Set<ObjectIdentifier> = []

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        active.insert(id)
        Task {
            let url = task.request.url!
            let image = await Self.read(url.path(percentEncoded: false))
            // WebKit raises an exception if a stopped task receives data.
            guard active.remove(id) != nil else { return }
            guard let image else { return task.didFailWithError(URLError(.fileDoesNotExist)) }
            task.didReceive(URLResponse(
                url: url, mimeType: image.type, expectedContentLength: image.data.count, textEncodingName: nil))
            task.didReceive(image.data)
            task.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
        active.remove(ObjectIdentifier(task))
    }

    @concurrent
    private nonisolated static func read(_ path: String) async -> (data: Data, type: String)? {
        let file = URL(filePath: path).resolvingSymlinksInPath()
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .contentTypeKey]),
              values.isRegularFile == true, let type = values.contentType, type.conforms(to: .image),
              let data = try? Data(contentsOf: file)
        else { return nil }
        return (data, type.preferredMIMEType ?? "application/octet-stream")
    }
}
