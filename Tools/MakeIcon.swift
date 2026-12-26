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

private func drawAppIcon(small: Bool) {
    let context = NSGraphicsContext.current!.cgContext
    func shape(_ r: CGRect, _ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
    }
    func shadow(_ path: NSBezierPath, _ y: CGFloat, _ blur: CGFloat, _ color: NSColor) {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -y), blur: blur,
                          color: color.cgColor)
        path.fill(.white)
        context.restoreGState()
    }
    // Draw at every native size. The small glyph trades the fine edge for
    // a larger pointer silhouette and a simpler touch target.
    let tile = shape(CGRect(x: 100, y: 100, width: 824, height: 824), 188)
    shadow(tile, 11, 24, ink(0x08182A, 0.21))
    tile.shade([ink(0x6BBEFA), ink(0x2184EF), ink(0x0E60D3)],
               from: .init(x: 510, y: 100), to: .init(x: 510, y: 924))
    if !small {
        shape(tile.bounds.insetBy(dx: 4, dy: 4), 184).outline(7, ink(0xFFFFFF, 0.24))
    }
    let rim = shape(CGRect(x: 205, y: 287, width: 614, height: 452), 78)
    shadow(rim, 21, 37, ink(0x05326B, 0.31))
    rim.shade([ink(0xFFFFFF), ink(0xA7BFDF)], from: .init(x: 512, y: 578), to: .init(x: 512, y: 742))
    let trackpad = shape(CGRect(x: 208, y: 286, width: 608, height: 434), 76)
    trackpad.shade([ink(0xFFFFFF), ink(0xEFF5FE), ink(0xD9E5F6)],
                   from: .init(x: 512, y: 286), to: .init(x: 512, y: 721))
    if !small { trackpad.outline(5, ink(0xFFFFFF, 0.83)) }
    let point = CGPoint(x: 401, y: 419)
    let touch = NSBezierPath(ovalIn: CGRect(x: point.x-97, y: point.y-97, width: 194, height: 194))
    touch.fill(ink(0x2084F3, 0.13))
    touch.outline(small ? 34 : 15, ink(0x1D81EF, 0.86))
    let arrow = NSBezierPath()
    arrow.move(to: point)
    for p in [CGPoint(x: 674, y: 585), .init(x: 550, y: 606),
              .init(x: 624, y: 742), .init(x: 558, y: 777),
              .init(x: 485, y: 641), .init(x: 403, y: 737)] { arrow.line(to: p) }
    arrow.close()
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 17, color: ink(0x0C284F, 0.32).cgColor)
    arrow.outline(small ? 53 : 38, .white)
    context.restoreGState()
    arrow.outline(small ? 18 : 9, ink(0x182434))
    arrow.shade([ink(0x374456), ink(0x121923)], from: point, to: .init(x: 564, y: 764))
}

private func drawMenuIcon() {
    let sides = NSBezierPath()
    sides.move(to: CGPoint(x: 1, y: 9))
    sides.line(to: CGPoint(x: 1, y: 13))
    sides.curve(to: CGPoint(x: 4, y: 16), controlPoint1: CGPoint(x: 1, y: 15), controlPoint2: CGPoint(x: 2, y: 16))
    sides.line(to: CGPoint(x: 6, y: 16))
    sides.move(to: CGPoint(x: 17, y: 9))
    sides.line(to: CGPoint(x: 17, y: 13))
    sides.curve(to: CGPoint(x: 14, y: 16), controlPoint1: CGPoint(x: 17, y: 15), controlPoint2: CGPoint(x: 16, y: 16))
    sides.line(to: CGPoint(x: 12, y: 16))
    sides.outline(1.8, .black)
    let cursor = NSBezierPath()
    cursor.move(to: CGPoint(x: 5, y: 1.3))
    for (x, y) in [(14.6, 6.9), (10.2, 7.5), (12.8, 12.0), (10.6, 13.2), (8.1, 8.7), (5.3, 12.0)] {
        cursor.line(to: CGPoint(x: x, y: y))
    }
    cursor.close()
    cursor.outline(0.65, .black)
    cursor.fill(.black)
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
