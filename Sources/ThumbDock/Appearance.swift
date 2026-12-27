import AppKit

/// The same accessibility settings apply to the menus, panel material, and movement cues.
/// The self-test can exercise the non-animated opaque branch without changing system settings.
@MainActor enum UIOptions {
    static var testingAccessibility = false
    static var reducedMotion: Bool {
        testingAccessibility || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    static var opaque: Bool {
        testingAccessibility || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }
    static var highContrast: Bool {
        testingAccessibility || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }
    static var border: NSColor { highContrast ? .secondaryLabelColor : .separatorColor }
}

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}

enum Ink {
    static func box(_ r: CGRect, _ radius: CGFloat, _ color: NSColor, _ border: NSColor? = nil, width: CGFloat = 1) {
        let path = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
        color.setFill()
        path.fill()
        if let border { border.setStroke(); path.lineWidth = width; path.stroke() }
    }
    static func circle(_ p: CGPoint, _ r: CGFloat, _ fill: NSColor, _ stroke: NSColor? = nil, width: CGFloat = 1) {
        box(.init(x: p.x-r, y: p.y-r, width: r*2, height: r*2), r, fill, stroke, width: width)
    }
    static func text(_ string: String, at p: CGPoint, size: CGFloat = NSFont.systemFontSize,
                     color: NSColor = .labelColor, weight: NSFont.Weight = .regular, maxWidth: CGFloat? = nil) {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        var a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        var sz = string.size(withAttributes: a)
        if let maxWidth, maxWidth > 0, sz.width > maxWidth {
            a[.font] = NSFont.systemFont(ofSize: size * maxWidth / sz.width, weight: weight)
            sz = string.size(withAttributes: a)
        }
        string.draw(at: .init(x: round(p.x - sz.width/2), y: round(p.y - sz.height/2)), withAttributes: a)
    }
    static func icon(_ name: String, _ size: CGFloat, weight: NSFont.Weight = .medium,
                     description: String? = nil, color: NSColor? = nil) -> NSImage? {
        var cfg = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
        if let color { cfg = cfg.applying(.init(paletteColors: [color])) }
        return NSImage(systemSymbolName: name, accessibilityDescription: description)?.withSymbolConfiguration(cfg)
    }
    static func symbol(_ name: String, at p: CGPoint, size: CGFloat = 16, color: NSColor = .labelColor,
                       weight: NSFont.Weight = .medium) {
        guard let image = icon(name, size, weight: weight, color: color) else { return }
        // NSButton coordinates are flipped. Preserve the direction of page
        // chevrons and the top/bottom symbols in both kinds of AppKit views.
        let origin = CGPoint(x: round(p.x - image.size.width/2), y: round(p.y - image.size.height/2))
        image.draw(in: .init(origin: origin, size: image.size), from: .zero,
                   operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    static func shadowed(_ opacity: CGFloat = 0.16, blur: CGFloat = 3, draw: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = CGSize(width: 0, height: -1)
        shadow.shadowBlurRadius = blur
        shadow.shadowColor = NSColor.black.withAlphaComponent(opacity)
        shadow.set()
        draw()
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// One layer of system material, reserved for the floating controls. The content
/// stays in the same NSView hierarchy while accessibility preferences change.
private final class PanelTint: NSView {
    var field: CGRect? { didSet { if oldValue != field { needsDisplay = true } } }
    var radius: CGFloat = 22 { didSet { needsDisplay = true } }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        // Floating above arbitrary content, black-on-clear and white-on-clear
        // can both disappear. Give the system material a neutral tonal floor.
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let opacity: CGFloat = UIOptions.highContrast ? 0.88 : (dark ? 0.56 : 0.70)
        Ink.box(bounds, radius, NSColor.windowBackgroundColor.withAlphaComponent(opacity))
        if let field {
            Ink.box(field.insetBy(dx: 0.5, dy: 0.5), 15, NSColor.controlBackgroundColor.withAlphaComponent(0.76))
        }
    }
}

final class PanelMaterial: NSView {
    private let glass = NSGlassEffectView()
    private let backing = PanelTint()
    let body = NSView()
    // The content stays at full contrast. Only the glass and the field tint
    // underneath it fade, with extra backing under text and controls.
    var field: CGRect? {
        get { backing.field }
        set {
            if backing.field != newValue { backing.field = newValue; needsDisplay = true }
        }
    }
    var transparency: CGFloat = 0 { didSet { if oldValue != transparency { update() } } }
    var glassOpacity: CGFloat { glass.alphaValue }
    var backingOpacity: CGFloat { min(0.95, transparency * 4) }
    var idle = false { didSet {
        guard oldValue != idle else { return }
        if idle && !UIOptions.reducedMotion && !UIOptions.opaque && !UIOptions.highContrast {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.24
                glass.animator().alphaValue = min(0.67, 1-transparency)
            }
        } else { update() }
    } }
    var radius: CGFloat = 22 { didSet { update() } }
    var interactive = false { didSet { glass.effectIsInteractive = interactive } }
    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizesSubviews = true
        glass.style = .regular
        glass.contentView = backing
        glass.autoresizingMask = [.width, .height]
        body.autoresizingMask = [.width, .height]
        addSubview(glass)
        addSubview(body)
        update()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(update),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        glass.frame = bounds
        body.frame = bounds
    }
    @objc func update() {
        glass.cornerRadius = radius
        backing.radius = radius
        glass.isHidden = UIOptions.opaque
        let opacity = UIOptions.opaque ? 1 : 1 - transparency
        glass.alphaValue = idle && !UIOptions.highContrast && !UIOptions.opaque ? min(0.67, opacity) : opacity
        needsDisplay = true
        body.subviews.forEach { $0.needsDisplay = true }
    }
    override func draw(_ dirtyRect: NSRect) {
        if UIOptions.opaque {
            Ink.box(bounds.insetBy(dx: 0.5, dy: 0.5), radius, .windowBackgroundColor, UIOptions.border)
            return
        }
        if transparency > 0 {
            let chrome = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
            if let field {
                chrome.windingRule = .evenOdd
                chrome.appendRoundedRect(field.insetBy(dx: 0.5, dy: 0.5), xRadius: 15, yRadius: 15)
            }
            NSColor.windowBackgroundColor.withAlphaComponent(backingOpacity).setFill()
            chrome.fill()
        }
        if UIOptions.highContrast {
            Ink.box(bounds.insetBy(dx: 1, dy: 1), radius, .clear, UIOptions.border, width: 2)
        }
    }
}

final class HaloView: NSView {
    var held = false
    override func draw(_ dirtyRect: NSRect) {
        let p = bounds.center
        let radius: CGFloat = held ? 9 : 11.5
        Ink.circle(p, radius, .clear, .black.withAlphaComponent(0.65), width: 3.5)
        Ink.circle(p, radius, .clear, held ? .controlAccentColor : .white, width: 1.6)
        Ink.circle(p, 1.7, .white, .black.withAlphaComponent(0.75))
    }
}
