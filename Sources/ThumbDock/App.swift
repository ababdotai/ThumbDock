import AppKit
import ApplicationServices
import ThumbCore

@MainActor final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let layout: PanelLayout
    let docks: [CornerDock]
    let guide: Guide
    let access: AccessModel
    let permissions: PermissionGuide
    private var lastPanelMode: Tool = .pad
    private var lastScroll = false
    private var lastFront: pid_t?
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
    private(set) var language = InterfaceLanguage.preference()
    private let defaults = UserDefaults.standard
    private var showSides: Int { testing ? 0 : DockLimits.sides(defaults.integer(forKey: "sides")) }
    var preferred: CornerDock {
        let side: Side = showSides == 0 ? lastSide : (showSides == 1 ? .left : .right)
        return docks.first { $0.side == side }!
    }

    init(testTransport: ((CGEvent) -> Void)? = nil, testAccess: (() -> AccessState)? = nil,
         testAppURL: URL? = nil, testOpen: ((URL) -> Bool)? = nil) {
        output = Output(testTransport: testTransport)
        voiceOutput = VoiceOutput(output)
        testing = testTransport != nil
        let layout = PanelLayout(defaults: testing ? nil : .standard)
        self.layout = layout
        docks = Side.allCases.map { CornerDock(side: $0, layout: layout) }
        if !testing { paused = defaults.bool(forKey: "hidePanels") }
        voices = VoiceProfiles(defaults: testing ? nil : .standard)
        access = AccessModel(probe: testing ? (testAccess ?? { AccessState(post: true) }) : nil)
        permissions = PermissionGuide(access: access, url: testAppURL ?? Bundle.main.bundleURL,
                                      testOpen: testing ? (testOpen ?? { _ in false }) : nil)
        guide = Guide(voices: voices, access: access, layout: layout)
        super.init()
        defaults.register(defaults: ["sides": 0, "pointerSpeed": 1.0, "scrollSpeed": 1.0, "lift": 10.0,
                                    "showHalo": true, "panelScaleV2": 1.0, "doubleTapDrag": true,
                                    "panelTransparency": 0.0, "pointerAcceleration": DockLimits.defaultAcceleration])
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        if !testing, let pid = PermissionRelaunch.predecessor {
            Task { @MainActor in
                guard await PermissionRelaunch.waitForExit(of: pid) else { NSApp.terminate(nil); return }
                self.paused = self.paused || CommandLine.arguments.contains(PermissionRelaunch.keepHidden)
                self.configure()
                self.permissions.showRestartResult()
            }
            return
        }
        configure()
        guard !testing else { return }
        if CommandLine.arguments.contains("--settings") {
            guide.show()
        }
    }
    func configure() {
        guard !configured else { return }
        configured = true
        access.onChange = { [weak self] in
            self?.cancelAll()
            self?.permissions.permissionChanged()
            self?.updateMenuStatus()
        }
        guide.onLanguage = { [weak self] choice in
            DispatchQueue.main.async { self?.selectLanguage(choice) }
        }
        guide.onCustomize = { [weak self] in self?.customizeButtons() }
        layout.onChange = { [weak self] in
            guard let self else { return }
            for dock in self.docks where dock.panel.isVisible {
                dock.surface.configure()
                dock.place()
            }
        }
        guide.onPermission = { [weak self] in self?.showPermissionGuide() }
        access.onPoll = { [weak self] in self?.permissions.poll() }
        permissions.safeToRestart = { [weak self] in
            guard let self else { return false }
            return !self.inPractice && self.voices.edit == nil && self.voices.trial.empty &&
                self.currentPress == nil && !self.output.held
        }
        if !testing {
            permissions.onRestart = { [weak self] in
                guard let self else { return }
                self.cancelAll()
                Task { @MainActor in
                    if await PermissionRelaunch.startReplacement(hidden: self.paused) {
                        NSApp.terminate(nil)
                    } else {
                        self.permissions.restartFailed()
                    }
                }
            }
            NotificationCenter.default.addObserver(self, selector: #selector(localeChanged),
                name: NSLocale.currentLocaleDidChangeNotification, object: nil)
            access.start()
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            self.item = item
            let img = NSImage(named: "MenuIcon") ?? NSImage(systemSymbolName: "cursorarrow.square", accessibilityDescription: "ThumbDock")
            img?.isTemplate = true
            img?.size = .init(width: 18, height: 18)
            item.button?.image = img
            updateMenuStatus()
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
            dock.doubleTapDrag = { [weak self] in
                guard let self, !self.testing else { return true }
                return self.defaults.bool(forKey: "doubleTapDrag")
            }
            dock.preferences = { [weak self] in
                guard let self, !self.testing else { return (DockLimits.layoutScale(1), DockLimits.defaultAcceleration) }
                return (DockLimits.layoutScale(self.defaults.double(forKey: "panelScaleV2")),
                        DockLimits.acceleration(self.defaults.double(forKey: "pointerAcceleration")))
            }
            dock.onBegin = { [weak self, weak dock] in
                if let dock {
                    self?.lastSide = dock.side
                }
                self?.docks.filter { $0 !== dock }.forEach { $0.cancel() }
                self?.voiceOutput.cancel()
            }
            dock.onVoice = { [weak self] phase in self?.voice(phase) ?? false }
            dock.onCommand = { [weak self, weak dock] tool, direct in
                if let dock { self?.command(tool, from: dock, direct: direct) }
            }
            dock.prepare = { [weak self, weak dock] direct, reader in
                guard let self, self.canSend() else { return false }
                if !self.inPractice { self.output.begin(direct: direct, reader: reader) }
                dock?.engine.navigatingMenu = !self.inPractice && self.output.selectingMenu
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
        guide.onTransparency = { [weak self] value in
            self?.docks.forEach { $0.setTransparency(value) }
        }
        guide.onTransparency(testing ? 0 : defaults.double(forKey: "panelTransparency"))
        output.allowed = { [weak self] in
            guard let self else { return false }
            return self.testing ? self.access.state.post : CGPreflightPostEventAccess()
        }
        voiceOutput.mayStart = { [weak self] in self?.output.allowed() == true }
        guide.onPractice = { [weak self] active in self?.practiceChanged(active) }
        refresh()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard configured else { return false }
        showGuide()
        return true
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        guard configured else { return }
        cancelAll()
        docks.filter { $0.panel.isVisible }.forEach { $0.place() }
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        if configured && !testing {
            localeChanged()
            access.refresh()
        }
    }
    @objc private func localeChanged() {
        guard language == .system, language.resolved() != InterfaceLanguage.current,
              !inPractice, voices.edit == nil, !voices.confirmDelete, voices.trial.empty else { return }
        selectLanguage(.system)
    }

    func selectLanguage(_ choice: InterfaceLanguage) {
        language = choice
        guard choice.resolved() != InterfaceLanguage.current else { return }
        cancelAll()
        choice.activate()
        for dock in docks {
            dock.surface.reloadLanguage()
            dock.fan.refreshAppearance()
        }
        guide.reloadLanguage()
        permissions.reloadLanguage()
        applyVoiceSettings()
        updateMenuStatus()
    }
    func applicationWillTerminate(_ notification: Notification) {
        access.stop()
        permissions.window?.close()
        cancelAll()
        PanelCursor.release()
    }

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
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard pid != lastFront else { return }
        lastFront = pid
        output.endMenu()
        cancelVoice()
        // A synthetic mouse-down can itself activate a window. Don't interrupt an active drag.
        for dock in docks where !dock.engine.isDragging && (dock.engine.needsTick || dock.engine.isActive) { dock.cancel() }
    }
    func cancelVoice() {
        for dock in docks where dock.surface.voicePressed { dock.cancel() }
        voiceOutput.cancel()
        currentPress = nil
    }
    private func canSend() -> Bool { inPractice || access.refresh() }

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
        if mode == .more && dock.mode != .more {
            lastPanelMode = dock.mode == .reader ? .reader : .pad
            lastScroll = dock.surface.fullScroll
        }
        dock.show(mode)
    }
    private func command(_ tool: Tool, from dock: CornerDock, direct: Bool) {
        if dock.surface.editingButtons && !Surface.tabs.contains(tool) {
            if tool == .collapse { dock.surface.editingButtons = false }
            else if let group = ButtonGroup.group(for: tool, mode: dock.mode) { layout.edit(tool, in: group) }
            return
        }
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
            expand(other, lastPanelMode)
            other.surface.fullScroll = lastPanelMode == .pad && lastScroll
        case .precision:
            precision.toggle()
            docks.forEach { $0.surface.precision = precision }
            if inPractice { practice.changedMode(.pad) }
            expand(dock, .pad)
        case .settings: showGuide()
        case .rightClick:
            guard dock.prepare(direct, false) else { return }
            dock.onOutput([.rightClick])
        default:
            guard canSend() else { return }
            if inPractice { practice.shortcut(tool) }
            else { output.shortcut(tool) }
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
        if !paused, let mode, old?.panel.isVisible != true {
            let scroll = old?.surface.fullScroll ?? false
            expand(preferred, mode)
            preferred.surface.fullScroll = mode == .pad && scroll
        }
    }
    @objc private func togglePractice() {
        if inPractice { practice.close() } else { startPractice() }
    }
    @objc private func togglePause() {
        paused.toggle()
        if !testing { defaults.set(paused, forKey: "hidePanels") }
        refresh()
    }
    @objc private func customizeButtons() {
        guard !inPractice else { return }
        cancelAll()
        if paused { togglePause() }
        let dock = docks.first { $0.panel.isVisible && $0.mode != .collapse } ?? preferred
        if dock.mode == .collapse { expand(dock, .pad) }
        dock.surface.editingButtons.toggle()
        dock.panel.orderFrontRegardless()
    }
    @objc private func resetPositions() {
        cancelAll()
        layout.reset(positionsOnly: true)
    }
    @objc private func collapse() { refresh() }
    @objc private func openPad() { expand(preferred, .pad) }
    @objc private func openReader() { expand(preferred, .reader) }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func showPermissionGuide() {
        guard !access.refresh() else { return }
        cancelAll()
        permissions.present()
    }
    private func updateMenuStatus() {
        let label = access.state.post ? uiText("ThumbDock · One-handed controls", "ThumbDock · 单手触控") : uiText("ThumbDock · Accessibility access needed", "ThumbDock · 需要辅助功能权限")
        item?.button?.toolTip = label
        item?.button?.setAccessibilityLabel(label)
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        if !testing { localeChanged() }
        cancelAll()
        menu.removeAllItems()
        func add(_ title: String, _ selector: Selector?, _ icon: String, key: String = "") {
            let entry = NSMenuItem(title: title, action: selector, keyEquivalent: key)
            entry.target = self
            entry.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            menu.addItem(entry)
        }
        if !access.refresh() {
            add(uiText("Set Up Accessibility…", "需要辅助功能权限…"), #selector(showPermissionGuide), "exclamationmark.triangle.fill")
            menu.addItem(.separator())
        }
        if !paused {
            add(uiText("Trackpad", "触控板"), #selector(openPad), "cursorarrow")
            add(Tool.reader.label.1, #selector(openReader), Tool.reader.label.0)
            if docks.contains(where: { $0.mode != .collapse && $0.panel.isVisible }) {
                add(uiText("Collapse Panel", "收起面板"), #selector(collapse), "chevron.down")
            }
        }
        if !inPractice {
            if !paused {
                let editing = docks.contains { $0.surface.editingButtons }
                add(editing ? uiText("Done Editing", "完成按钮编辑") : uiText("Customize Buttons…", "自定义按钮…"), #selector(customizeButtons), "slider.horizontal.3")
                if layout.hasPositions { add(uiText("Reset to Corners", "移回屏幕下角"), #selector(resetPositions), "arrow.uturn.backward") }
            }
            add(paused ? uiText("Show Floating Controls", "显示悬浮按钮") : uiText("Hide Floating Controls", "隐藏悬浮按钮"), #selector(togglePause), paused ? "eye" : "eye.slash")
        }
        menu.addItem(.separator())
        let voiceEntry = NSMenuItem(title: uiText("Voice Input", "语音输入"), action: nil, keyEquivalent: "")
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
        let edit = NSMenuItem(title: uiText("Voice Settings…", "语音设置…"), action: #selector(openVoice), keyEquivalent: "")
        edit.target = self
        submenu.addItem(edit)
        voiceEntry.submenu = submenu
        menu.addItem(voiceEntry)
        add(inPractice ? uiText("End Practice", "结束练习") : uiText("Practice Gestures", "练习手势"), #selector(togglePractice), "cursorarrow.click")
        add(uiText("Gesture Guide", "手势演示"), #selector(openLessons), "hand.tap")
        add(uiText("Settings…", "设置…"), #selector(showGuide), "gearshape", key: ",")
        menu.addItem(.separator())
        add(uiText("Quit ThumbDock", "退出 ThumbDock"), #selector(quit), "power", key: "q")
    }
}
