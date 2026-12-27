import AppKit

// Runs in its own uniquely named test bundle. No real grants, global input,
// Finder interaction, or commands to any running copy of ThumbDock.
@MainActor private final class Check: NSObject, NSApplicationDelegate {
    let access = AccessModel(probe: { AccessState(post: false) })
    lazy var guide = PermissionGuide(access: access, testOpen: { _ in true })
    var trusted = false

    func log(_ text: String) {
        let output = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("result.txt")
        let previous = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
        try! (previous + "\(getpid()) \(text)\n").write(to: output, atomically: true, encoding: .utf8)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard Bundle.main.bundleIdentifier == "local.thumbdock.relaunchcheck" else { exit(1) }
        DispatchQueue.main.asyncAfter(deadline: .now()+18) { self.log("FAIL timeout"); exit(2) }
        if let old = PermissionRelaunch.predecessor {
            Task { @MainActor in
                let stopped = await PermissionRelaunch.waitForExit(of: old)
                let hidden = CommandLine.arguments.contains(PermissionRelaunch.keepHidden)
                guard stopped, hidden else {
                    self.log("FAIL handoff stopped \(stopped) hidden \(hidden) live \(String(describing: NSRunningApplication(processIdentifier: old)?.isTerminated))"); exit(3)
                }
                self.guide.showRestartResult()
                for _ in 0..<8 { self.guide.poll() }
                let peers = NSRunningApplication.runningApplications(withBundleIdentifier: "local.thumbdock.relaunchcheck")
                guard self.guide.message == .stillDenied && self.guide.remaining == nil &&
                      peers.filter({ !$0.isTerminated }).count == 1 else { self.log("FAIL duplicate"); exit(4) }
                self.log("PASS replacement started at the same URL, predecessor \(old) exited, no restart loop")
                NSApp.terminate(nil)
            }
            return
        }
        log("initial instance")
        guide.trusted = { self.trusted }
        guide.onRestart = {
            self.log("countdown complete")
            Task { @MainActor in
                guard await PermissionRelaunch.startReplacement(hidden: true) else {
                    self.log("FAIL replacement launch"); exit(5)
                }
                self.log("handoff to replacement")
                NSApp.terminate(nil)
            }
        }
        access.onPoll = { self.guide.poll() }
        guide.present()
        access.start()
        trusted = true
    }
    func applicationWillTerminate(_ notification: Notification) { log("normal termination") }
}

@main private struct RelaunchCheck {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let check = Check()
        app.delegate = check
        withExtendedLifetime(check) { app.run() }
    }
}
