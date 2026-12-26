import CoreGraphics
import Foundation

public enum DockLimits {
    public static let defaultAcceleration = 0.40
    public static func acceleration(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : defaultAcceleration
    }
    // This factor is relative to the original 312×272 design grid. UI percentages
    // use the new 390×340 baseline, independently of the 0.6 preference.
    public static let scaleRange = 0.75...1.5
    public static func scale(_ value: Double) -> Double {
        value.isFinite ? min(scaleRange.upperBound, max(scaleRange.lowerBound, value)) : 1
    }
    public static func layoutScale(_ value: Double) -> Double { 1.25 * scale(value) }
    public static let transparencyRange = 0.0...0.85
    public static func transparency(_ value: Double) -> Double {
        value.isFinite ? min(transparencyRange.upperBound, max(0, value)) : 0
    }
    public static func sides(_ value: Int) -> Int { (0...2).contains(value) ? value : 0 }
    public static func pointer(_ value: Double) -> Double { value.isFinite ? min(1.8, max(0.4, value)) : 1 }
    public static func scroll(_ value: Double) -> Double { value.isFinite ? min(2, max(0.4, value)) : 1 }
    public static func lift(_ value: Double) -> Double { value.isFinite ? min(160, max(4, value)) : 10 }
}

public enum Side: Int, CaseIterable {
    case left, right
    public var sign: CGFloat { self == .left ? 1 : -1 }
}

public enum Choice: Int, CaseIterable {
    case reader, pad, switchApp
}

public enum Corner {
    public static func choice(from anchor: CGPoint, to point: CGPoint, side: Side) -> Choice? {
        let x = (point.x - anchor.x) * side.sign
        let y = point.y - anchor.y
        guard hypot(x, y) >= 23, x >= -16, y >= -16 else { return nil }
        let angle = atan2(max(0, y), max(0, x)) * 180 / .pi
        if angle < 24 { return .reader }
        if angle > 66 { return .switchApp }
        return .pad
    }

    public static func frame(inside area: CGRect, size: CGSize, side: Side, inset: CGFloat, lift: CGFloat) -> CGRect {
        let gap = min(max(0, inset), max(0, area.width - size.width))
        let x = side == .left ? area.minX + gap : area.maxX - gap - size.width
        let y = min(area.maxY - size.height, area.minY + max(0, lift))
        return CGRect(origin: CGPoint(x: max(area.minX, x.rounded()), y: max(area.minY, y.rounded())), size: size)
    }
}

public struct Desktop {
    public var primaryHeight: CGFloat
    public var screens: [CGRect]  // Quartz global coordinates
    public init(primaryHeight: CGFloat, screens: [CGRect]) {
        self.primaryHeight = primaryHeight
        self.screens = screens
    }
    public func flip(_ point: CGPoint) -> CGPoint {
        .init(x: point.x, y: primaryHeight - point.y)
    }
    public func clamp(_ point: CGPoint) -> CGPoint {
        guard point.x.isFinite, point.y.isFinite else { return screens.first?.origin ?? .zero }
        if screens.contains(where: { $0.contains(point) }) { return point }
        var best = point, distance = CGFloat.infinity
        for frame in screens where !frame.isEmpty {
            let x = max(frame.minX, min(frame.maxX - 1, point.x))
            let y = max(frame.minY, min(frame.maxY - 1, point.y))
            let d = hypot(x - point.x, y - point.y)
            if d < distance {
                distance = d
                best = .init(x: x, y: y)
            }
        }
        return best
    }
}

/// Keep fractional wheel distances instead of rounding every slow frame to zero.
public struct WheelAccumulator {
    private var remainder = CGPoint.zero
    public init() {}
    public mutating func add(dx: CGFloat, dy: CGFloat) -> (x: Int32, y: Int32) {
        guard dx.isFinite, dy.isFinite else { remainder = .zero; return (0,0) }
        remainder.x = max(CGFloat(Int32.min), min(CGFloat(Int32.max), remainder.x + dx))
        remainder.y = max(CGFloat(Int32.min), min(CGFloat(Int32.max), remainder.y + dy))
        let x = Int32(remainder.x.rounded(.towardZero))
        let y = Int32(remainder.y.rounded(.towardZero))
        remainder.x -= CGFloat(x)
        remainder.y -= CGFloat(y)
        return (x, y)
    }
}
