import AppKit
import ThumbCore

/// Preserve a stationary finger across callbacks that only report a changed
/// contact. NSTouch instances are transient, their identity is stable until lift.
struct DirectContacts {
    private var active: [AnyHashable: CGPoint] = [:]
    private var order: [AnyHashable] = []
    var points: [CGPoint] { order.compactMap { active[$0] } }
    mutating func update(id: AnyHashable, location: CGPoint, lifted: Bool) {
        if lifted {
            active.removeValue(forKey: id)
            order.removeAll { $0 == id }
        } else {
            if active[id] == nil { order.append(id) }
            active[id] = location
        }
    }
}

final class ContactRecognizer: NSGestureRecognizer, NSGestureRecognizerDelegate {
    private var contacts = DirectContacts()
    private(set) var points = [CGPoint]() // local points
    private(set) var direct = false
    private(set) var time: TimeInterval = 0
    private var lastPosition = CGPoint.zero
    static let tag = ProbeState.tag

    var captures: (CGPoint) -> Bool = { _ in true }
    func attach(to surface: NSView) {
        allowedTouchTypes = .direct
        delaysPrimaryMouseButtonEvents = true
        delegate = self
        surface.addGestureRecognizer(self)
    }
    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
        guard let view, Self.acceptsStart(event.type) else { return false }
        // A direct touch starts its own AppKit stream. Its location and type
        // are filtered by shouldReceive(touch:), separately from mouse events.
        if event.type != .leftMouseDown { return true }
        guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != Self.tag else { return false }
        return captures(view.convert(event.locationInWindow, from: nil))
    }
    static func acceptsStart(_ type: NSEvent.EventType) -> Bool {
        type == .directTouch || type == .gesture || type == .leftMouseDown
    }
    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldReceive touch: NSTouch) -> Bool {
        touch.type == .direct && (direct || captures(touch.location(in: view)))
    }
    override func touchesBegan(with event: NSEvent) { super.touchesBegan(with: event); touch(event) }
    override func touchesMoved(with event: NSEvent) { super.touchesMoved(with: event); touch(event) }
    override func touchesEnded(with event: NSEvent) { super.touchesEnded(with: event); touch(event) }
    override func touchesCancelled(with event: NSEvent) { super.touchesCancelled(with: event); cancel() }
    private func touch(_ event: NSEvent) {
        guard let view else { return cancel() }
        direct = true
        time = event.timestamp
        let touches = event.touches(matching: .any, in: view).filter { $0.type == .direct }
        guard !touches.isEmpty else { return cancel() }
        for touch in touches {
            guard touch.phase != .cancelled, let identity = touch.identity as? AnyHashable else { return cancel() }
            contacts.update(id: identity, location: touch.location(in: view), lifted: touch.phase == .ended)
        }
        points = contacts.points
        if let first = points.first {
            lastPosition = view.convert(first, to: nil)
            state = state == .possible ? .began : .changed
        } else {
            if let end = touches.first(where: { $0.phase == .ended }) {
                lastPosition = view.convert(end.location(in: view), to: nil)
            }
            state = state == .possible ? .failed : .ended
        }
    }

    override func mouseDown(with event: NSEvent) { super.mouseDown(with: event); mouse(event, state: .began) }
    override func mouseDragged(with event: NSEvent) { super.mouseDragged(with: event); mouse(event, state: .changed) }
    override func mouseUp(with event: NSEvent) { super.mouseUp(with: event); mouse(event, state: .ended) }
    override func mouseCancelled(with event: NSEvent) { super.mouseCancelled(with: event); cancel() }
    private func mouse(_ event: NSEvent, state next: State) {
        guard !direct, let view else { return }
        time = event.timestamp
        lastPosition = event.locationInWindow
        points = next == .ended ? [] : [view.convert(lastPosition, from: nil)]
        state = next
    }
    private func cancel() {
        contacts = DirectContacts()
        points.removeAll()
        state = state == .possible ? .failed : .cancelled
    }
    override func reset() {
        super.reset()
        contacts = DirectContacts()
        direct = false
        points.removeAll()
        lastPosition = .zero
        time = 0
    }
    override func location(in view: NSView?) -> NSPoint {
        view?.convert(lastPosition, from: nil) ?? lastPosition
    }
}

/// NSCursor.current can differ from the visible pointer in a non-key panel.
/// Limit background cursor ownership to the current grip or ongoing drag.
@MainActor enum PanelCursor {
    private typealias Connection = @convention(c) () -> Int32
    private typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFBoolean) -> Int32

    // These symbols are undocumented. Keep normal AppKit cursor handling
    // available when either symbol or the property is unavailable.
    private static let support: (Connection, SetProperty)? = {
        let process = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let connection = dlsym(process, "CGSMainConnectionID"),
              let setter = dlsym(process, "CGSSetConnectionProperty") else { return nil }
        return (unsafeBitCast(connection, to: Connection.self), unsafeBitCast(setter, to: SetProperty.self))
    }()

    private static weak var owner: Surface?
    private static var backgroundConnection: Int32?
    private static let key = "SetsCursorInBackground" as CFString

    static func update(for surface: Surface) {
        guard let cursor = surface.moveCursor, let window = surface.window, window.isVisible,
              window.frame.contains(NSEvent.mouseLocation) || (cursor == .closedHand && NSEvent.pressedMouseButtons & 1 != 0)
        else {
            if owner === surface { release() }
            return
        }
        let entered = owner !== surface
        owner = surface
        if entered, backgroundConnection == nil, let (connection, setProperty) = support {
            let id = connection()
            if id != 0, setProperty(id, id, key, kCFBooleanTrue) == 0 { backgroundConnection = id }
        }
        cursor.set()
        // WindowServer may recompute the pointer as the panel moves under it.
        // Reapply once after that transition, only if this grip is still live.
        if entered {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) { [weak surface] in
                guard let surface, owner === surface, let window = surface.window, window.isVisible,
                      window.frame.contains(NSEvent.mouseLocation) else { return }
                surface.moveCursor?.set()
            }
        }
    }

    static func release() {
        guard owner != nil || backgroundConnection != nil else { return }
        owner = nil
        NSCursor.arrow.set()
        if let id = backgroundConnection, let (_, setProperty) = support {
            _ = setProperty(id, id, key, kCFBooleanFalse)
            backgroundConnection = nil
        }
    }
}

/// Only the visible controls receive input. The fan and pointer highlight are passive windows.
final class Overlay: NSPanel {
    override var canBecomeMain: Bool { false }
    override var canBecomeKey: Bool { false }
    override func sendEvent(_ event: NSEvent) {
        if [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .scrollWheel].contains(event.type),
           event.cgEvent?.getIntegerValueField(.eventSourceUserData) == ContactRecognizer.tag { return }
        super.sendEvent(event)
    }
    init(_ view: NSView, passive: Bool = false) {
        super.init(contentRect: view.bounds, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        becomesKeyOnlyIfNeeded = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = !passive
        acceptsMouseMovedEvents = !passive
        allowsToolTipsWhenApplicationIsInactive = !passive
        ignoresMouseEvents = passive
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        contentView = view
    }
}
