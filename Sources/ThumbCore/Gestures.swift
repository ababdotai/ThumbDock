import Foundation
import CoreGraphics

public enum PadMode: Equatable { case pointer, reader }

public enum PadAction: Equatable {
    /// AppKit 坐标系，向上为正。dragStart 和 dragEnd 之间的 move 是拖动。
    case move(dx: CGFloat, dy: CGFloat)
    /// 每次只发一对按下和抬起，count 是这次点击的 clickState。
    case click(count: Int), rightClick, dragStart, dragEnd
    /// Quartz 像素滚动量，向上阅读为正。调用端应保留小数余量。
    case scroll(dx: CGFloat, dy: CGFloat)
    case zoomIn, zoomOut, back, forward, pageDown
}

/// 一个操作区用一个实例。输入完整的当前触点快照，时间以单调时钟秒为单位。
/// 只在 needsTick 时按显示刷新率调用 tick。失焦、中断、收起时务必转发 cancel 的输出。
public final class GestureEngine {
    public var pointerSpeed: CGFloat = 1
    public var acceleration = DockLimits.defaultAcceleration
    public var scrollSpeed: CGFloat = 1
    public var doubleTapInterval: TimeInterval = 0.36
    public var doubleTapDrag = true
    public var navigatingMenu = false
    public var isDragging: Bool { phase == .dragging }
    public var isActive: Bool { phase != .idle }
    public private(set) var readingOffset: CGPoint = .zero
    public var isNavigating: Bool { phase == .navigating }
    /// 预览和抬指采用同一方向锁与阈值，竖向阅读中斜滑不会误报为返回。
    public var pendingNavigation: PadAction? {
        guard isNavigating, abs(readingOffset.x) >= max(32, abs(readingOffset.y) * 1.2) else { return nil }
        return readingOffset.x < 0 ? .back : .forward
    }
    public var needsTick: Bool {
        momentum != nil || (phase == .pending && holdToDrag) || readerMoving
    }

    private enum Phase {
        case idle, pending, moving, dragging, scrolling, reading, navigating
        case twoPending, panning, pinching, finishingTap, finishingPan, blocked
    }

    private var phase: Phase = .idle
    private var mode: PadMode = .pointer
    private var rail = false
    private var stoppedMomentum = false
    private var holdToDrag: Bool { mode == .pointer && !rail && !navigatingMenu }
    private let holdDelay = 0.38
    private let tapSlop: CGFloat = 3
    private var origin: CGPoint = .zero
    private var started: TimeInterval = 0
    private var last: CGPoint = .zero
    private var sampled: TimeInterval = 0
    private var lastTap: (point: CGPoint, time: TimeInterval)?
    private var secondContact = false
    private var mayGrabOnSecond = false
    private var lastSecondary: (center: CGPoint, time: TimeInterval)?
    private var firstTravel: CGFloat = 0
    private var repeatedPair = false
    private var lastStep = CGPoint.zero
    private var speed: CGFloat = 0
    private var gap: CGFloat = 0
    private var mayRightClick = false
    private var velocity: CGPoint = .zero
    private var momentum: (velocity: CGPoint, time: TimeInterval)?
    private var readAt: TimeInterval = 0
    private var readerMoving: Bool { phase == .reading && abs(readingOffset.y) > 6 }

    public init() {}

