import AppKit
import MarkusCore

/// The config file plus any menu choices made since it last changed.
final class Settings {
    private(set) var config = Config()
    /// The theme, then the fonts from the settings, which replace the theme's.
    var themeCSS: String {
        var rules = ""
        if let font = config.font { rules += "--font-body: \(font); --font-heading: \(font); " }
        if let mono = config.monoFont { rules += "--font-mono: \(mono); " }
        return rules.isEmpty ? themeSource : themeSource + "\n:root { \(rules)}\n"
    }

    private var themeSource = ""
    private(set) var problem: String?
    var onChange: () -> Void = {}

    private var file = Config()
    private var fileProblem: String?
    private var configWatcher: FileWatcher?
    private var themeWatcher: FileWatcher?

    init() {
        readFile()
        config = file
        loadTheme()
        configWatcher = FileWatcher(Paths.settings) { [weak self] in self?.fileChanged() }
    }

    /// Applies a menu choice. It lasts until the config file changes or the app quits.
    func override(_ change: (inout Config) -> Void) {
        change(&config)
        loadTheme()
        onChange()
    }

    func resetZoom() {
        override { $0.zoom = file.zoom }
    }

    var themeNames: [String] {
        let names = Theme.names(in: Paths.builtInThemes) + Theme.names(in: Paths.userThemes)
        return Set(names).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func fileChanged() {
        let (oldFile, oldProblem) = (file, fileProblem)
        readFile()
        guard file != oldFile || fileProblem != oldProblem else { return }
        if file != oldFile { config = file }
        loadTheme()
        onChange()
    }

    /// Keeps the last working settings when the file has an error.
    private func readFile() {
        fileProblem = nil
        guard FileManager.default.fileExists(atPath: Paths.settings.path) else {
            file = Config()
            return
        }
        do {
            file = try Config(toml: String(contentsOf: Paths.settings, encoding: .utf8))
            // The built-in theme was once called "writer", and settings files made then still name it.
            if file.theme == "writer", !Theme.names(in: Paths.userThemes).contains("writer") { file.theme = "markus" }
        } catch {
            fileProblem = "config.toml: \(error)"
        }
    }

    private func loadTheme() {
        problem = fileProblem
        let user = Paths.userThemes.appending(path: config.theme + ".css")
        let builtIn = Paths.builtInThemes.appending(path: config.theme + ".css")
        themeWatcher = FileWatcher(user) { [weak self] in
            self?.loadTheme()
            self?.onChange()
        }
        var userCSS = try? String(contentsOf: user, encoding: .utf8)
        if userCSS.map(Theme.loadsResources) == true {
            userCSS = nil
            problem = problem ?? "Theme “\(config.theme)” was not loaded, because it refers to files or addresses with url()"
        }
        if let css = userCSS ?? (try? String(contentsOf: builtIn, encoding: .utf8)) {
            themeSource = css
        } else {
            problem = problem ?? "Theme “\(config.theme)” was not found in \(Paths.userThemes.path)"
            if themeSource.isEmpty {
                let fallback = Paths.builtInThemes.appending(path: "markus.css")
                themeSource = (try? String(contentsOf: fallback, encoding: .utf8)) ?? ""
            }
        }
    }
}
