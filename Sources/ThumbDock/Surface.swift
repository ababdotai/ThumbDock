import AppKit
import ThumbCore

enum Tool: String, CaseIterable, Codable {
    case collapse, pad, reader, more, back, forward, zoomOut, zoomIn, rightClick, enter
    case pageUp, pageDown, top, bottom, leftSpace, rightSpace, mission, lastApp, prevTab, nextTab
    case settings, precision
    // Keep the old layout key so custom positions and hidden buttons survive upgrades.
    case quit = "swap"

    var label: (String, String) {
        switch self {
        case .collapse: return ("chevron.down", uiText("Collapse", "收起"))
        case .pad: return ("cursorarrow", uiText("Trackpad", "触控板"))
        case .reader: return ("book", uiText("Pages", "翻页"))
        case .more: return ("square.grid.2x2", uiText("Tools", "工具"))
        case .back: return ("chevron.left", uiText("Back", "返回"))
        case .forward: return ("chevron.right", uiText("Forward", "前进"))
        case .zoomOut: return ("minus.magnifyingglass", uiText("Zoom Out", "缩小"))
        case .zoomIn: return ("plus.magnifyingglass", uiText("Zoom In", "放大"))
        case .rightClick: return ("computermouse", uiText("Right Click", "右键"))
        case .enter: return ("return", uiText("Return", "回车"))
        case .pageUp: return ("chevron.up", uiText("Previous", "上一页"))
        case .pageDown: return ("chevron.down", uiText("Next", "下一页"))
        case .top: return ("arrow.up.to.line", uiText("Top", "顶部"))
        case .bottom: return ("arrow.down.to.line", uiText("Bottom", "底部"))
        case .leftSpace: return ("arrow.left.to.line", uiText("Space Left", "左侧桌面"))
        case .rightSpace: return ("arrow.right.to.line", uiText("Space Right", "右侧桌面"))
        case .mission: return ("rectangle.3.group", uiText("Mission Control", "调度中心"))
        case .lastApp: return ("rectangle.on.rectangle", uiText("Switch Apps", "切换应用"))
        case .prevTab: return ("chevron.backward.square", uiText("Previous Tab", "上一标签"))
        case .nextTab: return ("chevron.forward.square", uiText("Next Tab", "下一标签"))
        case .settings: return ("gearshape", uiText("Settings", "设置"))
        case .precision: return ("scope", uiText("Precision", "精细定位"))
        case .quit: return ("power", uiText("Quit", "退出"))
        }
    }
}

