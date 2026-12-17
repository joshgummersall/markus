import WebKit

/// The separate JavaScript world where the app's own scripts run.
public enum PageWorld {
    /// By default, an element with a name such as "body" replaces `document.body`, even for the
    /// app's scripts. A document could use that to get past the sanitizer, so it is turned off here.
    @MainActor public static let shared: WKContentWorld = {
        let configuration = WKContentWorld.Configuration()
        configuration.legacyBuiltinOverridesEnabled = false
        return WKContentWorld(configuration: configuration)
    }()
}
