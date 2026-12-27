import AppKit
import ThumbCore

enum Tool: Int, CaseIterable {
    case collapse, pad, reader, more, back, forward, zoomOut, zoomIn, rightClick, enter
    case pageUp, pageDown, top, bottom, leftSpace, rightSpace, mission, lastApp, prevTab, nextTab
    case settings, precision, swap

    var label: (String, String) {
        switch self {
        case .collapse: return ("chevron.down", "收起")
        case .pad: return ("cursorarrow", "触控板")
        case .reader: return ("book", "翻页")
        case .more: return ("square.grid.2x2", "工具")
        case .back: return ("chevron.left", "返回")
        case .forward: return ("chevron.right", "前进")
        case .zoomOut: return ("minus.magnifyingglass", "缩小")
        case .zoomIn: return ("plus.magnifyingglass", "放大")
        case .rightClick: return ("computermouse", "右键")
        case .enter: return ("return", "回车")
        case .pageUp: return ("chevron.up", "上一页")
        case .pageDown: return ("chevron.down", "下一页")
        case .top: return ("arrow.up.to.line", "顶部")
        case .bottom: return ("arrow.down.to.line", "底部")
        case .leftSpace: return ("arrow.left.to.line", "左侧桌面")
        case .rightSpace: return ("arrow.right.to.line", "右侧桌面")
        case .mission: return ("rectangle.3.group", "调度中心")
        case .lastApp: return ("rectangle.on.rectangle", "切换应用")
        case .prevTab: return ("chevron.backward.square", "上一标签")
        case .nextTab: return ("chevron.forward.square", "下一标签")
        case .settings: return ("gearshape", "设置")
        case .precision: return ("scope", "精细定位")
        case .swap: return ("arrow.left.arrow.right", "移到对侧")
        }
    }
}

private final class PanelButton: NSButton {
    let tool: Tool
    private let tile: Bool
    var paging = false { didSet { needsDisplay = true } }
    var scale: CGFloat = 1
    private var hover: NSTrackingArea?
    private var inside = false { didSet { needsDisplay = true } }
    init(_ tool: Tool, tile: Bool) {
        self.tool = tool
        self.tile = tile
        super.init(frame: .zero)
        let (symbol, name) = tool.label
        let useText = [.enter, .rightClick, .pageUp, .pageDown].contains(tool)
        setButtonType(.momentaryChange)
        isBordered = false
        bezelStyle = .regularSquare
        title = tile || useText ? name : ""
        if !useText {
            image = Ink.icon(symbol, tile ? 19 : 15, weight: .medium, description: name)
            imagePosition = tile ? .imageAbove : .imageOnly
        }
        font = .systemFont(ofSize: tile ? 12 : 13, weight: tile ? .regular : .medium)
        contentTintColor = .labelColor
        toolTip = name
        setAccessibilityLabel(name)
        setAccessibilityIdentifier("ThumbDock.\(tool)")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hover { removeTrackingArea(hover) }
        let tracking = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                      owner: self, userInfo: nil)
        hover = tracking
        addTrackingArea(tracking)
    }
    override func mouseEntered(with event: NSEvent) { inside = true }
    override func mouseExited(with event: NSEvent) { inside = false }
    private func drawPagingButton() {
        let page = tool == .pageDown || tool == .pageUp
        let center = bounds.center
        let primary = tool == .pageDown
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let fg: NSColor = primary ? .alternateSelectedControlTextColor : .labelColor
        if page {
            Ink.box(rect, 15 * scale, primary ? .selectedContentBackgroundColor : .controlBackgroundColor,
                    primary ? nil : UIOptions.border, width: UIOptions.highContrast ? 1.25 : 0.55)
        }
        if isHighlighted || inside {
            Ink.box(rect, (page ? 15 : 11) * scale, fg.withAlphaComponent(isHighlighted ? 0.19 : 0.07))
        }
        if page {
            Ink.symbol(tool.label.0, at: .init(x: center.x - 29 * scale, y: center.y),
                       size: 15 * scale, color: fg, weight: .semibold)
            Ink.text(tool.label.1, at: .init(x: center.x + 11 * scale, y: center.y),
                     size: max(14, 15 * scale), color: fg, weight: .semibold)
        } else {
            let up: CGFloat = isFlipped ? -1 : 1
            Ink.symbol(tool.label.0, at: .init(x: center.x, y: center.y + up * 10 * scale),
                       size: 15 * scale, color: fg)
            Ink.text(tool.label.1, at: .init(x: center.x, y: center.y - up * 11 * scale),
                     size: max(12, 12 * scale), color: fg, weight: .medium)
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        if paging { drawPagingButton(); return }
        let selected = tool == .precision && state == .on
        if inside || isHighlighted || selected {
            let color: NSColor = selected ? .controlAccentColor : .labelColor
            Ink.box(bounds.insetBy(dx: 3, dy: 5), 11,
                    color.withAlphaComponent(isHighlighted ? 0.16 : selected ? 0.12 : 0.065))
        }
        guard tile else { super.draw(dirtyRect); return }
        // NSButton's imageAbove places its image against the top edge of a
        // tall hit area. Keep both lines centered as one control instead.
        let center = bounds.center
        let tint: NSColor = selected ? .controlAccentColor : .labelColor
        let up: CGFloat = isFlipped ? -1 : 1
        Ink.symbol(tool.label.0, at: .init(x: center.x, y: center.y + up*10*scale), size: 18*scale, color: tint)
        Ink.text(title, at: .init(x: center.x, y: center.y - up*14*scale), size: max(12,12*scale),
                 weight: selected ? .medium : .regular)
    }
}

