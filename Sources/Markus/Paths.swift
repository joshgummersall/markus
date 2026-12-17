import Foundation

enum Paths {
    private static let environment = ProcessInfo.processInfo.environment

    static let config = folder("MARKUS_CONFIG_DIR", default: URL.homeDirectory.appending(path: ".config/markus"))
    static let state = folder("MARKUS_STATE_DIR", default: URL.applicationSupportDirectory.appending(path: "Markus"))
    static let isStateOverridden = environment["MARKUS_STATE_DIR"] != nil
    static let resources = Bundle.main.resourceURL!

    static let settings = config.appending(path: "config.toml")
    static let userThemes = config.appending(path: "themes")
    static let builtInThemes = resources.appending(path: "themes")
    static let session = state.appending(path: "session.json")

    /// The variables let benchmarks and manual tests run without touching real settings.
    private static func folder(_ variable: String, default fallback: URL) -> URL {
        environment[variable].map { URL(filePath: $0) } ?? fallback
    }
}
