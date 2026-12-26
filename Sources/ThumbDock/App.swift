import AppKit
import ApplicationServices
import ThumbCore

@MainActor final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let docks = Side.allCases.map { CornerDock(side: $0) }
    let guide: Guide
    let voices: VoiceProfiles
    let voiceOutput: VoiceOutput
    private var currentPress: VoiceProfile?
    var practice: Practice { guide.practice }
    let output: Output
    private var item: NSStatusItem?
    private var paused = false
    private var inPractice = false
    private var precision = false
    private var beforePractice = false
    private var savedPrecision = false
    private var lastSide: Side = .right
    private let testing: Bool
    private var configured = false
    private let defaults = UserDefaults.standard
    private var showSides: Int { defaults.integer(forKey: "sides") }
    var preferred: CornerDock {
        let side: Side = showSides == 0 ? lastSide : (showSides == 1 ? .left : .right)
        return docks.first { $0.side == side }!
    }

    init(testTransport: ((CGEvent) -> Void)? = nil) {
        output = Output(testTransport: testTransport)
        voiceOutput = VoiceOutput(output)
        testing = testTransport != nil
        voices = VoiceProfiles(defaults: testing ? nil : .standard)
        guide = Guide(voices: voices)
        super.init()
        defaults.register(defaults: ["sides": 0, "pointerSpeed": 1.0, "scrollSpeed": 1.0, "lift": 10.0, "showHalo": true])
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        configure()
        if !testing && (!CGPreflightPostEventAccess() || CommandLine.arguments.contains("--settings")) { guide.show() }
    }
    func configure() {
        guard !configured else { return }
        configured = true
        if !testing {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            self.item = item
            let img = NSImage(named: "MenuIcon") ?? NSImage(systemSymbolName: "cursorarrow.square", accessibilityDescription: "ThumbDock")
            img?.isTemplate = true
            img?.size = .init(width: 18, height: 18)
            item.button?.image = img
            item.button?.toolTip = "ThumbDock · 单手触控"
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            let center = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                         NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidSleepNotification] {
                center.addObserver(self, selector: #selector(cancelAll), name: name, object: nil)
            }
            center.addObserver(self, selector: #selector(frontChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        }
        output.isCovered = { [weak self] point in
            self?.docks.contains { $0.panel.isVisible && $0.panel.frame.contains(point) } ?? false
        }
        output.bypass = { [weak self] point in
            // Let clicks targeting the space behind an overlay reach the underlying window.
            guard let self, !self.testing else { return }
            for dock in self.docks where dock.panel.isVisible && dock.panel.frame.contains(point) {
                dock.panel.ignoresMouseEvents = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { [weak dock] in
                    dock?.panel.ignoresMouseEvents = false
                }
            }
        }
        for dock in docks {
            dock.onBegin = { [weak self, weak dock] in
                if let dock { self?.lastSide = dock.side }
                self?.docks.filter { $0 !== dock }.forEach { $0.cancel() }
                self?.voiceOutput.cancel()
            }
            dock.onVoice = { [weak self] phase in self?.voice(phase) ?? false }
            dock.onCommand = { [weak self, weak dock] tool, direct in
                if let dock { self?.command(tool, from: dock, direct: direct) }
            }
            dock.prepare = { [weak self] direct, reader in
                guard let self, self.canSend() else { return false }
                if !self.inPractice { self.output.begin(direct: direct, reader: reader) }
                return true
            }
            dock.onOutput = { [weak self] actions in
                guard let self else { return }
                for action in actions {
                    if self.inPractice { self.practice.apply(action) }
                    else { self.output.perform(action) }
                }
            }
        }
        voices.onChange = { [weak self] in self?.updateVoiceSettings() }
        applyVoiceSettings()
        guide.onChange = { [weak self] in self?.preferencesChanged() }
        guide.onPermission = { [weak self] in self?.askForAccess() }
        guide.onPractice = { [weak self] active in self?.practiceChanged(active) }
        refresh()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showGuide()
        return true
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) { if configured { refresh() } }
    func applicationWillTerminate(_ notification: Notification) { cancelAll() }

    @objc func cancelAll() {
        docks.forEach { $0.cancel() }
        voiceOutput.cancel()
        currentPress = nil
        output.clear()
    }
    private func applyVoiceSettings() {
        for dock in docks {
            dock.surface.voiceVisible = voices.visible
            dock.surface.voiceLabel(voices.current)
            dock.voiceRequiresHold = voices.current.trigger == .hold
        }
        practice.voice = voices.current
    }
    private func updateVoiceSettings() {
        cancelAll()
        applyVoiceSettings()
        for dock in docks where dock.panel.isVisible { dock.place() }
        if inPractice && practice.topic == .voice { practice.resetBoard() }
    }
    @discardableResult
    private func voice(_ phase: VoiceContact) -> Bool {
        switch phase {
        case .begin:
            guard voices.visible, canSend() else { return false }
            let profile = voices.current
            currentPress = profile
            if inPractice { practice.voiceFeedback(pressed: true) }
            else { voiceOutput.begin(profile) }
        case .finish, .cancel:
            guard let profile = currentPress else { return false }
            currentPress = nil
            if inPractice { practice.voiceFeedback(pressed: false, cancelled: phase == .cancel) }
            else if phase == .finish { voiceOutput.finish(profile) }
            else { voiceOutput.cancel() }
        }
        return true
    }
    @objc private func frontChanged() {
        cancelVoice()
        // A synthetic mouse-down can itself activate a window. Don't interrupt an active drag.
        for dock in docks where !dock.engine.isActive && dock.engine.needsTick { dock.cancel() }
    }
    func cancelVoice() {
        for dock in docks where dock.surface.voicePressed { dock.cancel() }
        voiceOutput.cancel()
        currentPress = nil
    }
    private func canSend() -> Bool {
        if inPractice || testing || CGPreflightPostEventAccess() { return true }
        guide.show()
        return false
    }
    private func refresh() {
        cancelAll()
        for dock in docks {
            dock.surface.precision = precision
            dock.surface.training = inPractice
            let visible = !paused && (showSides == 0 || showSides == dock.side.rawValue + 1)
            if visible { dock.show(.collapse) } else { dock.hide() }
        }
    }
    func expand(_ dock: CornerDock, _ mode: Tool) {
        for other in docks where other !== dock && other.panel.isVisible && other.mode != .collapse {
            other.show(.collapse)
        }
        dock.show(mode)
    }
    private func command(_ tool: Tool, from dock: CornerDock, direct: Bool) {
        switch tool {
        case .collapse:
            dock.show(.collapse)
            output.clear()
        case .pad, .reader:
            if inPractice { practice.changedMode(tool) }
            expand(dock, tool)
        case .more: expand(dock, .more)
        case .swap:
            guard let other = docks.first(where: { $0 !== dock }) else { return }
            if showSides != 0 {
                if inPractice { dock.hide() }
                else { defaults.set(other.side.rawValue + 1, forKey: "sides"); refresh() }
            }
            lastSide = other.side
            let target: Tool = inPractice && practice.topic == .reader ? .reader : .pad
            expand(other, target)
        case .precision:
            precision.toggle()
            docks.forEach { $0.surface.precision = precision }
            if inPractice { practice.changedMode(.pad) }
            expand(dock, .pad)
        case .settings: showGuide()
        case .click, .rightClick:
            guard dock.prepare(direct, false) else { return }
            dock.onOutput([tool == .click ? .click(count: 1) : .rightClick])
        default:
            guard canSend() else { return }
            if inPractice { practice.shortcut(tool) }
            else { output.shortcut(tool) }
        }
    }

    @objc private func askForAccess() {
        guard !testing else { return }
        _ = CGRequestPostEventAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
    @objc private func showGuide() {
        if inPractice { practice.close() }
        cancelAll()
        guide.show()
    }
    @objc func startPractice() { guide.practiceMode(.drag) }
    @objc private func openLessons() {
        cancelAll()
        guide.show(.gestures)
    }
    @objc private func openVoice() {
        cancelAll()
        guide.show(.voice)
    }
    @objc private func selectVoice(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { voices.select(id) }
    }
    private func practiceChanged(_ active: Bool) {
        guard active != inPractice else { return }
        cancelAll()
        if active {
            beforePractice = paused
            savedPrecision = precision
            precision = false
            paused = false
        } else {
            paused = beforePractice
            precision = savedPrecision
        }
        inPractice = active
        refresh()
        if active && guide.preferredMode != .collapse { expand(preferred, guide.preferredMode) }
    }

    private func preferencesChanged() {
        // Live position edits should not collapse the panel under the user's thumb.
        let old = docks.first { $0.panel.isVisible && $0.mode != .collapse }
        let mode = old?.mode
        cancelAll()
        for dock in docks {
            let visible = !paused && (showSides == 0 || showSides == dock.side.rawValue + 1)
            if !visible { dock.hide() }
            else if dock.panel.isVisible { dock.place() }
            else { dock.show(.collapse) }
        }
        if !paused, let mode, old?.panel.isVisible != true { expand(preferred, mode) }
    }
    @objc private func togglePractice() {
        if inPractice { practice.close() } else { startPractice() }
    }
    @objc private func togglePause() { paused.toggle(); refresh() }
    @objc private func collapse() { refresh() }
    @objc private func openPad() { expand(preferred, .pad) }
    @objc private func openReader() { expand(preferred, .reader) }
    @objc private func quit() { NSApp.terminate(nil) }
    func menuNeedsUpdate(_ menu: NSMenu) {
        cancelAll()
        menu.removeAllItems()
        func add(_ title: String, _ selector: Selector?, _ icon: String, key: String = "") {
            let entry = NSMenuItem(title: title, action: selector, keyEquivalent: key)
            entry.target = self
            entry.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            menu.addItem(entry)
        }
        if !CGPreflightPostEventAccess() && !inPractice {
            add("开启辅助功能…", #selector(askForAccess), "hand.raised")
            menu.addItem(.separator())
        }
        if !paused {
            add("触控板", #selector(openPad), "cursorarrow")
            add("阅读", #selector(openReader), "book")
            if docks.contains(where: { $0.mode != .collapse && $0.panel.isVisible }) {
                add("收起面板", #selector(collapse), "chevron.down")
            }
        }
        if !inPractice {
            add(paused ? "显示角落按钮" : "隐藏角落按钮", #selector(togglePause), paused ? "eye" : "eye.slash")
        }
        menu.addItem(.separator())
        let voiceEntry = NSMenuItem(title: "语音输入", action: nil, keyEquivalent: "")
        voiceEntry.image = NSImage(systemSymbolName: "mic", accessibilityDescription: nil)
        let submenu = NSMenu()
        for profile in voices.profiles {
            let title = "\(profile.label)    \(profile.trigger.description) \(profile.chord.label)"
            let entry = NSMenuItem(title: title, action: #selector(selectVoice(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = profile.id
            entry.state = profile.id == voices.current.id ? .on : .off
            submenu.addItem(entry)
        }
        submenu.addItem(.separator())
        let edit = NSMenuItem(title: "语音设置…", action: #selector(openVoice), keyEquivalent: "")
        edit.target = self
        submenu.addItem(edit)
        voiceEntry.submenu = submenu
        menu.addItem(voiceEntry)
        add(inPractice ? "结束练习" : "练习手势", #selector(togglePractice), "cursorarrow.click")
        add("手势演示", #selector(openLessons), "hand.tap")
        add("设置…", #selector(showGuide), "gearshape", key: ",")
        menu.addItem(.separator())
        add("退出 ThumbDock", #selector(quit), "power", key: "q")
    }
}
