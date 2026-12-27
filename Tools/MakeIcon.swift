// Run from the package root with swift Tools/MakeIcon.swift
import AppKit

private func ink(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

private func render(_ size: Int, units: CGFloat, draw: () -> Void) -> NSBitmapImageRep {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let context = NSGraphicsContext.current!.cgContext
    let scale = CGFloat(size) / units
    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: scale, y: -scale)
    context.clear(CGRect(x: 0, y: 0, width: units, height: units))
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return image
}

private extension NSBitmapImageRep {
    var png: Data { representation(using: .png, properties: [:])! }
}

private extension NSBezierPath {
    func fill(_ color: NSColor) { color.setFill(); fill() }
    func outline(_ width: CGFloat, _ color: NSColor) {
        lineWidth = width
        lineJoinStyle = .round
        lineCapStyle = .round
        color.setStroke()
        stroke()
    }

    func shade(_ colors: [NSColor], from start: NSPoint, to end: NSPoint) {
        NSGraphicsContext.saveGraphicsState()
        addClip()
        NSGradient(colors: colors)!.draw(from: start, to: end, options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
        NSGraphicsContext.restoreGraphicsState()
    }

}

/// Continuous outline for the pointing finger, curled fingers and thumb.
/// The fingertip sits at (0,0), shared by every representation and the menu.
private func touchHand(near p: CGPoint, scale: CGFloat) -> NSBezierPath {
    let hand = NSBezierPath()
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x:p.x + (0.883*x+0.469*y)*scale, y:p.y + (0.883*y-0.469*x)*scale)
    }
    func arc(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) {
        hand.curve(to:pt(x, y), controlPoint1:pt(a,b), controlPoint2:pt(c,d))
    }
    hand.move(to:pt(-42,232))
    hand.line(to:pt(-42,3))
    arc(42,3, -42,-55, 42,-55)
    hand.line(to:pt(42,129))
    arc(122,146, 64,99, 117,109)
    arc(195,177, 145,123, 190,138)
    arc(263,216, 224,160, 263,182)
    hand.line(to:pt(263,277))
    arc(245,366, 263,325, 258,342)
    arc(229,413, 236,384, 232,400)
    arc(207,431, 226,424, 220,431)
    hand.line(to:pt(35,431))
    arc(12,418, 24,431, 17,427)
    arc(-56,358, -3,393, -35,375)
    hand.line(to:pt(-164,241))
    arc(-107,182, -200,201, -152,142)
    hand.line(to:pt(-42,232))
    hand.close()
    return hand
}

private func drawAppIcon(small: Bool) {
    let context = NSGraphicsContext.current!.cgContext
    func shape(_ r: CGRect, _ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
    }
    func shadow(_ path: NSBezierPath, _ y: CGFloat, _ blur: CGFloat, _ color: NSColor) {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -y), blur: blur, color: color.cgColor)
        path.fill(ink(0x0F192F))
        context.restoreGState()
    }
    let tile = shape(CGRect(x:100,y:100,width:824,height:824),188)
    shadow(tile,11,24,ink(0x091526,0.25))
    tile.shade([ink(0x81DAFF),ink(0x368EF8),ink(0x1C54CA)],
               from:.init(x:294,y:100),to:.init(x:690,y:924))
    if !small { shape(tile.bounds.insetBy(dx:4,dy:4),184).outline(7,ink(0xFFFFFF,0.35)) }
    let shell = shape(CGRect(x:198,y:257,width:628,height:431),51)
    shadow(shell,14,30,ink(0x061F59,0.46))
    shell.fill(ink(0x070D1B))
    shell.outline(small ? 14 : 8,ink(0xDAEAFC))
    let glass = shape(CGRect(x:216,y:275,width:592,height:389),36)
    let touch = CGPoint(x:488,y:439)
    context.saveGState()
    glass.addClip()
    glass.shade([ink(0x0B1835),ink(0x040820),ink(0x040311)],
                from:.init(x:234,y:298),to:.init(x:793,y:640))
    // Soft folded bands of light cross the black glass behind the finger.
    for n in 0...1 {
        let wave = NSBezierPath()
        let d: CGFloat = CGFloat(n) * 56
        wave.move(to:.init(x:200,y:465+d))
        wave.curve(to:.init(x:835,y:307+d),controlPoint1:.init(x:449,y:774+d),controlPoint2:.init(x:675,y:236+d))
        wave.line(to:.init(x:835,y:700))
        wave.line(to:.init(x:200,y:700))
        wave.close()
        wave.shade(n == 0 ? [ink(0x00D2FA),ink(0x0345CF),ink(0x011346)] :
                              [ink(0x3878FB),ink(0x3E33C4),ink(0x1C1662)],
                   from:.init(x:514,y:468+d),to:.init(x:564,y:680+d))
    }
    NSGradient(colors:[ink(0x22CBFF,0.93),ink(0x006DFF,0.56),ink(0x114AFF,0)])!
        .draw(fromCenter:touch,radius:0,toCenter:touch,radius:211,options:[])
    func ripple(_ r:CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn:CGRect(x:touch.x-r,y:touch.y-r,width:r*2,height:r*2))
    }
    if !small {
        ripple(128).outline(8,ink(0x6CEAFF,0.6))
        ripple(94).fill(ink(0x55DFFF,0.15))
    }
    ripple(small ? 105 : 94).outline(small ? 32 : 15,ink(0xC1FAFF))
    context.restoreGState()
    let base = NSBezierPath()
    base.move(to:.init(x:150,y:674))
    base.line(to:.init(x:874,y:674))
    base.curve(to:.init(x:810,y:728),controlPoint1:.init(x:874,y:710),controlPoint2:.init(x:847,y:728))
    base.line(to:.init(x:214,y:728))
    base.curve(to:.init(x:150,y:674),controlPoint1:.init(x:177,y:728),controlPoint2:.init(x:150,y:710))
    base.close()
    shadow(base,14,16,ink(0x092963,0.34))
    base.shade([ink(0xFFFFFF),ink(0xEAF2FF),ink(0x94AED1)],from:.init(x:512,y:675),to:.init(x:512,y:729))
    if !small { shape(CGRect(x:442,y:675,width:140,height:13),6.5).fill(ink(0x8CA4BF)) }
    let hand = touchHand(near:touch,scale:0.96)
    shadow(hand,19,25,ink(0x050A22,0.44))
    hand.outline(small ? 45 : 25,ink(0x081530))
    hand.shade([ink(0xFFFFFF),ink(0xF4FAFF),ink(0xC0D9FF)],from:touch,to:.init(x:782,y:796))
    if !small { hand.outline(6,ink(0xFFFFFF)) }
}

