import AppKit

if CommandLine.arguments.contains("--make-default") {
    // Used by scripts/install.sh.
    Task {
        do {
            for type in AppDelegate.markdownTypes
            where NSWorkspace.shared.urlForApplication(toOpen: type)?.path != Bundle.main.bundleURL.path {
                try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type)
            }
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("Could not set the default app: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
    RunLoop.main.run()
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
