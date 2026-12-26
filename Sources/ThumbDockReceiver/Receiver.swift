import AppKit
import ThumbCore

/// Independent AppKit receiver. No event tap, no AX use and no capability
/// to synthesize global events. A focus loss or outside input stops the run.
@MainActor final class Receiver: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 608, height: 390),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
    let scroll = NSScrollView()
    let page = Page(frame: CGRect(x: 0, y: 0, width: 608, height: 3400))
    var monitor: Any?
    var status = ProbeState()
    var ready = false
    let local = CommandLine.arguments.contains("--local-check")
    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "ThumbDock · 输入验证（按 Esc 结束）"
        window.acceptsMouseMovedEvents = true
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.delegate = self
        scroll.frame = window.contentView!.bounds
        scroll.hasVerticalScroller = true
        scroll.documentView = page
        page.setFrameSize(CGSize(width: 608, height: 3400))
        page.layoutManager?.ensureLayout(for: page.textContainer!)
        page.receiver = self
        page.isEditable = false
        page.isSelectable = true
        page.minSize = CGSize(width: 0, height: 3400)
        page.maxSize = CGSize(width: 608, height: 5000)
        page.isVerticallyResizable = true
        page.textContainer?.containerSize = CGSize(width: 570, height: 5000)
        page.textContainerInset = CGSize(width: 18, height: 22)
        page.string = (1...12).map { index in
            "第 \(index) 页    ·    验证指针、拖移、滚动和翻页\n\n请暂时不要碰键盘或鼠标。切换窗口会中止验证。" + String(repeating: "\n", count: 14)
        }.joined()
        page.font = .systemFont(ofSize: 16)
        page.textColor = .labelColor
        page.setSelectedRange(NSRange(location: 0, length: 0))
        window.contentView = scroll
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(page)
        NSApp.activate(ignoringOtherApps: true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                               .scrollWheel, .keyDown, .keyUp, .flagsChanged, .rightMouseDown]) { [weak self] e in
            MainActor.assumeIsolated { self?.observe(e) }
            return e
        }
        DispatchQueue.main.asyncAfter(deadline: .now()+18) { exit(1) }
        if local {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 400_000_000)
                await self.localCheck()
            }
            return
        }
        let parent = getppid()
        Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, parent == getppid(), parent > 1 else { exit(0) }
                self.report()
            }
        }.tolerance = 0.01

    }
    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
    func observe(_ e: NSEvent) {
        guard e.cgEvent?.getIntegerValueField(.eventSourceUserData) == ProbeState.tag else {
            if e.type == .keyDown && e.keyCode == 53 { NSApp.terminate(nil) }
            if ready && [.leftMouseDown, .keyDown, .rightMouseDown].contains(e.type) { status.interrupted = true }
            return
        }
        switch e.type {
        case .mouseMoved: status.moved += 1
        case .scrollWheel: status.wheels += 1
        case .flagsChanged where e.keyCode == 55:
            if e.modifierFlags.contains(.command) { status.modifierDown += 1 } else { status.modifierUp += 1 }
        case .keyDown: status.keyDown += 1
        case .keyUp: status.keyUp += 1
        default: break
        }
    }
    func report() {
        let center = window.convertPoint(toScreen: CGPoint(x: 304, y: 195))
        let visible = NSWindow.windowNumber(at: center, belowWindowWithWindowNumber: 0) == window.windowNumber
        status.active = NSApp.isActive && window.isKeyWindow && visible
        if ready && !status.active { status.interrupted = true }
        ready = ready || status.active
        status.center = center
        status.offset = scroll.contentView.bounds.minY
        if var data = try? JSONEncoder().encode(status) {
            data.append(10)
            try? FileHandle.standardOutput.write(contentsOf: data)
        }
    }

    /// Exercise the page responder in isolation. Never pass this result off
    /// as proof that a cross-process event was delivered.
    func localCheck() async {
        report()
        guard window.isKeyWindow, window.firstResponder === page else { exit(5) }
        print("clip",scroll.contentView.bounds,"doc",page.frame,"vis",page.visibleRect)
        let old = scroll.contentView.bounds.minY
        for code: CGKeyCode in [121, 116] {
            let key = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
            key.flags = []
            guard let e = NSEvent(cgEvent: key) else { exit(2) }
            window.sendEvent(e)
            try? await Task.sleep(nanoseconds: 550_000_000)
            let y = scroll.contentView.bounds.minY
            print("local page", code, "offset", y)
            if code == 121 && y < old + 100 { exit(3) }
        }
        guard scroll.contentView.bounds.minY == old else { exit(4) }
        let zoom = CGEvent(keyboardEventSource: nil, virtualKey: 24, keyDown: true)!
        zoom.flags = .maskCommand
        guard let e = NSEvent(cgEvent: zoom), window.performKeyEquivalent(with: e),
              status.zoom == 1 && status.pageUp == 1 && status.pageDown == 1 else { exit(6) }
        print("PASS local receiver only, responder scroll and zoom")
        exit(0)
    }
}

final class Page: NSTextView {
    weak var receiver: Receiver?
    var start: CGPoint?
    var marker = CGPoint(x: 304, y: 195)
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let r = CGFloat(16 + (receiver?.status.zoom ?? 0))
        NSColor.controlAccentColor.setFill()
        NSBezierPath(ovalIn: .init(x: marker.x-r, y: marker.y-r, width: r*2, height: r*2)).fill()
    }
    override func mouseDown(with e: NSEvent) {
        guard e.cgEvent?.getIntegerValueField(.eventSourceUserData) == ProbeState.tag else { return }
        start = convert(e.locationInWindow, from: nil)
        receiver?.status.dragDistance = 0
        receiver?.status.presses += 1
    }
    override func mouseDragged(with e: NSEvent) {
        guard let start, e.cgEvent?.getIntegerValueField(.eventSourceUserData) == ProbeState.tag else { return }
        marker = convert(e.locationInWindow, from: nil)
        receiver?.status.dragDistance = hypot(marker.x-start.x, marker.y-start.y)
        needsDisplay = true
    }
    override func mouseUp(with e: NSEvent) {
        guard start != nil, e.cgEvent?.getIntegerValueField(.eventSourceUserData) == ProbeState.tag else { return }
        receiver?.status.releases += 1
        start = nil
    }
    override func keyDown(with e: NSEvent) {
        guard receiver?.local == true || e.cgEvent?.getIntegerValueField(.eventSourceUserData) == ProbeState.tag else { return }
        if e.keyCode == 121 { receiver?.status.pageDown += 1 }
        if e.keyCode == 116 { receiver?.status.pageUp += 1 }
        super.keyDown(with: e)
    }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard e.modifierFlags.contains(.command), e.keyCode == 24,
              receiver?.local == true || e.cgEvent?.getIntegerValueField(.eventSourceUserData) == ProbeState.tag
        else { return super.performKeyEquivalent(with: e) }
        receiver?.status.zoom += 1
        needsDisplay = true
        return true
    }
}

@main struct ReceiverMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = Receiver()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
