import AppKit
import ApplicationServices
import IOKit.hidsystem
import ThumbCore

extension NSScreen {
    static var touchTarget: NSScreen? {
        let screens = Self.screens.filter { $0.touchCapabilities.contains(.multiTouch) }
        return screens.first(where: {
            guard let id = ($0.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value else { return false }
            return CGDisplayIsBuiltin(id) != 0
        }) ?? screens.first ?? NSScreen.main
    }
    static var desktop: Desktop {
        let h = Self.screens.first?.frame.height ?? 0
        return Desktop(primaryHeight: h, screens: Self.screens.map {
            let f = $0.frame
            return CGRect(x: f.minX, y: h - f.maxY, width: f.width, height: f.height)
        })
    }
}

/// Translate actions to Quartz events. The test transport only collects events in memory.
@MainActor final class Output {
    let testTransport: ((CGEvent) -> Void)?
    private let source = CGEventSource(stateID: .combinedSessionState)
    private var wheel = WheelAccumulator()
    private var desktop = NSScreen.desktop
    private var pointer: CGPoint?
    private var focus: CGPoint?
    private var direct = true
    private var scrollHere: CGPoint?
    private(set) var held = false
    private lazy var haloView = HaloView(frame: .init(x: 0, y: 0, width: 34, height: 34))
    private lazy var halo = Overlay(haloView, passive: true)
    private var hideHalo: Timer?
    private var haloRequested = false
    var isCovered: (CGPoint) -> Bool = { _ in false }
    var bypass: (CGPoint) -> Void = { _ in }
    init(testTransport: ((CGEvent) -> Void)? = nil) {
        self.testTransport = testTransport
        source?.localEventsSuppressionInterval = 0
    }
    func begin(direct: Bool, reader: Bool) {
        self.direct = direct
        haloRequested = UserDefaults.standard.bool(forKey: "showHalo")
        desktop = NSScreen.desktop
        wheel = .init()
        let actual = CGEvent(source: nil)?.location ?? .zero
        let covered = isCovered(desktop.flip(actual))
        if direct && !covered { pointer = actual }
        if pointer == nil || !desktop.screens.contains(where: { $0.contains(pointer!) }) {
            let screen = NSScreen.touchTarget?.visibleFrame ?? .zero
            pointer = desktop.flip(CGPoint(x: screen.midX, y: screen.midY))
        }
        focus = reader ? frontCenter() : nil
        scrollHere = nil
    }
    // Read only the focused window's frame, once per reader gesture.
    private func frontCenter() -> CGPoint? {
        guard testTransport == nil, let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let process = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(process, 0.045)
        var item: CFTypeRef?
        guard AXUIElementCopyAttributeValue(process, kAXFocusedWindowAttribute as CFString, &item) == .success,
              let item, CFGetTypeID(item) == AXUIElementGetTypeID() else { return nil }
        let win = item as! AXUIElement
        AXUIElementSetMessagingTimeout(win, 0.045)
        var pos: CFTypeRef?, size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(win, kAXPositionAttribute as CFString, &pos) == .success,
              AXUIElementCopyAttributeValue(win, kAXSizeAttribute as CFString, &size) == .success,
              let pos, let size, CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        guard AXValueGetValue(pos as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s),
              s.width > 0, s.height > 0 else { return nil }
        return desktop.clamp(CGPoint(x: p.x + s.width * 0.53, y: p.y + s.height * 0.52))
    }

