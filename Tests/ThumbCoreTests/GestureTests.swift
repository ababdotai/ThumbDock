import CoreGraphics
import Foundation
import Testing
@testable import ThumbCore

private func p(_ x: CGFloat, _ y: CGFloat = 0) -> CGPoint {
    CGPoint(x: x, y: y)
}

private extension GestureEngine {
    @discardableResult
    func finger(_ point: CGPoint, _ time: TimeInterval, rail: Bool = false) -> [PadAction] {
        update(points: [point], time: time, mode: .pointer, onRail: rail)
    }

    @discardableResult
    func pair(_ a: CGPoint, _ b: CGPoint, _ time: TimeInterval) -> [PadAction] {
        update(points: [a, b], time: time, mode: .pointer)
    }

    @discardableResult
    func lift(_ time: TimeInterval, mode: PadMode = .pointer) -> [PadAction] {
        update(points: [], time: time, mode: mode)
    }

    @discardableResult
    func reader(_ point: CGPoint, _ time: TimeInterval) -> [PadAction] {
        update(points: [point], time: time, mode: .reader)
    }
}

private extension Array where Element == PadAction {
    var move: CGPoint? {
        guard count == 1, case let .move(x,y) = first else { return nil }
        return p(x,y)
    }
    var wheel: CGPoint? {
        guard count == 1, case let .scroll(x,y) = first else { return nil }
        return p(x,y)
    }
}

struct GestureTests {
    @Test func tapToleranceAndDoubleClick() {
        let pad = GestureEngine()
        pad.finger(p(50), 0)
        #expect(pad.finger(p(51, 2), 0.02).isEmpty)
        #expect(pad.lift(0.05) == [.click(count: 1)])
        pad.finger(p(55), 0.12)
        #expect(pad.lift(0.17) == [.click(count: 2)])
        pad.finger(p(55), 0.19)
        #expect(pad.lift(0.21) == [.click(count: 1)])
        pad.finger(p(95), 0.22)
        #expect(pad.lift(0.25) == [.click(count: 1)])
        pad.finger(p(95), 0.65)
        #expect(pad.lift(0.68) == [.click(count: 1)])
        #expect(!pad.needsTick && !pad.isActive)
    }

    @Test func slowMovementSkipsTapSlop() throws {
        let pad = GestureEngine()
        pad.finger(.zero, 0)
        #expect(pad.finger(p(3), 0.05).isEmpty)
        let first = try #require(pad.finger(p(3.25), 0.06).move)
        #expect(first.x > 0 && first.x <= 0.25)
        let next = try #require(pad.finger(p(3.75, 0.5), 0.08).move)
        #expect(abs(next.x - 0.36) < 0.001 && next.y == next.x)
        #expect(pad.lift(0.1).isEmpty)
        #expect(pad.tick(time: 0.12).isEmpty && !pad.needsTick)
    }

    @Test(arguments: [60, 120])
    func fastSwipeCanCrossDisplay(_ hz: Int) throws {
        let pad = GestureEngine()
        pad.acceleration = 1
        let steps = hz / 6
        pad.finger(.zero, 0)
        var travel: CGFloat = 0
        for i in 1...steps {
            let delta = try #require(pad.finger(p(-200 * CGFloat(i) / CGFloat(steps)), Double(i) / Double(hz)).move)
            #expect(delta.x < 0 && delta.y == 0)
            travel += abs(delta.x)
        }
        #expect(travel >= 2064)
        #expect(pad.lift(0.2).isEmpty)
        #expect(!pad.needsTick)
    }

    @Test func speedMultipliers() throws {
        func travel(_ speed: CGFloat) throws -> (CGFloat, CGFloat) {
            let pad = GestureEngine()
            pad.pointerSpeed = speed
            pad.scrollSpeed = speed
            pad.finger(.zero, 0)
            let motion = try #require(pad.finger(p(18, 8), 0.08).move)
            pad.lift(0.10)
            pad.finger(.zero, 1, rail: true)
            let pan = try #require(pad.finger(p(10, 15), 1.1).wheel)
            return (motion.x, pan.y)
        }
        let low = try travel(0.5)
        let high = try travel(1.5)
        #expect(abs(high.0 - 3 * low.0) < 0.001)
        #expect(abs(high.1 - 3 * low.1) < 0.001)
    }

