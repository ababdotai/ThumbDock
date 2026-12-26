import AppKit
import ThumbCore

/// The only freeform control in the panel. Its coordinate space matches the
/// gesture engine (positive y goes up), even when the toolbar is mirrored.
final class InputField: NSView {
    weak var surface: Surface?
    var onRail: (() -> Void)?
    func updateAccessibility() {
        guard let surface else { return }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(surface.mode == .reader ? "阅读摇杆" : surface.fullScroll ? "全板滚动" : "触控区域")
        setAccessibilityHelp(surface.mode == .reader ? "上推向下阅读，下拉回看，松手停止。" :
                                "轻点侧边滚动条可在移动指针和全板滚动间切换。")
        if surface.mode == .pad {
            setAccessibilityCustomActions([NSAccessibilityCustomAction(
                name: surface.fullScroll ? "恢复指针" : "开启全板滚动",
                handler: { [weak self] in self?.onRail?(); return true })])
        } else { setAccessibilityCustomActions([]) }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let surface else { return }
        let inset = bounds.insetBy(dx: 0.5, dy: 0.5)
        let base = NSColor.controlBackgroundColor.withAlphaComponent(UIOptions.opaque ? 1 : 0.76)
        Ink.box(inset, 15, base, UIOptions.border, width: UIOptions.highContrast ? 1.25 : 0.6)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: inset, xRadius: 15, yRadius: 15).addClip()
        if surface.mode == .reader { reader(surface) } else { pad(surface) }
        if surface.training {
            let start: CGFloat = surface.mode == .pad && surface.side == .left ? 49 : 0
            Ink.text("练习", at: .init(x: start + 27, y: bounds.height - 17), size: 11, color: .secondaryLabelColor, weight: .medium)
        }
        if surface.mode != .reader || surface.touches.count > 1 {
            for finger in surface.touches {
                let p = CGPoint(x: finger.x - surface.pad.minX, y: finger.y - surface.pad.minY)
                Ink.circle(p, 15, NSColor.controlAccentColor.withAlphaComponent(0.15), .controlAccentColor, width: 1)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func pad(_ surface: Surface) {
        let rail = surface.rail.offsetBy(dx: -surface.pad.minX, dy: -surface.pad.minY)
        let cx = bounds.midX + surface.side.sign * rail.width/2
        let cy = bounds.midY
        let scrolling = surface.fullScroll
        let fg = NSColor.labelColor
        let accent = NSColor.controlAccentColor
        let track = rail.insetBy(dx: 5, dy: 5)
        Ink.box(track, 11, scrolling ? accent.withAlphaComponent(0.16) : fg.withAlphaComponent(0.055),
                scrolling ? accent.withAlphaComponent(0.72) : nil)
        let rx = rail.midX
        Ink.symbol("chevron.up", at: .init(x: rx, y: cy + 54), size: 11, color: fg)
        Ink.text(scrolling ? "指" : "滚", at: .init(x: rx, y: cy + 8), size: 12, color: fg, weight: .medium)
        Ink.text(scrolling ? "针" : "动", at: .init(x: rx, y: cy - 8), size: 12, color: fg, weight: .medium)
        Ink.symbol("chevron.down", at: .init(x: rx, y: cy - 54), size: 11, color: fg)
        let active = surface.dragging || scrolling || surface.precision
        let icon = scrolling ? "arrow.up.and.down.and.arrow.left.and.right" : surface.dragging ? "hand.draw" :
            surface.precision ? "scope" : "cursorarrow.motionlines"
        let hint = scrolling ? "全板滚动" : surface.dragging ? "松手放下" :
            surface.precision ? "精细定位" : "滑动移指针，按住拖移"
        if surface.touches.isEmpty || active {
            Ink.symbol(icon, at: .init(x: cx, y: cy + 14), size: 22,
                       color: active ? accent : .secondaryLabelColor, weight: .regular)
            Ink.text(hint, at: .init(x: cx, y: cy - 15), size: 12,
                     color: UIOptions.highContrast ? .labelColor : .secondaryLabelColor)
        }
    }

    private func reader(_ surface: Surface) {
        let p = bounds.center
        let offset = surface.offset
        let horizontal = surface.navigating
        let delta = max(-40, min(40, offset.y * 0.7))
        let text: NSColor = UIOptions.highContrast ? .labelColor : .secondaryLabelColor
        let track = CGRect(x: p.x-3, y: p.y-42, width: 6, height: 84)
        let fill = NSColor.controlAccentColor
        Ink.box(track, 3, NSColor.labelColor.withAlphaComponent(0.12))
        if !horizontal && abs(delta) > 2 {
            Ink.box(CGRect(x: p.x-3, y: p.y+min(0,delta), width: 6, height: abs(delta)), 3, fill)
        }
        let thumb = CGPoint(x: p.x, y: p.y+(horizontal ? 0 : delta))
        Ink.shadowed {
            Ink.circle(thumb, 14, .white, .black.withAlphaComponent(0.13), width: 0.5)
        }
        Ink.symbol("arrow.up.and.down", at: thumb, size: 13, color: .black.withAlphaComponent(0.7))
        Ink.text("上推阅读", at: .init(x: p.x, y: p.y + 65), size: 12, color: text)
        Ink.text("下拉回看", at: .init(x: p.x, y: p.y - 65), size: 12, color: text)
        if horizontal && abs(offset.x) > 4 {
            let sign: CGFloat = offset.x < 0 ? -1 : 1
            let selected = surface.pendingNavigation != nil
            let color: NSColor = selected ? .labelColor : text
            let cx = p.x + sign*89
            if selected {
                Ink.box(CGRect(x: cx-36, y: p.y-16, width: 72, height: 32), 16,
                        fill.withAlphaComponent(0.16), fill)
            }
            Ink.symbol(sign < 0 ? "chevron.left" : "chevron.right",
                       at: .init(x: cx+sign*19, y: p.y), size: 11, color: color)
            Ink.text(sign < 0 ? "返回" : "前进", at: .init(x: cx-sign*5, y: p.y), size: 12, color: color)
        }
    }
}

final class Fan: NSView {
    static let size = CGSize(width: 183, height: 183)
    static let inset: CGFloat = 35
    var side: Side = .left { didSet { needsLayout = true } }
    var choice: Choice? { didSet {
        guard oldValue != choice else { return }
        for (item, view) in items { view.active = choice == item }
    } }
    private var items: [Choice: FanItem] = [:]
    override init(frame: NSRect) {
        super.init(frame: frame)
        for item in Choice.allCases {
            let view = FanItem(item)
            items[item] = view
            addSubview(view)
        }
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        let origin = CGPoint(x: side == .left ? Self.inset : bounds.width-Self.inset, y: Self.inset)
        for (item, view) in items {
            let angle = CGFloat(item.rawValue) * .pi/4
            let x = origin.x + cos(angle)*110*side.sign
            let y = origin.y + sin(angle)*110
            view.frame = CGRect(x: x-32, y: y-32, width: 64, height: 64).integral
        }
    }
    func refreshAppearance() { items.values.forEach { $0.refreshAppearance() } }
}

private final class FanItem: NSView {
    let item: Choice
    let material = PanelMaterial(frame: .zero)
    let label = NSTextField(labelWithString: "")
    let icon = NSImageView()
    var active = false { didSet { refreshAppearance() } }
    init(_ item: Choice) {
        self.item = item
        super.init(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        material.frame = bounds
        material.radius = 32
        addSubview(material)
        let command: Tool = item == .pad ? .pad : item == .reader ? .reader : .lastApp
        icon.image = Ink.icon(command.label.0, 17)
        icon.frame = CGRect(x: 4, y: 29, width: 56, height: 23)
        label.stringValue = item == .switchApp ? "切换" : command.label.1
        label.font = .systemFont(ofSize: 11.5, weight: .medium)
        label.alignment = .center
        label.frame = CGRect(x: 2, y: 11, width: 60, height: 17)
        material.body.addSubview(icon)
        material.body.addSubview(label)
        material.body.wantsLayer = true
        refreshAppearance()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }
    func refreshAppearance() {
        material.update()
        material.body.layer?.cornerRadius = 32
        material.body.layer?.backgroundColor = active ? NSColor.selectedContentBackgroundColor.cgColor : nil
        icon.contentTintColor = active ? .alternateSelectedControlTextColor : .labelColor
        label.textColor = active ? .alternateSelectedControlTextColor : .labelColor
    }
}