    public func update(points: [CGPoint], time: TimeInterval, mode: PadMode,
                       onRail: Bool = false) -> [PadAction] {
        guard time.isFinite, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              points.count <= 2, !isActive || self.mode == mode else {
            let actions = cancel()
            if !points.isEmpty { phase = .blocked }
            return actions
        }
        guard let point = points.first else { return finish(at: time) }
        if phase == .idle {
            firstTravel = 0
            repeatedPair = false
            stoppedMomentum = momentum != nil
            momentum = nil
            velocity = .zero
            speed = 0
            lastStep = .zero
            self.mode = mode
            rail = onRail
            started = time
            sampled = time
            last = point
            origin = point
            phase = .pending
            secondContact = false
            mayGrabOnSecond = false
            if holdToDrag, let tap = lastTap {
                secondContact = time >= tap.time && time - tap.time <= doubleTapInterval
                    && distance(tap.point, point) <= 26
                mayGrabOnSecond = secondContact && doubleTapDrag && time - tap.time <= 0.30
                    && distance(tap.point, point) <= 16
            }
            lastTap = nil
        }
        if phase == .blocked { return [] }
        if points.count == 2 {
            return twoFingers(point, points[1], time: time)
        }

        // 抬起双指通常相差一两帧，余下的一指不能突然移动光标或触发单击。
        switch phase {
        case .twoPending:
            phase = .finishingTap
            last = point
            return []
        case .finishingTap:
            if distance(point, last) > 8 { phase = .blocked }
            return []
        case .panning:
            // 仅在最后一指抬起时启动惯性。留下一指停住时自然耗尽速度。
            phase = .finishingPan
            return []
        case .finishingPan:
            return []
        case .pinching:
            phase = .blocked
            return []
        default:
            break
        }

        let displacement = delta(point, origin)
        firstTravel = max(firstTravel, length(displacement))
        if mode == .reader && !rail {
            let wasMoving = readerMoving
            readingOffset = displacement
            if phase == .pending {
                if abs(displacement.x) > max(9, abs(displacement.y) * 1.2) {
                    phase = .navigating
                } else if abs(displacement.y) > 6 {
                    phase = .reading
                }
            }
            if readerMoving && !wasMoving { readAt = time }
            return []
        }

        // A fast swipe immediately after a tap is a reposition, not a grab.
        // Require both a settled second contact and deliberate movement.
        let slop: CGFloat = mayGrabOnSecond ? 5 : tapSlop
        let secondDrag = phase == .pending && mayGrabOnSecond &&
            time - started >= 0.18 && length(displacement) > slop
        var actions = beginDragIfHeld(time, moved: secondDrag)
        if !actions.isEmpty && length(displacement) <= slop {
            last = point
            return actions
        }
        var distanceForSpeed: CGFloat?
        if phase == .pending || secondDrag {
            let travel = length(displacement)
            guard travel > slop else {
                // 长按进入拖动后从最后一个真实位置开始，避免补走抖动。
                last = point
                return []
            }
            if !secondDrag { phase = rail ? .scrolling : .moving }
            lastTap = nil
            // 首帧只移动越过点击容差的部分。加速仍按完整行程估速。
            let fraction = slop / travel
            last = CGPoint(x: origin.x + displacement.x * fraction,
                           y: origin.y + displacement.y * fraction)
            distanceForSpeed = travel
        }
        if phase == .scrolling { return pan(to: point, time: time) }
        let step = delta(point, last)
        if step != .zero {
            let dt = max(1 / 240.0, time - sampled)
            let instantaneous = (distanceForSpeed ?? length(step)) / dt
            // Drop stored speed immediately on reversal or a pause. Only
            // smooth acceleration, never the pointer position or release.
            if lastStep.x*step.x + lastStep.y*step.y < 0 || dt > 0.08 { speed = 0 }
            lastStep = step
            let weight = speed == 0 || instantaneous < speed ? 1 : 1 - exp(-dt / 0.024)
            speed += (instantaneous - speed) * weight
            let s = min(1, max(0, (speed - 150) / 1000))
            let boost = DockLimits.acceleration(acceleration) * (isDragging ? 5 : 12)
            let gain = (0.72 + boost * s * s * (3 - 2 * s)) * pointerSpeed
            actions.append(.move(dx: step.x * gain, dy: step.y * gain))
            last = point
            sampled = time
        }
        return actions
    }

    private func beginDragIfHeld(_ time: TimeInterval, moved: Bool = false) -> [PadAction] {
        guard phase == .pending, holdToDrag,
              moved || time - started >= holdDelay else { return [] }
        phase = .dragging
        lastTap = nil
        if !moved { sampled = max(started, time - 1.0 / 60) }
        return [.dragStart]
    }

    private func twoFingers(_ a: CGPoint, _ b: CGPoint, time: TimeInterval) -> [PadAction] {
        let center = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        let span = max(16, distance(a, b))
        switch phase {
        case .twoPending:
            // 方向锁定后不再切换，防止斜向滚动夹杂缩放快捷键。
            let translation = distance(center, origin)
            if abs(span - gap) > 10 { mayRightClick = false }
            // Do not lock into a pinch on tremor that cannot even produce
            // one zoom step. A deliberate pinch still wins over translation.
            if abs(span - gap) > max(7, translation * 1.25) &&
                (span >= gap * 1.18 || span <= gap / 1.18) {
                phase = .pinching
            } else if translation > 7 {
                phase = .panning
            } else { return [] }
        case .pinching, .panning:
            break
        case .finishingTap, .finishingPan:
            phase = .blocked
            return []
        default:
            let release = isDragging
            let earlyDrift = phase == .moving && time - started <= 0.12 && firstTravel <= 8
            mayRightClick = mode == .pointer && (phase == .pending || earlyDrift)
            if let lastSecondary {
                let interval = started - lastSecondary.time
                repeatedPair = interval >= 0 && interval <= min(0.45, max(0.25, doubleTapInterval))
                    && distance(lastSecondary.center, center) <= 42
            }
            lastSecondary = nil
            phase = .twoPending
            readingOffset = .zero
            velocity = .zero
            lastTap = nil
            origin = center
            last = center
            sampled = time
            gap = span
            return release ? [.dragEnd] : []
        }
        if phase == .panning { return pan(to: center, time: time) }
        // 分档发出通用缩放命令。保留档内余量，手指在边界附近抖动时不会反复触发。
        var actions: [PadAction] = []
        while span >= gap * 1.18 && actions.count < 3 {
            actions.append(.zoomIn)
            gap *= 1.18
        }
        while span <= gap / 1.18 && actions.count < 3 {
            actions.append(.zoomOut)
            gap /= 1.18
        }
        // 单帧跨度过大时丢弃超过限额的整档，静止触点不能继续发缩放命令。
        if actions.count == 3 && (span >= gap * 1.18 || span <= gap / 1.18) { gap = span }
        return actions
    }