    @Test func holdDoesNotReplayJitter() throws {
        let pad = GestureEngine()
        pad.finger(.zero, 0)
        #expect(pad.needsTick)
        #expect(pad.tick(time: 0.37).isEmpty)
        pad.finger(p(2.8), 0.374)
        #expect(pad.tick(time: 0.39) == [.dragStart])
        #expect(pad.isDragging && !pad.needsTick)
        #expect(pad.finger(p(2.8), 0.4).isEmpty)
        let delta = try #require(pad.finger(p(3.3), 0.41).move)
        #expect(delta.x > 0 && delta.x < 1)
        #expect(pad.lift(0.5) == [.dragEnd])
        #expect(!pad.isDragging && !pad.isActive)
        #expect(pad.cancel().isEmpty)
    }

    @Test func lateFirstMovementSuppliesDragStart() {
        let pad = GestureEngine()
        pad.finger(p(30), 1)
        let events = pad.finger(p(46), 1.43)
        #expect(events.first == .dragStart)
        #expect(events.count == 2)
        #expect(pad.cancel() == [.dragEnd])
        #expect(pad.cancel().isEmpty)
        #expect(pad.lift(1.46).isEmpty)
    }

    @Test func dragReleasesWhenSecondFingerArrives() {
        let pad = GestureEngine()
        pad.finger(.zero, 0)
        #expect(pad.tick(time: 0.39) == [.dragStart])
        #expect(pad.pair(.zero, p(30), 0.4) == [.dragEnd])
        #expect(!pad.isDragging)
        #expect(pad.lift(0.41).isEmpty)
    }

    @Test func blockedAndInvalidContactsReleaseDrag() {
        for points in [[p(0),p(8),p(16)], [p(.nan)], [p(0, .infinity)]] {
            let pad = GestureEngine()
            pad.finger(.zero, 0)
            #expect(pad.tick(time: 0.4) == [.dragStart])
            #expect(pad.update(points: points, time: 0.42, mode: .pointer) == [.dragEnd])
            #expect(pad.finger(p(20), 0.48).isEmpty)
            #expect(pad.lift(0.51).isEmpty)
            #expect(!pad.isActive && !pad.needsTick)
        }
    }

    @Test func interruptedGestures() {
        let pad = GestureEngine()
        pad.finger(.zero, 0)
        #expect(pad.tick(time: 0.39) == [.dragStart])
        #expect(pad.reader(p(10), 0.42) == [.dragEnd])
        #expect(pad.lift(0.43, mode: .reader).isEmpty)
        pad.finger(.zero, 1)
        #expect(pad.tick(time: 1.4) == [.dragStart])
        #expect(pad.tick(time: .nan) == [.dragEnd])
        #expect(!pad.needsTick && !pad.isActive)
    }

    @Test func railIsLockedAtTouchDownAndCannotClick() throws {
        let pad = GestureEngine()
        pad.finger(.zero, 0, rail: true)
        #expect(!pad.needsTick)
        #expect(pad.lift(0.1).isEmpty)
        pad.finger(p(20), 0.2, rail: true)
        let wheel = try #require(pad.finger(p(-10, 10), 0.25).wheel)
        #expect(wheel.x < 0 && wheel.y < 0)
        pad.lift(0.4)
        #expect(!pad.needsTick)
        pad.finger(.zero, 1)
        #expect(pad.finger(p(20), 1.05, rail: true).move != nil)
    }

