import AppKit
import ThumbCore

enum VoiceContact { case begin, finish, cancel }

@MainActor final class CornerDock: NSObject {
    let surface: Surface
    let panel: Overlay
    let fan: Fan
    let popup: Overlay
    let engine = GestureEngine()
    var mode: Tool { surface.mode }
    var side: Side { surface.side }
    var onCommand: (Tool, Bool) -> Void = { _,_ in }
    var onOutput: ([PadAction]) -> Void = { _ in }
    var prepare: (Bool, Bool) -> Bool = { _,_ in false }
    var onBegin: () -> Void = {}
    var onVoice: (VoiceContact) -> Bool = { _ in false }
    var voiceRequiresHold: Bool = true
    var doubleTapDrag: () -> Bool = { true }
    var preferences: () -> (scale: CGFloat, acceleration: CGFloat) = { (1, DockLimits.defaultAcceleration) }
    private var display: CADisplayLink?
    private var fade: Timer?
    private var activeOpacity: CGFloat = 1
    private var reveal: Timer?
    private var hovered = false
    private var anchor = CGPoint.zero
    private var travel: CGFloat = 0
    private var direct = false
    private var canToggleRail = false
    private var downTime: TimeInterval = 0
    private var zone: Zone = .none
    private enum Zone {
        case none, launcher, microphone, button(Tool), surface
    }
    init(side: Side) {
        let surface = Surface(side: side)
        self.surface = surface
        panel = Overlay(surface)
        let fan = Fan(frame: .init(x: 0, y: 0, width: Fan.size.width, height: Fan.size.height))
        fan.side = side
        self.fan = fan
        popup = Overlay(fan, passive: true)
        super.init()
        surface.onHover = { [weak self] inside in
            guard let self else { return }
            self.hovered = inside
            if inside {
                self.fade?.invalidate()
                self.panel.alphaValue = self.activeOpacity
            } else { self.scheduleFade() }
        }
        surface.onAction = { [weak self] tool in
            guard let self else { return }
            self.onBegin()
            self.cancel()
            self.onCommand(tool, true)
        }
        surface.onVoiceAccessibility = { [weak self] in
            guard let self, self.surface.voiceVisible else { return }
            let p = self.surface.voiceHit.center
            let now = ProcessInfo.processInfo.systemUptime
            if !self.surface.voicePressed {
                self.input(.began, points: [p], location: p, time: now, direct: true)
                if self.voiceRequiresHold { return }
            }
            self.input(.ended, points: [], location: p, time: now, direct: true)
        }
        surface.onInput = { [weak self] recognizer in
            guard let self else { return }
            self.input(recognizer.state, points: recognizer.points, location: recognizer.location(in: self.surface),
                       time: recognizer.time, direct: recognizer.direct)
        }
    }
    func setTransparency(_ value: Double) {
        activeOpacity = 1 - DockLimits.transparency(value)
        fade?.invalidate()
        panel.alphaValue = activeOpacity
        popup.alphaValue = activeOpacity
        if panel.isVisible, case .none = zone { scheduleFade() }
    }
    func place() {
        guard let screen = NSScreen.touchTarget else { return }
        let lift = DockLimits.lift(UserDefaults.standard.double(forKey: "lift"))
        let available = screen.visibleFrame
        surface.scale = min(preferences().scale, available.width / Surface.expanded.width,
                            available.height / Surface.expanded.height)
        let size = mode == .collapse ? surface.compactSize : surface.expandedSize
        let frame = Corner.frame(inside: screen.visibleFrame, size: size, side: side, inset: 10, lift: lift)
        panel.setFrame(frame, display: true)
        surface.layoutSubtreeIfNeeded()
        surface.needsDisplay = true
        panel.invalidateShadow()
    }
    func show(_ mode: Tool) {
        cancel()
        surface.mode = mode
        surface.fullScroll = false
        surface.needsDisplay = true
        place()
        panel.alphaValue = activeOpacity
        panel.orderFrontRegardless()
        scheduleFade()
    }
    private func scheduleFade() {
        fade?.invalidate()
        guard mode == .collapse, !hovered else { return }
        fade = Timer.scheduledTimer(withTimeInterval: 2.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.mode == .collapse, case .none = self.zone else { return }
                guard !self.hovered, !UIOptions.highContrast else { return }
                let target: CGFloat = min(0.67, self.activeOpacity)
                if UIOptions.reducedMotion { self.panel.alphaValue = target; return }
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.24
                    self.panel.animator().alphaValue = target
                }
            }
        }
    }
    func hide() {
        cancel()
        fade?.invalidate()
        panel.orderOut(nil)
    }
    func cancel() {
        if case .microphone = zone { _ = onVoice(.cancel) }
        surface.voicePressed = false
        let actions = engine.cancel()
        if !actions.isEmpty { onOutput(actions) }
        zone = .none
        reveal?.invalidate()
        surface.touches = []
        surface.pressed = nil
        popup.orderOut(nil)
        drawState()
        scheduleFade()
    }
    private func drawState() {
        surface.offset = engine.readingOffset
        surface.navigating = engine.isNavigating
        surface.pendingNavigation = engine.pendingNavigation
        surface.dragging = engine.isDragging
        surface.needsDisplay = true
        if engine.needsTick && display == nil {
            let link = surface.displayLink(target: self, selector: #selector(tick))
            let fps = Float(max(60, panel.screen?.maximumFramesPerSecond ?? 60))
            link.preferredFrameRateRange = .init(minimum: min(60, fps), maximum: fps, preferred: fps)
            display = link
            link.add(to: .main, forMode: .common)
        } else if !engine.needsTick && display != nil {
            display?.invalidate()
            display = nil
        }
    }
    @objc private func tick() {
        let wasDragging = engine.isDragging
        let events = engine.tick(time: ProcessInfo.processInfo.systemUptime)
        if !events.isEmpty { onOutput(events) }
        if !engine.needsTick || wasDragging != engine.isDragging { drawState() }
    }

    /// All coordinates are in this surface. A stream is owned by the zone of its first contact.
    func input(_ state: NSGestureRecognizer.State, points: [CGPoint], location: CGPoint,
               time: TimeInterval, direct: Bool) {
        if state == .cancelled || state == .failed { cancel(); return }
        let end = state == .ended
        let p = points.first ?? location
        if state == .began {
            onBegin()
            if engine.isActive || surface.voicePressed { cancel() }
            fade?.invalidate()
            panel.alphaValue = activeOpacity
            anchor = p
            downTime = time
            canToggleRail = mode == .pad && surface.rail.insetBy(dx: -1, dy: -2).contains(anchor) && !engine.needsTick
            travel = 0
            self.direct = direct
            if surface.voiceHit.contains(p) {
                _ = engine.cancel()
                guard points.count == 1, onVoice(.begin) else { cancel(); return }
                zone = .microphone
                surface.voicePressed = true
            } else if mode == .collapse {
                zone = .launcher
                let origin = panel.frame.origin
                fan.choice = nil
                let handle = surface.launcherCenter
                let scale = surface.scale
                let offset = side == .left ? Fan.inset : Fan.size.width - Fan.inset
                popup.setFrame(.init(x: origin.x + handle.x - offset*scale,
                                     y: origin.y + handle.y - Fan.inset*scale,
                                     width: Fan.size.width*scale, height: Fan.size.height*scale), display: false)
                fan.bounds = CGRect(origin: .zero, size: Fan.size)
                fan.layoutSubtreeIfNeeded()
                reveal?.invalidate()
                reveal = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, case .launcher = self.zone else { return }
                        self.popup.orderFrontRegardless()
                    }
                }
            } else if let hit = surface.buttons.first(where: { $0.1.contains(p) }) {
                _ = engine.cancel()
                zone = .button(hit.0)
            } else if mode != .more && surface.inputArea.contains(p) {
                guard prepare(direct, mode == .reader) else { cancel(); return }
                let defaults = UserDefaults.standard
                engine.pointerSpeed = DockLimits.pointer(defaults.double(forKey: "pointerSpeed")) * (surface.precision ? 0.24 : 1)
                engine.acceleration = surface.precision ? 0 : preferences().acceleration
                engine.scrollSpeed = DockLimits.scroll(defaults.double(forKey: "scrollSpeed"))
                engine.doubleTapInterval = min(0.5, NSEvent.doubleClickInterval)
                engine.doubleTapDrag = doubleTapDrag()
                zone = .surface
            } else { cancel(); return }
        }
        travel = max(travel, hypot(p.x - anchor.x, p.y - anchor.y))
        let active = zone
        if end { zone = .none }
        switch active {
        case .none: return
        case .microphone:
            guard points.count <= 1 else { cancel(); return }
            if end {
                surface.voicePressed = false
                let inside = surface.voiceHit.insetBy(dx: -8, dy: -8).contains(p)
                _ = onVoice(inside || voiceRequiresHold ? .finish : .cancel)
                scheduleFade()
            }
        case .launcher:
            guard points.count <= 1 else { cancel(); return }
            surface.touches = points
            fan.choice = Corner.choice(from: anchor, to: p, side: side)
            if !end && travel > 8 && !popup.isVisible {
                reveal?.invalidate()
                popup.orderFrontRegardless()
            }
            if end {
                reveal?.invalidate()
                popup.orderOut(nil)
                scheduleFade()
                switch fan.choice {
                case .pad: onCommand(.pad, direct)
                case .reader: onCommand(.reader, direct)
                case .switchApp: onCommand(.lastApp, direct)
                case nil: if travel < 16 { onCommand(.pad, direct) }
                }
            }
        case .button(let tool):
            guard points.count <= 1 else { cancel(); return }
            let inside = surface.buttons.first { $0.0 == tool }?.1.insetBy(dx: -3, dy: -3).contains(p) ?? false
            surface.pressed = inside && !end ? tool : nil
            if inside && end { onCommand(tool, self.direct) }
        case .surface:
            let lastPoint = surface.touches.count == 1 ? surface.touches.first : nil
            surface.touches = points
            if points.count > 1 { canToggleRail = false }
            let onRail = mode == .pad && (surface.fullScroll || surface.rail.insetBy(dx: -1, dy: -2).contains(anchor))
            if end, let lastPoint, lastPoint != location {
                let final = engine.update(points: [location], time: time, mode: mode == .reader ? .reader : .pointer, onRail: onRail)
                if !final.isEmpty { onOutput(final) }
            }
            let actions = engine.update(points: points, time: time, mode: mode == .reader ? .reader : .pointer, onRail: onRail)
            if !actions.isEmpty { onOutput(actions) }
            if end && canToggleRail && travel <= 3 && time - downTime < 0.38 {
                surface.fullScroll.toggle()
            }
        }
        drawState()
    }
}
