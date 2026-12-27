import AppKit
import SwiftUI
import ThumbCore

private final class PreferencesTabs: NSTabViewController {
    var selectionChanged: ((Int) -> Void)?
    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        selectionChanged?(selectedTabViewItemIndex)
    }
    override func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace] + super.toolbarDefaultItemIdentifiers(toolbar) + [.flexibleSpace]
    }
}

@MainActor final class Guide: NSObject, NSWindowDelegate {
    enum Page: Int { case general, gestures, voice, practice }
    let voices: VoiceProfiles
    let layout: PanelLayout
    var onCustomize: () -> Void = {}
    let access: AccessModel
    static let size = CGSize(width: 550, height: 450)
    let practice = Practice()
    private(set) var window: NSWindow?
    private var tabs: PreferencesTabs?
    private var prior: Page = .general
    private(set) var page: Page = .general
    let lesson = LessonSelection()
    var onChange: () -> Void = {}
    var onTransparency: (Double) -> Void = { _ in }
    var onPractice: (Bool) -> Void = { _ in }
    var onPermission: () -> Void = {}
    init(voices: VoiceProfiles, access: AccessModel, layout: PanelLayout) {
        self.layout = layout
        self.access = access
        self.voices = voices
        super.init()
    }
    private var requestedLesson: Lesson?
    var preferredMode: Tool {
        switch practice.topic {
        case .reader: return .reader
        case .corner, .voice: return .collapse
        default: return .pad
        }
    }

