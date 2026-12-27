import AppKit

/// Launch the exact .app through Launch Services. The replacement waits for
/// the previous instance to exit before adding a menu extra or accepting input.
@MainActor enum PermissionRelaunch {
    private static let marker = "--after-permission-restart"
    static let keepHidden = "--keep-dock-hidden"

    static var predecessor: pid_t? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: marker), i + 1 < args.count,
              let pid = pid_t(args[i+1]), pid > 0, pid != getpid() else { return nil }
        return pid
    }

    private static func sameApp(_ app: NSRunningApplication) -> Bool {
        app.bundleIdentifier == Bundle.main.bundleIdentifier &&
        app.bundleURL?.resolvingSymlinksInPath().path == Bundle.main.bundleURL.resolvingSymlinksInPath().path
    }

    static func waitForExit(of pid: pid_t) async -> Bool {
        // For an accessory process the original NSRunningApplication can
        // outlive its Launch Services entry without updating isTerminated.
        for _ in 0..<200 {
            guard let previous = NSRunningApplication(processIdentifier: pid),
                  !previous.isTerminated, sameApp(previous) else { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return false
    }

    static func startReplacement(hidden: Bool) async -> Bool {
        let url = Bundle.main.bundleURL.resolvingSymlinksInPath()
        guard url.pathExtension == "app", let executable = Bundle.main.executableURL,
              FileManager.default.isExecutableFile(atPath: executable.path) else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = false
        configuration.arguments = [marker, String(getpid())] + (hidden ? [keepHidden] : [])
        guard let next = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration),
              next.processIdentifier != getpid(), sameApp(next) else { return false }
        for _ in 0..<100 {
            guard let live = NSRunningApplication(processIdentifier: next.processIdentifier),
                  !live.isTerminated, sameApp(live) else { return false }
            if live.isFinishedLaunching { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        // If the old process stays alive, the new process exits on its own.
        return false
    }
}
