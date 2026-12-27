import AppKit
import ThumbCore
import SwiftUI
import ApplicationServices

/// Offer the exact running .app as a file URL. Do not search by bundle ID:
/// multiple releases may have the same identifier and different signatures.
@MainActor final class AppDragSource: NSView, NSDraggingSource {
    let appURL: URL
    let icon: NSImage
    var finished: (Bool) -> Void = { _ in }
    var began: () -> Void = {}

    init(url: URL, icon: NSImage) {
        appURL = url
        self.icon = icon
        super.init(frame: .zero)
        allowedTouchTypes = .direct
        let pan = NSPanGestureRecognizer(target: self, action: #selector(startDrag(_:)))
        pan.allowedTouchTypes = .direct
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(uiText("ThumbDock. Drag to the list in System Settings.", "ThumbDock，拖到系统设置的允许列表"))
        setAccessibilityHelp(uiText("You can also use Copy Path below.", "也可使用下方的复制路径按钮。"))
    }

    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    func fileItem(at point: NSPoint) -> NSDraggingItem {
        let item = NSDraggingItem(pasteboardWriter: appURL as NSURL)
        item.setDraggingFrame(NSRect(x: point.x-28, y: point.y-28, width: 56, height: 56), contents: icon)
        return item
    }

    @objc private func startDrag(_ pan: NSPanGestureRecognizer) {
        guard pan.state == .began else { return }
        began()
        let data = [fileItem(at: pan.location(in: self))]
        if beginDraggingSession(items: data, gesture: pan, source: self) == nil {
            finished(false)
        }
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic] : []
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        finished(!operation.isEmpty)
    }
}

private struct DragArea: NSViewRepresentable {
    let guide: PermissionGuide
    let url: URL
    func makeNSView(context: Context) -> AppDragSource {
        let view = AppDragSource(url: url, icon: guide.icon)
        view.began = { [weak guide] in guide?.beganDrag() }
        view.finished = { [weak guide] accepted in guide?.didDrop(accepted) }
        return view
    }
    func updateNSView(_ nsView: AppDragSource, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AppDragSource, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

private struct AccessCard: View {
    @ObservedObject var guide: PermissionGuide
    var body: some View {
        VStack(spacing: 14) {
            if guide.message == .ready {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 38)).foregroundStyle(.green)
                Text(uiText("Access granted", "已允许控制其他应用")).font(.headline)
            } else if let seconds = guide.remaining {
                Image(systemName: "arrow.clockwise.circle").font(.system(size: 37)).foregroundStyle(.tint)
                Text(uiText("Restarting ThumbDock in \(seconds)s", "\(seconds) 秒后重启 ThumbDock")).font(.headline).monospacedDigit()
                Text(uiText("Access changed. Restart to apply it.\nThumbDock will check again.", "检测到权限变化，输入尚未生效。\n重启后会再次检查。"))
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                HStack(spacing: 14) {
                    Button(uiText("Cancel", "取消")) { guide.cancelRestart() }.keyboardShortcut(.cancelAction)
                    Button(uiText("Restart Now", "立即重启")) { guide.restart() }.buttonStyle(.borderedProminent)
                }.controlSize(.large)
            } else if guide.message == .restarting {
                ProgressView().controlSize(.small)
                Text(uiText("Restarting ThumbDock…", "正在重启 ThumbDock…"))
            } else {
                Text(guide.message.text)
                    .font(.system(size: 14))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, minHeight: 44)
                if let url = guide.appURL {
                    HStack(spacing: 10) {
                        Image(nsImage: guide.icon).resizable().frame(width: 58, height: 58)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("ThumbDock").font(.system(size: 16, weight: .semibold))
                            Text(uiText("Drag from here", "按住这里拖动")).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "hand.draw").font(.title2).foregroundStyle(.tint)
                    }
                    .padding(.horizontal, 15)
                    .frame(height: 84)
                    .background(.tint.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.tint.opacity(0.65),
                                style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
                    .overlay(DragArea(guide: guide, url: url))
                }
                HStack {
                    if guide.appURL != nil {
                        Button(guide.message == .copied ? uiText("Path Copied", "已复制路径") : uiText("Copy Path", "复制路径")) { guide.copyPath() }
                            .help(uiText("Use the plus button in the list to add this app manually.", "用允许列表的加号手动添加当前应用"))
                    }
                    Spacer()
                    Button(uiText("System Settings", "打开系统设置")) { guide.present() }
                        .buttonStyle(.borderedProminent)
                }.controlSize(.large)
                if guide.appURL != nil && guide.message != .stillDenied {
                    Button(action: guide.restart) {
                        Text(uiText("Already enabled? Restart ThumbDock", "开关已打开？重启 ThumbDock"))
                            .padding(.horizontal, 6).frame(minHeight: 40).contentShape(Rectangle())
                    }.buttonStyle(.link)
                        .help(uiText("Quit and reopen this copy. Your settings are saved.", "退出并重新打开当前版本，保留已保存的设置。"))
                }
            }
        }
        .padding(.horizontal, 20)
        .frame(width: 332, height: 276)
    }
}