    @Test func panStopsOnNewTouchOrLongPause() throws {
        func flick() -> GestureEngine {
            let pad = GestureEngine()
            pad.finger(.zero, 0, rail: true)
            pad.finger(p(0, 35), 0.035)
            pad.lift(0.04)
            return pad
        }
        let pad = flick()
        #expect(pad.needsTick && !pad.isActive)
        let first = try #require(pad.tick(time: 0.05).wheel)
        let second = try #require(pad.tick(time: 0.06).wheel)
        #expect(first.y < second.y && second.y < 0)
        pad.finger(.zero, 0.07, rail: true)
        #expect(!pad.needsTick && pad.tick(time: 0.08).isEmpty)
        #expect(pad.lift(0.09).isEmpty)
        let braking = flick()
        braking.finger(.zero, 0.07)
        #expect(braking.lift(0.10).isEmpty && !braking.needsTick)
        let paused = flick()
        #expect(paused.tick(time: 1).isEmpty && !paused.needsTick)
        let cancelled = flick()
        #expect(cancelled.cancel().isEmpty)
        #expect(!cancelled.needsTick && cancelled.tick(time: 0.05).isEmpty)
    }

    @Test func coastTravelIndependentOfFrameRate() throws {
        func travel(hz: Int) throws -> CGFloat {
            let pad = GestureEngine()
            pad.finger(.zero, 0, rail: true)
            pad.finger(p(0, -30), 0.03)
            pad.lift(0.04)
            var y: CGFloat = 0
            for step in 1...(2 * hz) where pad.needsTick {
                let wheel = try #require(pad.tick(time: 0.04 + Double(step) / Double(hz)).wheel)
                #expect(wheel.y > 0 && wheel.x == 0)
                y += wheel.y
            }
            #expect(!pad.needsTick)
            return y
        }
        let slow = try travel(hz: 60)
        let fast = try travel(hz: 120)
        #expect(slow > 0 && abs(fast - slow) < 0.2)
    }

    @Test func rightTapCanLiftTogetherOrStaggered() {
        let pad = GestureEngine()
        pad.pair(.zero, p(55), 0)
        #expect(pad.lift(0.1) == [.rightClick] && !pad.needsTick)
        #expect(pad.tick(time: 0.19).isEmpty)
        pad.finger(.zero, 0.3)
        pad.pair(.zero, p(55), 0.33)
        #expect(pad.finger(p(55), 0.37).isEmpty)
        #expect(pad.lift(0.4).isEmpty)
        #expect(pad.tick(time: 0.9).isEmpty && !pad.needsTick)
        pad.pair(.zero, p(55), 0.6)
        pad.finger(p(55), 0.67)
        pad.finger(p(66), 0.69)
        #expect(pad.lift(0.72).isEmpty)
    }

    @Test func panLocksAndWaitsForBothFingersToLift() throws {
        let pad = GestureEngine()
        pad.pair(.zero, p(50), 0)
        let wheel = try #require(pad.pair(p(60, 20), p(10, 20), 0.03).wheel)
        #expect(wheel.x > 0 && wheel.y < 0)
        #expect(pad.pair(p(110, 30), p(0, 30), 0.05).wheel != nil)
        #expect(pad.finger(p(110, 30), 0.055).isEmpty)
        #expect(!pad.needsTick && pad.tick(time: 0.065).isEmpty)
        #expect(pad.lift(0.07).isEmpty)
        #expect(pad.needsTick)
        #expect(pad.tick(time: 0.08).wheel != nil)
        _ = pad.cancel()
        pad.pair(.zero, p(50), 1)
        pad.pair(p(60, 20), p(10, 20), 1.03)
        pad.finger(p(60, 20), 1.04)
        #expect(pad.lift(1.2).isEmpty && !pad.needsTick)
    }

