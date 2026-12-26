import AppKit
import ThumbCore

final class EventRecorder {
    var events: [CGEvent] = []
    var types: [CGEventType] { events.map(\.type) }
}

private struct CheckFailure: Error { let step: String }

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
        let mid = CGPoint(x: 144, y: 138)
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
                      screenFrame.contains(dock.panel.frame) && dock.panel.frame.size == Surface.compact, "\(side) nonactivating launcher")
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
            try check(dock.mode == .pad && dock.surface.bounds.size == Surface.expanded, "\(side) switch to pad")
            log.events.removeAll()
            tap(mid); tap(mid)
            try check(log.types == [.leftMouseDown, .leftMouseUp, .leftMouseDown, .leftMouseUp] &&
                      log.events.last?.getIntegerValueField(.mouseEventClickState) == 2, "\(side) double click state")
            let other = CGPoint(x: mid.x + 51, y: mid.y - 15)
            log.events.removeAll()
            event(.began, [mid, other]); event(.ended, [mid])
            try check(log.types == [.rightMouseDown, .rightMouseUp], "\(side) two-finger secondary click")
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
        try check(log.events.count == 2 && voiceOutput.held == nil && testDock.panel.frame.width == 56 &&
                  testDock.surface.voiceHit.isNull, "hiding voice releases Fn and restores the compact handle")
        voices.visible = true
        log.events.removeAll()
        startPractice()
        try await drain(0.08)
        let dock = preferred
        dock.input(.began, points: [mid], location: mid, time: t, direct: true)
        dock.input(.ended, points: [], location: mid, time: t + 0.04, direct: true)
        try check(practice.active && log.events.isEmpty && dock.surface.training, "practice isolates system events")
        practice.apply(.dragStart)
        practice.apply(.move(dx: 262/0.36, dy: 0))
        practice.apply(.dragEnd)
        try check(practice.succeeded && log.events.isEmpty, "practice accepts simulated drop")
        practice.resetBoard()
        try check(!practice.succeeded, "practice restart")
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
        print("All window and event checks passed")
    }
}
