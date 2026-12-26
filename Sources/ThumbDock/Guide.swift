import AppKit
import SwiftUI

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
    static let size = CGSize(width: 550, height: 450)
    let practice = Practice()
    private(set) var window: NSWindow?
    private var tabs: PreferencesTabs?
    private var prior: Page = .general
    private(set) var page: Page = .general
    let lesson = LessonSelection()
    var onChange: () -> Void = {}
    var onPermission: () -> Void = {}
    var onPractice: (Bool) -> Void = { _ in }
    init(voices: VoiceProfiles) {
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
                                   authorize: { [weak self] in self?.onPermission() },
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
    @AppStorage("pointerSpeed") private var pointerSpeed: Double = 1
    @AppStorage("scrollSpeed") private var scrollSpeed: Double = 1
    @AppStorage("lift") private var lift: Double = 10
    @AppStorage("sides") private var sides: Int = 0
    @AppStorage("showHalo") private var showHalo = true
    let changed: () -> Void
    let authorize: () -> Void
    let tryIt: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        permission(granted: CGPreflightPostEventAccess())
                    }
                }
                Section("角落按钮") {
                    Picker("显示位置", selection: $sides) {
                        Text("左下角").tag(1)
                        Text("两侧").tag(0)
                        Text("右下角").tag(2)
                    }
                    .pickerStyle(.segmented)
                    adjustment("底部间距", $lift, 4...160, 1, "\(Int(lift)) pt")
                }
                Section("指针与滚动") {
                    adjustment("指针速度", $pointerSpeed, 0.4...1.8, 0.1, String(format: "%.1f×", pointerSpeed))
                    adjustment("滚动速度", $scrollSpeed, 0.4...2, 0.1, String(format: "%.1f×", scrollSpeed))
                    Toggle("移动时显示指针圆环", isOn: $showHalo).toggleStyle(.switch)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            HStack {
                Button("恢复默认设置") {
                    sides = 0
                    lift = 10
                    scrollSpeed = 1
                    pointerSpeed = 1
                    showHalo = true
                }.disabled(sides == 0 && lift == 10 && pointerSpeed == 1 && scrollSpeed == 1 && showHalo)
                Spacer()
                Button("练习手势", action: tryIt).help("无需授权即可练习")
            }
            .controlSize(.large)
            .padding(.horizontal, 19)
            .padding(.bottom, 16)
        }
        .frame(width: Guide.size.width, height: Guide.size.height)
        .onChange(of: sides) { changed() }
        .onChange(of: lift) { changed() }
        .onChange(of: showHalo) { changed() }
    }

    private func permission(granted: Bool) -> some View {
        HStack(spacing: 11) {
            Image(systemName: granted ? "checkmark.circle.fill" : "hand.raised")
                .font(.system(size: 21))
                .foregroundStyle(granted ? Color.green : Color.secondary)
                .frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(granted ? "已允许控制其他应用" : "辅助功能权限").fontWeight(.medium)
                Text(granted ? "轻点屏幕下角的手指图标打开触控板。" : "允许移动指针、滚动和发送语音快捷键。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            if !granted {
                Button("打开系统设置…", action: authorize)
                    .controlSize(.large).buttonStyle(.borderedProminent)
            }
        }
        .padding(.vertical, 3)
    }

    private func adjustment(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                            _ step: Double, _ displayed: String) -> some View {
        // Round in the binding instead of adding 157 tick marks to a short slider.
        let snapped = Binding<Double>(get: { value.wrappedValue }, set: { newValue in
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
