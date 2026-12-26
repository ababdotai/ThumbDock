import CoreGraphics
import Foundation
import Testing
@testable import ThumbCore

@Test(arguments: Side.allCases)
func mirroredCorners(_ side: Side) {
    let start = CGPoint(x: 33, y: 32)
    func select(_ x: CGFloat, _ y: CGFloat) -> Choice? {
        Corner.choice(from: start, to: .init(x: 33 + side.sign * x, y: 32 + y), side: side)
    }
    #expect(select(0, 0) == nil)
    #expect(select(-54, 0) == nil)
    #expect(select(5, -25) == nil)
    #expect(select(35, 1) == .reader)
    #expect(select(40, 45) == .pad)
    #expect(select(2, 46) == .switchApp)
    let area = CGRect(x: -1500, y: 82, width: 1500, height: 1211)
    let frame = Corner.frame(inside: area, size: .init(width: 286, height: 268), side: side, inset: 12, lift: 10)
    #expect(area.contains(frame))
    #expect(frame.minY == 92)
    #expect(side == .left ? frame.minX == -1488 : frame.maxX == -12)
}

@Test func monitorGeometry() {
    let desktop = Desktop(primaryHeight: 1347, screens: [
        CGRect(x: 0, y: 0, width: 2064, height: 1347),
        CGRect(x: -1100, y: -400, width: 1100, height: 1000)])
    #expect(desktop.flip(.init(x: -10, y: 1348)) == CGPoint(x: -10, y: -1))
    #expect(desktop.clamp(.init(x: -20, y: 70)) == CGPoint(x: -20, y: 70))
    #expect(desktop.clamp(.init(x: -20, y: 1100)) == CGPoint(x: 0, y: 1100))
    #expect(desktop.clamp(.init(x: 2300, y: -50)) == CGPoint(x: 2063, y: 0))
}

@Test func slowScrollPrecision() {
    var wheel = WheelAccumulator()
    for _ in 0..<7 { #expect(wheel.add(dx: 0.125, dy: -0.125) == (0,0)) }
    #expect(wheel.add(dx: 0.125, dy: -0.125) == (1,-1))
}

@Test func monitorEdgesAndGaps() {
    let desktop = Desktop(primaryHeight: 900, screens: [
        CGRect(x: 0, y: 0, width: 1440, height: 900),
        CGRect(x: 1440, y: -500, width: 1920, height: 1080),
        CGRect(x: -1200, y: 250, width: 1200, height: 800)])
    for screen in desktop.screens {
        let center = CGPoint(x: screen.midX, y: screen.midY)
        #expect(desktop.flip(desktop.flip(center)) == center)
        #expect(desktop.clamp(center) == center)
    }
    #expect(desktop.clamp(.init(x: 1500, y: 780)) == .init(x: 1439, y: 780))
    #expect(desktop.clamp(.init(x: 2000, y: -600)) == .init(x: 2000, y: -500))
    #expect(desktop.clamp(.init(x: -80, y: 120)) == .init(x: 0, y: 120))
}

@Test func narrowScreenWithMaximumLift() {
    for side in Side.allCases {
        let safe = CGRect(x: -318, y: -110, width: 318, height: 300)
        let dock = Corner.frame(inside: safe, size: CGSize(width: 312, height: 272), side: side, inset: 10, lift: 160)
        #expect(safe.contains(dock))
    }
}

@Test func settingsAndScrollAreBounded() {
    #expect(DockLimits.sides(-1) == 0 && DockLimits.sides(3) == 0)
    #expect(DockLimits.sides(1) == 1 && DockLimits.sides(2) == 2)
    #expect(DockLimits.pointer(-3) == 0.4 && DockLimits.pointer(9) == 1.8)
    #expect(DockLimits.scroll(0.01) == 0.4 && DockLimits.scroll(30) == 2)
    #expect(DockLimits.scroll(.nan) == 1 && DockLimits.pointer(.infinity) == 1)
    #expect(DockLimits.lift(.nan) == 10 && DockLimits.lift(-10) == 4 && DockLimits.lift(500) == 160)
    var wheel = WheelAccumulator()
    #expect(wheel.add(dx: .nan, dy: 0) == (0,0))
    #expect(wheel.add(dx: 1e20, dy: -1e20) == (Int32.max,Int32.min))
    #expect(wheel.add(dx: 0, dy: 0) == (0,0))
}

@Test func transparencyNeverCreatesAnInvisibleHitTarget() {
    #expect(DockLimits.transparency(-1) == 0)
    #expect(DockLimits.transparency(.nan) == 0)
    #expect(DockLimits.transparency(0.45) == 0.45)
    #expect(DockLimits.transparency(1) == 0.85)
}
