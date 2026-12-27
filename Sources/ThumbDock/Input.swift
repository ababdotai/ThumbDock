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
        allowsToolTipsWhenApplicationIsInactive = !passive
        ignoresMouseEvents = passive
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        contentView = view
    }
}