    @Test func pinchLocksAndDoesNotClickOnLift() {
        let pad = GestureEngine()
        pad.pair(p(-25), p(25), 0)
        #expect(pad.pair(p(26), p(-26), 0.02).isEmpty)
        #expect(pad.pair(p(-30), p(30), 0.04) == [.zoomIn])
        #expect(pad.pair(p(-30, 12), p(30, 12), 0.06).isEmpty)
        #expect(pad.pair(p(-24, 12), p(24, 12), 0.08) == [.zoomOut])
        #expect(pad.finger(p(24, 12), 0.09).isEmpty)
        #expect(pad.lift(0.11).isEmpty && !pad.needsTick)
    }

    @Test func stationaryPinchDoesNotQueueMoreZoomSteps() {
        let pad = GestureEngine()
        pad.pair(p(-10), p(10), 0)
        let burst = pad.pair(p(-60), p(60), 0.02)
        #expect(burst.count == 3 && burst.allSatisfy { $0 == .zoomIn })
        #expect(pad.pair(p(-60), p(60), 0.04).isEmpty)
        #expect(pad.pair(p(-10), p(10), 0.06).count == 3)
        #expect(pad.pair(p(-10), p(10), 0.08).isEmpty)
    }

    @Test func readerVelocityAndImmediateStop() throws {
        let pad = GestureEngine()
        pad.reader(p(60, 65), 0)
        pad.reader(p(60, 85), 0.01)
        #expect(pad.readingOffset == p(0, 20))
        let slow = try #require(pad.tick(time: 0.02).wheel)
        pad.reader(p(60, 125), 0.023)
        let fast = try #require(pad.tick(time: 0.03).wheel)
        #expect(fast.y < slow.y && slow.y < 0 && fast.x == 0)
        pad.reader(p(60, 69), 0.035)
        #expect(!pad.needsTick && pad.tick(time: 0.04).isEmpty)
        pad.reader(p(60, 30), 0.05)
        let reverse = try #require(pad.tick(time: 0.06).wheel)
        #expect(reverse.y > 0)
        #expect(pad.lift(0.07, mode: .reader).isEmpty)
        #expect(pad.readingOffset == .zero)
        #expect(!pad.needsTick && pad.tick(time: 0.08).isEmpty)
    }

    @Test func horizontalPreviewMatchesRelease() {
        let pad = GestureEngine()
        pad.reader(.zero, 0)
        pad.reader(p(12, 1), 0.01)
        #expect(pad.isNavigating && pad.pendingNavigation == nil)
        pad.reader(p(32, 3), 0.02)
        #expect(pad.pendingNavigation == .forward)
        pad.reader(p(20, 2), 0.03)
        #expect(pad.pendingNavigation == nil)
        pad.reader(p(-48, 5), 0.04)
        #expect(pad.pendingNavigation == .back)
        #expect(pad.lift(0.05, mode: .reader) == [.back])
        #expect(pad.pendingNavigation == nil && !pad.isNavigating)
    }

    @Test func verticalReadDoesNotPreviewNavigation() {
        let pad = GestureEngine()
        pad.reader(.zero, 0)
        pad.reader(p(4, 25), 0.01)
        pad.reader(p(85, 25), 0.02)
        #expect(pad.needsTick && !pad.isNavigating && pad.pendingNavigation == nil)
        #expect(pad.lift(0.03, mode: .reader).isEmpty)
        pad.reader(.zero, 0.04)
        pad.reader(p(-45), 0.05)
        #expect(pad.pendingNavigation == .back)
        #expect(pad.cancel().isEmpty && pad.pendingNavigation == nil)
    }

    @Test func readerTapAndHorizontalNavigation() {
        let pad = GestureEngine()
        pad.reader(.zero, 0)
        #expect(pad.lift(0.1, mode: .reader) == [.pageDown])
        pad.reader(.zero, 0.2)
        pad.reader(p(-40, 3), 0.25)
        #expect(!pad.needsTick)
        #expect(pad.lift(0.3, mode: .reader) == [.back])
        pad.reader(.zero, 0.4)
        pad.reader(p(50), 0.45)
        #expect(pad.lift(0.5, mode: .reader) == [.forward])
        pad.reader(.zero, 0.6)
        pad.reader(p(25), 0.65)
        #expect(pad.lift(0.7, mode: .reader).isEmpty)
        pad.reader(.zero, 0.8)
        #expect(pad.lift(1.3, mode: .reader).isEmpty)
    }
}

