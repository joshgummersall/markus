import AppKit

/// Times the operations in AGENTS.md. Run it with scripts/benchmark.sh, which sets
/// MARKUS_BENCHMARK to a folder that holds small.md, second.md and large.md.
enum Benchmark {
    static func startIfRequested(app: AppDelegate) {
        guard let path = ProcessInfo.processInfo.environment["MARKUS_BENCHMARK"] else { return }
        let folder = URL(filePath: path)
        Task {
            let small = await opened("small.md", in: folder, app: app)
            report("launch", sinceProcessStart())
            try? await Task.sleep(for: .seconds(1.5))

            var start = Date.now
            _ = await opened("second.md", in: folder, app: app)
            report("open_tab", Date.now.timeIntervalSince(start))
            try? await Task.sleep(for: .seconds(1.5))

            app.open(folder.appending(path: "small.md"))
            try? await Task.sleep(for: .seconds(0.5))
            start = .now
            await withCheckedContinuation { done in
                small.onPaint = { small.onPaint = nil; done.resume() }
                let file = try! FileHandle(forWritingTo: folder.appending(path: "small.md"))
                try! file.seekToEnd()
                try! file.write(contentsOf: Data("\nA new paragraph.\n".utf8))
                try! file.close()
            }
            report("reload", Date.now.timeIntervalSince(start))
            try? await Task.sleep(for: .seconds(1))

            start = .now
            _ = await opened("large.md", in: folder, app: app)
            report("open_1mb", Date.now.timeIntervalSince(start))
            exit(0)
        }
    }

    private static func opened(_ name: String, in folder: URL, app: AppDelegate) async -> Tab {
        await withCheckedContinuation { done in
            let tab = app.open(folder.appending(path: name))
            tab.onPaint = { tab.onPaint = nil; done.resume(returning: tab) }
        }
    }

    private static func report(_ name: String, _ seconds: TimeInterval) {
        print("\(name) \(Int((seconds * 1000).rounded()))")
        fflush(stdout)
    }

    private static func sinceProcessStart() -> TimeInterval {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&query, 4, &info, &size, nil, 0)
        let start = info.kp_proc.p_starttime
        return Date.now.timeIntervalSince1970 - Double(start.tv_sec) - Double(start.tv_usec) / 1_000_000
    }
}