/// A 44 pt target can have a visually smaller glyph. Use AppKit controls for
/// commands and reserve our recognizer for the continuous input surface.
final class Surface: NSView {
    static let compact = CGSize(width: 106, height: 56)
    var scale: CGFloat = 1 { didSet { if oldValue != scale { configure() } } }
    private var handleSize: CGFloat { max(52, (56 * scale).rounded()) }
    var compactSize: CGSize {
        .init(width: handleSize + (voiceVisible ? (50 * scale).rounded() : 0), height: handleSize)
    }
    var expandedSize: CGSize {
        .init(width: (Self.expanded.width * scale).rounded(), height: (Self.expanded.height * scale).rounded())
    }
    var launcherCenter: CGPoint {
        CGPoint(x: side == .left ? handleSize/2 : compactSize.width-handleSize/2, y: handleSize/2)
    }
    private var topSize: CGFloat { max(44, (44 * scale).rounded()) }
    private var topY: CGFloat { expandedSize.height - topSize - (6 * scale).rounded() }
    private var edgeX: CGFloat { (7 * scale).rounded() }
    private var gap: CGFloat { max(8, (8 * scale).rounded()) }
    var voiceHit: CGRect {
        guard voiceVisible else { return .null }
        if mode == .collapse {
            return CGRect(x: side == .left ? handleSize : 0, y: 0, width: compactSize.width-handleSize, height: handleSize)
        }
        let margin = edgeX + topSize + 2
        return CGRect(x: side == .left ? margin : expandedSize.width-margin-topSize, y: topY, width: topSize, height: topSize)
    }
    static let expanded = CGSize(width: 312, height: 272)
    static let tabs: [Tool] = [.pad, .reader, .more]
    let side: Side
    let material = PanelMaterial(frame: .zero)
    let segments = NSSegmentedControl(labels: tabs.map { $0.label.1 }, trackingMode: .selectOne,
                                      target: nil, action: nil)
    private let field = InputField(frame: .zero)
    private let handle = Handle(frame: .zero)
    private let microphone = MicControl(frame: .zero)
    private let micDivider = NSBox()
    var voiceVisible = true { didSet { if voiceVisible != oldValue { configure() } } }
    var voicePressed: Bool {
        get { microphone.active }
        set { microphone.active = newValue }
    }
    var onVoiceAccessibility: (() -> Void)? {
        get { microphone.onPress }
        set { microphone.onPress = newValue }
    }
    func voiceLabel(_ profile: VoiceProfile) {
        microphone.setAccessibilityLabel("语音输入，" + profile.label)
        microphone.setAccessibilityHelp(profile.hint)
        microphone.toolTip = profile.label + " · " + profile.hint
    }
    private var controls: [Tool: PanelButton] = [:]
    private var separators: [NSBox] = []
    private var hover: NSTrackingArea?
    var onInput: ((ContactRecognizer) -> Void)?
    var onAction: ((Tool) -> Void)?
    var onHover: ((Bool) -> Void)?
    var mode: Tool = .collapse { didSet { if oldValue != mode { configure() } } }
    var touches: [CGPoint] = [] { didSet {
        if mode == .collapse { handle.active = !touches.isEmpty }
        else { field.needsDisplay = true }
    } }
    var offset = CGPoint.zero { didSet { if oldValue != offset { field.needsDisplay = true } } }
    var navigating = false { didSet { if oldValue != navigating { field.needsDisplay = true } } }
    var pendingNavigation: PadAction? { didSet { if oldValue != pendingNavigation { field.needsDisplay = true } } }
    var dragging = false { didSet { if oldValue != dragging { field.needsDisplay = true } } }
    var fullScroll = false { didSet { if oldValue != fullScroll { updateField() } } }
    var training = false { didSet { if oldValue != training { updateField() } } }
    var precision = false { didSet { updatePrecision() } }
    var pressed: Tool? { didSet {
        if let oldValue { controls[oldValue]?.highlight(false) }
        if let pressed { controls[pressed]?.highlight(true) }
    } }
    private var margin: CGFloat { (10 * scale).rounded() }
    private var footerHeight: CGFloat { max(44, (46 * scale).rounded()) }
    private var footerY: CGFloat { (4 * scale).rounded() }
    private var pageWidth: CGFloat { (112 * scale).rounded() }
    private var actionHeight: CGFloat { (54 * scale).rounded() }
    private var actionY: CGFloat { topY - 2 - actionHeight }
    var pad: CGRect {
        let width = expandedSize.width - 2 * margin
        if mode == .reader {
            let x = margin + (side == .left ? pageWidth + gap : 0)
            return .init(x: x, y: margin, width: width - pageWidth - gap, height: actionY - gap - margin)
        }
        let y = footerY + footerHeight + 2
        return CGRect(x: margin, y: y, width: width, height: topY - 4 - y)
    }
    var inputArea: CGRect { mode == .reader ? pad : pad.insetBy(dx: -8, dy: -2) }
    var rail: CGRect {
        let width = max(44, (46 * scale).rounded())
        return CGRect(x: side == .left ? pad.minX : pad.maxX - width, y: pad.minY, width: width, height: pad.height)
    }
    private var tabFrame: CGRect {
        let reserved = edgeX + topSize + 4 + (voiceVisible ? topSize+2 : 0)
        let inner = (13 * scale).rounded()
        return .init(x: side == .left ? reserved : inner, y: topY,
                     width: expandedSize.width-reserved-inner, height: topSize)
    }
    var buttons: [(Tool, CGRect)] {
        guard mode != .collapse else { return [] }
        let w = expandedSize.width
        var result: [(Tool, CGRect)] = [(.collapse, CGRect(x: side == .left ? edgeX : w-edgeX-topSize,
                                                            y: topY, width: topSize, height: topSize))]
        let tabWidth = tabFrame.width / 3
        for (index, tool) in Self.tabs.enumerated() {
            let start = (tabWidth * CGFloat(index)).rounded()
            let end = (tabWidth * CGFloat(index+1)).rounded()
            result.append((tool, CGRect(x: tabFrame.minX + start, y: tabFrame.minY,
                                        width: end-start, height: tabFrame.height)))
        }
        if mode == .more {
            let quick: [Tool] = [.leftSpace, .mission, .rightSpace, .prevTab, .lastApp, .nextTab,
                                 .settings, .precision, .swap]
            for (index, tool) in quick.enumerated() {
                let x = CGFloat(index % 3), y = CGFloat(2 - index/3)
                let width = (w - 2*gap)/3, height = (topY-2*gap)/3
                let left = (x*width).rounded(), bottom = (y*height).rounded()
                result.append((tool, CGRect(x: gap+left, y: gap+bottom,
                    width: ((x+1)*width).rounded()-left, height: ((y+1)*height).rounded()-bottom)))
            }
        } else if mode == .reader {
            let actions: [Tool] = [.back, .forward, .top, .bottom]
            let width = (w-2*margin-3*gap)/4
            for (i, tool) in actions.enumerated() {
                result.append((tool, .init(x: margin + CGFloat(i)*(width+gap), y: actionY, width: width, height: actionHeight)))
            }
            let x = side == .left ? margin : w-margin-pageWidth
            let h = (pad.height-gap)/2
            result.append((.pageUp, .init(x: x, y: pad.maxY-h, width: pageWidth, height: h)))
            result.append((.pageDown, .init(x: x, y: margin, width: pageWidth, height: h)))
        } else {
            let footer: [Tool] = [.back, .forward, .zoomOut, .zoomIn, .rightClick, .enter]
            let width = floor((w-2*gap)/6)
            for (index, tool) in footer.enumerated() {
                let slot = side == .right ? index : index < 4 ? index+2 : 5-index
                result.append((tool, CGRect(x: w/2 + CGFloat(slot-3)*width, y: footerY, width: width, height: footerHeight)))
            }
        }
        return result
    }

