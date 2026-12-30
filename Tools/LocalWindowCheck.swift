import AppKit
import ThumbCore

// This executable always injects a non-posting transport into the real App.
// Its own NSWindow is the only recipient. It never moves the system pointer,
// changes permissions or forwards input to the user's apps.
private final class TestPage: NSTextView {
    var moves = 0, clicks = [Int](), releases = 0, zoom = 0
    var rightDown = 0, rightUp = 0
    override func rightMouseDown(with event: NSEvent) { rightDown += 1 }
    override func rightMouseUp(with event: NSEvent) { rightUp += 1 }
    var anchor: CGPoint?
    var dragDistance: CGFloat = 0
    override func mouseMoved(with event: NSEvent) { moves += 1 }
    override func mouseDown(with event: NSEvent) {
        dragDistance = 0
        clicks.append(event.clickCount)
        anchor = event.locationInWindow
    }
    override func mouseDragged(with event: NSEvent) {
        guard let anchor else { return }
        dragDistance = hypot(event.locationInWindow.x-anchor.x, event.locationInWindow.y-anchor.y)
    }
    override func mouseUp(with event: NSEvent) {
        if anchor != nil { releases += 1 }
        anchor = nil
    }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard e.keyCode == 24 && e.modifierFlags.contains(.command) else {
            return super.performKeyEquivalent(with: e)
        }
        zoom += 1
        return true
    }
}