@Test(arguments: [0.4, 1.0, 1.8])
func precisionAndPointerExtremes(_ value: Double) throws {
    let engine = GestureEngine()
    for gain in [1.0, 0.24] {
        engine.pointerSpeed = DockLimits.pointer(value) * gain
        engine.finger(.zero, 0)
        let delta = try #require(engine.finger(p(4), 0.1).move)
        #expect(abs(delta.x - 0.72*value*gain) < 0.001)
        _ = engine.cancel()
    }
}

@Test func tapThenDragWithoutDoubleClick() throws {
    let pad = GestureEngine()
    pad.finger(p(55), 0)
    #expect(pad.lift(0.05) == [.click(count: 1)])
    #expect(pad.finger(p(58), 0.16).isEmpty)
    #expect(pad.finger(p(59), 0.17).isEmpty)
    let start = pad.finger(p(70), 0.36)
    #expect(start.count == 2 && start.first == .dragStart && pad.isDragging)
    #expect(try #require(Array(start.dropFirst()).move).x > 0)
    #expect(pad.lift(0.43) == [.dragEnd])
    #expect(pad.cancel().isEmpty && pad.tick(time: 0.9).isEmpty)
}

@Test func doubleTapHoldAndInterruption() {
    let pad = GestureEngine()
    pad.finger(.zero, 0)
    pad.lift(0.06)
    pad.finger(p(2), 0.13)
    #expect(pad.tick(time: 0.25).isEmpty)
    #expect(pad.tick(time: 0.35).isEmpty)
    #expect(pad.finger(p(14), 0.36).first == .dragStart)
    #expect(pad.pair(p(2),p(30),0.37) == [.dragEnd])
    #expect(pad.lift(0.4).isEmpty)
    #expect(!pad.isDragging && !pad.needsTick)
}

@Test func tapThenScrollOrDistantMotionDoesNotGrab() {
    for (dt, x, rail) in [(0.10, 0.0, true),(0.56, 0.0, false),(0.10, 80.0, false)] {
        let pad = GestureEngine()
        pad.finger(.zero, 0)
        pad.lift(0.05)
        pad.finger(p(x), dt, rail: rail)
        let output = pad.finger(p(x, 20), dt+0.03, rail: rail)
        #expect(!pad.isDragging && (rail ? output.wheel != nil : output.move != nil))
        #expect(!pad.cancel().contains(.dragEnd))
    }
}

@Test func accelerationAndReversal() throws {
    var distances: [CGFloat] = []
    for value in [0.0, DockLimits.defaultAcceleration, 1.0] {
        let pad = GestureEngine()
        pad.acceleration = value
        pad.finger(.zero, 0)
        let fast = try #require(pad.finger(p(27), 0.016).move)
        distances.append(fast.x)
        let correction = try #require(pad.finger(p(26), 0.028).move)
        #expect(abs(correction.x + 0.72) < 0.0001)
        #expect(pad.lift(0.04).isEmpty && !pad.needsTick)
    }
    #expect(abs(distances[0] - 24*0.72) < 0.001)
    #expect(distances[1] > distances[0] && distances[1] < 0.5*distances[2])
    #expect(DockLimits.acceleration(-1) == 0 && DockLimits.acceleration(2) == 1)
    #expect(DockLimits.acceleration(.nan) == DockLimits.defaultAcceleration)
    #expect(DockLimits.scale(-1) == 0.75 && DockLimits.scale(99) == 1.5 && DockLimits.scale(.infinity) == 1)
}

@Test func fullSizeBaseline() {
    #expect(DockLimits.layoutScale(1) == 1.25)
    #expect(DockLimits.layoutScale(0.80) == 1.0)
    #expect(DockLimits.layoutScale(.nan) == 1.25)
}