    private func makeWindow() {
        let general = SettingsPane(changed: { [weak self] in self?.onChange() },
                                   transparencyChanged: { [weak self] in self?.onTransparency($0) },
                                   layout: layout, customize: { [weak self] in self?.onCustomize() },
                                   access: access,
                                   grant: { [weak self] in self?.onPermission() },
                                   tryIt: { [weak self] in self?.practiceMode(.drag) })
        let gestures = GesturePane(model: lesson, voices: voices, tryIt: { [weak self] topic in
            guard let self else { return }
            if topic == .voice && !self.voices.visible { self.show(.voice) }
            else { self.practiceMode(topic) }
        })
        let voice = VoicePane(voices: voices, tryIt: { [weak self] in self?.practiceMode(.voice) })
        let tabs = PreferencesTabs()
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = []
        tabs.canPropagateSelectedChildViewControllerTitle = false
        func add(_ vc: NSViewController, _ id: String, _ title: String, _ symbol: String) {
            vc.preferredContentSize = Self.size
            let item = NSTabViewItem(viewController: vc)
            item.identifier = "ThumbDock." + id
            item.label = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(item)
        }
        add(NSHostingController(rootView: general), "General", "通用", "gearshape")
        add(NSHostingController(rootView: gestures), "Gestures", "手势", "hand.tap")
        add(NSHostingController(rootView: voice), "Voice", "语音", "mic")
        add(practice, "Practice", "练习", "cursorarrow.click")
        tabs.selectedTabViewItemIndex = 0
        let panel = NSWindow(contentRect: .init(origin: .zero, size: Self.size),
                             styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        panel.title = "ThumbDock"
        panel.toolbarStyle = .preference
        panel.isReleasedWhenClosed = false
        panel.contentViewController = tabs
        panel.toolbar?.displayMode = .iconAndLabel
        panel.toolbar?.allowsUserCustomization = false
        panel.setContentSize(Self.size)
        panel.delegate = self
        panel.center()
        window = panel
        self.tabs = tabs
        tabs.selectionChanged = { [weak self] in self?.didSelect($0) }
        practice.onClose = { [weak self] in
            guard let self else { return }
            self.show(self.prior)
        }
    }
    private func didSelect(_ index: Int) {
        guard let next = Page(rawValue: index), next != page else { return }
        let old = page
        if old == .voice { clearTrial() }
        page = next
        if next == .practice {
            prior = old
            let topic = requestedLesson ?? (old == .gestures ? lesson.topic : old == .voice ? .voice : .drag)
            practice.voice = voices.current
            practice.start(topic == .voice && !voices.visible ? .drag : topic)
            requestedLesson = nil
            onPractice(true)
        } else if old == .practice {
            onPractice(false)
            practice.finish()
        }
        if next == .gestures { lesson.replay() }
        if old == .gestures { lesson.stop() }
    }
    func practiceMode(_ lesson: Lesson) {
        guard !practice.active else { window?.makeKeyAndOrderFront(nil); return }
        requestedLesson = lesson
        show(.practice)
    }
    func show(_ destination: Page = .general) {
        if window == nil { makeWindow() }
        access.refresh()
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        if tabs?.selectedTabViewItemIndex != destination.rawValue {
            tabs?.selectedTabViewItemIndex = destination.rawValue
        }
        didSelect(destination.rawValue)
        if ProcessInfo.processInfo.arguments.contains("--self-test") == false {
            NSApp.activate(ignoringOtherApps: true)
        }
        window?.makeKeyAndOrderFront(nil)
    }
    func close() { window?.close() }
    private func clearTrial() {
        voices.trial.clear()
    }
    func windowWillMiniaturize(_ notification: Notification) { clearTrial(); leavePractice() }
    func windowWillClose(_ notification: Notification) {
        clearTrial()
        lesson.stop()
        leavePractice()
    }
    private func leavePractice() {
        if practice.active {
            onPractice(false)
            practice.finish()
            page = prior
            tabs?.selectedTabViewItemIndex = page.rawValue
        }
    }
}

private struct SettingsPane: View {
    @AppStorage("panelScaleV2") private var scale: Double = 1
    @AppStorage("panelTransparency") private var transparency = 0.0
    @AppStorage("doubleTapDrag") private var doubleTapDrag = true
    @AppStorage("pointerAcceleration") private var acceleration: Double = DockLimits.defaultAcceleration
    @AppStorage("pointerSpeed") private var pointerSpeed: Double = 1
    @AppStorage("scrollSpeed") private var scrollSpeed: Double = 1
    @AppStorage("lift") private var lift: Double = 10
    @AppStorage("sides") private var sides: Int = 0
    @AppStorage("showHalo") private var showHalo = true
    let changed: () -> Void
    let transparencyChanged: (Double) -> Void
    @ObservedObject var layout: PanelLayout
    let customize: () -> Void
    @ObservedObject var access: AccessModel
    let grant: () -> Void
    let tryIt: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if !access.state.post {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("需要辅助功能权限").fontWeight(.medium)
                                Text("允许后才能移动指针、翻页和发送快捷键。")
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("去设置…", action: grant).controlSize(.large).buttonStyle(.borderedProminent)
                        }.frame(minHeight: 44)
                    }
                }
                Section {
                    Picker("悬浮按钮", selection: $sides) {
                        Text("左侧").tag(1)
                        Text("两侧").tag(0)
                        Text("右侧").tag(2)
                    }
                    .pickerStyle(.segmented)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Button("自定义按钮…", action: customize)
                            Button("恢复布局") { layout.reset() }.disabled(!layout.customized)
                                .help("恢复两侧入口、面板位置和所有操作按钮，保留其他偏好设置。")
                        }
                        Text("长按手指图标后拖动入口。展开后，拖动收起箭头移动面板。")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    adjustment("操作区大小", $scale, DockLimits.scaleRange, 0.05, "\(Int((DockLimits.scale(scale)*100).rounded()))%")
                        .help("同时调整两侧入口和展开后的面板，手指移动距离不受缩放影响。")
                    adjustment("面板透明度", $transparency, DockLimits.transparencyRange, 0.05,
                               "\(Int((DockLimits.transparency(transparency)*100).rounded()))%")
                        .help("调整触控区背景，文字和按钮保持清晰。透明区域仍接收触控。")
                    if layout.hasPositions {
                        LabeledContent("已自定义位置") {
                            Button("移回屏幕下角") { layout.reset(positionsOnly: true) }
                        }
                    } else {
                        adjustment("底部间距", $lift, 4...160, 1, "\(Int(DockLimits.lift(lift))) pt")
                    }
                }
                Section {
                    adjustment("指针速度", $pointerSpeed, 0.4...1.8, 0.1, String(format: "%.1f×", DockLimits.pointer(pointerSpeed)))
                    adjustment("指针加速", $acceleration, 0...1, 0.05,
                               acceleration == 0 ? "关闭" : "\(Int((DockLimits.acceleration(acceleration)*100).rounded()))%")
                        .help("快滑时额外移动的距离。调低更稳，拖到最左侧可关闭加速。")
                    adjustment("滚动速度", $scrollSpeed, 0.4...2, 0.1, String(format: "%.1f×", DockLimits.scroll(scrollSpeed)))
                    Toggle("双击按住拖移", isOn: $doubleTapDrag).toggleStyle(.switch)
                        .help("第二次按住片刻再移动。关闭后仍可长按拖移。")
                    Toggle("移动时显示指针圆环", isOn: $showHalo).toggleStyle(.switch)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            HStack {
                Button("恢复本页默认值") {
                    layout.reset()
                    sides = 0
                    lift = 10
                    scrollSpeed = 1
                    pointerSpeed = 1
                    scale = 1
                    transparency = 0
                    doubleTapDrag = true
                    acceleration = DockLimits.defaultAcceleration
                    showHalo = true
                }.disabled(!layout.customized && sides == 0 && lift == 10 && pointerSpeed == 1 && scrollSpeed == 1 && showHalo &&
                           scale == 1 && transparency == 0 && acceleration == DockLimits.defaultAcceleration && doubleTapDrag)
                Spacer()
                Button("练习手势", action: tryIt).help("无需授权即可练习")
            }
            .controlSize(.large)
            .padding(.horizontal, 19)
            .padding(.bottom, 16)
        }
        .frame(width: Guide.size.width, height: Guide.size.height)
        .onChange(of: sides) { changed() }
        .onChange(of: scale) { changed() }
        .onChange(of: transparency) { transparencyChanged(transparency) }
        .onChange(of: doubleTapDrag) { changed() }
        .onChange(of: lift) { changed() }
        .onChange(of: showHalo) { changed() }
    }

    private func adjustment(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                            _ step: Double, _ displayed: String) -> some View {
        // Round in the binding instead of adding 157 tick marks to a short slider.
        let snapped = Binding<Double>(get: {
            let v = value.wrappedValue
            return v.isFinite ? min(range.upperBound, max(range.lowerBound, v)) :
                (step == 1 ? 10 : range == DockLimits.transparencyRange ? 0 : range.lowerBound == 0 ? DockLimits.defaultAcceleration : 1)
        }, set: { newValue in
            let v = (newValue / step).rounded() * step
            value.wrappedValue = min(range.upperBound, max(range.lowerBound, v))
        })
        return LabeledContent(title) {
            HStack(spacing: 10) {
                Slider(value: snapped, in: range) { Text(title) }
                    .labelsHidden().accessibilityValue(displayed)
                Text(displayed).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)
                    .accessibilityHidden(true)
            }.frame(width: 275)
        }
    }
}