@MainActor final class PermissionGuide: NSObject, ObservableObject, NSWindowDelegate {
    enum Message {
        case drag, dropped, copied, manual, unavailable, ready
        case restarting, restartFailed, busy, stillDenied
        var text: String {
            switch self {
            case .drag: return uiText("Drag the app into the list in System Settings,\nthen turn on ThumbDock.", "将下方应用拖到系统设置的允许列表，\n然后打开 ThumbDock 的开关。")
            case .dropped: return uiText("Turn on ThumbDock in the list.\nThis window closes when access is active.", "请打开 ThumbDock 的开关。\n输入生效后，此窗口会自动关闭。")
            case .busy: return uiText("Finish practice, save your voice profile or clear the test field before restarting.", "请先结束练习、保存语音方案或清空试用内容，再重启。")
            case .restarting: return uiText("Restarting ThumbDock…", "正在重启 ThumbDock…")
            case .restartFailed: return uiText("Restart failed. ThumbDock is still running.\nQuit from the menu bar and reopen it.", "未能重启，当前应用仍在运行。\n请从菜单栏退出后重新打开。")
            case .stillDenied: return uiText("Access is still inactive after restart.\nCheck that this copy is enabled.", "已重启，输入权限仍未生效。\n请确认已为下方这份应用打开开关。")
            case .copied: return uiText("Click + below the list. Press ⇧⌘G,\npaste the path and press Return.", "点列表下方的「＋」，按 ⇧⌘G，\n粘贴路径后按回车。")
            case .manual: return uiText("In Privacy & Security, open Device Control\nand Data Access or Accessibility.", "在「隐私与安全性」中打开\n「设备控制和数据访问」或「辅助功能」。")
            case .unavailable: return uiText("Open ThumbDock.app before\nsetting up Accessibility access.", "请先从 ThumbDock.app 启动应用，\n再设置辅助功能权限。")
            case .ready: return uiText("Access granted", "已允许控制其他应用")
            }
        }
    }
    static let settingsURL = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    let access: AccessModel
    let appURL: URL?
    lazy var icon: NSImage = {
        if let appURL,
           let image = NSImage(contentsOf: appURL.appendingPathComponent("Contents/Resources/ThumbDock.icns")) {
            return image
        }
        return NSApp.applicationIconImage ?? NSImage(size: CGSize(width: 56, height: 56))
    }()
    @Published private(set) var message: Message = .drag
    @Published private(set) var remaining: Int?
    var trusted: () -> Bool = { AXIsProcessTrusted() }
    var safeToRestart: () -> Bool = { true }
    var onRestart: (() -> Void)?
    private var previousTrust: Bool?
    private var launching = false
    private var dragging = false
    private(set) var window: NSPanel?
    private let open: (URL) -> Bool
    private var placement: Task<Void, Never>?
    private var dismiss: Task<Void, Never>?
    private let testing: Bool

    init(access: AccessModel, url: URL = Bundle.main.bundleURL, testOpen: ((URL) -> Bool)? = nil) {
        self.access = access
        let resolved = url.resolvingSymlinksInPath()
        appURL = resolved.isFileURL && resolved.pathExtension == "app" ? resolved : nil
        testing = testOpen != nil
        open = testOpen ?? { NSWorkspace.shared.open($0) }
        super.init()
    }

    func present() {
        guard !launching, !access.refresh() else { return }
        if remaining != nil {
            window?.orderFrontRegardless()
            return
        }
        message = appURL == nil ? .unavailable : .drag
        showWindow()
        guard appURL != nil else { return }
        let wasTrusted = trusted()
        guard open(Self.settingsURL) else { previousTrust = nil; message = .manual; return }
        previousTrust = wasTrusted
        if !testing { positionBesideSettings() }
    }

    func reloadLanguage() {
        guard let window else { return }
        window.title = uiText("Accessibility Access", "辅助功能权限")
        window.contentView = NSHostingView(rootView: AccessCard(guide: self))
    }

    private func showWindow() {
        dismiss?.cancel()
        stopPositioning()
        let panel: NSPanel
        if let window { panel = window }
        else {
            let content = NSHostingView(rootView: AccessCard(guide: self))
            panel = NSPanel(contentRect: NSRect(origin: .zero, size: content.fittingSize),
                            styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.title = uiText("Accessibility Access", "辅助功能权限")
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            panel.contentView = content
            panel.delegate = self
            window = panel
        }
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            panel.setFrameOrigin(Self.origin(size: panel.frame.size, visible: screen.visibleFrame, settings: nil))
        }
        panel.orderFrontRegardless()
    }

