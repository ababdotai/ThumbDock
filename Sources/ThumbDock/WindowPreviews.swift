#if DEBUG
import AppKit
import ScreenCaptureKit
import ThumbCore

/// Bitmap caching omits composited system controls (segmented selection and glass).
/// Only the debug self-test can render a preview, and only for its own NSWindows.
@MainActor enum WindowPreviews {
    enum Failure: Error { case unavailableWindow, missingImage }
    static func write(_ window: NSWindow, label: String, directory: URL) async throws {
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        try await Task.sleep(nanoseconds: 240_000_000)
        let own = try await SCShareableContent.currentProcess
        guard let target = own.windows.first(where: {
            $0.windowID == CGWindowID(window.windowNumber) && $0.owningApplication?.processID == getpid()
        }) else { throw Failure.unavailableWindow }
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let settings = SCScreenshotConfiguration()
        settings.ignoreShadows = true
        settings.includeChildWindows = false
        settings.showsCursor = false
        settings.dynamicRange = .sdr
        settings.width = Int(target.frame.width)*2
        settings.height = Int(target.frame.height)*2
        let result = try await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: settings)
        guard let image = result.sdrImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            else { throw Failure.missingImage }
        try png.write(to: directory.appendingPathComponent(label + ".png"), options: .atomic)
    }
}

extension App {
    func previews(at directory: URL) async throws {
        guard output.testTransport != nil else { return }
        let initial = NSApp.appearance
        defer {
            NSApp.appearance = initial
            UIOptions.testingAccessibility = false
            guide.close()
            docks.forEach { $0.hide() }
        }
        let lite = ProcessInfo.processInfo.arguments.contains("--quick")
        let restricted = App(testTransport: { _ in }, testAccess: { AccessState(post: false) },
                             testAppURL: directory.appendingPathComponent("ThumbDock.app"), testOpen: { _ in true })
        if let image = NSImage(contentsOf: directory.appendingPathComponent("icon-256.png")) {
            restricted.permissions.icon = image
        }
        restricted.configure()
        var trust = false
        restricted.permissions.trusted = { trust }
        restricted.docks.forEach { $0.hide() }
        defer { restricted.permissions.window?.close(); restricted.guide.close() }
        for (id, style) in [("light", NSAppearance.Name.aqua), ("dark", NSAppearance.Name.darkAqua)] {
            NSApp.appearance = NSAppearance(named: style)
            let dock = docks.first { $0.side == .right }!
            dock.panel.appearance = NSApp.appearance
            dock.popup.appearance = NSApp.appearance
            dock.surface.refreshAppearance()
            dock.fan.refreshAppearance()
            func picture(_ window: NSWindow, _ part: String) async throws {
                try await WindowPreviews.write(window, label: id + "-" + part, directory: directory)
            }
            guide.show()
            guard let window = guide.window else { throw WindowPreviews.Failure.unavailableWindow }
            window.appearance = NSApp.appearance
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            try await Task.sleep(nanoseconds: 380_000_000)
            try await picture(window, "general")
            restricted.guide.show()
            trust = false
            restricted.guide.onPermission()
            if let general = restricted.guide.window, let help = restricted.permissions.window {
                general.appearance = NSApp.appearance
                help.appearance = NSApp.appearance
                try await picture(general, "access")
                try await picture(help, "permission")
                trust = true
                restricted.permissions.poll()
                try await picture(help, "restart")
                help.close()
                restricted.guide.close()
            } else { throw WindowPreviews.Failure.unavailableWindow }
            guide.show(.voice)
            try await picture(window, "voice")
            if !lite && id == "light" {
                voices.edit = VoiceDraft(voices.current)
                try await Task.sleep(nanoseconds: 460_000_000)
                if let editor = window.attachedSheet { try await picture(editor, "editor") }
                voices.edit = nil
                try await Task.sleep(nanoseconds: 350_000_000)
            }
            guide.show(.gestures)
            for entry in (lite || id == "dark" ? [.corner] : Lesson.allCases) {
                guide.lesson.topic = entry
                guide.lesson.stop()
                try await picture(window, "lesson-\(entry.rawValue)")
            }
            startPractice()
            try await picture(window, "practice")
            if !lite {
                practice.apply(.dragStart)
                practice.apply(.move(dx: 262, dy: 0))
                practice.apply(.dragEnd)
                try await picture(window, "success")
                practice.close()
                guide.practiceMode(.reader)
                try await picture(window, "reading-practice")
                practice.close()
                guide.practiceMode(.voice)
                try await picture(window, "voice-practice")
            }
            guide.close()
            dock.show(.collapse)
            if !lite {
                let begin = dock.surface.launcherCenter
                dock.input(.began, points: [begin], location: begin, time: 1, direct: true)
                let inward = CGPoint(x: begin.x + dock.side.sign * 68, y: begin.y)
                dock.input(.changed, points: [inward], location: inward, time: 1.1, direct: true)
                try await picture(dock.popup, "fan")
                dock.cancel()
                try await picture(dock.panel, "handle")
                let mic = dock.surface.voiceHit.center
                dock.input(.began, points: [mic], location: mic, time: 2, direct: true)
                try await picture(dock.panel, "speaking")
                dock.cancel()
            }
            for mode in [Tool.pad, .reader, .more] {
                dock.show(mode)
                try await picture(dock.panel, mode == .more ? "tools" : mode == .pad ? "pad" : "reader")
                if mode == .reader {
                    dock.surface.offset = .init(x: 0, y: 46)
                    try await picture(dock.panel, "reading")
                    dock.surface.offset = .zero
                    let saved = dock.preferences
                    for scale in [DockLimits.layoutScale(0.75), DockLimits.layoutScale(1.5)] {
                        dock.preferences = { (scale, DockLimits.defaultAcceleration) }
                        dock.place()
                        try await picture(dock.panel, scale < 1 ? "compact-reader" : "large-reader")
                    }
                    dock.preferences = saved
                    dock.place()
                }
                if mode == .pad && !lite {
                    dock.surface.fullScroll = true
                    try await picture(dock.panel, "scroll")
                }
            }
            if !lite {
                let other = docks.first { $0 !== dock }!
                other.panel.appearance = NSApp.appearance
                for mode in [Tool.pad, .reader, .more] {
                    expand(other, mode)
                    try await picture(other.panel, "left-" + (mode == .pad ? "pad" : mode == .reader ? "reader" : "tools"))
                    if mode == .pad {
                        other.surface.fullScroll = true
                        try await picture(other.panel, "left-scroll")
                    }
                }
                other.hide()
                UIOptions.testingAccessibility = true
                dock.show(.pad)
                dock.surface.refreshAppearance()
                try await picture(dock.panel, "contrast")
                UIOptions.testingAccessibility = false
                dock.surface.refreshAppearance()
            }
            dock.hide()
        }
    }
}
#endif
