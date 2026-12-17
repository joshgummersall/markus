import AppKit
import Security

/// macOS asks before an app reads Documents, Desktop or Downloads, and ties the answer to the
/// app's exact build unless an Apple developer certificate signs it. After an upgrade the old
/// answer no longer matches, and macOS refuses access without asking.
enum FolderAccess {
    /// Clears answers given to an earlier build, so that macOS asks again. Call before reading files.
    static func forgetEarlierBuild() {
        // Test runs must not touch the real permissions.
        guard !Paths.isStateOverridden, let build = currentBuild() else { return }
        let record = Paths.state.appending(path: "build")
        guard (try? String(contentsOf: record, encoding: .utf8)) != build else { return }
        for folder in ["Documents", "Desktop", "Downloads"] {
            let reset = Process()
            reset.executableURL = URL(filePath: "/usr/bin/tccutil")
            reset.arguments = ["reset", "SystemPolicy\(folder)Folder", Bundle.main.bundleIdentifier!]
            reset.standardOutput = FileHandle.nullDevice
            reset.standardError = FileHandle.nullDevice
            do {
                try reset.run()
                reset.waitUntilExit()
            } catch {
                NSLog("Could not reset access to \(folder): \(error)")
                return
            }
        }
        do {
            try FileManager.default.createDirectory(at: Paths.state, withIntermediateDirectories: true)
            try build.write(to: record, atomically: true, encoding: .utf8)
        } catch {
            NSLog("Could not record the build: \(error)")
        }
    }

    /// True if macOS privacy settings, and not the file's own permissions, blocked a read.
    static func isBlocked(_ error: any Error) -> Bool {
        let cause = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError
        return cause?.domain == NSPOSIXErrorDomain && cause?.code == Int(EPERM)
    }

    static func openSettings() {
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
    }

    /// The hash that macOS uses to identify this build.
    private static func currentBuild() -> String? {
        var code: SecCode?
        var file: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopySigningInformation(file, [], &info) == errSecSuccess,
              let hash = (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data
        else { return nil }
        return hash.map { String(format: "%02x", $0) }.joined()
    }
}