    private func send(_ event: CGEvent?) {
        guard let event else { return }
        event.setIntegerValueField(.eventSourceUserData, value: ContactRecognizer.tag)
        if let testTransport { testTransport(event) }
        else { event.post(tap: .cghidEventTap) }
    }
    func sendVoice(_ stroke: VoiceStroke) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: stroke.code, keyDown: stroke.down) else { return }
        // Some voice apps distinguish left and right even though the public
        // modifier flags (such as maskAlternate) are shared by both keys.
        var flags = stroke.flags
        for modifier in stroke.modifiers {
            let bit: Int32
            switch modifier {
            case .fn: continue
            case .control: bit = NX_DEVICELCTLKEYMASK
            case .rightControl: bit = NX_DEVICERCTLKEYMASK
            case .shift: bit = NX_DEVICELSHIFTKEYMASK
            case .rightShift: bit = NX_DEVICERSHIFTKEYMASK
            case .option: bit = NX_DEVICELALTKEYMASK
            case .rightOption: bit = NX_DEVICERALTKEYMASK
            case .command: bit = NX_DEVICELCMDKEYMASK
            case .rightCommand: bit = NX_DEVICERCMDKEYMASK
            }
            flags.insert(CGEventFlags(rawValue: UInt64(bit)))
        }
        if VoiceModifier(rawValue: stroke.code) != nil { event.type = .flagsChanged }
        event.flags = flags
        send(event)
    }
    private func mouse(_ type: CGEventType, right: Bool = false, count: Int = 1) {
        guard let pointer else { return }
        let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: pointer,
                            mouseButton: right ? .right : .left)
        event?.setIntegerValueField(.mouseEventClickState, value: Int64(count))
        event?.flags = []
        send(event)
    }
    private func mark() {
        guard testTransport == nil, haloRequested, let pointer else { return }
        let p = desktop.flip(pointer)
        haloView.held = held
        haloView.needsDisplay = true
        halo.setFrameOrigin(.init(x: p.x - 17, y: p.y - 17))
        if !halo.isVisible { halo.orderFrontRegardless() }
        if let hideHalo, hideHalo.isValid {
            hideHalo.fireDate = Date(timeIntervalSinceNow: 0.90)
        } else {
            hideHalo = Timer.scheduledTimer(withTimeInterval: 0.90, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.halo.orderOut(nil) }
            }
        }
    }
    func clear() {
        if held { perform(.dragEnd) }
        hideHalo?.invalidate()
        if testTransport == nil { halo.orderOut(nil) }
    }
    func perform(_ action: PadAction) {
        guard let point = pointer else { return }
        switch action {
        case .move(let dx, let dy):
            let next = desktop.clamp(.init(x: point.x + dx, y: point.y - dy))
            pointer = next
            if direct || held {
                let event = CGEvent(mouseEventSource: source, mouseType: held ? .leftMouseDragged : .mouseMoved,
                                    mouseCursorPosition: next, mouseButton: .left)
                event?.setIntegerValueField(.mouseEventDeltaX, value: Int64((next.x - point.x).rounded()))
                event?.setIntegerValueField(.mouseEventDeltaY, value: Int64((next.y - point.y).rounded()))
                event?.flags = []
                send(event)
            }
            mark()
        case .click(let count):
            bypass(desktop.flip(point))
            mouse(.leftMouseDown, count: count)
            mouse(.leftMouseUp, count: count)
            mark()
        case .rightClick:
            bypass(desktop.flip(point))
            mouse(.rightMouseDown, right: true)
            mouse(.rightMouseUp, right: true)
            mark()
        case .dragStart:
            guard !held else { return }
            bypass(desktop.flip(point))
            mouse(.leftMouseDown)
            held = true
            mark()
        case .dragEnd:
            guard held else { return }
            mouse(.leftMouseUp)
            held = false
            mark()
        case .scroll(let dx, let dy):
            let step = wheel.add(dx: dx, dy: dy)
            guard step != (0, 0) else { return }
            if scrollHere == nil {
                scrollHere = focus ?? (isCovered(desktop.flip(point)) ? frontCenter() : nil) ?? point
            }
            let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                                wheel1: step.y, wheel2: step.x, wheel3: 0)
            event?.location = scrollHere ?? point
            event?.flags = []
            send(event)
        case .zoomIn: shortcut(.zoomIn)
        case .zoomOut: shortcut(.zoomOut)
        case .back: shortcut(.back)
        case .forward: shortcut(.forward)
        case .pageDown: shortcut(.pageDown)
        }
    }
    func shortcut(_ tool: Tool) {
        let key: CGKeyCode
        let flags: CGEventFlags
        switch tool {
        case .back: (key, flags) = (33, .maskCommand)       // Cmd [
        case .forward: (key, flags) = (30, .maskCommand)    // Cmd ]
        case .zoomIn: (key, flags) = (24, .maskCommand)
        case .zoomOut: (key, flags) = (27, .maskCommand)
        case .pageUp: (key, flags) = (116, [])
        case .pageDown: (key, flags) = (121, [])
        case .top: (key, flags) = (115, [])
        case .bottom: (key, flags) = (119, [])
        case .mission: (key, flags) = (126, .maskControl)
        case .leftSpace: (key, flags) = (123, .maskControl)
        case .rightSpace: (key, flags) = (124, .maskControl)
        case .lastApp: (key, flags) = (48, .maskCommand)
        case .prevTab: (key, flags) = (48, [.maskControl, .maskShift])
        case .nextTab: (key, flags) = (48, .maskControl)
        default: return
        }
        func postKey(_ code: CGKeyCode, _ down: Bool, _ mod: CGEventFlags) {
            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
            event?.flags = mod
            send(event)
        }
        // The application switcher commits when Command is released.
        if tool == .lastApp { postKey(55, true, flags) }
        postKey(key, true, flags)
        postKey(key, false, flags)
        if tool == .lastApp { postKey(55, false, []) }
    }
}