private final class PanelButton: NSButton {
    let tool: Tool
    private let tile: Bool
    var excluded: Bool? { didSet { needsDisplay = true } }
    var dropTarget = false { didSet { needsDisplay = true } }
    var primary = false { didSet { if primary != oldValue { needsDisplay = true } } }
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
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let fg: NSColor = primary ? .alternateSelectedControlTextColor : .labelColor
        if page || primary {
            Ink.box(rect, (page ? 15 : 11) * scale, primary ? .selectedContentBackgroundColor : .controlBackgroundColor,
                    primary ? nil : UIOptions.border, width: UIOptions.highContrast ? 1.25 : 0.55)
        }
        if isHighlighted || inside {
            Ink.box(rect, (page ? 15 : 11) * scale, fg.withAlphaComponent(isHighlighted ? 0.19 : 0.07))
        }
        if page {
            Ink.symbol(tool.label.0, at: .init(x: center.x - 29 * scale, y: center.y),
                       size: 15 * scale, color: fg, weight: .semibold)
            Ink.text(tool.label.1, at: .init(x: center.x + 11 * scale, y: center.y),
                     size: max(14, 15 * scale), color: fg, weight: .semibold, maxWidth: 54 * scale)
        } else {
            let up: CGFloat = isFlipped ? -1 : 1
            Ink.symbol(tool.label.0, at: .init(x: center.x, y: center.y + up * 10 * scale),
                       size: 15 * scale, color: fg)
            Ink.text(tool.label.1, at: .init(x: center.x, y: center.y - up * 11 * scale),
                     size: max(12, 12 * scale), color: fg, weight: .medium)
        }
    }
    private func drawFooterLabel(_ color: NSColor, weight: NSFont.Weight) {
        if tool == .rightClick && InterfaceLanguage.current == .english {
            let line = (isFlipped ? 6.2 : -6.2) * scale
            Ink.text("Right", at: .init(x: bounds.midX, y: bounds.midY - line), size: 11.5 * scale, color: color, weight: weight)
            Ink.text("Click", at: .init(x: bounds.midX, y: bounds.midY + line), size: 11.5 * scale, color: color, weight: weight)
        } else {
            Ink.text(title, at: bounds.center, size: max(12, 13 * scale), color: color, weight: weight, maxWidth: bounds.width - 15 * scale)
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        if let excluded {
            let accent = NSColor.controlAccentColor
            let frame = bounds.insetBy(dx: 2, dy: 2)
            Ink.box(frame, 10, accent.withAlphaComponent(dropTarget ? 0.22 : 0.045),
                    dropTarget ? accent : UIOptions.border, width: dropTarget ? 2 : 0.7)
            let fg = excluded ? NSColor.secondaryLabelColor : .labelColor
            let y = isFlipped ? -1.0 : 1.0
            Ink.symbol(excluded ? "eye.slash" : tool.label.0, at: .init(x: frame.midX, y: frame.midY+y*8),
                       size: 14, color: fg)
            Ink.text(tool.label.1, at: .init(x: frame.midX, y: frame.midY-y*9), size: 11.5, color: fg, maxWidth: frame.width - 4)
            return
        }
        if paging { drawPagingButton(); return }
        let selected = tool == .precision && state == .on
        if primary {
            let fill = bounds.insetBy(dx: 3, dy: tile ? 3 : 5)
            let radius = (tile ? 12.0 : 10.0)*scale
            Ink.box(fill, radius, .selectedContentBackgroundColor)
            if inside || isHighlighted {
                Ink.box(fill, radius, NSColor.black.withAlphaComponent(isHighlighted ? 0.19 : 0.07))
            }
            if !tile {
                let fg = NSColor.alternateSelectedControlTextColor
                if title.isEmpty {
                    Ink.symbol(tool.label.0, at: bounds.center, size: 15*scale, color: fg, weight: .semibold)
                } else {
                    drawFooterLabel(fg, weight: .semibold)
                }
                return
            }
        } else if inside || isHighlighted || selected {
            let color: NSColor = .labelColor
            Ink.box(bounds.insetBy(dx: 3, dy: 5), 11,
                    color.withAlphaComponent(isHighlighted ? 0.16 : selected ? 0.12 : 0.065))
        }
        if !tile && !title.isEmpty && InterfaceLanguage.current == .english {
            drawFooterLabel(.labelColor, weight: .medium)
            return
        }
        guard tile else { super.draw(dirtyRect); return }
        // NSButton's imageAbove places its image against the top edge of a
        // tall hit area. Keep both lines centered as one control instead.
        let center = bounds.center
        let tint: NSColor = primary ? .alternateSelectedControlTextColor : .labelColor
        let up: CGFloat = isFlipped ? -1 : 1
        Ink.symbol(tool.label.0, at: .init(x: center.x, y: center.y + up*10*scale), size: 18*scale,
                   color: tool == .quit ? .systemRed : tint)
        Ink.text(title, at: .init(x: center.x, y: center.y - up*14*scale), size: max(12,12*scale),
                 color: tint, weight: primary ? .semibold : selected ? .medium : .regular, maxWidth: bounds.width - 8)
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
    var moving: Bool { mouseDraggingPanel || handle.moving }
    func canMovePanel(at point: CGPoint) -> Bool {
        !training && !editingButtons && bounds.contains(point) && !voiceHit.contains(point)
            && (mode == .collapse || point.y >= topY)
    }
    let arrangement: PanelLayout
    var editingButtons = false { didSet { if oldValue != editingButtons { configure() } } }
    private let hint = NSTextField(labelWithString: "")
    private var showsMic: Bool { voiceVisible && !editingButtons }
    var voiceHit: CGRect {
        guard showsMic else { return .null }
        if mode == .collapse {
            return CGRect(x: side == .left ? handleSize : 0, y: 0, width: compactSize.width-handleSize, height: handleSize)
        }
        let margin = edgeX + topSize + 2
        return CGRect(x: side == .left ? margin : expandedSize.width-margin-topSize, y: topY, width: topSize, height: topSize)
    }
    static let expanded = CGSize(width: 312, height: 272)
    static let tabs: [Tool] = [.pad, .reader, .more]
    let side: Side
    var toolsSide: Side { didSet { if oldValue != toolsSide && mode == .more { configure() } } }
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
        microphone.setAccessibilityLabel(uiText("Voice input, ", "语音输入，") + profile.label)
        microphone.setAccessibilityHelp(profile.hint)
        microphone.toolTip = profile.label + " · " + profile.hint
    }
    private var controls: [Tool: PanelButton] = [:]
    private var separators: [NSBox] = []
    private var pointerInside = false
    private var mouseDraggingPanel = false
    private(set) var moveCursor: NSCursor?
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
    var training = false { didSet { if oldValue != training { configure() } } }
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
    private var contentTop: CGFloat { topY - (editingButtons ? 26 : 0) }
    private var actionY: CGFloat { contentTop - 2 - actionHeight }
    private func items(_ group: ButtonGroup) -> [Tool] {
        arrangement.buttons(group, side: group == .tools ? toolsSide : side, editing: editingButtons || training)
    }
    var pad: CGRect {
        let width = expandedSize.width - 2 * margin
        if mode == .reader {
            let reserved = items(.pages).isEmpty ? 0 : pageWidth + gap
            let x = margin + (side == .left ? reserved : 0)
            let top = items(.navigation).isEmpty ? contentTop - 4 : actionY - gap
            return .init(x: x, y: margin, width: width - reserved, height: top - margin)
        }
        let y = items(.footer).isEmpty ? margin : footerY + footerHeight + 2
        return CGRect(x: margin, y: y, width: width, height: contentTop - 4 - y)
    }
    var inputArea: CGRect { mode == .reader ? pad : pad.insetBy(dx: -8, dy: -2) }
    var rail: CGRect {
        let width = max(44, (46 * scale).rounded())
        return CGRect(x: side == .left ? pad.minX : pad.maxX - width, y: pad.minY, width: width, height: pad.height)
    }
    private var tabFrame: CGRect {
        let reserved = edgeX + topSize + 4 + (showsMic ? topSize+2 : 0)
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
            let quick = items(.tools)
            let cols = min(3, max(1, quick.count))
            let rows = max(1, (quick.count + cols - 1)/cols)
            for (index, tool) in quick.enumerated() {
                let lastRow = index / cols == rows - 1
                let indent = toolsSide == .right && lastRow ? rows * cols - quick.count : 0
                let x = CGFloat(index % cols + indent), y = CGFloat(rows - 1 - index/cols)
                let width = (w - 2*gap)/CGFloat(cols), height = (contentTop-2*gap)/CGFloat(rows)
                let left = (x*width).rounded(), bottom = (y*height).rounded()
                result.append((tool, CGRect(x: gap+left, y: gap+bottom,
                    width: ((x+1)*width).rounded()-left, height: ((y+1)*height).rounded()-bottom)))
            }
        } else if mode == .reader {
            let actions = items(.navigation)
            let count = CGFloat(max(1, actions.count))
            let width = (w-2*margin-(count-1)*gap)/count
            for (i, tool) in actions.enumerated() {
                result.append((tool, .init(x: margin + CGFloat(i)*(width+gap), y: actionY, width: width, height: actionHeight)))
            }
            let x = side == .left ? margin : w-margin-pageWidth
            let pages = items(.pages)
            let h = pages.count == 2 ? (pad.height-gap)/2 : pad.height
            for (i, tool) in pages.enumerated() {
                result.append((tool, .init(x: x, y: pad.maxY-h-CGFloat(i)*(h+gap), width: pageWidth, height: h)))
            }
        } else {
            let footer = items(.footer)
            let count = CGFloat(max(1, footer.count))
            let width = floor((w-2*gap)/count)
            for (index, tool) in footer.enumerated() {
                result.append((tool, CGRect(x: w/2 + (CGFloat(index)-count/2)*width, y: footerY, width: width, height: footerHeight)))
            }
        }
        return result
    }

    init(side: Side, arrangement: PanelLayout) {
        self.arrangement = arrangement
        self.side = side
        self.toolsSide = side
        super.init(frame: .init(origin: .zero, size: Self.compact))
        allowedTouchTypes = .direct
        // The panel stays non-key. Track movement even while another app is active.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited,
                        .mouseMoved, .inVisibleRect], owner: self))
        addSubview(material)
        hint.alignment = .center
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: 12, weight: .medium)
        material.body.addSubview(hint)
        material.body.addSubview(handle)
        field.toolTip = uiText("Slide on the strip to scroll. Tap to scroll with the full pad.", "侧边竖条可滚动，轻点竖条可切换全板滚动")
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
        reloadLanguage()
    }
    func reloadLanguage() {
        controls.values.forEach { $0.removeFromSuperview() }
        controls.removeAll()
        handle.toolTip = uiText("Click to open the trackpad or drag to move. On the touchscreen, swipe for shortcuts or hold to move.", "点按打开触控板，拖动可移动入口。触屏滑动选择快捷操作，长按后拖动入口。")
        segments.setAccessibilityLabel(uiText("Panel mode", "操作模式"))
        handle.setAccessibilityLabel(uiText("Open Trackpad", "打开触控板"))
        handle.setAccessibilityHelp(handle.toolTip)
        microphone.setAccessibilityValue(microphone.active ? uiText("Pressed", "已按下") : uiText("Released", "已松开"))
        for (idx, tab) in Self.tabs.enumerated() {
            segments.setLabel(tab.label.1, forSegment: idx)
            segments.setToolTip(tab.label.1, forSegment: idx)
        }
        setAccessibilityLabel(side == .left ? uiText("Left corner", "左侧入口") : uiText("Right corner", "右侧入口"))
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
    @objc private func command(_ sender: PanelButton) {
        recordButton(sender.tool)
        onAction?(sender.tool)
    }
    func recordButton(_ tool: Tool) {
        guard !editingButtons, !training, controls[tool] != nil, tool != .collapse else { return }
        arrangement.record(tool, mode: mode)
        updatePrimary()
    }
    var primaryTools: Set<Tool> { Set(controls.compactMap { $0.value.primary ? $0.key : nil }) }
    private func updatePrimary() {
        let primary = editingButtons ? nil : arrangement.primary(in: mode, visible: Set(controls.keys), training: training)
        for (tool, button) in controls {
            button.primary = tool == primary
        }
    }

    func button(for tool: Tool) -> NSButton? { controls[tool] }
    private func control(at p: CGPoint) -> NSControl? {
        guard mode != .collapse else { return nil }
        // Track title-bar presses through release, so a drag across tabs
        // moves the window without selecting a different tab.
        if canMovePanel(at: p) { return nil }
        if segments.frame.contains(p) { return segments }
        // A native NSButton enters synchronous mouse tracking. The grip and
        // editable tiles need the whole stream, including drags outside bounds.
        if editingButtons { return nil }
        return controls.values.first { $0.tool != .collapse && $0.frame.contains(p) }
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        guard !isHidden, bounds.contains(p) else { return nil }
        return control(at: p) ?? self
    }
    // A physical trackpad delivers a secondary mouse event, not direct touches.
    override func rightMouseDown(with event: NSEvent) {
        guard !editingButtons, mode == .pad, inputArea.contains(convert(event.locationInWindow, from: nil)),
              event.cgEvent?.getIntegerValueField(.eventSourceUserData) != ContactRecognizer.tag
            else { return }
        onAction?(.rightClick)
    }
    func previewSwap(_ source: Tool, at point: CGPoint, delta: CGPoint) {
        guard let button = controls[source], let group = ButtonGroup.group(for: source, mode: mode),
              let origin = buttons.first(where: { $0.0 == source })?.1 else { return }
        for (tool, frame) in buttons where group.tools.contains(tool) {
            controls[tool]?.dropTarget = tool != source && frame.contains(point)
        }
        if material.body.subviews.last !== button {
            material.body.addSubview(button, positioned: .above, relativeTo: nil)
        }
        button.frame = PanelLayout.constrain(origin.offsetBy(dx: delta.x, dy: delta.y), to: bounds)
        button.alphaValue = 0.8
    }
    func configure() {
        let compact = mode == .collapse
        handle.isHidden = !compact
        handle.active = false
        microphone.isHidden = !showsMic
        let empty = mode == .more && items(.tools).isEmpty
        hint.isHidden = !editingButtons && !empty
        hint.stringValue = empty ? uiText("Restore buttons in Customize Buttons…", "在菜单栏「自定义按钮…」中恢复按钮") : uiText("Drag to move · Tap to hide or show · ✓ Done", "拖动换位 · 轻点隐藏或显示 · 点 ✓ 完成")
        hint.frame = CGRect(x: 0, y: empty ? topY / 2 - 12 : contentTop, width: expandedSize.width, height: 24)
        micDivider.isHidden = !compact || !voiceVisible
        segments.isHidden = compact
        segments.selectedSegment = Self.tabs.firstIndex(of: mode) ?? 0
        field.isHidden = compact || mode == .more
        segments.font = .systemFont(ofSize: InterfaceLanguage.current == .english ? 12 * scale : max(12, 13*scale))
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
            button.alphaValue = 1
            button.dropTarget = false
            button.excluded = nil
            if tool == .collapse {
                let symbol = editingButtons ? "checkmark.circle.fill" : tool.label.0
                button.image = Ink.icon(symbol, (editingButtons ? 21 : 15) * scale)
                button.toolTip = editingButtons ? uiText("Done Editing", "完成编辑") : uiText("Tap to collapse or drag to move the panel.", "轻点收起，拖动可移动面板")
                button.setAccessibilityLabel(editingButtons ? uiText("Done Editing", "完成编辑") : uiText("Collapse", "收起"))
                button.contentTintColor = editingButtons ? .controlAccentColor : .labelColor
            } else if editingButtons, let group = ButtonGroup.group(for: tool, mode: mode) {
                let hidden = arrangement.hidden(tool, in: group)
                button.excluded = hidden
                button.toolTip = (hidden ? uiText("Show ", "显示") : uiText("Hide ", "隐藏")) + tool.label.1
                button.setAccessibilityLabel(button.toolTip)
            } else {
                let label = tool == .quit ? uiText("Quit ThumbDock", "退出 ThumbDock") : tool.label.1
                button.toolTip = label
                button.setAccessibilityLabel(label)
            }
        }
        for (i, line) in separators.enumerated() {
            line.isHidden = compact || editingButtons || (mode == .reader && (i == 1 || items(.navigation).count != 4))
                || (mode == .more && items(.tools).count != 9) || (mode == .pad && items(.footer).count != 6)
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
        updatePrimary()
        updatePrecision()
        updateField()
        needsLayout = true
    }
    private func updatePrecision() {
        if !editingButtons, let b = controls[.precision] {
            b.state = precision ? .on : .off
            b.title = precision ? uiText("Normal", "恢复速度") : uiText("Precision", "精细定位")
            b.toolTip = precision ? uiText("Restore normal pointer speed", "关闭精细定位，恢复指针速度") : uiText("Slow the pointer for small targets", "降低指针速度，便于点按小目标")
            b.contentTintColor = precision ? .controlAccentColor : .labelColor
            b.setAccessibilityLabel(precision ? uiText("Turn off precision mode", "关闭精细定位") : uiText("Turn on precision mode", "开启精细定位"))
        }
        field.needsDisplay = true
    }
    private func updateField() {
        field.toolTip = mode == .reader ? uiText("Slide up to read on or down to go back. Slide farther for speed. Lift to stop. Tap for the next page or swipe to navigate.", "上滑看下文，下滑回看。滑得越远越快，松手即停。轻点下一页，横滑返回或前进。") :
            fullScroll ? uiText("Slide one finger in any direction. Tap the strip to move the pointer again.", "单指向任意方向滑动。轻点侧边“指针”恢复移动。") : uiText("Tap with two fingers to right-click. Hold to drag. Tap the strip to scroll with the entire pad.", "双指轻点或双指双击打开右键菜单。长按拖动。轻点侧边竖条切换全板滚动。")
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
        material.field = field.isHidden ? nil : pad
        let h = min(topSize, max(28, segments.intrinsicContentSize.height))
        segments.frame = CGRect(x: tabFrame.minX, y: round(tabFrame.midY - h/2), width: tabFrame.width, height: h)
        if pointerInside { refreshMoveCursor() }
    }
    override func mouseEntered(with event: NSEvent) {
        mouseMoved(with: event)
    }
    override func mouseMoved(with event: NSEvent) {
        if !pointerInside {
            pointerInside = true
            onHover?(true)
        }
        updateMoveCursor(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseExited(with event: NSEvent) { endHover() }
    func endHover() {
        pointerInside = false
        updateMoveCursor(at: nil)
        onHover?(false)
    }
    func setMoving(_ value: Bool, direct: Bool) {
        guard value != moving else { return }
        handle.moving = value && direct
        mouseDraggingPanel = value && !direct
        refreshMoveCursor()
    }
    private func refreshMoveCursor() {
        let point = window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) }
        updateMoveCursor(at: pointerInside ? point : nil)
    }
    private func updateMoveCursor(at point: CGPoint?) {
        let cursor: NSCursor?
        if moving { cursor = mouseDraggingPanel ? .closedHand : nil }
        else if let point, canMovePanel(at: point) { cursor = .openHand }
        else { cursor = nil }
        moveCursor = cursor
        PanelCursor.update(for: self)
    }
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
            setAccessibilityValue(active ? uiText("Pressed", "已按下") : uiText("Released", "已松开"))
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
    var moving = false { didSet { needsDisplay = true } }
    var onOpen: (() -> Void)?
    var active = false { didSet { if active != oldValue { needsDisplay = true } } }
    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityPerformPress() -> Bool {
        onOpen?()
        return true
    }
    override func draw(_ dirtyRect: NSRect) {
        if active { Ink.circle(bounds.center, 21.5, NSColor.labelColor.withAlphaComponent(0.09)) }
        Ink.symbol(moving ? "arrow.up.and.down.and.arrow.left.and.right" : "hand.tap", at: bounds.center, size: 19 * bounds.height / 44, color: .labelColor, weight: .medium)
    }
}
