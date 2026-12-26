import AppKit

/// Only follows pop-up windows produced by a ThumbDock right click. Retain
/// window IDs and bounds, never titles, screen images or global input events.
@MainActor final class ContextMenuSession {
    struct Snapshot {
        let owner: pid_t
        let target: CGWindowID?
        let menus: [CGRect]
    }

    private var origin: CGPoint = .zero
    private var owner: pid_t = 0
    private var target: CGWindowID?
    private var openedAt: TimeInterval = 0
    private var lastSeen: TimeInterval?
    private var lastTouch: TimeInterval?
    private var expires: TimeInterval = 0
    private var timer: Timer?
    private(set) var active = false
    private var recovering = false
    private var lastRecovery: TimeInterval = -.infinity
    var didRestore: () -> Void = {}
    var reopen: (CGPoint) -> Bool = { _ in false }
    var snapshot: (CGPoint) -> Snapshot? = ContextMenuSession.current
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    private let scheduled: Bool

    init(scheduled: Bool = true) { self.scheduled = scheduled }

    static func current(at point: CGPoint) -> Snapshot? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        return windows(of: pid, at: point)
    }

    static func windows(of pid: pid_t, at point: CGPoint) -> Snapshot? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                        kCGNullWindowID) as? [[String:Any]] else { return nil }
        var source: CGWindowID?
        var menuFrames = [CGRect]()
        var foundSource = false
        for window in windows {
            guard let level = window[kCGWindowLayer as String] as? Int,
                  let owner = window[kCGWindowOwnerPID as String] as? Int32,
                  let bounds = window[kCGWindowBounds as String] as? [String:Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { continue }
            if level == NSWindow.Level.popUpMenu.rawValue && owner == pid {
                menuFrames.append(frame)
            } else if !foundSource, level == NSWindow.Level.normal.rawValue, frame.contains(point) {
                foundSource = true
                if owner == pid { source = window[kCGWindowNumber as String] as? CGWindowID }
            }
        }
        return Snapshot(owner: pid, target: source, menus: menuFrames)
    }

    func arm(at point: CGPoint, before: Snapshot?) {
        reset()
        guard let before, before.menus.isEmpty else { return }
        owner = before.owner
        target = before.target
        origin = point
        openedAt = now()
        expires = openedAt + 15
        active = true
        if scheduled {
            let watcher = Timer(timeInterval: 0.075, repeats: true) { [weak self] timer in
                MainActor.assumeIsolated {
                    guard let self else { timer.invalidate(); return }
                    self.poll()
                }
            }
            timer = watcher
            RunLoop.main.add(watcher, forMode: .common)
        }
    }

    func reset() {
        active = false
        timer?.invalidate()
        timer = nil
        lastSeen = nil
        lastTouch = nil
        lastRecovery = -.infinity
        recovering = false
    }

    /// A new direct touch can be treated as an outside click by macOS, even
    /// though the floating panel never becomes key. Keep the virtual location.
    func resume() -> Bool {
        guard active else { return false }
        lastTouch = now()
        poll()
        if active { expires = now()+15 }
        return active
    }

    @discardableResult func poll() -> [CGRect] {
        guard active else { return [] }
        let time = now()
        guard time < expires, let view = snapshot(origin), view.owner == owner else {
            reset()
            return []
        }
        // Context menus can grow left or up near the desktop edges.
        if view.menus.contains(where: { $0.insetBy(dx: -26, dy: -26).contains(origin) }) {
            lastSeen = time
            if recovering {
                recovering = false
                lastTouch = nil
                didRestore()
            }
            return view.menus
        }
        guard view.menus.isEmpty else { reset(); return [] }
        guard let lastSeen else {
            if time - openedAt > 0.42 { reset() }
            return []
        }
        guard time - lastSeen <= 0.20 else { reset(); return [] }
        // Restore at most once per new pad contact and only when the previously
        // observed menu vanished on that contact, over the same target window.
        guard let touch = lastTouch, time-touch <= 0.18, time-lastRecovery >= 0.35,
              target != nil, view.target == target else { return [] }
        self.lastTouch = nil
        self.lastSeen = nil
        lastRecovery = time
        openedAt = time
        recovering = true
        if !reopen(origin) { reset() }
        return []
    }

    func maySelect(at point: CGPoint) -> Bool {
        // The menu window can include a translucent margin around the
        // anchor. A stationary re-touch must not select or dismiss it.
        guard active, hypot(point.x-origin.x, point.y-origin.y) >= 5 else { return false }
        return poll().contains { $0.contains(point) }
    }
}