    init(side: Side) {
        self.side = side
        super.init(frame: .init(origin: .zero, size: Self.compact))
        allowedTouchTypes = .direct
        addSubview(material)
        material.body.addSubview(handle)
        handle.toolTip = "轻点打开触控板，向内横滑打开翻页，向上滑切换应用"
        field.toolTip = "侧边竖条可滚动，轻点竖条可切换全板滚动"
        material.body.addSubview(microphone)
        micDivider.boxType = .separator
        material.body.addSubview(micDivider)
        material.body.addSubview(field)
        field.surface = self
        handle.onOpen = { [weak self] in self?.onAction?(.pad) }
        field.onRail = { [weak self] in self?.fullScroll.toggle() }
        segments.controlSize = .large
        segments.selectedSegmentBezelColor = .controlAccentColor
        segments.segmentDistribution = .fillEqually
        segments.role = .tabs
        segments.target = self
        segments.action = #selector(selectMode)
        segments.setAccessibilityLabel("操作模式")
        for (idx, tab) in Self.tabs.enumerated() { segments.setToolTip(tab.label.1, forSegment: idx) }
        material.body.addSubview(segments)
        for _ in 0..<2 {
            let line = NSBox()
            line.boxType = .separator
            material.body.addSubview(line)
            separators.append(line)
        }
        let capture = ContactRecognizer(target: self, action: #selector(receive))
        capture.captures = { [weak self] point in self?.control(at: point) == nil }
        capture.attach(to: self)
        setAccessibilityRole(.group)
        setAccessibilityLabel(side == .left ? "左下角" : "右下角")
        configure()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    @objc private func receive(_ sender: ContactRecognizer) { onInput?(sender) }
    @objc private func selectMode() {
        guard Self.tabs.indices.contains(segments.selectedSegment) else { return }
        let selected = Self.tabs[segments.selectedSegment]
        if selected != mode { onAction?(selected) }
    }
    @objc private func command(_ sender: PanelButton) { onAction?(sender.tool) }

    func button(for tool: Tool) -> NSButton? { controls[tool] }
    private func control(at p: CGPoint) -> NSControl? {
        guard mode != .collapse else { return nil }
        if segments.frame.contains(p) { return segments }
        return controls.values.first { $0.frame.contains(p) }
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        guard !isHidden, bounds.contains(p) else { return nil }
        return control(at: p) ?? self
    }
    // A physical trackpad delivers a secondary mouse event, not direct touches.
    override func rightMouseDown(with event: NSEvent) {
        guard mode == .pad, inputArea.contains(convert(event.locationInWindow, from: nil)),
              event.cgEvent?.getIntegerValueField(.eventSourceUserData) != ContactRecognizer.tag
            else { return }
        onAction?(.rightClick)
    }
    private func configure() {
        let compact = mode == .collapse
        handle.isHidden = !compact
        handle.active = false
        microphone.isHidden = !voiceVisible
        micDivider.isHidden = !compact || !voiceVisible
        segments.isHidden = compact
        segments.selectedSegment = Self.tabs.firstIndex(of: mode) ?? 0
        field.isHidden = compact || mode == .more
        segments.font = .systemFont(ofSize: max(12, 13*scale))
        material.radius = (compact ? 22 : 24) * scale
        material.interactive = compact
        let visible = buttons.filter { !Self.tabs.contains($0.0) }
        let keep = Set(visible.map(\.0))
        for tool in Array(controls.keys) where !keep.contains(tool) {
            controls.removeValue(forKey: tool)?.removeFromSuperview()
        }
        for (tool, frame) in visible {
            let button: PanelButton
            if let previous = controls[tool] { button = previous }
            else {
                button = PanelButton(tool, tile: mode == .more && tool != .collapse)
                button.target = self
                button.action = #selector(command(_:))
                controls[tool] = button
                material.body.addSubview(button)
            }
            button.scale = scale
            button.paging = mode == .reader && tool != .collapse
            if !button.paging && mode != .more {
                button.font = .systemFont(ofSize: max(12, 13 * scale), weight: .medium)
                if ![.enter, .rightClick].contains(tool) {
                    button.image = Ink.icon(tool.label.0, 15 * scale, description: tool.label.1)
                }
            }
            button.frame = frame
        }
        for (i, line) in separators.enumerated() {
            line.isHidden = compact || (mode == .reader && i == 1)
            let w = expandedSize.width
            if mode == .reader {
                line.frame = .init(x: w/2, y: actionY + 10*scale, width: 1, height: actionHeight-20*scale)
            } else if mode == .more {
                let y = gap + (topY-2*gap)/3 * CGFloat(i+1)
                line.frame = .init(x: 26*scale, y: y.rounded(), width: w-52*scale, height: 1)
            } else {
                let x = w/2 + (i == 0 ? -1 : 1)*floor((w-2*gap)/6)
                line.frame = .init(x: x, y: footerY+footerHeight*0.3, width: 1, height: footerHeight*0.4)
            }
        }
        updatePrecision()
        updateField()
        needsLayout = true
    }
    private func updatePrecision() {
        if let b = controls[.precision] {
            b.state = precision ? .on : .off
            b.title = precision ? "恢复速度" : "精细定位"
            b.toolTip = precision ? "关闭精细定位，恢复指针速度" : "降低指针速度，便于点按小目标"
            b.contentTintColor = precision ? .controlAccentColor : .labelColor
            b.setAccessibilityLabel(precision ? "关闭精细定位" : "开启精细定位")
        }
        field.needsDisplay = true
    }
    private func updateField() {
        field.toolTip = mode == .reader ? "上滑看下文，下滑回看。滑得越远越快，松手即停。轻点下一页，横滑返回或前进。" :
            fullScroll ? "单指向任意方向滑动。轻点侧边“指针”恢复移动。" : "双指轻点或双指双击打开右键菜单。长按拖动。轻点侧边竖条切换全板滚动。"
        field.updateAccessibility()
        field.needsDisplay = true
    }
    override func layout() {
        super.layout()
        material.frame = mode == .collapse ? bounds.insetBy(dx: 6, dy: 6) : bounds
        material.layoutSubtreeIfNeeded()
        if mode == .collapse {
            let h = handleSize-12
            handle.frame = CGRect(x: launcherCenter.x-h/2-6, y: 0, width: h, height: h)
            microphone.frame = voiceVisible ? CGRect(x: voiceHit.midX-h/2-6, y: 0, width: h, height: h) : .zero
            micDivider.frame = CGRect(x: material.bounds.midX-0.5, y: h*0.3, width: 1, height: h*0.4)
        } else if voiceVisible {
            microphone.frame = voiceHit
        }
        field.frame = pad
        let h = min(topSize, max(28, segments.intrinsicContentSize.height))
        segments.frame = CGRect(x: tabFrame.minX, y: round(tabFrame.midY - h/2), width: tabFrame.width, height: h)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hover { removeTrackingArea(hover) }
        let next = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self)
        addTrackingArea(next)
        hover = next
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
    func refreshAppearance() {
        material.update()
        controls.values.forEach { $0.needsDisplay = true }
        field.needsDisplay = true
        handle.needsDisplay = true
        microphone.needsDisplay = true
    }
}

/// A continuous press, including when the pointer leaves the button. The
/// parent recognizer owns release/cancellation, unlike a click-only NSButton.
private final class MicControl: NSView {
    var onPress: (() -> Void)?
    var active = false {
        didSet {
            guard active != oldValue else { return }
            setAccessibilityValue(active ? "已按下" : "已松开")
            needsDisplay = true
        }
    }
    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityIdentifier("ThumbDock.voice")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityPerformPress() -> Bool {
        guard !isHidden, let onPress else { return false }
        onPress()
        return true
    }
    override func draw(_ dirtyRect: NSRect) {
        let p = bounds.center
        if active { Ink.circle(p, 19, .selectedContentBackgroundColor) }
        Ink.symbol(active ? "mic.fill" : "mic", at: p, size: 18 * bounds.height / 44,
                   color: active ? .alternateSelectedControlTextColor : .labelColor)
    }
}

private final class Handle: NSView {
    var onOpen: (() -> Void)?
    var active = false { didSet { if active != oldValue { needsDisplay = true } } }
    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("打开触控板")
        setAccessibilityHelp("向内横滑打开翻页，向上滑切换应用。")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityPerformPress() -> Bool {
        onOpen?()
        return true
    }
    override func draw(_ dirtyRect: NSRect) {
        if active { Ink.circle(bounds.center, 21.5, NSColor.labelColor.withAlphaComponent(0.09)) }
        Ink.symbol("hand.tap", at: bounds.center, size: 19 * bounds.height / 44, color: .labelColor, weight: .medium)
    }
}