@Test func singlePairFiresOnLiftBeforeAnImmediateNewTouch() {
    let pad = GestureEngine()
    pad.pair(.zero, p(38), 0)
    #expect(pad.lift(0.04) == [.rightClick])
    pad.finger(p(60), 0.07)
    #expect(pad.finger(p(82), 0.10).move != nil)
    #expect(pad.lift(0.13).isEmpty)
    #expect(pad.tick(time: 0.15).isEmpty)
    #expect(pad.tick(time: 0.37).isEmpty)
    #expect(!pad.needsTick && pad.tick(time: 0.48).isEmpty)
}

@Test func twoFingerTapToleratesLandingDriftAndStaggeredLift() {
    let pad = GestureEngine()
    pad.finger(p(10), 0)
    pad.finger(p(14), 0.025)
    pad.pair(p(15), p(75), 0.05)
    #expect(pad.pair(p(17,4),p(83,4),0.085).isEmpty)
    pad.finger(p(83,4), 0.10)
    pad.finger(p(86,5), 0.13)
    #expect(pad.lift(0.15) == [.rightClick])
    pad.finger(p(10), 0.8)
    pad.finger(p(30), 0.83)
    pad.pair(p(30), p(85), 0.85)
    #expect(pad.lift(0.9).isEmpty)
}

@Test func cancelledOrPanningSecondPairNeverPostsAStaleMenu() {
    let pad = GestureEngine()
    pad.pair(.zero, p(38), 0)
    pad.lift(0.05)
    pad.pair(.zero,p(40),0.12)
    #expect(pad.pair(p(0,22),p(40,22),0.18).wheel != nil)
    #expect(pad.lift(0.36).isEmpty && pad.tick(time: 0.75).isEmpty)
    pad.pair(.zero,p(30),1)
    pad.lift(1.04)
    #expect(pad.cancel().isEmpty && pad.tick(time: 2).isEmpty)
}

@Test func fastSwipeFollowingTapIsNeverDrag() {
    for delay in [0.01,0.06,0.12,0.17] {
        let pad = GestureEngine()
        pad.finger(.zero, 0)
        pad.lift(0.05)
        pad.finger(.zero, 0.12)
        #expect(pad.finger(p(16),0.12+delay).move != nil)
        #expect(pad.tick(time: 0.72).isEmpty && !pad.isDragging)
        #expect(pad.lift(0.78).isEmpty)
    }
}

@Test func secondPressJitterAndReleaseOnlyDoubleClicks() {
    let pad = GestureEngine()
    pad.finger(.zero,0); pad.lift(0.05)
    pad.finger(p(2),0.10)
    #expect(pad.finger(p(6),0.19).isEmpty)
    #expect(pad.tick(time: 0.34).isEmpty)
    #expect(pad.lift(0.36) == [.click(count: 2)])
}

@Test func disablingTapDragStillAllowsOrdinaryLongHold() {
    let pad = GestureEngine()
    pad.doubleTapDrag = false
    pad.finger(.zero,0); pad.lift(0.04)
    pad.finger(.zero,0.10)
    #expect(pad.finger(p(15),0.31).move != nil)
    #expect(pad.lift(0.4).isEmpty)
    pad.finger(.zero,1)
    #expect(pad.tick(time: 1.40) == [.dragStart])
    #expect(pad.lift(1.45) == [.dragEnd])
}

@Test func restingInMenuCannotDragOrDoubleClick() {
    let pad = GestureEngine()
    pad.navigatingMenu = true
    pad.finger(.zero,0)
    #expect(!pad.needsTick && pad.tick(time: 0.50).isEmpty)
    #expect(pad.finger(p(20),0.60).move != nil)
    #expect(pad.lift(0.63).isEmpty)
    for start in [1.0, 1.12] {
        pad.finger(.zero,start)
        #expect(pad.lift(start+0.055) == [.click(count: 1)])
    }
}
