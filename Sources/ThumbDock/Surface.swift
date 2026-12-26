import AppKit
import ThumbCore

enum Tool: Int, CaseIterable {
    case collapse, pad, reader, more, back, forward, zoomOut, zoomIn, rightClick, click
    case pageUp, pageDown, top, bottom, leftSpace, rightSpace, mission, lastApp, prevTab, nextTab
    case settings, precision, swap

    var label: (String, String) {
        switch self {
        case .collapse: return ("chevron.down", "收起")
        case .pad: return ("cursorarrow", "触控板")
        case .reader: return ("book", "阅读")
        case .more: return ("square.grid.2x2", "工具")
        case .back: return ("chevron.left", "返回")
        case .forward: return ("chevron.right", "前进")
        case .zoomOut: return ("minus.magnifyingglass", "缩小")
        case .zoomIn: return ("plus.magnifyingglass", "放大")
        case .rightClick: return ("computermouse", "右键")
        case .click: return ("cursorarrow.click", "点按")
        case .pageUp: return ("chevron.up", "上页")
        case .pageDown: return ("chevron.down", "下页")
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
    private var hover: NSTrackingArea?
    private var inside = false { didSet { needsDisplay = true } }
    init(_ tool: Tool, tile: Bool) {
        self.tool = tool
        self.tile = tile
        super.init(frame: .zero)
        let (symbol, name) = tool.label
        let useText = [.click, .rightClick, .pageUp, .pageDown].contains(tool)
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
    override func draw(_ dirtyRect: NSRect) {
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
        Ink.symbol(tool.label.0, at: .init(x: center.x, y: center.y + up*10), size: 18, color: tint)
        Ink.text(title, at: .init(x: center.x, y: center.y - up*14), size: 12,
                 weight: selected ? .medium : .regular)
    }
}

/// A 44 pt target can have a visually smaller glyph. Use AppKit controls for
/// commands and reserve our recognizer for the continuous input surface.
final class Surface: NSView {
    static let compact = CGSize(width: 106, height: 56)
    var compactSize: CGSize { voiceVisible ? Self.compact : CGSize(width: 56, height: 56) }
    var launcherCenter: CGPoint {
        CGPoint(x: side == .left ? 28 : compactSize.width-28, y: 28)
    }
    var voiceHit: CGRect {
        guard voiceVisible else { return .null }
        if mode == .collapse { return CGRect(x: side == .left ? 56 : 0, y: 0, width: 50, height: 56) }
        return CGRect(x: side == .left ? 53 : 215, y: 222, width: 44, height: 44)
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
    let pad = CGRect(x: 10, y: 52, width: 292, height: 166)
    var rail: CGRect {
        CGRect(x: side == .left ? pad.minX : pad.maxX - 46, y: pad.minY, width: 46, height: pad.height)
    }
    private var tabFrame: CGRect {
        let space: CGFloat = voiceVisible ? 46 : 0
        return .init(x: side == .left ? 55+space : 13, y: 222, width: 244-space, height: 44)
    }
    var buttons: [(Tool, CGRect)] {
        guard mode != .collapse else { return [] }
        var result: [(Tool, CGRect)] = [(.collapse, CGRect(x: side == .left ? 7 : 261, y: 222, width: 44, height: 44))]
        let tabWidth = tabFrame.width / 3
        for (index, tool) in Self.tabs.enumerated() {
            result.append((tool, CGRect(x: tabFrame.minX + tabWidth * CGFloat(index), y: tabFrame.minY,
                                        width: tabWidth, height: tabFrame.height)))
        }
        if mode == .more {
            let quick: [Tool] = [.leftSpace, .mission, .rightSpace, .prevTab, .lastApp, .nextTab,
                                 .settings, .precision, .swap]
            for (index, tool) in quick.enumerated() {
                result.append((tool, CGRect(x: 9 + (index % 3) * 98, y: 8 + (2 - index / 3) * 70, width: 98, height: 70)))
            }
        } else {
            let footer: [Tool] = mode == .reader
                ? [.back, .forward, .top, .bottom, .pageUp, .pageDown]
                : [.back, .forward, .zoomOut, .zoomIn, .rightClick, .click]
            for (index, tool) in footer.enumerated() {
                var slot = index
                if side == .left {
                    slot = index < 4 ? index + 2 : (mode == .pad ? 5 - index : index - 4)
                }
                result.append((tool, CGRect(x: 9 + slot * 49, y: 4, width: 49, height: 46)))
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
    private func configure() {
        let compact = mode == .collapse
        handle.isHidden = !compact
        handle.active = false
        microphone.isHidden = !voiceVisible
        micDivider.isHidden = !compact || !voiceVisible
        segments.isHidden = compact
        segments.selectedSegment = Self.tabs.firstIndex(of: mode) ?? 0
        field.isHidden = compact || mode == .more
        material.radius = compact ? 22 : 24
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
            button.frame = frame
        }
        for (i, line) in separators.enumerated() {
            line.isHidden = compact
            line.frame = mode == .more
                ? CGRect(x: 26, y: 77 + i*70, width: 260, height: 1)
                : CGRect(x: 106 + i*98, y: 18, width: 1, height: 18)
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
        field.updateAccessibility()
        field.needsDisplay = true
    }
    override func layout() {
        super.layout()
        material.frame = mode == .collapse ? bounds.insetBy(dx: 6, dy: 6) : bounds
        material.layoutSubtreeIfNeeded()
        if mode == .collapse {
            handle.frame = CGRect(x: launcherCenter.x-28, y: 0, width: 44, height: 44)
            microphone.frame = CGRect(x: side == .left ? 50 : 0, y: 0, width: 44, height: 44)
            micDivider.frame = CGRect(x: 46.5, y: 13, width: 1, height: 18)
        } else if voiceVisible {
            microphone.frame = voiceHit
        }
        field.frame = pad
        let h = min(44, max(28, segments.intrinsicContentSize.height))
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
        Ink.symbol(active ? "mic.fill" : "mic", at: p, size: 18,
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
        setAccessibilityHelp("向内横滑打开阅读，向上滑切换应用。")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityPerformPress() -> Bool {
        onOpen?()
        return true
    }
    override func draw(_ dirtyRect: NSRect) {
        if active { Ink.circle(bounds.center, 21.5, NSColor.labelColor.withAlphaComponent(0.09)) }
        Ink.symbol("hand.tap", at: bounds.center, size: 19, color: .labelColor, weight: .medium)
    }
}