@MainActor private final class LocalWindow: NSObject, NSApplicationDelegate {
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 620, height: 410),
                          styleMask: [.titled], backing: .buffered, defer: false)
    let scroll = NSScrollView()
    let page = TestPage(frame: CGRect(x: 0, y: 0, width: 620, height: 4000))
    var down = 0, up = 0, modifiers = 0, scrollEvents = 0
    var initial: CGPoint?
    var received = CGPoint.zero
    var offset: CGFloat { scroll.contentView.bounds.minY }
    lazy var controller = App(testTransport: { [weak self] e in self?.route(e) })
    func applicationDidFinishLaunching(_ note: Notification) {
        if CommandLine.arguments.contains("--cursor") {
            Task { @MainActor in await self.checkCursor() }
            return
        }
        window.title = "ThumbDock · 本地窗口回归（不会发送系统输入）"
        scroll.frame = window.contentView!.bounds
        scroll.hasVerticalScroller = true
        page.isEditable = false
        page.isSelectable = true
        page.minSize = CGSize(width: 0, height: 4000)
        page.maxSize = CGSize(width: 620, height: 6000)
        page.isVerticallyResizable = true
        page.textContainer?.containerSize = CGSize(width: 590, height: 6000)
        page.string = (1...180).map { "本地滚动文档    \($0)" }.joined(separator: "\n")
        page.font = .systemFont(ofSize: 18)
        scroll.documentView = page
        window.contentView = scroll
        window.acceptsMouseMovedEvents = true
        window.center()
        window.orderFrontRegardless()
        window.makeFirstResponder(page)
        controller.configure()
        Task { @MainActor in await self.run() }
    }
    func route(_ event: CGEvent) {
        precondition(event.getIntegerValueField(.eventSourceUserData) == ProbeState.tag)
        guard let converted = NSEvent(cgEvent: event) else { exit(2) }
        switch event.type {
        case .keyDown, .keyUp:
            if event.type == .keyDown { down += 1 } else { up += 1 }
            // Local CGEvents have no destination window. Bind Return to the
            // test editor without modifying key code, text, or modifiers.
            if converted.keyCode == 36 {
                let local = NSEvent.keyEvent(with: converted.type, location: .zero,
                    modifierFlags: converted.modifierFlags, timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: converted.characters ?? "",
                    charactersIgnoringModifiers: converted.charactersIgnoringModifiers ?? "",
                    isARepeat: false, keyCode: converted.keyCode)!
                window.sendEvent(local)
            } else if event.type == .keyUp || !window.performKeyEquivalent(with: converted) {
                window.sendEvent(converted)
            }
        case .flagsChanged:
            modifiers += converted.modifierFlags.contains(.command) ? 1 : -1
            window.sendEvent(converted)
        case .scrollWheel:
            scrollEvents += 1
            scroll.scrollWheel(with: converted)
        case .mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .rightMouseUp:
            // Translate the collected point into this document's local coordinate
            // system. There is no global cursor positioning in this fixture.
            let p = event.location
            if initial == nil { initial = p }
            received = CGPoint(x: 310 + p.x-initial!.x, y: 205 - p.y+initial!.y)
            guard let local = NSEvent.mouseEvent(with: converted.type, location: received, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: Int(event.getIntegerValueField(.mouseEventClickState)),
                    pressure: event.type == .leftMouseUp ? 0 : 1) else { exit(3) }
            // This window is intentionally inactive. Use its own hit test rather
            // than relying on WindowServer to route mouse events to a key app.
            guard scroll.hitTest(local.locationInWindow) === page else {
                print("FAIL fixture hit test", local.locationInWindow)
                exit(6)
            }
            switch event.type {
            case .mouseMoved: page.mouseMoved(with: local)
            case .leftMouseDown: page.mouseDown(with: local)
            case .leftMouseDragged: page.mouseDragged(with: local)
            case .leftMouseUp: page.mouseUp(with: local)
            case .rightMouseDown: page.rightMouseDown(with: local)
            case .rightMouseUp: page.rightMouseUp(with: local)
            default: exit(7)
            }
        default: exit(4)
        }
    }
    func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
    // Opt-in: put only this fixture's windows under a stationary pointer. Local
    // NSCursor.current alone can pass while a different cursor is displayed.
    private func checkCursor() async {
        await pause(180)
        let position = NSEvent.mouseLocation
        let front = NSWorkspace.shared.frontmostApplication
        for side in Side.allCases {
            let dock = CornerDock(side: side, layout: PanelLayout(defaults: nil))
            let surface = dock.surface
            func place(_ point: CGPoint) {
                dock.panel.setFrameOrigin(CGPoint(x: position.x - point.x, y: position.y - point.y))
            }
            func expect(_ cursor: NSCursor?, _ step: String) async {
                await pause(180)
                guard NSEvent.mouseLocation == position, NSEvent.pressedMouseButtons == 0 else {
                    dock.hide()
                    print("Pointer moved. Repeat --cursor with the pointer stationary.")
                    exit(2)
                }
                let visible = NSCursor.currentSystem?.image.tiffRepresentation
                let matches = cursor.map { visible == $0.image.tiffRepresentation }
                    ?? (visible != NSCursor.openHand.image.tiffRepresentation && visible != NSCursor.closedHand.image.tiffRepresentation)
                let focus = !NSApp.isActive && !dock.panel.isKeyWindow && front == NSWorkspace.shared.frontmostApplication
                guard visible != nil, matches, focus else {
                    dock.hide()
                    print("FAIL", side, step, "visible pointer matches", matches, "focus", focus)
                    exit(5)
                }
                print("PASS", side, step, "system cursor and focus")
            }
            dock.show(.collapse)
            place(surface.launcherCenter)
            await expect(.openHand, "capsule")
            place(CGPoint(x: -20, y: 0))
            await expect(nil, "exit")
            dock.show(.pad)
            place(surface.segments.frame.center)
            await expect(.openHand, "title")
            surface.setMoving(true, direct: false)
            await expect(.closedHand, "drag")
            surface.setMoving(false, direct: false)
            await expect(.openHand, "release")
            dock.hide()
            await expect(nil, "hide")
        }
        exit(0)
    }
    func check(_ ok: Bool, _ description: String) {
        let focus = window.firstResponder === page
        print(ok && focus ? "PASS" : "FAIL", description, "focus", focus)
        guard ok && focus else { exit(5) }
    }
    // No global posting. Exercise the same window-level detection against
    // an actual NSMenu, including a forced dismissal on resuming the pad.
    func localPopup() async {
        let tracker = ContextMenuSession(scheduled: false)
        tracker.snapshot = { ContextMenuSession.windows(of: getpid(), at: $0) }
        let local = CGPoint(x: 260,y: 215)
        let anchor = NSScreen.desktop.flip(window.convertPoint(toScreen: local))
        let menu = NSMenu(title: "手势测试")
        for i in 1...6 { menu.addItem(withTitle: "测试选项 \(i)", action: nil, keyEquivalent: "") }
        let start = tracker.snapshot(anchor)
        check(start?.target != nil, "popup anchor is on this document")
        var recovered = 0
        tracker.reopen = { point in
            guard point == anchor else { return false }
            recovered += 1
            return true
        }
        tracker.arm(at: anchor, before: start)
        let closePopup: @MainActor @Sendable () -> Void = { menu.cancelTrackingWithoutAnimation() }
        for cycle in 0...1 {
            let dismiss = Timer(timeInterval: 0.21, repeats: false) { _ in
                MainActor.assumeIsolated {
                    let menus = tracker.poll()
                    self.check(!menus.isEmpty, "AppKit menu detected, cycle \(cycle)")
                    self.check(tracker.resume() && !tracker.maySelect(at: anchor),
                               "stationary contact suppressed without replay")
                    self.check(tracker.maySelect(at: CGPoint(x: anchor.x+25,y: anchor.y+25)),
                               "moved pointer can select in menu bounds")
                    closePopup()
                }
            }
            RunLoop.main.add(dismiss, forMode: .common)
            menu.popUp(positioning: nil, at: local, in: scroll)
            if cycle == 0 {
                for _ in 1...15 where recovered == 0 {
                    await pause(10)
                    tracker.poll()
                }
                check(recovered == 1, "one restore requested on outside touch")
            }
        }
        tracker.reset()
        check(recovered == 1, "single recovery at original anchor")
    }
    func run() async {
        await pause(210)
        let app = controller
        check(app.output.testTransport != nil && !app.preferred.panel.canBecomeKey, "local only, non-key overlay")
        let dock = app.preferred
        let mid = dock.surface.pad.center
        func touch(_ phase: NSGestureRecognizer.State, _ point: CGPoint) {
            dock.input(phase, points: phase == .ended ? [] : [point], location: point,
                       time: ProcessInfo.processInfo.systemUptime, direct: true)
        }
        func press(_ tool: Tool) { dock.surface.button(for: tool)!.performClick(nil) }
        app.expand(dock, .reader)
        press(.pageDown)
        await pause(570)
        let y = offset
        check(y > 80 && down == 1 && up == 1, "下页 0 → \(y) pt")
        press(.pageUp)
        await pause(570)
        check(offset == 0 && down == up, "上页 \(y) → \(offset) pt")
        app.expand(dock, .pad)
        app.output.verifying = true
        app.output.positionForCheck(NSScreen.desktop.flip(window.frame.center))
        let start = received
        touch(.began, mid)
        await pause(90)
        let end = CGPoint(x: mid.x + 18, y: mid.y)
        touch(.changed, end)
        touch(.ended, end)
        check(page.moves >= 2 && received != start, "move \(start) → \(received)")
        touch(.began, mid); touch(.ended, mid)
        touch(.began, mid); touch(.ended, mid)
        check(page.clicks == [1,2] && page.releases == 2, "single, double \(page.clicks), releases \(page.releases)")
        touch(.began, mid)
        await pause(475)
        check(app.output.held && page.anchor != nil, "held after 475 ms")
        for i in 1...5 {
            await pause(34)
            touch(.changed, CGPoint(x: mid.x - CGFloat(i*4), y: mid.y))
        }
        touch(.ended, CGPoint(x: mid.x-20, y: mid.y))
        check(!app.output.held && page.anchor == nil && page.releases == 3 && page.dragDistance > 2,
              "drag distance \(page.dragDistance), releases \(page.releases)")
        touch(.began, mid); touch(.ended, mid)
        await pause(70)
        touch(.began, mid)
        await pause(210)
        touch(.changed, end)
        check(app.output.held && page.anchor != nil && page.dragDistance > 2 &&
              page.clicks.suffix(2) == [1,1] && page.releases == 4,
              "tap then drag \(page.dragDistance) pt, no second double-click \(page.clicks.suffix(2))")
        touch(.ended, end)
        check(!app.output.held && page.anchor == nil && page.releases == 5, "tap-drag matching release")
        let rail = dock.surface.rail.center, high = CGPoint(x: rail.x, y: rail.y+45)
        touch(.began, rail)
        await pause(70)
        touch(.changed, high)
        await pause(125)
        touch(.ended, high)
        await pause(420)
        let afterScroll = offset
        check(afterScroll > 0 && scrollEvents > 0, "rail 0 → \(afterScroll) pt")
        app.expand(dock, .reader)
        let scrollCenter = dock.surface.pad.center
        let push = CGPoint(x: scrollCenter.x, y: scrollCenter.y + 38)
        touch(.began, scrollCenter); touch(.changed, push)
        await pause(315)
        touch(.ended, push)
        let stopEvents = scrollEvents
        await pause(490)
        check(offset > afterScroll && scrollEvents == stopEvents, "read → \(offset) pt, stopped at \(scrollEvents) wheel events")
        app.expand(dock, .pad)
        press(.zoomIn)
        check(page.zoom == 1 && down == up, "zoom and release")
        for mode in VoiceTrigger.allCases {
            let old = page.zoom
            let profile = VoiceProfile(name: "test", chord: VoiceChord([.command], key: 24), trigger: mode)
            app.voiceOutput.begin(profile)
            await pause(90)
            app.voiceOutput.finish(profile)
            await pause(310)
            check(page.zoom-old == (mode == .twice ? 2 : 1) && app.voiceOutput.held == nil &&
                  down == up && modifiers == 0, "\(mode.description) Cmd+=, key pairs \(up), modifier balance \(modifiers)")
        }
        app.cancelAll()
        await localPopup()
        let center = dock.surface.pad.center
        let pair = [center, CGPoint(x: center.x+53, y: center.y)]
        for _ in 0..<2 {
            dock.input(.began, points: pair, location: center, time: ProcessInfo.processInfo.systemUptime, direct: true)
            await pause(47)
            touch(.ended, center)
            check(page.rightDown == 1 && page.rightUp == 1, "two-finger tap gives one immediate pair; repeat suppressed")
        }
        page.isEditable = true
        page.isRichText = false
        page.string = "AB"
        page.setSelectedRange(NSRange(location: 1, length: 0))
        await pause(100)
        let previous = up
        press(.enter)
        await pause(80)
        check(page.string == "A\nB" && down == previous+1 && up == down, "Return inserts one newline and releases")
        print("LOCAL-ONLY PASS. No event posting, physical touch or microphone.")
        exit(0)
    }
}

@main private struct WindowCheck {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = LocalWindow()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
