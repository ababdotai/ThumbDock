import AppKit
import ThumbCore

/// The only freeform control in the panel. Its coordinate space matches the
/// gesture engine (positive y goes up), even when the toolbar is mirrored.
final class InputField: NSView {
    weak var surface: Surface?
    var onRail: (() -> Void)?
    func updateAccessibility() {
        guard let surface else { return }
        setAccessibilityElement(!surface.editingButtons)
        if surface.editingButtons {
            setAccessibilityCustomActions([])
            return
        }
        setAccessibilityRole(.group)
        setAccessibilityLabel(surface.mode == .reader ? uiText("Auto Scroll", "连续滚动") : surface.fullScroll ? uiText("Scroll Mode", "全板滚动") : uiText("Touch area", "触控区域"))
        setAccessibilityHelp(surface.mode == .reader ? uiText("Slide up to read on, down to go back. Lift to stop. Tap for the next page.", "上滑看下文，下滑回看，松手停止。轻点翻到下一页。") :
                                uiText("Tap with two fingers to right-click. Hold to drag. Tap the strip to switch to scrolling.", "双指轻点或双指双击打开右键菜单。长按拖移，轻点侧边竖条切换全板滚动。"))
        if surface.mode == .pad {
            setAccessibilityCustomActions([NSAccessibilityCustomAction(
                name: surface.fullScroll ? uiText("Use Pointer", "恢复指针") : uiText("Scroll with Full Pad", "开启全板滚动"),
                handler: { [weak self] in self?.onRail?(); return true })])
        } else { setAccessibilityCustomActions([]) }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let surface else { return }
        let inset = bounds.insetBy(dx: 0.5, dy: 0.5)
        let base: NSColor = UIOptions.opaque ? .controlBackgroundColor : .clear
        Ink.box(inset, 15, base, UIOptions.border, width: UIOptions.highContrast ? 1.25 : 0.6)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: inset, xRadius: 15, yRadius: 15).addClip()
        if surface.editingButtons {
            backing(surface, at: bounds.center, width: 124, height: 61)
            Ink.symbol("hand.draw", at: CGPoint(x: bounds.midX, y: bounds.midY+11), size: 20, color: .secondaryLabelColor)
            Ink.text(uiText("Editing Buttons", "正在编辑按钮"), at: CGPoint(x: bounds.midX, y: bounds.midY-15), size: 13, color: .secondaryLabelColor)
        } else if surface.mode == .reader { reader(surface) } else { pad(surface) }
        if surface.training {
            let start: CGFloat = surface.mode == .reader ? bounds.midX-8 : surface.side == .left ? surface.rail.width : 0
            backing(surface, at: .init(x: start + 27, y: bounds.height-17), width: 42, height: 24)
            Ink.text(uiText("Practice", "练习"), at: .init(x: start + 27, y: bounds.height - 17), size: 11, color: .secondaryLabelColor, weight: .medium)
        }
        if surface.mode != .reader || surface.touches.count > 1 {
            for finger in surface.touches {
                let p = CGPoint(x: finger.x - surface.pad.minX, y: finger.y - surface.pad.minY)
                Ink.circle(p, 15, NSColor.controlAccentColor.withAlphaComponent(0.15), .controlAccentColor, width: 1)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    // Protect just the hints and rail, leaving the rest of the pad transparent.
    private func backing(_ surface: Surface, at center: CGPoint, width: CGFloat, height: CGFloat) {
        guard !UIOptions.opaque, surface.material.transparency > 0 else { return }
        let rect = CGRect(x: center.x-width/2, y: center.y-height/2, width: width, height: height)
        Ink.box(rect, min(14, height/2), NSColor.controlBackgroundColor.withAlphaComponent(surface.material.backingOpacity))
    }
    private func pad(_ surface: Surface) {
        let rail = surface.rail.offsetBy(dx: -surface.pad.minX, dy: -surface.pad.minY)
        let cx = bounds.midX + surface.side.sign * rail.width/2
        let cy = bounds.midY
        let scrolling = surface.fullScroll
        let fg = NSColor.labelColor
        let accent = NSColor.controlAccentColor
        let track = rail.insetBy(dx: 5, dy: 5)
        let scale = surface.scale
        backing(surface, at: track.center, width: track.width, height: track.height)
        Ink.box(track, 11, scrolling ? accent.withAlphaComponent(0.16) : fg.withAlphaComponent(0.055),
                scrolling ? accent.withAlphaComponent(0.72) : nil)
        let rx = rail.midX
        Ink.symbol("chevron.up", at: .init(x: rx, y: cy + track.height*0.35), size: 11*scale, color: fg)
        if InterfaceLanguage.current == .chinese {
            Ink.text(scrolling ? "指" : "滚", at: .init(x: rx, y: cy + 8*scale), size: max(12,12*scale), color: fg, weight: .medium)
            Ink.text(scrolling ? "针" : "动", at: .init(x: rx, y: cy - 8*scale), size: max(12,12*scale), color: fg, weight: .medium)
        } else {
            Ink.text(scrolling ? "Move" : "Scroll", at: .init(x: rx, y: cy), size: 11*scale, color: fg, weight: .medium)
        }
        Ink.symbol("chevron.down", at: .init(x: rx, y: cy - track.height*0.35), size: 11*scale, color: fg)
        let active = surface.dragging || scrolling || surface.precision
        let icon = scrolling ? "arrow.up.and.down.and.arrow.left.and.right" : surface.dragging ? "hand.draw" :
            surface.precision ? "scope" : "cursorarrow.motionlines"
        let hint = scrolling ? uiText("Scroll Mode", "全板滚动") : surface.dragging ? uiText("Lift to drop", "松手放下") :
            surface.precision ? uiText("Precision", "精细定位") : uiText("Slide to move · Tap to click", "滑动移指针 · 双指轻点右键")
        if surface.touches.isEmpty || active {
            let fg: NSColor = UIOptions.highContrast || surface.material.transparency > 0 ? .labelColor : .secondaryLabelColor
            let width = min(bounds.width-rail.width-10, (active ? 92 : 170)*scale)
            backing(surface, at: .init(x: cx, y: cy), width: width, height: 66*scale)
            Ink.symbol(icon, at: .init(x: cx, y: cy + 14*scale), size: 22*scale,
                       color: active ? accent : fg, weight: .regular)
            Ink.text(hint, at: .init(x: cx, y: cy - 15*scale), size: max(12,12*scale),
                     color: fg, weight: .medium)
        }
    }

    private func reader(_ surface: Surface) {
        let center = bounds.center
        let scale = surface.scale
        let offset = surface.offset
        let fg: NSColor = UIOptions.highContrast || surface.material.transparency > 0 ? .labelColor : .secondaryLabelColor
        let accent = NSColor.controlAccentColor
        backing(surface, at: center, width: min(bounds.width-8, 148*scale),
                height: min(bounds.height-8, (surface.navigating ? 70 : 120)*scale))
        if surface.navigating {
            let back = offset.x < 0
            let ready = surface.pendingNavigation != nil
            let tool: Tool = back ? .back : .forward
            Ink.symbol(tool.label.0, at: .init(x: center.x, y: center.y + 14*scale),
                       size: 23*scale, color: ready ? accent : fg, weight: .semibold)
            Ink.text(ready ? uiText("Release for ", "松手") + tool.label.1 : uiText("Keep swiping", "继续横滑"), at: .init(x: center.x, y: center.y-16*scale),
                     size: max(13,14*scale), weight: .medium)
            return
        }
        let moving = abs(offset.y) > 6
        let trackX = center.x - 53*scale
        let travel = 39*scale
        let delta = min(1, max(-1,offset.y/64))*travel
        Ink.box(.init(x: trackX-2*scale, y: center.y-travel, width: 4*scale, height: 2*travel),
                2*scale, NSColor.labelColor.withAlphaComponent(0.14))
        if moving {
            Ink.box(.init(x: trackX-2*scale, y: center.y+min(0,delta), width: 4*scale, height: abs(delta)),
                    2*scale, accent)
        }
        let knob = CGPoint(x: trackX, y: center.y+delta)
        Ink.shadowed {
            Ink.circle(knob, 15*scale, moving ? .selectedContentBackgroundColor : .controlBackgroundColor,
                       UIOptions.border, width: 0.6)
        }
        let symbol = moving ? (delta > 0 ? "arrow.up" : "arrow.down") : "arrow.up.and.down"
        Ink.symbol(symbol, at: knob, size: 14*scale, color: moving ? .alternateSelectedControlTextColor : .labelColor)
        let x = center.x + 19*scale
        Ink.text(moving ? (delta > 0 ? uiText("Read On", "查看下文") : uiText("Go Back", "回看前文")) : uiText("Auto Scroll", "连续滚动"),
                 at: .init(x: x, y: center.y+11*scale), size: max(14,15*scale), weight: .semibold)
        Ink.text(moving ? uiText("Lift to stop", "松手即停") : uiText("Slide & hold", "上下滑，松手停"), at: .init(x: x, y: center.y-12*scale),
                 size: max(12,12*scale), color: fg)
        if moving {
            let amount = min(1, (abs(offset.y)-6)/58)
            let bar = CGRect(x: x-35*scale, y: center.y-33*scale, width: 70*scale, height: 4*scale)
            Ink.box(bar, 2*scale, NSColor.labelColor.withAlphaComponent(0.12))
            Ink.box(.init(origin: bar.origin, size: .init(width: bar.width*amount, height: bar.height)), 2*scale, accent)
        }
    }
}

final class Fan: NSView {
    static let size = CGSize(width: 183, height: 183)
    static let inset: CGFloat = 35
    var downward = false { didSet { needsLayout = true } }
    var side: Side = .left { didSet { needsLayout = true } }
    var choice: Choice? { didSet {
        guard oldValue != choice else { return }
        for (item, view) in items { view.active = choice == item }
    } }
    private var items: [Choice: FanItem] = [:]
    var transparency: CGFloat = 0 {
        didSet { items.values.forEach { $0.material.transparency = transparency } }
    }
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
        let origin = CGPoint(x: side == .left ? Self.inset : bounds.width-Self.inset, y: downward ? bounds.height-Self.inset : Self.inset)
        for (item, view) in items {
            let angle = CGFloat(item.rawValue) * .pi/4
            let x = origin.x + cos(angle)*110*side.sign
            let y = origin.y + sin(angle)*110*(downward ? -1 : 1)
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
        let command: Tool = item == .pad ? .pad : item == .reader ? .reader : .lastApp
        label.stringValue = item == .switchApp ? uiText("Switch", "切换") : command.label.1
        material.update()
        material.body.layer?.cornerRadius = 32
        material.body.layer?.backgroundColor = active ? NSColor.selectedContentBackgroundColor.cgColor : nil
        icon.contentTintColor = active ? .alternateSelectedControlTextColor : .labelColor
        label.textColor = active ? .alternateSelectedControlTextColor : .labelColor
    }
}
