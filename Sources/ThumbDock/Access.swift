import AppKit
import ApplicationServices
import Combine

/// Check only the capability needed for sending. Read window geometry only
/// when a scrolling gesture explicitly needs a target. Neither check prompts.
struct AccessState: Equatable {
    let post: Bool
    static func read() -> Self { .init(post: CGPreflightPostEventAccess()) }
    static func mayReadWindow(of app: NSRunningApplication) -> Bool {
        if #available(macOS 27.3, *), let id = app.bundleIdentifier {
            return AXIsProcessTrustedWithOptions(
                [kAXTrustedCheckOptionTargetBundleIdentifier as String: id] as CFDictionary)
        }
        return AXIsProcessTrusted()
    }
}

@MainActor final class AccessModel: ObservableObject {
    @Published private(set) var state: AccessState
    private let read: () -> AccessState
    private var timer: Timer?
    var onChange: () -> Void = {}
    init(probe: (() -> AccessState)? = nil) {
        read = probe ?? AccessState.read
        state = read()
    }
    func start() {
        stop()
        let watcher = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.refresh() }
        }
        timer = watcher
        RunLoop.main.add(watcher, forMode: .common)
    }
    func stop() { timer?.invalidate(); timer = nil }
    @discardableResult func refresh() -> Bool {
        let result = read()
        if state != result {
            state = result
            onChange()
        }
        return result.post
    }
    func openSettings() {
        guard !refresh(),
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        else { return }
        NSWorkspace.shared.open(url)
    }
}
