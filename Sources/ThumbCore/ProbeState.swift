import Foundation

/// One-way reports from the separate, unprivileged test window. Only tagged
/// events delivered to that window are counted. No text is collected.
public struct ProbeState: Codable {
    public static let tag: Int64 = 0x5468756D62
    public var active = false
    public var interrupted = false
    public var center = CGPoint.zero    // AppKit screen coordinates
    public var moved = 0
    public var presses = 0
    public var releases = 0
    public var dragDistance: CGFloat = 0
    public var wheels = 0
    public var offset: CGFloat = 0
    public var pageDown = 0
    public var pageUp = 0
    public var keyDown = 0
    public var keyUp = 0
    public var zoom = 0
    public var modifierDown = 0
    public var modifierUp = 0
    public var safe: Bool { active && !interrupted }
    public init() {}
}
