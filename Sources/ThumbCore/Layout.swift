import CoreGraphics
import Foundation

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
        let x = side == .left ? area.minX + inset : area.maxX - inset - size.width
        let y = min(area.maxY - size.height, area.minY + lift)
        return CGRect(origin: CGPoint(x: x, y: y), size: size).integral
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
        remainder.x += dx
        remainder.y += dy
        let x = Int32(remainder.x.rounded(.towardZero))
        let y = Int32(remainder.y.rounded(.towardZero))
        remainder.x -= CGFloat(x)
        remainder.y -= CGFloat(y)
        return (x, y)
    }
}
