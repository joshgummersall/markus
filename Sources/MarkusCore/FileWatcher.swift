import Foundation

/// Reports changes to one path, including files that do not exist yet, are deleted and come
/// back, or are saved by replacement.
///
/// It watches the file itself for writes in place, and the nearest existing folder for
/// everything else. Each event re-arms both, so a replaced file is followed automatically.
@MainActor
public final class FileWatcher {
    private let url: URL
    private let onChange: @MainActor () -> Void
    private var sources: [any DispatchSourceFileSystemObject] = []
    private var pending: Task<Void, Never>?

    public init(_ url: URL, onChange: @escaping @MainActor () -> Void) {
        self.url = url
        self.onChange = onChange
        arm()
    }

    isolated deinit {
        pending?.cancel()
        sources.forEach { $0.cancel() }
    }

    private func arm() {
        sources.forEach { $0.cancel() }
        let target = url.resolvingSymlinksInPath()
        let paths = Set([target.path, nearestFolder(of: url), nearestFolder(of: target)])
        sources = paths.compactMap(watch)
    }

    private func nearestFolder(of url: URL) -> String {
        var folder = url.deletingLastPathComponent()
        while folder.path != "/", !FileManager.default.fileExists(atPath: folder.path) {
            folder.deleteLastPathComponent()
        }
        return folder.path
    }

    private func watch(_ path: String) -> (any DispatchSourceFileSystemObject)? {
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .extend, .delete, .rename, .revoke], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.changed() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }

    /// Waits briefly, because one save causes several events and may truncate the file first.
    private func changed() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(25))
            guard !Task.isCancelled, let self else { return }
            arm()
            onChange()
        }
    }
}