private func drawMenuIcon() {
    let edge=NSBezierPath()
    edge.move(to:.init(x:4.3,y:13))
    edge.line(to:.init(x:1.75,y:13))
    edge.line(to:.init(x:1.75,y:4))
    edge.curve(to:.init(x:4,y:1.75),controlPoint1:.init(x:1.75,y:2.5),controlPoint2:.init(x:2.5,y:1.75))
    edge.line(to:.init(x:14,y:1.75))
    edge.curve(to:.init(x:16.25,y:4),controlPoint1:.init(x:15.5,y:1.75),controlPoint2:.init(x:16.25,y:2.5))
    edge.line(to:.init(x:16.25,y:6.4))
    edge.outline(1.55,.black)
    let hand = touchHand(near:.init(x:7.9,y:7.1),scale:0.024)
    hand.fill(.black)
    hand.outline(0.46,.black)
    let ring=NSBezierPath()
    ring.appendArc(withCenter:.init(x:7.9,y:7.1),radius:3.1,startAngle:138,endAngle:351)
    ring.outline(1.25,.black)
}

// Each modern ICNS entry consists of a four-byte type, a big-endian length, and PNG data.
private func chunk(_ type: String, _ data: Data) -> Data {
    let length = UInt32(data.count + 8).bigEndian
    return Data(type.utf8) + withUnsafeBytes(of: length) { Data($0) } + data
}

let resources = URL(fileURLWithPath: "Resources", isDirectory: true)
try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
var entries = Data()
for (type, pixels) in [("icp4", 16), ("ic11", 32), ("icp5", 32), ("ic12", 64), ("ic07", 128),
                       ("ic13", 256), ("ic08", 256), ("ic14", 512), ("ic09", 512), ("ic10", 1024)] {
    let image = render(pixels, units: 1024) { drawAppIcon(small: pixels <= 32) }
    entries.append(chunk(type, image.png))
    if let dir = ProcessInfo.processInfo.environment["THUMBDOCK_ICON_PREVIEWS"], ["ic08","icp5","icp4"].contains(type) {
        let url = URL(fileURLWithPath: dir).appendingPathComponent("icon-\(pixels).png")
        try image.png.write(to: url)
    }
}
try chunk("icns", entries).write(to: resources.appendingPathComponent("ThumbDock.icns"), options: .atomic)
for (file, pixels) in [("MenuIcon.png", 18), ("MenuIcon@2x.png", 36)] {
    let image = render(pixels, units: 18, draw: drawMenuIcon)
    try image.png.write(to: resources.appendingPathComponent(file), options: .atomic)
}
