import WebKit

/// The separate JavaScript world where the app's own scripts run.
public enum PageWorld {
    @MainActor public static let shared = WKContentWorld.world(name: "markus")
}
