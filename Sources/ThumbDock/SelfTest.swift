import AppKit
import ThumbCore

final class EventRecorder {
    var events: [CGEvent] = []
    var types: [CGEventType] { events.map(\.type) }
}

private struct CheckFailure: Error { let step: String }

/// Exercise AppKit's recognizer without giving the system an actual drag.
@MainActor private final class PermissionDragProbe: NSObject {
    var items: [NSDraggingItem] = []
    @objc func capture(_ pan: NSPanGestureRecognizer) {
        if let view = pan.view as? AppDragSource, pan.state == .began {
            items.append(view.fileItem(at: pan.location(in: view)))
        }
    }
}

extension App {
    /// Use the actual AppKit windows, drawing code and Quartz event constructor.
    /// In self-test mode no input is posted to the system and no settings are changed.
    func runChecks(_ log: EventRecorder) async throws {
        func check(_ ok: Bool, _ step: String) throws {
            guard ok else { throw CheckFailure(step: step) }
            print("PASS", step)
        }
        func drain(_ seconds: Double = 0.025) async throws {
            try await Task.sleep(nanoseconds: UInt64(seconds*1_000_000_000))
        }
        try check(output.testTransport != nil, "non-posting event transport")
        try check(ContactRecognizer.acceptsStart(.directTouch) && ContactRecognizer.acceptsStart(.gesture)
                  && ContactRecognizer.acceptsStart(.leftMouseDown) && !ContactRecognizer.acceptsStart(.scrollWheel)
                  && !ContactRecognizer.acceptsStart(.keyDown), "direct-touch streams pass the recognizer delegate")
        let symbols = Tool.allCases.map { $0.label.0 } + Lesson.allCases.map(\.symbol)
            + ["arrow.up.and.down.and.arrow.left.and.right", "cursorarrow.motionlines", "hand.draw.fill"]
        let missing = symbols.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        try check(missing.isEmpty, "SF Symbols resolve \(missing)")
        guard let screen = NSScreen.touchTarget else { throw CheckFailure(step: "WindowServer required") }
        print("Screen", screen.frame, "multiTouch", screen.touchCapabilities.contains(.multiTouch),
              "maxHz", screen.maximumFramesPerSecond, "postPermission", CGPreflightPostEventAccess())
        var mid = CGPoint(x: 144, y: 138)
        var t = ProcessInfo.processInfo.systemUptime
        for dock in docks {
            dock.show(.collapse)
            let center = dock.surface.launcherCenter
            let screenFrame = screen.visibleFrame
            let side = dock.side
            try check(dock.surface.allowedTouchTypes.contains(.direct)
                      && dock.surface.gestureRecognizers.contains { $0 is ContactRecognizer && $0.allowedTouchTypes.contains(.direct) },
                      "\(side) direct input is enabled on both view and recognizer")
            func event(_ state: NSGestureRecognizer.State, _ pts: [CGPoint], _ dt: Double = 0.016) {
                t += dt
                dock.input(state, points: state == .ended ? [] : pts, location: pts.first ?? .zero, time: t, direct: true)
            }
            func tap(_ p: CGPoint) { event(.began, [p]); event(.ended, [p]) }
            func button(_ tool: Tool) throws {
                guard let hit = dock.surface.buttons.first(where: { $0.0 == tool })?.1 else { throw CheckFailure(step: "missing \(tool)") }
                tap(CGPoint(x: hit.midX, y: hit.midY))
            }
            func nativeClick(_ tool: Tool) async throws {
                guard let frame = dock.surface.buttons.first(where: { $0.0 == tool })?.1 else {
                    throw CheckFailure(step: "missing native target \(tool)")
                }
                dock.surface.layoutSubtreeIfNeeded()
                let location = dock.surface.convert(frame.center, to: nil)
                let start = ProcessInfo.processInfo.systemUptime
                // AppKit tracks a button synchronously. Queue its release before
                // dispatching mouseDown, so the tracking loop never needs HID input.
                func mouse(_ type: NSEvent.EventType) -> NSEvent {
                    NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                       timestamp: start + (type == .leftMouseDown ? 0 : 0.01),
                                       windowNumber: dock.panel.windowNumber, context: nil,
                                       eventNumber: 19, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
                }
                NSApp.postEvent(mouse(.leftMouseUp), atStart: true)
                dock.panel.sendEvent(mouse(.leftMouseDown))
                try await drain(0.065)
            }
            func verifyControls() throws {
                let targets = dock.surface.buttons
                let valid = targets.allSatisfy { tool, rect in
                    guard rect.width >= 44, rect.height >= 44, dock.surface.bounds.contains(rect),
                          targets.allSatisfy({ other in other.0 == tool || !other.1.intersects(rect) }) else { return false }
                    if Surface.tabs.contains(tool) { return true }
                    guard let control = dock.surface.button(for: tool) else { return false }
                    return control.frame == rect && !(control.accessibilityLabel() ?? "").isEmpty
                }
                try check(valid, "\(side) \(dock.mode) named controls and non-overlapping 44 pt targets")
            }
            try check(dock.panel.isVisible && !dock.panel.canBecomeKey && !dock.panel.canBecomeMain &&
                      screenFrame.contains(dock.panel.frame) && dock.panel.frame.size == dock.surface.compactSize && dock.surface.scale == 1.25, "\(side) nonactivating launcher")
            let swipe = CGPoint(x: center.x + side.sign * 65, y: 31)
            let mic = dock.surface.voiceHit.center
            log.events.removeAll()
            event(.began, [mic])
            try check(dock.surface.voicePressed && log.types == [.flagsChanged] &&
                      log.events.first?.flags.contains(.maskSecondaryFn) == true &&
                      log.events.first?.getIntegerValueField(.keyboardEventKeycode) == 63,
                      "\(side) hold voice presses Fn immediately")
            event(.changed, [center])
            event(.ended, [center])
            try check(!dock.surface.voicePressed && log.types == [.flagsChanged, .flagsChanged] &&
                      log.events.last?.flags.contains(.maskSecondaryFn) == false &&
                      voiceOutput.held == nil && dock.mode == .collapse, "\(side) voice releases outside original target")
            log.events.removeAll()
            event(.began, [mic])
            event(.changed, [mic,center])
            event(.ended, [mic])
            try check(voiceOutput.held == nil && log.events.count == 2, "\(side) additional contact cancels voice once")
            log.events.removeAll()
            event(.began, [mic])
            cancelVoice()
            event(.ended, [mic])
            try check(log.events.count == 2 && !dock.surface.voicePressed, "\(side) focus change releases voice")
            log.events.removeAll()
            event(.began, [center])
            try check(!dock.popup.isVisible, "\(side) no fan flash at touch down")
            try await drain(0.19)
            try check(dock.popup.isVisible, "\(side) hold shows shortcuts")
            event(.changed, [swipe])
            event(.changed, [center])
            event(.ended, [center])
            try check(dock.mode == .collapse && !dock.popup.isVisible, "\(side) slide back cancels")
            event(.began, [center])
            event(.changed, [swipe])
            try check(dock.popup.isVisible && dock.fan.choice == .reader, "\(side) fan hit")
            event(.ended, [swipe])
            try check(dock.mode == .reader && !dock.popup.isVisible && screenFrame.contains(dock.panel.frame), "\(side) open reader")
            try check(log.events.isEmpty, "\(side) swiping over the mic never triggers Fn")
            log.events.removeAll()
            mid = dock.surface.pad.center
            event(.began, [mid])
            let high = CGPoint(x: mid.x, y: mid.y + 47)
            event(.changed, [high])
            for outputAction in dock.engine.tick(time: t + 0.02) { output.perform(outputAction) }
            event(.ended, [high], 0.04)
            try check(log.types == [.scrollWheel] && log.events[0].getIntegerValueField(.scrollWheelEventPointDeltaAxis1) < 0 &&
                      !dock.engine.needsTick, "\(side) reader scroll and instant stop")
            log.events.removeAll()
            t = ProcessInfo.processInfo.systemUptime - 0.04
            event(.began, [mid])
            event(.changed, [high])
            try await drain(0.15)
            event(.ended, [high], 0.15)
            let received = log.events.count
            try await drain(0.045)
            try check(received >= 2 && received == log.events.count && log.types.allSatisfy { $0 == .scrollWheel },
                      "\(side) real display link drives scrolling and stops on lift")
            try button(.pad)
            try check(dock.mode == .pad && dock.surface.bounds.size == CGSize(width: 390, height: 340), "\(side) switch to pad")
            log.events.removeAll()
            mid = dock.surface.pad.center
            tap(mid); tap(mid)
            try check(log.types == [.leftMouseDown, .leftMouseUp, .leftMouseDown, .leftMouseUp] &&
                      log.events.last?.getIntegerValueField(.mouseEventClickState) == 2, "\(side) double click state")
            log.events.removeAll()
            tap(mid)
            event(.began, [mid])
            let dragPoint = CGPoint(x: mid.x-15, y: mid.y)
            event(.changed, [dragPoint], 0.21)
            try check(output.held && dock.engine.isDragging && dock.surface.dragging, "\(side) deliberate second hold grabs on movement")
            event(.ended, [dragPoint])
            try check(!output.held && log.types == [.leftMouseDown,.leftMouseUp,.leftMouseDown,.leftMouseDragged,.leftMouseUp] &&
                      log.events.allSatisfy { $0.getIntegerValueField(.mouseEventClickState) != 2 },
                      "\(side) double-tap drag drops once without opening the target")
            let other = CGPoint(x: mid.x + 51, y: mid.y - 15)
            log.events.removeAll()
            var contacts = DirectContacts()
            contacts.update(id: 10, location: mid, lifted: false)
            event(.began, contacts.points)
            contacts.update(id: 21, location: other, lifted: false)
            event(.changed, contacts.points, 0.035)
            contacts.update(id: 10, location: mid, lifted: true)
            event(.changed, contacts.points, 0.04)
            contacts.update(id: 21, location: other, lifted: true)
            event(.ended, [other])
            try check(contacts.points.isEmpty && log.types == [.rightMouseDown, .rightMouseUp] &&
                      log.events.allSatisfy { $0.getIntegerValueField(.mouseEventButtonNumber) == 1 } &&
                      !dock.engine.needsTick, "\(side) staggered two-finger tap emits a right click immediately")
            event(.began, [mid, other], 0.10); event(.ended, [mid])
            try check(log.types == [.rightMouseDown, .rightMouseUp], "\(side) no duplicate secondary click")
            log.events.removeAll()
            event(.began, [mid])
            event(.changed, [mid], 0.44)
            event(.changed, [other])
            event(.cancelled, [])
            try check(log.types == [.leftMouseDown, .leftMouseDragged, .leftMouseUp] && !output.held, "\(side) interrupted drag releases button")
            log.events.removeAll()
            let rail = CGPoint(x: dock.surface.rail.midX, y: mid.y)
            tap(rail)
            try check(dock.surface.fullScroll && log.events.isEmpty, "\(side) enable full pad scrolling")
            event(.began, [mid])
            event(.changed, [other])
            event(.ended, [other], 0.12)
            try check(log.types == [.scrollWheel] && log.events[0].getIntegerValueField(.scrollWheelEventPointDeltaAxis2) > 0 &&
                      log.events[0].getIntegerValueField(.scrollWheelEventPointDeltaAxis1) > 0, "\(side) two-axis one-finger pan")
            tap(rail)
            try check(!dock.surface.fullScroll, "\(side) resume pointer mode")
            log.events.removeAll()
            event(.began, [mid, other])
            event(.changed, [.init(x: mid.x - 8, y: mid.y), .init(x: other.x + 8, y: other.y)])
            event(.ended, [mid])
            try check(log.types == [.keyDown, .keyUp] && log.events[0].getIntegerValueField(.keyboardEventKeycode) == 24, "\(side) pinch produces one zoom step")
            log.events.removeAll()
            event(.began, [rail])
            event(.changed, [.init(x: rail.x, y: rail.y + 36)])
            event(.ended, [.init(x: rail.x, y: rail.y + 36)])
            try check(log.types == [.scrollWheel] && dock.engine.needsTick, "\(side) edge rail momentum")
            try button(.more)
            try check(dock.mode == .more && !dock.engine.needsTick, "\(side) stop coast before tools")
            log.events.removeAll()
            try button(.lastApp)
            try check(log.types == [.flagsChanged, .keyDown, .keyUp, .flagsChanged] && log.events[1].flags.contains(.maskCommand)
                      && log.events[1].getIntegerValueField(.keyboardEventKeycode) == 48 &&
                      log.events.allSatisfy { $0.getIntegerValueField(.eventSourceUserData) == ContactRecognizer.tag },
                      "\(side) app switch and event tagging")
            try button(.collapse)
            try check(dock.mode == .collapse, "\(side) collapse")
            // Send genuine AppKit mouse events to this window only, not through the HID event tap.
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let evt = NSEvent.mouseEvent(with: type, location: center, modifierFlags: [],
                                              timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: dock.panel.windowNumber, context: nil,
                                              eventNumber: 1, clickCount: 1, pressure: 1)!
                dock.panel.sendEvent(evt)
                try await drain()
            }
            try check(dock.mode == .pad, "\(side) NSPanel → gesture recognizer → pad")
            try verifyControls()
            log.events.removeAll()
            let keyBefore = NSApp.keyWindow
            try await nativeClick(.enter)
            try check(log.types == [.keyDown, .keyUp] && NSApp.keyWindow === keyBefore &&
                      log.events.allSatisfy { $0.getIntegerValueField(.keyboardEventKeycode) == 36 && $0.flags.isEmpty },
                      "\(side) Return sends a single unmodified key pair while preserving focus")
            log.events.removeAll()
            for type in [NSEvent.EventType.rightMouseDown, .rightMouseUp] {
                let event = NSEvent.mouseEvent(with: type, location: dock.surface.pad.center, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: dock.panel.windowNumber,
                        context: nil, eventNumber: 43, clickCount: 1, pressure: 1)!
                dock.panel.sendEvent(event)
            }
            try check(log.types == [.rightMouseDown, .rightMouseUp], "\(side) trackpad secondary mouse event reaches virtual pointer")
            log.events.removeAll()
            let expandedVoice = dock.surface.voiceHit.center
            tap(expandedVoice)
            try check(log.types == [.flagsChanged, .flagsChanged] && dock.mode == .pad, "\(side) expanded voice target")
            log.events.removeAll()
            try await nativeClick(.reader)
            try check(dock.mode == .reader && dock.surface.segments.selectedSegment == 1, "\(side) native reader segment")
            try verifyControls()
            try await nativeClick(.pageUp)
            try check(log.types == [.keyDown, .keyUp] && log.events[0].getIntegerValueField(.keyboardEventKeycode) == 116,
                      "\(side) native page up sends one shortcut")
            log.events.removeAll()
            try await nativeClick(.pageDown)
            try check(log.types == [.keyDown, .keyUp] &&
                      log.events.allSatisfy { $0.getIntegerValueField(.keyboardEventKeycode) == 121 &&
                          $0.getIntegerValueField(.eventSourceUserData) == ProbeState.tag },
                      "\(side) native 下页 sends one matched Page Down pair")
            try await nativeClick(.more)
            try check(dock.mode == .more, "\(side) native tools segment")
            try verifyControls()
            try await nativeClick(.precision)
            try check(dock.mode == .pad && dock.surface.precision, "\(side) precision turns on")
            try await nativeClick(.more)
            try await nativeClick(.precision)
            try check(!dock.surface.precision && dock.mode == .pad, "\(side) precision turns off")
            try await nativeClick(.collapse)
            try check(dock.mode == .collapse && log.events.count == 2, "\(side) native collapse sends no input")
            try checkScaledLayout(dock)
            try await checkCustomLayout(dock, log)
        }
        let testDock = preferred
        func micEvent(_ state: NSGestureRecognizer.State) {
            let point = testDock.surface.voiceHit.center
            testDock.input(state, points: state == .ended ? [] : [point], location: point,
                           time: ProcessInfo.processInfo.systemUptime, direct: true)
        }
        let original = voices.current
        log.events.removeAll()
        // Exercise the real non-activating window path, including cancel safety
        // and AppKit's interpretation of the resulting Quartz modifier event.
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: testDock.surface.voiceHit.center,
                                          modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: testDock.panel.windowNumber, context: nil,
                                          eventNumber: 20, clickCount: 1, pressure: 1)!
            testDock.panel.sendEvent(event)
            try await drain()
        }
        let appKitKeys = log.events.compactMap { NSEvent(cgEvent: $0) }
        try check(appKitKeys.count == 2 && appKitKeys.allSatisfy { $0.type == .flagsChanged && $0.keyCode == 63 }
                  && appKitKeys[0].modifierFlags.contains(.function) && !appKitKeys[1].modifierFlags.contains(.function),
                  "native mic input round trips to AppKit Function flags")
        log.events.removeAll()
        micEvent(.began)
        testDock.hide()
        try check(log.events.count == 2 && voiceOutput.held == nil && !testDock.surface.voicePressed,
                  "hiding a pressed panel releases Fn")
        testDock.show(.collapse)
        log.events.removeAll()
        micEvent(.began)
        voices.select(voices.profiles.last!.id)
        micEvent(.ended)
        try check(log.events.count == 2 && voiceOutput.held == nil && log.events[1].flags == [],
                  "profile change releases the original chord")
        let custom = VoiceProfile(name: "Test", chord: VoiceChord([.rightControl,.rightOption], key: 49), trigger: .tap)
        voices.save(custom)
        log.events.removeAll()
        micEvent(.began)
        try check(log.events.isEmpty, "tap waits for release")
        micEvent(.ended)
        try await drain(0.09)
        try check(log.events.map { $0.getIntegerValueField(.keyboardEventKeycode) } == [62,61,49,49,61,62]
                  && log.events[2].flags.contains([.maskControl,.maskAlternate]) && log.events.last?.flags == [],
                  "right-side chord with space is balanced")
        voices.removeCurrent()
        voices.select(voices.profiles.first { $0.trigger == .twice }!.id)
        log.events.removeAll()
        micEvent(.began)
        micEvent(.ended)
        try await drain(0.26)
        try check(log.events.map { $0.flags.contains(.maskSecondaryFn) } == [true,false,true,false],
                  "tap sends two distinct Fn pairs")
        log.events.removeAll()
        micEvent(.began)
        micEvent(.ended)
        cancelAll()
        try await drain(0.22)
        try check(log.events.count == 2 && voiceOutput.held == nil, "cancel never leaves a delayed second shortcut")
        voices.select(original.id)
        log.events.removeAll()
        micEvent(.began)
        voices.visible = false
        try check(log.events.count == 2 && voiceOutput.held == nil && testDock.panel.frame.width == 70 &&
                  testDock.surface.voiceHit.isNull, "hiding voice releases Fn and restores the compact handle")
        voices.visible = true
        log.events.removeAll()
        startPractice()
        try await drain(0.08)
        let dock = preferred
        dock.input(.began, points: [mid], location: mid, time: t, direct: true)
        dock.input(.ended, points: [], location: mid, time: t + 0.04, direct: true)
        try check(practice.active && log.events.isEmpty && dock.surface.training, "practice isolates system events")
        practice.resetBoard()
        let start = CGPoint(x: 78, y: 135)
        func track(_ phase: NSGestureRecognizer.State, _ x: CGFloat, _ dt: TimeInterval) {
            let pt = CGPoint(x: start.x+x, y: start.y)
            dock.input(phase, points: phase == .ended ? [] : [pt], location: pt, time: t+1+dt, direct: true)
        }
        dock.cancel()
        track(.began,0,0)
        track(.ended,0,0.04)
        track(.began,0,0.10)
        dock.engine.pointerSpeed = 1
        for step in 1...14 { track(.changed, CGFloat(step*10), 0.30+Double(step)*0.014) }
        track(.ended,140,0.51)
        try check(practice.succeeded && log.events.isEmpty && !dock.engine.isDragging,
                  "practice accepts one 140 pt double-tap drag to the folder, no global output")
        practice.resetBoard()
        try check(!practice.succeeded, "practice restart")
        expand(dock, .more)
        guard let quitButton = dock.surface.button(for: .quit) else { throw CheckFailure(step: "missing Quit") }
        quitButton.performClick(nil)
        try check(practice.active && dock.mode == .more && log.events.isEmpty, "practice simulates Quit without exiting or sending keys")
        practice.close()
        try await drain()
        try check(!practice.active && !dock.surface.training && dock.mode == .collapse, "practice exit")
        guide.show()
        try await drain(0.24)
        try check(guide.window?.isVisible == true, "guide opens")
        guard let tabs = guide.window?.contentViewController as? NSTabViewController else {
            throw CheckFailure(step: "native preferences toolbar")
        }
        tabs.selectedTabViewItemIndex = Guide.Page.gestures.rawValue
        try await drain()
        try check(guide.page == .gestures && !practice.active, "toolbar opens gestures")
        tabs.selectedTabViewItemIndex = Guide.Page.practice.rawValue
        try await drain()
        try check(guide.page == .practice && practice.active && dock.surface.training, "toolbar isolates practice")
        tabs.selectedTabViewItemIndex = Guide.Page.general.rawValue
        try await drain()
        try check(!practice.active && !dock.surface.training, "toolbar exits practice")
        guide.practiceMode(.reader)
        try check(practice.active && dock.mode == .reader, "read lesson opens reader practice")
        practice.apply(.scroll(dx: 0, dy: -125))
        try check(practice.readingPosition == 125, "reader practice scrolls the local text")
        practice.shortcut(.top)
        try check(practice.readingPosition == 0, "reader practice jumps back to top")
        practice.close()
        guide.show(.voice)
        try await drain(0.08)
        let scratch = voices.trial.field
        scratch.stringValue = "Test only"
        guide.window?.makeFirstResponder(scratch)
        try check(scratch.window === guide.window && scratch.currentEditor() != nil,
                  "trial text field is an editable native control")
        guide.show(.general)
        try check(scratch.stringValue.isEmpty && scratch.currentEditor() == nil, "leaving the voice tab clears the scratch field")
        guide.show(.voice)
        guide.practiceMode(.voice)
        micEvent(.began)
        try check(practice.topic == .voice && dock.surface.voicePressed && voiceOutput.held == nil &&
                  log.events.isEmpty, "voice practice does not send a shortcut")
        micEvent(.ended)
        guide.close()
        try check(!practice.active && dock.mode == .collapse && log.events.isEmpty, "close restores idle state")
        guide.show(.voice)
        try await drain(0.08)
        try check(scratch.stringValue.isEmpty, "reopening the actual field has no stale text")
        scratch.stringValue = "Test only"
        guide.close()
        try check(scratch.stringValue.isEmpty, "closing settings clears the scratch field")
        let menu = NSMenu()
        menuNeedsUpdate(menu)
        try check(menu.items.allSatisfy { $0.isSeparatorItem || ($0.image != nil && ($0.action != nil || $0.hasSubmenu)) },
                  "menu commands and symbols")
        let choices = menu.items.first { $0.hasSubmenu }?.submenu?.items.filter { $0.representedObject != nil }
        try check(choices?.count == 2 && choices?.filter { $0.state == .on }.count == 1,
                  "menu shows every voice profile with one current selection")
        UIOptions.testingAccessibility = true
        defer { UIOptions.testingAccessibility = false }
        guide.lesson.replay()
        dock.surface.refreshAppearance()
        try check(guide.lesson.progress == 1 && UIOptions.opaque && UIOptions.highContrast, "reduced motion, transparency and contrast")
        try await checkAccessChanges()
        try await checkPermissionGuide()
        try checkContextMenu()
        try checkTransparency()
        try checkPrimaryButtons()
        let priorLanguage = language
        let savedChoice = InterfaceLanguage.preference()
        let originalProfiles = voices.profiles
        let originalID = voices.current.id
        guide.show(.general)
        let originalWindow = guide.window
        expand(dock, .reader)
        for choice in [InterfaceLanguage.english, .chinese, .english, priorLanguage] {
            guide.onLanguage(choice)
            try await drain(0.08)
            let chinese = choice.resolved() == .chinese
            let expected = chinese ? "翻页" : "Pages"
            let tabs = guide.window?.contentViewController as? NSTabViewController
            menuNeedsUpdate(menu)
            try check(language == choice && guide.window === originalWindow && tabs?.tabViewItems.first?.label == (chinese ? "通用" : "General") &&
                      menu.items.contains { $0.title == expected } && dock.mode == .reader &&
                      docks.allSatisfy { $0.surface.segments.label(forSegment: 1) == expected },
                      "live language change preserves window and panel mode, updates both sides and menu (\(choice))")
            try check(VoiceChord.keyName(49) == (chinese ? "空格" : "Space") &&
                      voices.profiles == originalProfiles && voices.current.id == originalID &&
                      VoiceDraft(voices.current).result == voices.current && !output.held && voiceOutput.held == nil,
                      "localized keys, intact voice settings, no held input")
        }
        try check(savedChoice == InterfaceLanguage.preference(), "language test leaves user preference untouched")
        guide.close()
        dock.show(.collapse)
        print("All window and event checks passed")
    }

    private func checkTransparency() throws {
        let original = UIOptions.testingAccessibility
        defer {
            UIOptions.testingAccessibility = original
            guide.onTransparency(0)
            docks.forEach { $0.show(.collapse) }
        }
        UIOptions.testingAccessibility = true
        guide.onTransparency(0.85)
        guard docks.allSatisfy({ $0.surface.material.glassOpacity == 1 }) else {
            throw CheckFailure(step: "reduce transparency overrides the slider")
        }
        UIOptions.testingAccessibility = false
        for mode in [Tool.collapse, .pad, .reader, .more] {
            for dock in docks {
                dock.show(mode)
                dock.surface.fullScroll = mode == .pad
            }
            let before = docks.map { $0.panel.frame }
            for value in [0.45, 0.85, 0.20, 0.0] {
                guide.onTransparency(value)
                for (i, dock) in docks.enumerated() {
                    dock.surface.onHover?(true)
                    let material = dock.surface.material
                    let opacity = UIOptions.opaque ? 1 : 1 - value
                    let field: CGRect? = (mode == .pad || mode == .reader) ? dock.surface.pad : nil
                    guard dock.panel.alphaValue == 1, dock.popup.alphaValue == 1, material.body.alphaValue == 1,
                          material.body.subviews.allSatisfy({ $0.alphaValue == 1 }),
                          abs(material.glassOpacity - opacity) < 0.006, material.field == field,
                          dock.fan.transparency == value, value < 0.45 || material.backingOpacity >= 0.8,
                          dock.mode == mode, dock.panel.frame == before[i],
                          dock.surface.fullScroll == (mode == .pad) else { throw CheckFailure(step: "live opacity") }
                    dock.surface.onHover?(false)
                }
            }
        }
        print("PASS clear foreground, protected controls, live background transparency and opaque accessibility mode")
    }
    private func checkPrimaryButtons() throws {
        let legacy = try JSONDecoder().decode([Tool].self, from: Data(#"["swap","precision","settings"]"#.utf8))
        guard legacy == [.quit, .precision, .settings] else { throw CheckFailure(step: "legacy tool layout") }
        for side in Side.allCases {
            let model = PanelLayout(defaults: nil)
            let view = Surface(side: side, arrangement: model)
            let failure = CheckFailure(step: "\(side) primary action")
            for (mode, expected) in [(Tool.pad, Tool.enter), (.reader, .pageDown), (.more, .settings)] {
                view.mode = mode
                guard view.primaryTools == [expected] else { throw failure }
                view.editingButtons = true
                guard view.primaryTools.isEmpty else { throw failure }
                view.editingButtons = false
            }
            guard let quitButton = view.button(for: .quit), quitButton.title == uiText("Quit", "退出"),
                  quitButton.accessibilityLabel() == uiText("Quit ThumbDock", "退出 ThumbDock"),
                  model.primary(in: .more, visible: [.quit], training: false) == nil else { throw failure }
            model.edit(.mission, in: .tools, swapWith: .lastApp, side: side)
            view.configure()
            let tools = ButtonGroup.tools.tools
            for tool in tools where tool != .settings {
                let frames = view.buttons.filter { tools.contains($0.0) }.map(\.1)
                guard let settings = view.button(for: .settings)?.frame,
                      frames.allSatisfy({ $0.minY >= settings.minY }),
                      frames.allSatisfy({ side == .left ? $0.minX >= settings.minX : $0.maxX <= settings.maxX }),
                      view.primaryTools == [.settings] else { throw failure }
                model.edit(tool, in: .tools)
                view.configure()
            }
            model.edit(.settings, in: .tools)
            view.configure()
            guard view.primaryTools.isEmpty else { throw failure }
            model.reset()
            model.edit(.settings, in: .tools, swapWith: .mission, side: side)
            view.configure()
            guard view.button(for: .settings)?.frame.midY == view.button(for: .leftSpace)?.frame.midY else { throw failure }
            model.reset()
            view.configure()
            let first = view.button(for: .settings)?.frame.midX
            view.toolsSide = side == .left ? .right : .left
            guard let first, let second = view.button(for: .settings)?.frame.midX,
                  side == .left ? first < second : first > second else { throw failure }
            view.mode = .pad
            for _ in 0..<2 { view.recordButton(.back) }
            guard view.primaryTools == [.enter] else { throw failure }
            view.training = true
            view.recordButton(.back)
            view.training = false
            guard view.primaryTools == [.enter] else { throw failure }
            view.button(for: .back)?.performClick(nil)
            guard view.primaryTools == [.back] else { throw failure }
            view.mode = .reader
            guard view.primaryTools == [.pageDown] else { throw failure }
            model.edit(.back, in: .footer)
            view.mode = .pad
            guard view.primaryTools == [.enter] else { throw failure }
        }
        print("PASS per-tab primary actions, usage, hidden commands, practice isolation and mirrored Settings")
    }

    private func checkContextMenu() throws {
        let tracker = ContextMenuSession(scheduled: false)
        let log = EventRecorder()
        let output = Output(testTransport: { log.events.append($0) }, testMenu: tracker)
        let anchor = CGPoint(x: 120, y: 200)
        let frame = CGRect(x: 128, y: 200, width: 200, height: 180)
        var stamp = 1.0, owner: pid_t = 42
        var target: CGWindowID = 501
        var menus: [CGRect] = []
        tracker.now = { stamp }
        tracker.snapshot = { _ in .init(owner: owner, target: target, menus: menus) }
        output.allowed = { true }
        output.verifying = true
        func check(_ ok: Bool, _ step: String) throws {
            guard ok else { throw CheckFailure(step: step) }
            print("PASS", step)
        }
        func open() {
            output.clear()
            menus = []
            output.positionForCheck(anchor)
            log.events.removeAll()
            output.perform(.rightClick)
            menus = [frame]
            stamp += 0.06
            tracker.poll()
        }
        open()
        output.begin(direct: true, reader: false)
        output.perform(.click(count: 1))
        try check(log.types == [.rightMouseDown, .rightMouseUp], "resting on pad does not click behind the menu")
        output.perform(.move(dx: 42, dy: -30))
        output.begin(direct: true, reader: false)
        output.perform(.click(count: 1))
        try check(log.types == [.rightMouseDown,.rightMouseUp,.mouseMoved,.leftMouseDown,.leftMouseUp] &&
                  log.events.last?.location == CGPoint(x: 162, y: 230), "menu pointer survives retouch, single selection at moved position")
        open()
        menus = []
        stamp += 0.03
        output.begin(direct: true, reader: false)
        tracker.poll()
        try check(log.types == [.rightMouseDown,.rightMouseUp,.rightMouseDown,.rightMouseUp] &&
                  log.events.allSatisfy { $0.location == anchor }, "dismissal during retouch restores original menu once at its anchor")
        menus = [frame]
        tracker.poll()
        try check(log.types.last == .mouseMoved, "restored menu gets virtual pointer position")
        for change in 0...3 {
            open()
            menus = []
            stamp += change == 2 ? 0.4 : 0.04
            if change == 0 { owner += 1 }
            if change == 1 { target += 1 }
            if change == 3 { output.allowed = { false } }
            output.begin(direct: true, reader: false)
            try check(log.events.count == 2, "no menu replay after app/window change, timeout or revocation (\(change))")
        }
    }

    private func checkCustomLayout(_ dock: CornerDock, _ log: EventRecorder) async throws {
        let surface = dock.surface
        let side = dock.side
        let initial = dock.panel.frame
        let focus = NSApp.keyWindow
        let failure = CheckFailure(step: "\(side) custom layout")
        guard let area = dock.panel.screen?.visibleFrame else { throw failure }
        defer { layout.reset(); dock.show(.collapse) }
        log.events.removeAll()
        func send(_ state: NSGestureRecognizer.State, _ p: CGPoint) {
            dock.input(state, points: state == .ended ? [] : [p], location: p,
                       time: ProcessInfo.processInfo.systemUptime, direct: true)
        }
        func button(_ tool: Tool) throws -> CGPoint {
            guard let r = surface.buttons.first(where: { $0.0 == tool })?.1 else { throw failure }
            return r.center
        }
        func mouse(_ type: NSEvent.EventType, _ point: CGPoint) async throws {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: dock.panel.windowNumber,
                    context: nil, eventNumber: 31, clickCount: 1, pressure: 1) else { throw failure }
            // Synthetic moves don't put the physical pointer into a tracking area.
            if type == .mouseMoved {
                surface.mouseMoved(with: event)
                return
            }
            dock.panel.sendEvent(event)
            // Keep each local mouse stream together. A run-loop turn between
            // drag and release can cancel it since no physical button is down.
            if type == .leftMouseUp { try await Task.sleep(nanoseconds: 25_000_000) }
        }
        func hover(_ point: CGPoint, hand: Bool) async throws {
            try await mouse(.mouseMoved, point)
            guard surface.moveCursor == (hand ? NSCursor.openHand : nil) else {
                throw CheckFailure(step: "\(side) \(dock.mode) hover at \(point), expected hand: \(hand)")
            }
        }
        let handle = surface.launcherCenter
        try await hover(handle, hand: true)
        try await hover(surface.voiceHit.center, hand: false)
        try await hover(handle, hand: true)
        try await mouse(.leftMouseDown, handle)
        try await mouse(.leftMouseDragged, CGPoint(x: handle.x + side.sign*22, y: handle.y+18))
        guard surface.moveCursor == .closedHand, !dock.popup.isVisible else { throw failure }
        try await mouse(.leftMouseUp, handle)
        guard dock.panel.frame == initial.offsetBy(dx: side.sign*22, dy: 18),
              dock.mode == .collapse, surface.moveCursor != .closedHand else { throw failure }
        layout.reset(positionsOnly: true)
        try await hover(handle, hand: true)
        dock.hide()
        guard surface.moveCursor == nil else { throw failure }
        dock.show(.collapse)
        try await mouse(.leftMouseDown, handle)
        try await mouse(.leftMouseUp, CGPoint(x: handle.x+2, y: handle.y))
        guard dock.mode == .pad else { throw CheckFailure(step: "\(side) click with slight drift opens the pad") }
        dock.show(.collapse)
        send(.began, handle)
        try await Task.sleep(nanoseconds: 650_000_000)
        guard surface.moving && !dock.popup.isVisible else { throw failure }
        send(.changed, CGPoint(x: handle.x+side.sign*60, y: handle.y+40))
        send(.ended, handle)
        let entry = dock.panel.frame
        guard entry == initial.offsetBy(dx: side.sign*60, dy: 40), dock.mode == .collapse else { throw failure }
        send(.began, handle)
        send(.ended, handle)
        let before = dock.panel.frame
        let grip = try button(.collapse)
        let tab = try button(.reader)
        let margin = CGPoint(x: surface.bounds.midX, y: surface.bounds.maxY - 2)
        try await hover(surface.pad.center, hand: false)
        try await hover(grip, hand: true)
        try await hover(surface.voiceHit.center, hand: false)
        try await hover(margin, hand: true)
        try await hover(tab, hand: true)
        try await mouse(.leftMouseDown, tab)
        try await mouse(.leftMouseDragged, CGPoint(x: tab.x + side.sign*26, y: tab.y+22))
        guard surface.moveCursor == .closedHand, dock.panel.frame == before.offsetBy(dx: side.sign*26, dy: 22) else {
            throw CheckFailure(step: "\(side) drag from an inactive tab")
        }
        try await mouse(.leftMouseUp, tab)
        guard dock.mode == .pad, dock.panel.frame == before.offsetBy(dx: side.sign*26, dy: 22),
              surface.moveCursor != .closedHand, log.events.isEmpty, NSApp.keyWindow === focus else { throw failure }
        try await mouse(.leftMouseDown, margin)
        try await mouse(.leftMouseDragged, CGPoint(x: margin.x - side.sign*26, y: margin.y-22))
        try await mouse(.leftMouseUp, margin)
        guard dock.mode == .pad, dock.panel.frame == before, surface.moveCursor != .closedHand,
              log.events.isEmpty, NSApp.keyWindow === focus else { throw failure }
        surface.endHover()
        guard surface.moveCursor == nil else { throw failure }
        print("PASS", side, "capsule and title hover, drag, cancel, exit, microphone and pad exclusions")
        let next = CGPoint(x: grip.x+side.sign*45, y: grip.y+33)
        send(.began, grip)
        send(.changed, next)
        send(.cancelled, grip)
        guard !surface.moving, dock.panel.frame == before else { throw failure }
        try await mouse(.leftMouseDown, grip)
        try await mouse(.leftMouseDragged, next)
        try await mouse(.leftMouseUp, grip)
        let moved = dock.panel.frame
        guard moved == before.offsetBy(dx: side.sign*45, dy: 33), dock.mode == .pad else {
            throw CheckFailure(step: "\(side) native panel drag \(moved) from \(before)")
        }
        dock.show(.collapse)
        guard dock.panel.frame == entry else { throw failure }
        dock.show(.pad)
        guard dock.panel.frame == moved else { throw failure }
        guide.onCustomize()
        guard surface.editingButtons, surface.voiceHit.isNull, !surface.canMovePanel(at: grip) else { throw failure }
        let enter = try button(.enter), back = try button(.back)
        send(.began, enter)
        send(.changed, back)
        send(.cancelled, back)
        guard surface.button(for: .enter)?.frame.center == enter, try button(.back) == back else {
            throw CheckFailure(step: "\(side) cancelled edit restores the original button layout")
        }
        try await mouse(.leftMouseDown, enter)
        try await mouse(.leftMouseDragged, back)
        guard surface.button(for: .enter)?.frame.center == back else {
            throw CheckFailure(step: "\(side) native drag previews the new button position")
        }
        try await mouse(.leftMouseUp, back)
        guard try button(.enter) == back, try button(.back) == enter else {
            throw CheckFailure(step: "\(side) native swap in layout editor")
        }
        send(.began, back)
        send(.ended, back)
        send(.began, surface.pad.center)
        send(.ended, surface.pad.center)
        let done = try button(.collapse)
        send(.began, done)
        send(.ended, done)
        guard !surface.editingButtons, surface.button(for: .enter) == nil, surface.button(for: .back) != nil,
              log.events.isEmpty, NSApp.keyWindow === focus else { throw failure }
        guide.onCustomize()
        send(.began, back)
        send(.ended, back)
        guide.onCustomize()
        guard try button(.enter) == back else { throw failure }
        for group in ButtonGroup.allCases {
            for tool in group.tools { layout.edit(tool, in: group) }
        }
        for mode in [Tool.pad, .reader, .more] {
            dock.show(mode)
            guard surface.buttons.count == 4, area.contains(dock.panel.frame) else { throw failure }
            if mode != .more && surface.inputArea.contains(surface.pad.center) == false { throw failure }
        }
        layout.reset(positionsOnly: true)
        guard !layout.hasPositions, layout.customized, surface.buttons.count == 4 else { throw failure }
        layout.reset()
        guard surface.button(for: .settings) != nil, log.events.isEmpty else { throw failure }
        dock.show(.collapse)
        guard dock.panel.frame == initial else { throw failure }
        let edge = CGRect(x: side == .left ? area.maxX - initial.width : area.minX, y: area.maxY - initial.height,
                          width: initial.width, height: initial.height)
        layout.move(edge, in: area, side: side, compact: true)
        send(.began, handle)
        let down = CGPoint(x: handle.x, y: handle.y-60)
        send(.changed, down)
        guard dock.fan.downward, dock.fan.side != side, dock.fan.choice == .switchApp else { throw failure }
        send(.cancelled, down)
        let narrow = CGRect(x: -680, y: -30, width: 677, height: 411)
        let resized = layout.frame(in: narrow, size: surface.expandedSize, side: side, compact: false, lift: 10)
        guard narrow.contains(resized), resized.maxY == narrow.maxY else { throw failure }
        func choose(_ title: String) throws {
            let menu = NSMenu()
            menuNeedsUpdate(menu)
            guard let index = menu.items.firstIndex(where: { $0.title == title }) else { throw failure }
            menu.performActionForItem(at: index)
        }
        try choose(uiText("Hide Floating Controls", "隐藏悬浮按钮"))
        guard docks.allSatisfy({ !$0.panel.isVisible }) else { throw failure }
        try choose(uiText("Show Floating Controls", "显示悬浮按钮"))
        guard dock.panel.isVisible, dock.panel.frame == edge else { throw failure }
        try choose(uiText("Reset to Corners", "移回屏幕下角"))
        guard dock.panel.frame == initial, log.events.isEmpty else { throw failure }
        print("PASS", side, "edge fan, display resizing, hide/show and menu recovery")
        print("PASS", side, "move entry and panel, cancel drag, swap, hide, restore, focus and input isolation")
    }

    private func checkScaledLayout(_ dock: CornerDock) throws {
        let saved = dock.preferences
        defer { dock.preferences = saved; dock.show(.collapse) }
        let surface = dock.surface
        for percent in stride(from: 75, through: 150, by: 5) {
            dock.preferences = { (DockLimits.layoutScale(CGFloat(percent)/100), DockLimits.defaultAcceleration) }
            for mode in [Tool.collapse,.pad,.reader,.more] {
                dock.show(mode)
                let buttons = surface.buttons
                let rects = buttons.map(\.1) + [surface.voiceHit]
                let failure = CheckFailure(step: "\(dock.side), \(percent)%, \(mode) size or hit test")
                guard dock.panel.screen?.visibleFrame.contains(dock.panel.frame) == true else { throw failure }
                guard !surface.canMovePanel(at: surface.voiceHit.center),
                      mode != .collapse || surface.canMovePanel(at: surface.launcherCenter),
                      buttons.allSatisfy({ tool, r in
                          surface.canMovePanel(at: r.center) == (tool == .collapse || Surface.tabs.contains(tool))
                      }) else { throw failure }
                for (i, r) in rects.enumerated() {
                    guard r.width >= 44 && r.height >= 44 && surface.bounds.contains(r),
                          !rects.dropFirst(i+1).contains(where: { $0.intersects(r) }) else { throw failure }
                }
                for (tool, r) in buttons where !Surface.tabs.contains(tool) {
                    guard let b = surface.button(for: tool), b.frame == r, surface.hitTest(r.center) === (tool == .collapse ? surface : b) else { throw failure }
                }
                if mode == .reader {
                    guard let prev = surface.button(for: .pageUp), let next = surface.button(for: .pageDown),
                          prev.frame.minY >= next.frame.maxY+8, next.frame.width >= 100,
                          (next.frame.midX < surface.pad.midX) == (dock.side == .left),
                          !rects.contains(where: { $0.intersects(surface.inputArea) }) else { throw failure }
                }
                if mode == .pad {
                    guard surface.rail.width >= 44 && surface.pad.contains(surface.rail),
                          !rects.contains(where: { $0.intersects(surface.pad) }) else { throw failure }
                }
            }
        }
        print("PASS", dock.side, "all 16 sizes, four modes, 44 pt targets, mirrored page keys and live hit testing")
    }

    private func checkPermissionGuide() async throws {
        func check(_ condition: Bool, _ name: String) throws {
            guard condition else { throw CheckFailure(step: name) }
            print("PASS", name)
        }
        func source(in view: NSView) -> AppDragSource? {
            if let drag = view as? AppDragSource { return drag }
            for child in view.subviews {
                if let drag = source(in: child) { return drag }
            }
            return nil
        }
        var allowed = false
        var opened: [URL] = []
        var acceptsURL = true
        let log = EventRecorder()
        let current = Bundle.main.bundleURL
        let url = current.pathExtension == "app" ? current :
            URL(fileURLWithPath: "/测试路径/This Version/ThumbDock.app", isDirectory: true)
        let app = App(testTransport: { log.events.append($0) }, testAccess: { AccessState(post: allowed) },
                      testAppURL: url, testOpen: { opened.append($0); return acceptsURL })
        app.configure()
        let panel = app.permissions
        var trusted = false
        var launches = 0
        panel.trusted = { trusted }
        panel.onRestart = { launches += 1 }
        let menu = NSMenu()
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            app.docks.forEach { $0.hide() }
            panel.window?.close()
        }
        app.menuNeedsUpdate(menu)
        try check(menu.items.first?.title == uiText("Set Up Accessibility…", "需要辅助功能权限…") && menu.items.first?.image != nil
                  && panel.window == nil && opened.isEmpty, "permission item first, no prompt on menu open")
        menu.performActionForItem(at: 0)
        try await Task.sleep(nanoseconds: 110_000_000)
        guard let w = panel.window, let root = w.contentView, let drag = source(in: root) else {
            throw CheckFailure(step: "menu action or drag area")
        }
        try check(opened == [PermissionGuide.settingsURL] && w.isVisible && !w.hidesOnDeactivate &&
                  w.level == .floating && w.styleMask.contains(.nonactivatingPanel),
                  "permission guide opens only on request and stays visible without activating")
        try check(drag.bounds.width >= 270 && drag.bounds.height >= 76 && drag.acceptsFirstMouse(for: nil)
                  && drag.allowedTouchTypes.contains(.direct)
                  && drag.gestureRecognizers.contains { $0 is NSPanGestureRecognizer && $0.allowedTouchTypes.contains(.direct) }
                  && root.hitTest(drag.convert(drag.bounds.center, to: root.superview)) === drag,
                  "whole drag tile receives the first contact, mouse and direct touch")
        let probe = PermissionDragProbe()
        guard let pan = drag.gestureRecognizers.first(where: { $0 is NSPanGestureRecognizer })
            else { throw CheckFailure(step: "drag recognizer") }
        pan.target = probe
        pan.action = #selector(PermissionDragProbe.capture(_:))
        let center = drag.convert(drag.bounds.center, to: nil)
        let time = ProcessInfo.processInfo.systemUptime
        for (i, type) in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseDragged, .leftMouseUp].enumerated() {
            let p = NSPoint(x: center.x + CGFloat(i*18), y: center.y)
            guard let event = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                    timestamp: time+Double(i)*0.025, windowNumber: w.windowNumber, context: nil,
                    eventNumber: 9, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)
                else { throw CheckFailure(step: "local gesture event") }
            w.sendEvent(event)
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        try check(probe.items.count == 1, "first mouse drag on the card creates one app item")
        let item = probe.items[0]
        guard let writer = item.item as? NSPasteboardWriting, board.writeObjects([writer]),
              let file = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])?.first as? URL
            else { throw CheckFailure(step: "drag file URL pasteboard round trip") }
        try check(file.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().path &&
                  board.types?.contains(.fileURL) == true, "drag exports the running application URL as public.file-url")
        drag.finished(false)
        try check(panel.message == .drag && !app.access.state.post, "cancelled drop keeps guide available")
        drag.finished(true)
        try check(panel.message == .dropped && !app.access.state.post, "accepted drop is not treated as authorization")
        panel.copyPath(to: board)
        try check(board.string(forType: .string) == file.path && panel.message == .copied,
                  "manual add copies the same unescaped path to a private test pasteboard")
        acceptsURL = false
        app.guide.onPermission()
        try check(panel.window === w && opened.count == 2 && panel.message == .manual,
                  "General and menu reuse one window, with a fallback when the URL fails")
        acceptsURL = true
        panel.present()
        func tick(_ n: Int) {
            for _ in 0..<n { app.access.refresh(); app.access.onPoll() }
        }
        panel.didDrop(true)
        tick(8)
        try check(launches == 0 && panel.remaining == nil, "drag and timeout alone never restart")
        trusted = true
        tick(1)
        try check(panel.remaining == 5, "new trust with blocked posting starts five-second countdown")
        panel.cancelRestart()
        tick(8)
        try check(launches == 0 && panel.remaining == nil, "cancelled countdown stays cancelled")
        panel.present()
        tick(6)
        try check(launches == 0 && panel.remaining == nil, "pre-existing trust does not imply restart")
        trusted = false; tick(1); trusted = true; tick(1)
        panel.window?.close()
        tick(7)
        try check(panel.window == nil && launches == 0, "closing the guide stops the pending restart")
        panel.present()
        try await Task.sleep(nanoseconds: 90_000_000)
        trusted = false; tick(1); trusted = true; tick(4)
        trusted = false; tick(3)
        try check(panel.remaining == nil && launches == 0, "trust withdrawn cancels countdown")
        trusted = true; tick(2)
        allowed = true; tick(8)
        panel.restart()
        try check(panel.message == .ready && launches == 0, "posting starts working before countdown: no restart")
        allowed = false; trusted = false; tick(1)
        panel.present()
        trusted = true; tick(6)
        panel.restart(); tick(8)
        try check(launches == 1 && panel.message == .restarting, "automatic restart is single flight")
        panel.restartFailed()
        try check(panel.message == .restartFailed, "failed launch leaves original instance usable")
        panel.safeToRestart = { false }
        panel.restart()
        try check(launches == 1 && panel.message == .busy, "restart deferred while editing")
        panel.safeToRestart = { true }
        panel.restart(); panel.restart()
        try check(launches == 2, "manual restart works once when a trust change cannot be seen")
        panel.restartFailed()
        let beforeResult = opened.count
        panel.showRestartResult()
        trusted = false; tick(2); trusted = true; tick(8)
        try check(launches == 2 && panel.message == .stillDenied && opened.count == beforeResult,
                  "no restart loop or settings jump if new instance still lacks permission")
        for screen in [CGRect(x: -1660, y: -500, width: 1660, height: 860),
                       CGRect(x: 0,y: 28,width: 930,height: 612)] {
            let size = w.frame.size
            for x in [screen.minX, screen.maxX-800, screen.midX-400] {
                let settings = CGRect(x: x, y: screen.minY-50, width: 800, height: 690)
                let frame = CGRect(origin: PermissionGuide.origin(size: size, visible: screen, settings: settings), size: size)
                try check(screen.contains(frame) && (frame.maxX <= settings.minX + 380 ||
                          frame.minX >= settings.maxX),
                          "guide keeps switches reachable on narrow and offset displays")
            }
        }
        allowed = true
        app.menuNeedsUpdate(menu)
        try check(panel.message == .ready && !menu.items.contains { $0.title.contains(uiText("Accessibility", "权限")) },
                  "real preflight state, not drag completion, controls menu visibility")
        app.guide.onPermission()
        try check(opened.count == beforeResult, "a stale permission action cannot open Settings after grant")
        allowed = false
        app.access.refresh()
        try check(panel.message == .drag, "revocation cancels pending success dismissal")
        allowed = true
        app.access.refresh()
        try await Task.sleep(nanoseconds: 1_360_000_000)
        try check(panel.window == nil && log.events.isEmpty, "guide closes after success without posting any input")
        allowed = false
        app.menuNeedsUpdate(menu)
        try check(menu.items.first?.title == uiText("Set Up Accessibility…", "需要辅助功能权限…") && panel.window == nil,
                  "revocation restores menu entry without reopening guide")
    }

    private func checkAccessChanges() async throws {
        var simulated = AccessState.read()
        let events = EventRecorder()
        let trial = App(testTransport: { events.events.append($0) }, testAccess: { simulated })
        trial.configure()
        defer {
            trial.cancelAll()
            trial.guide.close()
            trial.docks.forEach { $0.hide() }
        }
        func check(_ condition: Bool, _ name: String) throws {
            guard condition else { throw CheckFailure(step: name) }
            print("PASS", name)
        }
        let dock = trial.preferred
        trial.expand(dock, .reader)
        let keyWindow = NSApp.keyWindow
        guard let next = dock.surface.button(for: .pageDown) else { throw CheckFailure(step: "next page button") }
        if !simulated.post {
            next.performClick(nil)
            try check(trial.guide.window == nil && NSApp.keyWindow === keyWindow && dock.mode == .reader
                      && events.events.isEmpty,
                      "system preflight denied in this test process: 下页 leaves focus and reader intact")
        }
        simulated = AccessState(post: false)
        next.performClick(nil)
        next.performClick(nil)
        try check(trial.guide.window == nil && NSApp.keyWindow === keyWindow && dock.mode == .reader
                  && events.events.isEmpty,
                  "repeated denied page commands leave settings and focus unchanged")
        trial.expand(dock, .more)
        trial.guide.onCustomize()
        guard let quit = dock.surface.button(for: .quit) else { throw CheckFailure(step: "edit Quit") }
        quit.performClick(nil)
        try check(trial.layout.hidden(.quit, in: .tools) && events.events.isEmpty, "editing Quit only hides it")
        quit.performClick(nil)
        trial.guide.onCustomize()
        try check(dock.surface.button(for: .quit) != nil && !trial.layout.hidden(.quit, in: .tools),
                  "Quit can be restored without input access")
        trial.expand(dock, .reader)
        simulated = AccessState(post: true)
        trial.access.refresh()
        try check(events.events.isEmpty, "access restored without replaying stale pages")
        dock.surface.button(for: .pageDown)?.performClick(nil)
        try check(events.types == [.keyDown, .keyUp] &&
                  events.events.allSatisfy { $0.getIntegerValueField(.keyboardEventKeycode) == 121 } &&
                  NSApp.keyWindow === keyWindow, "PostEvent granted: 下页 emits exactly one Page Down pair")
        let left = trial.docks.first { $0 !== dock }!
        trial.expand(left, .reader)
        try check(left.mode == .reader && dock.mode == .collapse, "opening the other side collapses the first panel")
        trial.expand(dock, .pad)
        dock.surface.fullScroll = true
        trial.applicationDidChangeScreenParameters(Notification(name: NSApplication.didChangeScreenParametersNotification))
        try check(dock.mode == .pad && dock.surface.fullScroll && left.mode == .collapse, "screen changes keep full scroll")
        trial.expand(dock, .pad)
        let mid = dock.surface.pad.center
        let time = ProcessInfo.processInfo.systemUptime
        events.events.removeAll()
        dock.input(.began, points: [mid], location: mid, time: time, direct: true)
        dock.input(.changed, points: [mid], location: mid, time: time+0.45, direct: true)
        try check(trial.output.held, "drag is held before access change")
        simulated = AccessState(post: false)
        trial.access.refresh()
        try check(!trial.output.held && !dock.engine.needsTick && events.types.first == .leftMouseDown
                  && events.types.last == .leftMouseUp, "revocation attempts matching drag release and stops ticks")
        simulated = AccessState(post: true)
        trial.access.refresh()
        events.events.removeAll()
        let mic = dock.surface.voiceHit.center
        dock.input(.began, points: [mic], location: mic, time: time+1, direct: true)
        simulated = AccessState(post: false)
        trial.access.refresh()
        try check(!dock.surface.voicePressed && trial.voiceOutput.held == nil &&
                  events.types == [.flagsChanged, .flagsChanged] && events.events.last?.flags.isEmpty == true,
                  "revocation during voice releases Fn and clears pressed state")
        simulated = AccessState(post: true)
        trial.access.refresh()
        events.events.removeAll()
        trial.voiceOutput.finish(VoiceProfile(name: "双击", chord: VoiceChord([.command,.shift], key: 24), trigger: .twice))
        simulated = AccessState(post: false)
        trial.access.refresh()
        try await Task.sleep(nanoseconds: 225_000_000)
        try check(events.types == [.flagsChanged,.flagsChanged,.keyDown,.keyUp,.flagsChanged,.flagsChanged]
                  && events.events.last?.flags.isEmpty == true && trial.voiceOutput.held == nil,
                  "revocation releases a whole chord in reverse order and cancels delayed second press")
        simulated = AccessState(post: true)
        trial.access.refresh()
        events.events.removeAll()
        trial.voiceOutput.begin(trial.voices.current)
        trial.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        try check(trial.voiceOutput.held == nil && events.types == [.flagsChanged, .flagsChanged],
                  "quit attempts exactly one matching Fn release")
    }
}
