#if DEBUG
import AppKit
import ThumbCore

/// Only started explicitly, only with event access, only for our own foreground
/// receiver. A pipe carries observations back, never instructions or text.
@MainActor final class InputVerification {
    private let receiver = Process()
    private let reports = Pipe()
    private var bytes = Data()
    private var state = ProbeState()
    private var lastReport = Date.distantPast
    private var stopped = false
    private var failure = ""
    private var proof: [String] = []
    private(set) var driving = false
    var acceptsOutput: Bool {
        !stopped && receiver.isRunning && state.safe && Date().timeIntervalSince(lastReport) < 0.35 &&
        NSWorkspace.shared.frontmostApplication?.processIdentifier == receiver.processIdentifier
    }
    private struct Failure: Error { let reason: String }
    private func ingest(_ data: Data) {
        guard !stopped else { return }
        bytes.append(data)
        while let i = bytes.firstIndex(of: 10) {
            let line = Data(bytes[..<i])
            bytes.removeSubrange(...i)
            if let snapshot = try? JSONDecoder().decode(ProbeState.self, from: line) {
                state = snapshot
                lastReport = Date()
            }
        }
    }
    func stop() {
        stopped = true
        reports.fileHandleForReading.readabilityHandler = nil
        if receiver.isRunning { receiver.terminate() }
    }
    private func wait(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds*1e9))
        guard acceptsOutput, CGPreflightPostEventAccess() else {
            throw Failure(reason: "验证窗口已失去焦点、被遮挡或输入权限变化")
        }
    }
    private func expect(_ success: Bool, _ what: String) throws {
        guard success else { throw Failure(reason: what) }
    }
    private func safely(_ action: () -> Void) throws {
        guard acceptsOutput, CGPreflightPostEventAccess() else { throw Failure(reason: "焦点或权限变化") }
        driving = true
        defer { driving = false }
        action()
    }
    private func connect() async throws {
        let target = Bundle.main.bundleURL.appendingPathComponent(
            "Contents/Helpers/ThumbDockReceiver.app/Contents/MacOS/ThumbDockReceiver")
        receiver.executableURL = target
        receiver.standardOutput = reports
        reports.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            Task { @MainActor in self?.ingest(data) }
        }
        try receiver.run()
        for _ in 0..<70 where !acceptsOutput && !stopped && receiver.isRunning {
            try await Task.sleep(nanoseconds: 60_000_000)
        }
    }

    // Validate the packaged helper, its foreground guard and the report pipe
    // without asking for access or transmitting any keyboard / mouse events.
    func checkReceiverLink() async throws -> Bool {
        defer { stop() }
        try await connect()
        try await Task.sleep(nanoseconds: 180_000_000)
        return acceptsOutput && state.center != .zero && state.offset == 0 &&
            state.keyDown == 0 && state.presses == 0 && state.wheels == 0
    }

    func run(_ app: App) async -> String {
        do {
            guard CGPreflightPostEventAccess(), app.output.testTransport == nil else {
                throw Failure(reason: "当前进程未获输入许可")
            }
            try await connect()
            try await wait(0.18)
            let startPoint = CGEvent(source: nil)?.location
            let dock = app.preferred
            let output = app.output
            let oldPrecision = dock.surface.precision
            dock.surface.precision = false
            defer { dock.surface.precision = oldPrecision }
            let center = NSScreen.desktop.flip(state.center)
            func press(_ tool: Tool) throws {
                guard let button = dock.surface.button(for: tool) else { throw Failure(reason: "找不到\(tool.label.1)按钮") }
                try safely { button.performClick(nil) }
            }
            func touch(_ phase: NSGestureRecognizer.State, _ point: CGPoint) throws {
                try safely {
                    dock.input(phase, points: phase == .ended ? [] : [point], location: point,
                               time: ProcessInfo.processInfo.systemUptime, direct: true)
                }
            }
            // The original reported failure gets checked first. A key event alone
            // is insufficient: the other process must still be key and scroll.
            app.expand(dock, .reader)
            try await wait(0.12)
            try press(.pageDown)
            try await wait(0.52)
            try expect(state.pageDown == 1 && state.offset > 60, "下页未使测试文档滚动")
            let afterPage = state.offset
            try press(.pageUp)
            try await wait(0.52)
            try expect(state.pageUp == 1 && state.offset < afterPage && state.keyUp == state.keyDown, "上页或翻页释放未确认")
            proof.append("翻页 \(Int(afterPage)) pt")
            app.expand(dock, .pad)
            let mid = dock.surface.pad.center
            try await wait(0.12)
            try expect(!output.isCovered(state.center), "测试区域被面板遮挡")
            try safely { output.positionForCheck(center) }
            try await wait(0.18)
            let moves = state.moved
            try touch(.began, mid)
            try await wait(0.08)
            let end = CGPoint(x: mid.x+14, y: mid.y)
            try touch(.changed, end)
            try touch(.ended, end)
            try await wait(0.2)
            let actual = CGEvent(source: nil)?.location ?? .zero
            try expect(state.moved > moves && actual.x > center.x && actual.x < center.x+110 &&
                       abs(actual.y-center.y) < 20, "接收窗口未确认指针移动")
            proof.append("移动")
            try touch(.began, mid)
            try touch(.ended, mid)
            try await wait(0.18)
            try expect(state.presses == 1 && state.releases == 1, "点击未配对")
            proof.append("点击")
            try touch(.began, mid)
            try await wait(0.48)
            try expect(output.held, "长按没有抓住目标")
            for step in 1...6 {
                try await wait(0.032)
                try touch(.changed, .init(x: mid.x-CGFloat(step*4), y: mid.y))
            }
            try touch(.ended, .init(x: mid.x-24, y: mid.y))
            try await wait(0.22)
            try expect(!output.held && state.dragDistance > 2 && state.presses == 2 && state.releases == 2,
                       "拖移距离或抬起未确认")
            proof.append("拖移 \(Int(state.dragDistance)) pt")
            try touch(.began, mid)
            try touch(.ended, mid)
            try await wait(0.08)
            try touch(.began, mid)
            try await wait(0.22)
            let drag = CGPoint(x: mid.x+21, y: mid.y)
            try touch(.changed, drag)
            try await wait(0.12)
            try expect(output.held && state.presses == 4 && state.releases == 3, "第二次按住未抓住目标")
            try touch(.ended, drag)
            try await wait(0.15)
            try expect(!output.held && state.dragDistance > 2 && state.releases == 4, "双击拖移未确认放下")
            proof.append("双击按住拖移")
            let beforeWheel = state.offset
            let rail = dock.surface.rail.center
            try touch(.began, rail)
            try await wait(0.07)
            let high = CGPoint(x: rail.x, y: rail.y+45)
            try touch(.changed, high)
            try await wait(0.13)
            try touch(.ended, high)
            try await wait(0.22)
            try expect(state.wheels > 0 && state.offset > beforeWheel, "滚动条没有移动测试文档")
            proof.append("滚动")
            app.expand(dock, .reader)
            try await wait(0.12)
            let beforeRead = state.offset
            let scrollCenter = dock.surface.pad.center
            try touch(.began, scrollCenter)
            let up = CGPoint(x: scrollCenter.x, y: scrollCenter.y+34)
            try touch(.changed, up)
            try await wait(0.27)
            try touch(.ended, up)
            try await wait(0.25)
            let afterRead = state.offset
            try await wait(0.16)
            try expect(afterRead > beforeRead && state.offset == afterRead, "连续阅读未滚动或未停止")
            proof.append("连续阅读")
            app.expand(dock, .pad)
            try press(.zoomIn)
            try await wait(0.23)
            try expect(state.zoom == 1, "放大快捷键没有到达接收窗口")
            // Substitute the receiver's harmless zoom shortcut for the user's
            // voice key. Never press Fn, launch a recorder or change a profile.
            for mode in VoiceTrigger.allCases {
                let count = state.zoom
                let profile = VoiceProfile(name: "验证", chord: VoiceChord([.command], key: 24), trigger: mode)
                try safely { app.voiceOutput.begin(profile) }
                try await wait(0.10)
                try safely { app.voiceOutput.finish(profile) }
                try await wait(0.30)
                try expect(state.zoom == count + (mode == .twice ? 2 : 1) &&
                           app.voiceOutput.held == nil && state.modifierDown == state.modifierUp,
                           "未确认\(mode.description)快捷键及释放")
            }
            try expect(state.keyDown == state.keyUp && state.modifierDown == 4 && state.modifierUp == 4,
                       "按下与松开数量不一致")
            proof.append("快捷键及释放")
            if let startPoint { try safely { output.positionForCheck(startPoint) } }
            return "接收窗口已确认：" + proof.joined(separator: "、") + "。未测试录音。"
        } catch {
            failure = (error as? Failure)?.reason ?? error.localizedDescription
            let partial = proof.isEmpty ? "" : "。已确认 " + proof.joined(separator: "、")
            return "验证中止 · " + failure + partial
        }
    }
}
#endif
