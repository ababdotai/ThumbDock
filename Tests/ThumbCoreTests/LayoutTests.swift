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
