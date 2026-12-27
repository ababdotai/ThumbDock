import AppKit
import UniformTypeIdentifiers
import ThumbCore

/// Practice lives in the settings window. Switching away ends the isolated session.
@MainActor final class Practice: NSViewController {
    var onClose: () -> Void = {}
    private(set) var active = false
    private(set) var topic: Lesson = .drag
    var voice = VoiceProfile(name: "微信输入法", chord: .fn, trigger: .hold)
    private let board = PracticeBoard(frame: CGRect(x: 20, y: 104, width: 510, height: 262))
    private let diagram = Illustration()
    private let sample = ReadingSample()
    private let heading = NSTextField(labelWithString: "")
    private let message = NSTextField(labelWithString: "")
    private let metrics = NSTextField(labelWithString: "")
    private let instructions = NSTextField(wrappingLabelWithString: "")
    init() { super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() {
        let view = NSView(frame: CGRect(origin: .zero, size: Guide.size))
        self.view = view
        heading.font = .systemFont(ofSize: 16, weight: .semibold)
        heading.frame = CGRect(x: 20, y: 408, width: 506, height: 24)
        view.addSubview(heading)
        instructions.font = .systemFont(ofSize: 13)
        instructions.textColor = .secondaryLabelColor
        instructions.frame = CGRect(x: 20, y: 375, width: 510, height: 28)
        view.addSubview(instructions)
        board.setAccessibilityElement(true)
        board.setAccessibilityRole(.group)
        board.setAccessibilityLabel(uiText("Practice dragging a document", "文稿拖移练习"))
        view.addSubview(board)
        for surface in [sample as NSView, diagram] {
            surface.frame = board.frame
            view.addSubview(surface)
        }
        message.frame = CGRect(x: 22, y: 74, width: 240, height: 20)
        message.font = .systemFont(ofSize: 13, weight: .medium)
        view.addSubview(message)
        metrics.alignment = .right
        metrics.frame = CGRect(x: 266, y: 74, width: 264, height: 20)
        metrics.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        metrics.textColor = .secondaryLabelColor
        view.addSubview(metrics)
        let separator = NSBox()
        separator.boxType = .separator
        separator.frame = CGRect(x: 20, y: 59, width: 510, height: 1)
        view.addSubview(separator)
        let caption = NSTextField(labelWithString: uiText("Gestures only affect this window.", "练习时，角落手势只在这里生效。"))
        caption.font = .systemFont(ofSize: 12)
        caption.textColor = .secondaryLabelColor
        caption.frame = CGRect(x: 20, y: 21, width: 293, height: 19)
        view.addSubview(caption)
        let reset = NSButton(title: uiText("Try Again", "再试一次"), target: self, action: #selector(resetBoard))
        reset.controlSize = .large
        reset.frame = CGRect(x: 327, y: 11, width: 98, height: 39)
        view.addSubview(reset)
        let done = NSButton(title: uiText("Done", "结束练习"), target: self, action: #selector(close))
        done.controlSize = .large
        done.keyEquivalent = "\r"
        done.frame = CGRect(x: 431, y: 11, width: 102, height: 39)
        view.addSubview(done)
        resetBoard()
    }
    override func cancelOperation(_ sender: Any?) { close() }
    @objc func close() { if active { onClose() } }
    func start(_ lesson: Lesson) {
        _ = view
        active = true
        topic = lesson
        resetBoard()
    }
    func changedMode(_ tool: Tool) {
        guard active else { return }
        if tool == .reader && topic != .reader { start(.reader) }
        else if tool == .pad && (topic == .reader || topic == .corner || topic == .voice) { start(.pointer) }
    }
    func finish() { active = false }
    @objc func resetBoard() {
        let reading = topic == .scroll || topic == .reader
        board.isHidden = topic == .corner || topic == .voice || reading
        diagram.isHidden = topic != .corner && topic != .voice
        diagram.topic = topic
        diagram.held = false
        diagram.voiceLabel = voice.label + "   " + voice.chord.label
        diagram.left = UserDefaults.standard.integer(forKey: "sides") == 1
        diagram.needsDisplay = true
        sample.isHidden = !reading
        sample.jump(to: 0)
        board.reset(topic)
        board.setAccessibilityLabel(topic.title + uiText(" Practice", "练习"))
        sync()
    }
    func apply(_ action: PadAction) {
        guard active else { return }
        board.apply(action)
        if !sample.isHidden {
            switch action {
            case let .scroll(_, dy): sample.move(-dy)
            case .pageDown: sample.move(220)
            default: break
            }
        }
        sync()
    }
    func shortcut(_ tool: Tool) {
        guard active else { return }
        board.shortcut(tool)
        if !sample.isHidden {
            switch tool {
            case .pageUp: sample.move(-220)
            case .pageDown: sample.move(220)
            case .top: sample.jump(to: 0)
            case .bottom: sample.jump(to: .greatestFiniteMagnitude)
            default: break
            }
        }
        sync()
    }
    func feedback(_ text: String) {
        guard active else { return }
        message.stringValue = text
        board.setAccessibilityValue(text)
    }
    func voiceFeedback(pressed: Bool, cancelled: Bool = false) {
        guard active else { return }
        diagram.held = pressed
        diagram.needsDisplay = true
        if cancelled { feedback(uiText("Canceled", "操作已取消")); return }
        if voice.trigger == .hold {
            feedback((pressed ? uiText("Pressed ", "按下 ") : uiText("Released ", "松开 ")) + voice.chord.label)
        } else {
            feedback(pressed ? uiText("Lift to trigger", "松手触发") : voice.trigger.description + " " + voice.chord.label)
        }
    }
    var readingPosition: CGFloat { sample.position }
    var succeeded: Bool { board.success }
    private func sync() {
        let status = board.status
        if message.stringValue != status {
            message.stringValue = status
            board.setAccessibilityValue(status)
        }
        let distances = topic == .voice ? uiText("Simulated keys only", "仅模拟按键") : topic == .corner ? "" : sample.isHidden ? board.metrics : sample.progress
        if metrics.stringValue != distances { metrics.stringValue = distances }
        let title: String, tip: String
        switch topic {
        case .voice:
            title = uiText("Try the corner mic", "试试屏幕下角的麦克风")
            tip = voice.hint + uiText(" No audio is recorded in practice.", "练习时不会录音。")
        case .corner:
            title = uiText("Try the corner controls", "试试角落按钮")
            tip = uiText("Swipe inward from the hand for Pages. Tap it to open the trackpad.", "按住手指图标，朝屏幕中央横滑打开翻页。轻点可打开触控板。")
        case .pointer:
            title = uiText("Point at the document and tap", "移动指针，点按文稿")
            tip = uiText("Slide to the document, then tap. Try tapping twice.", "在下角触控板上滑动，移到文稿上再轻点。试试连续轻点两次。")
        case .drag:
            title = uiText("Drag the document into the folder", "试着把文稿拖进文件夹")
            tip = board.success ? uiText("Done! Try the scroll strip or pinch to zoom.", "移入成功。试试滑动侧边滚动条，或双指捏合缩放。")
                : uiText("Tap, pause on the second tap and drag right. Or hold for 0.4 seconds first.", "轻点一次，第二次按稳片刻后向右拖。也可以长按约 0.4 秒再拖。")
        case .scroll:
            title = uiText("Scroll with one finger", "用一根手指滚动短文")
            tip = uiText("Slide on the scroll strip or tap it to scroll with the entire pad.", "在触控板的侧边竖条上滑动。轻点竖条，也可以用整块触控板滚动。")
        case .reader:
            title = uiText("Try Pages and Auto Scroll", "试试翻页和连续滚动")
            tip = uiText("Tap Next or Previous. Slide up or down and hold in Auto Scroll. Lift to stop.", "点“下一页”或“上一页”。在连续滚动区上下滑动，保持速度，松手即停。")
        case .zoom:
            title = uiText("Zoom the document", "放大或缩小文稿")
            tip = uiText("Pinch with two fingers or tap the zoom buttons at the bottom.", "在下角触控板上张开或捏合两指，也可以轻点底部的放大和缩小按钮。")
        }
        if heading.stringValue != title { heading.stringValue = title }
        if instructions.stringValue != tip { instructions.stringValue = tip }
    }
}

private final class PracticeBoard: NSView {
    struct Session {
        var cursor = CGPoint(x: 124, y: 140)
        var file = CGPoint(x: 124, y: 140)
        var scroll = CGPoint.zero
        var zoom: CGFloat = 1
        var dragging = false
        var grab: CGPoint?
        var pulse = false
        var completed = false
        var message = uiText("Pointer ready", "指针已就位")
    }
    private let target = CGPoint(x: 386, y: 140)
    private let fileIcon = NSWorkspace.shared.icon(for: .plainText)
    private let folderIcon = NSWorkspace.shared.icon(for: .folder)
    private var state = Session()
    private var topic: Lesson = .drag
    var success: Bool { state.completed }
    var status: String { state.message }
    var metrics: String {
        let offset = abs(state.scroll.x) > abs(state.scroll.y) ? state.scroll.x : state.scroll.y
        return uiText("Scroll  \(Int(offset.rounded())) pt      Zoom  \(Int((state.zoom * 100).rounded()))%", "滚动  \(Int(offset.rounded())) pt      缩放  \(Int((state.zoom * 100).rounded()))%")
    }
    private var onFile: Bool {
        !success && hypot(state.cursor.x - state.file.x, state.cursor.y - state.file.y) <= 34 * state.zoom
    }
    private var nearTarget: Bool { hypot(target.x - state.file.x, target.y - state.file.y) <= 45 * state.zoom }
    func reset(_ topic: Lesson) {
        self.topic = topic
        state = Session()
        if topic == .pointer || topic == .zoom { state.file = CGPoint(x: bounds.midX, y: 140) }
        if [.corner, .scroll, .reader, .voice].contains(topic) { state.message = uiText("Ready", "准备就绪") }
        needsDisplay = true
    }
    private func bounded(_ p: CGPoint, inset: CGFloat) -> CGPoint {
        let frame = bounds.insetBy(dx: inset, dy: inset)
        return CGPoint(x: min(frame.maxX, max(frame.minX, p.x)), y: min(frame.maxY, max(frame.minY, p.y)))
    }
    func apply(_ action: PadAction) {
        state.pulse = false
        switch action {
        case let .move(dx, dy):
            // Drag practice already starts on the file. Keep displacement at
            // actual pointer scale so a single stroke can reach the folder.
            let gain: CGFloat = topic == .drag ? 1 : 0.36
            state.cursor = bounded(.init(x: state.cursor.x + dx * gain,
                                         y: state.cursor.y + dy * gain), inset: 11)
            if let offset = state.grab {
                state.file = bounded(.init(x: state.cursor.x + offset.x,
                                          y: state.cursor.y + offset.y), inset: 32 * state.zoom)
            }
            state.message = state.grab != nil ? (nearTarget ? uiText("Lift to drop", "松手放入") : uiText("Dragging", "正在拖移")) : uiText("Moving pointer", "移动指针")
        case .click(let count):
            state.pulse = true
            state.message = count > 1 ? uiText("Double Tap", "双击") : uiText("Tap", "单击")
            if onFile { state.message += uiText(" Document", "文稿") }
        case .rightClick:
            state.pulse = true
            state.message = uiText("Right-click", "右键点按")
        case .dragStart:
            state.dragging = true
            if topic == .drag && onFile {
                state.grab = CGPoint(x: state.file.x - state.cursor.x, y: state.file.y - state.cursor.y)
            }
            state.message = onFile ? uiText("Document selected", "已选中文稿") : uiText("Hold and drag", "按住拖移")
        case .dragEnd:
            state.dragging = false
            if nearTarget && state.grab != nil { state.completed = true }
            state.message = success ? uiText("Document moved to folder", "文稿已放入文件夹") : uiText("Released", "已松开")
            state.grab = nil
        case .scroll(let dx, let dy):
            state.scroll.x += dx
            state.scroll.y -= dy
            if abs(dx) > abs(dy) { state.message = dx > 0 ? uiText("Swiping right", "向右滑动") : uiText("Swiping left", "向左滑动") }
            else { state.message = dy > 0 ? uiText("Scrolling up", "向上滚动") : uiText("Scrolling down", "向下滚动") }
        case .zoomIn: shortcut(.zoomIn)
        case .zoomOut: shortcut(.zoomOut)
        case .back: shortcut(.back)
        case .forward: shortcut(.forward)
        case .pageDown: shortcut(.pageDown)
        }
        needsDisplay = true
    }
    func shortcut(_ tool: Tool) {
        state.pulse = false
        state.message = tool.label.1
        switch tool {
        case .zoomIn: state.zoom = min(1.65, state.zoom + 0.1)
        case .zoomOut: state.zoom = max(0.65, state.zoom - 0.1)
        case .pageUp: state.scroll.y -= 200
        case .pageDown: state.scroll.y += 200
        case .top: state.scroll.y = 0
        case .bottom: state.scroll.y = 2000
        default: break
        }
        state.file = bounded(state.file, inset: 32 * state.zoom)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        Ink.box(rect, 15, .controlBackgroundColor, UIOptions.border, width: 0.6)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: rect, xRadius: 15, yRadius: 15).addClip()
        let cx = bounds.midX
        let s = state.zoom
        let step = 27 * s
        let dots = NSBezierPath()
        for x in stride(from: (state.scroll.x*0.4).truncatingRemainder(dividingBy: step), to: bounds.width, by: step) {
            for y in stride(from: (state.scroll.y*0.4).truncatingRemainder(dividingBy: step), to: bounds.height, by: step) {
                dots.appendOval(in: CGRect(x: x, y: y, width: 1.4, height: 1.4))
            }
        }
        NSColor.labelColor.withAlphaComponent(0.09).setFill()
        dots.fill()
        func tile(_ icon: NSImage, _ point: CGPoint, _ caption: String, _ selected: Bool) {
            let size = 64*s
            let area = CGRect(x: point.x-size/2, y: point.y-size/2, width: size, height: size)
            if selected {
                Ink.box(area.insetBy(dx: -5, dy: -5), 10, NSColor.controlAccentColor.withAlphaComponent(0.15), .controlAccentColor)
            }
            icon.draw(in: area)
            if area.minY > 24 {
                Ink.text(caption, at: CGPoint(x: point.x, y: area.minY-15), size: 12)
            }
        }
        if topic == .drag && !success && state.grab == nil && !nearTarget {
            Ink.symbol("arrow.right", at: .init(x: cx, y: target.y), size: 23, color: .secondaryLabelColor, weight: .regular)
        }
        if topic == .drag { tile(folderIcon, target, uiText("Folder", "文件夹"), nearTarget && state.grab != nil) }
        if success {
            Ink.circle(.init(x: target.x+23*s, y: target.y-16*s), 11, .systemGreen, .white)
            Ink.symbol("checkmark", at: .init(x: target.x+23*s, y: target.y-16*s), size: 11, color: .white)
        } else {
            tile(fileIcon, state.file, uiText("Document", "文稿"), state.grab != nil || (state.pulse && onFile))
        }
        if state.pulse { Ink.circle(state.cursor, 15, .clear, .controlAccentColor, width: 1.5) }
        let cursor = state.dragging ? NSCursor.closedHand : NSCursor.arrow
        let image = cursor.image
        image.draw(at: .init(x: state.cursor.x - cursor.hotSpot.x, y: state.cursor.y + cursor.hotSpot.y - image.size.height),
                   from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// An actual local scroll view, so users can assess acceleration without
/// granting access to other applications or opening a real document.
private final class ReadingSample: NSScrollView {
    private(set) var position: CGFloat = 0
    private var limit: CGFloat { max(1, (documentView?.frame.height ?? 0) - contentSize.height) }
    var progress: String { uiText("Progress  \(Int((100 * position / limit).rounded()))%", "阅读进度  \(Int((100 * position / limit).rounded()))%") }
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 510, height: 262))
        hasVerticalScroller = true
        autohidesScrollers = true
        drawsBackground = false
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        let text = NSTextView(frame: CGRect(x: 0, y: 0, width: contentSize.width, height: 1800))
        text.isEditable = false
        text.isSelectable = false
        text.isVerticallyResizable = false
        text.backgroundColor = .controlBackgroundColor
        text.textContainerInset = CGSize(width: 17, height: 17)
        text.setAccessibilityLabel(uiText("Sample article", "阅读练习短文"))
        let sections = [
            (uiText("The City Wakes Up", "一座慢慢醒来的城市"), uiText("At dawn the corner shop rolls up its shutters. Steam curls around a bamboo lid as the first buns come out. A cyclist rests his bike against a tree and orders hot soy milk.", "天刚亮，街角的小店卷起了门。第一屉包子出笼，白汽从竹盖的缝隙冒出来。送报的人把单车停在树下，要了一杯热豆浆。")),
            (uiText("Down the Lane", "穿过小巷"), uiText("Last night’s rain still sits in shallow puddles on the paving stones. A child with a backpack walks beneath the eaves, picking out dry spots until one last jump sends a splash across both shoes.", "昨夜下过一阵雨，石板上还留着浅浅的水洼。一个背书包的孩子沿着屋檐走，专挑干燥的地方落脚。走到巷口，他忽然一跃，水花溅上了鞋。")),
            (uiText("The Early Ferry", "河边的早班船"), uiText("The clock strikes seven. The ferry lowers its ramp and a few cyclists roll aboard. A passenger sets down a basket and waves at a window across the river.", "码头的钟敲了七下。靠岸的渡船放下跳板，几辆自行车先上了船。有人把菜篮子搁在脚边，向对岸刚刚亮起的窗户挥了挥手。")),
            (uiText("The Corner Bookshop", "拐角的书店"), uiText("The owner carries a stack of books to the window. A train ticket slips out of an old album. The date is exactly ten years ago today. She puts it back between the pages and leaves the album in the sun.", "店主刚把一摞旧书搬到窗前。摊开的那本画册里夹着一张车票，日期是十年前的今天。她把书签放回原处，把画册留在阳光最好的位置。")),
            (uiText("Nine in the Morning", "上午九点"), uiText("The shadows have drawn back beneath the benches. A bell rings across the square as a flower seller wheels past with a cart of white daisies. The ferry returns with a group of children in yellow hats.", "树影已经缩到长椅底下。广场上响起一阵清脆的铃声，卖花的人推着一车白色雏菊经过。早班船又靠岸了，这回带来的是一群戴黄帽子的小学生。")),
            (uiText("One More Block", "再走一段路"), uiText("A cat asleep on a bench opens one eye at the sound of footsteps, then buries its face in its paws. Around the bend every seat in the corner shop is taken.", "路边的长椅上躺着一只猫。它睁开一只眼，看了看停下脚步的人，又把脸埋回爪子里。转过前面的弯，街角的小店已经坐满了客人。"))
        ]
        let content = NSMutableAttributedString()
        let titleStyle = NSMutableParagraphStyle()
        titleStyle.paragraphSpacing = 6
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        paragraph.paragraphSpacing = 15
        for (index, part) in sections.enumerated() {
            content.append(NSAttributedString(string: part.0 + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: index == 0 ? 19 : 15, weight: .semibold),
                .paragraphStyle: titleStyle, .foregroundColor: NSColor.labelColor]))
            content.append(NSAttributedString(string: part.1 + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph]))
        }
        text.textStorage?.setAttributedString(content)
        documentView = text
        if let layout = text.layoutManager, let container = text.textContainer {
            layout.ensureLayout(for: container)
            text.setFrameSize(CGSize(width: contentSize.width, height: ceil(layout.usedRect(for: container).height) + 34))
        }
        refreshBorder()
    }
    required init?(coder: NSCoder) { fatalError() }
    private func refreshBorder() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = NSColor.labelColor.withAlphaComponent(UIOptions.highContrast ? 0.52 : 0.16).cgColor
        }
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshBorder()
    }
    func move(_ amount: CGFloat) { jump(to: position + amount) }
    func jump(to target: CGFloat) {
        position = min(limit, max(0, target))
        contentView.scroll(to: CGPoint(x: 0, y: position.rounded()))
        reflectScrolledClipView(contentView)
    }
}