    private func pan(to point: CGPoint, time: TimeInterval) -> [PadAction] {
        let step = delta(point, last)
        guard step != .zero else { return [] }
        let pixels = CGPoint(x: step.x * 2.2 * scrollSpeed, y: -step.y * 2.2 * scrollSpeed)
        let dt = max(1 / 240.0, time - sampled)
        let reverses = velocity.x * pixels.x + velocity.y * pixels.y < 0
        let alpha = velocity == .zero || reverses ? 1 : 1 - exp(-dt / 0.035)
        velocity.x += (pixels.x / dt - velocity.x) * alpha
        velocity.y += (pixels.y / dt - velocity.y) * alpha
        sampled = time
        last = point
        return [.scroll(dx: pixels.x, dy: pixels.y)]
    }

    private func startCoasting(at time: TimeInterval) {
        let pause = max(0, time - sampled)
        let speed = length(velocity)
        guard pause < 0.08, speed > 150 else { return }
        let gain = min(0.84, 4400 / speed) * exp(-pause / 0.08)
        momentum = (CGPoint(x: velocity.x * gain, y: velocity.y * gain), time)
    }

    private func finish(at time: TimeInterval) -> [PadAction] {
        defer {
            phase = .idle
            readingOffset = .zero
        }
        switch phase {
        case .pending where time - started < holdDelay && !rail && !stoppedMomentum:
            if mode == .reader { return [.pageDown] }
            if navigatingMenu { return [.click(count: 1)] }
            if secondContact { return [.click(count: 2)] }
            lastTap = (origin, time)
            return [.click(count: 1)]
        case .dragging:
            return [.dragEnd]
        case .twoPending, .finishingTap:
            guard mayRightClick && time - started < holdDelay else { return [] }
            // Dispatch on lift, before the next contact can cancel the tap.
            // Suppress the second pair of a double tap, not the first.
            if repeatedPair { return [] }
            lastSecondary = (origin, time)
            return [.rightClick]
        case .panning, .finishingPan, .scrolling:
            startCoasting(at: time)
        case .navigating:
            return pendingNavigation.map { [$0] } ?? []
        default:
            break
        }
        return []
    }

    public func tick(time: TimeInterval) -> [PadAction] {
        guard time.isFinite else { return cancel() }
        if readerMoving {
            let dt = min(0.05, time - readAt)
            guard dt > 0 else { return [] }
            readAt = time
            let f = min(1, (abs(readingOffset.y) - 6) / 58)
            let rate = (50 + 1500 * f) * f * scrollSpeed
            return [.scroll(dx: 0, dy: (readingOffset.y > 0 ? -rate : rate) * dt)]
        }
        if let coast = momentum {
            let dt = time - coast.time
            guard dt > 0 else { return [] }
            guard dt < 0.15 else { momentum = nil; return [] }
            // 解析积分，60 Hz 和 120 Hz 使用同一减速曲线。
            let decay = exp(-dt / 0.20)
            let v = coast.velocity
            let next = CGPoint(x: v.x * decay, y: v.y * decay)
            momentum = length(next) > 12 ? (next, time) : nil
            let travel = 0.20 * (1 - decay)
            return [.scroll(dx: v.x * travel, dy: v.y * travel)]
        }
        return beginDragIfHeld(time)
    }

    public func cancel() -> [PadAction] {
        let release = isDragging
        phase = .idle
        readingOffset = .zero
        lastTap = nil
        momentum = nil
        lastSecondary = nil
        repeatedPair = false
        mayGrabOnSecond = false
        return release ? [.dragEnd] : []
    }

    private func delta(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: a.x - b.x, y: a.y - b.y)
    }
    private func length(_ point: CGPoint) -> CGFloat { hypot(point.x, point.y) }
    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { length(delta(a, b)) }
}