    // Only a new AX signal in an explicitly opened guide arms the timer.
    // PostEvent still decides whether any restart is needed.
    func poll() {
        guard let before = previousTrust, !access.state.post, !launching, !dragging,
              let window, window.isVisible else { return }
        let now = trusted()
        previousTrust = now
        guard now else { remaining = nil; return }
        guard window.occlusionState.contains(.visible), safeToRestart() else {
            if remaining != nil { cancelRestart() }
            return
        }
        if let seconds = remaining {
            if seconds <= 1 { restart() } else { remaining = seconds-1 }
        } else if !before {
            remaining = 5
        }
    }

    func cancelRestart() {
        previousTrust = nil
        remaining = nil
    }

    func restart() {
        guard !launching, window?.isVisible == true, appURL != nil,
              !access.refresh(), let onRestart else { return }
        if remaining != nil && !trusted() { cancelRestart(); return }
        cancelRestart()
        guard safeToRestart() else { message = .busy; return }
        launching = true
        message = .restarting
        stopPositioning()
        onRestart()
    }

    func restartFailed() {
        launching = false
        if access.refresh() { permissionChanged() }
        else { message = .restartFailed }
    }

    func showRestartResult() {
        cancelRestart()
        message = .stillDenied
        showWindow()
        if access.refresh() { permissionChanged() }
    }

    func beganDrag() {
        dragging = true
        stopPositioning()
    }

    func copyPath(to board: NSPasteboard = .general) {
        guard let appURL else { return }
        board.clearContents()
        if board.setString(appURL.path, forType: .string) { message = .copied }
    }

    func didDrop(_ accepted: Bool) {
        dragging = false
        // A successful drop only proves that a destination accepted a file.
        guard !access.refresh() else { return }
        message = accepted ? .dropped : .drag
    }
    func permissionChanged() {
        cancelRestart()
        dismiss?.cancel()
        guard !launching, window?.isVisible == true else { return }
        guard access.state.post else { message = .drag; return }
        stopPositioning()
        message = .ready
        dismiss = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled, self?.access.state.post == true else { return }
            self?.window?.close()
        }
    }
    func windowWillClose(_ notification: Notification) {
        cancelRestart()
        dragging = false
        stopPositioning()
        dismiss?.cancel()
        window?.contentView = nil
        window = nil
    }
    func windowWillMove(_ notification: Notification) { stopPositioning() }
    func stopPositioning() { placement?.cancel(); placement = nil }

    /// Prefer free space beside Settings. On a narrow screen cover the sidebar,
    /// keeping the app list and switches on the right reachable.
    static func origin(size: CGSize, visible: CGRect, settings: CGRect?) -> CGPoint {
        let margin: CGFloat = 12
        let left = visible.minX + margin
        let right = max(left, visible.maxX - margin - size.width)
        var x = left
        if let settings {
            let before = settings.minX - margin - size.width
            let after = settings.maxX + margin
            if before >= left { x = min(right, before) }
            else if after <= right { x = max(left, after) }
        }
        let y = (settings?.midY ?? visible.midY) - size.height/2
        return CGPoint(x: x.rounded(), y: max(visible.minY+margin, min(visible.maxY-size.height-margin, y)).rounded())
    }

    private func positionBesideSettings() {
        placement = Task { @MainActor [weak self] in
            for delay in [160, 350, 700, 1100] {
                try? await Task.sleep(nanoseconds: UInt64(delay)*1_000_000)
                guard !Task.isCancelled, let panel = self?.window, panel.isVisible else { return }
                guard let rect = Self.settingsFrame(),
                      let screen = NSScreen.screens.first(where: { $0.frame.contains(rect.center) }) else { continue }
                panel.setFrameOrigin(Self.origin(size: panel.frame.size, visible: screen.visibleFrame, settings: rect))
                panel.orderFrontRegardless()
                return
            }
        }
    }

    private static func settingsFrame() -> CGRect? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String:Any]] else { return nil }
        for w in list where w[kCGWindowOwnerPID as String] as? Int32 == app.processIdentifier {
            guard w[kCGWindowLayer as String] as? Int == NSWindow.Level.normal.rawValue,
                  let bounds = w[kCGWindowBounds as String] as? [String:Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width > 400, frame.height > 300 else { continue }
            return CGRect(x: frame.minX, y: (NSScreen.screens.first?.frame.height ?? 0) - frame.maxY,
                          width: frame.width, height: frame.height)
        }
        return nil
    }
}
