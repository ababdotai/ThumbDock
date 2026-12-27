import AppKit
import ThumbCore
import SwiftUI

enum Lesson: Int, CaseIterable, Identifiable {
    case corner, pointer, drag, scroll, reader, zoom, voice
    var id: Int { rawValue }
    var title: String {
        [uiText("Corners", "角落按钮"), uiText("Move & Click", "移动与点按"), uiText("Drag", "拖移"), uiText("Scroll", "滚动"), uiText("Pages", "翻页"), uiText("Two Fingers", "双指手势"), uiText("Voice Input", "语音输入")][rawValue]
    }
    var symbol: String {
        ["hand.tap", "cursorarrow", "hand.draw", "arrow.up.and.down", "book", "hand.pinch", "mic"][rawValue]
    }
    var heading: String {
        [uiText("Start in a bottom corner", "从屏幕下角开始"), uiText("Move and click", "控制指针快慢"), uiText("Tap, hold, then drag", "轻点，再按住拖动"), uiText("Scroll with one finger", "用一根手指滚动"), uiText("Turn pages or keep scrolling", "点按翻页，滑动滚动"), uiText("Scroll, zoom and right-click", "滚动、缩放与右键"), uiText("Use your voice shortcut", "用麦克风触发输入法")][rawValue]
    }
    var tip: String {
        switch self {
        case .corner: return uiText("Tap to open the trackpad. Swipe inward for Pages or up to switch apps. Slide back to cancel.", "轻点打开触控板。按住向屏幕中央横滑打开翻页，上滑切换应用。滑回原位可取消。")
        case .pointer: return uiText("Slide to move the pointer. Tap once to click or twice to double-click. Return sends a keystroke to the active app.", "滑动移动指针，轻点一次或两次即可单击或双击。底栏的“回车”会向当前应用发送回车键。")
        case .drag: return uiText("Tap once. Pause on the second tap, then drag. Or hold for 0.4 seconds and drag. You can turn off double-tap dragging in General.", "轻点一次，第二次按稳片刻后再拖动。也可长按约 0.4 秒再拖。可在通用中关闭双击按住拖移。")
        case .scroll: return uiText("Slide along the outer strip to scroll. Tap the strip to scroll with the entire pad. Tap it again to move the pointer.", "在外侧竖条上滑动以滚动。轻点竖条后，整块触控板都能滚动。再点一次恢复指针。")
        case .reader: return uiText("Tap a page button. In Auto Scroll, slide up to read on or down to go back. Lift to stop. Swipe sideways to navigate.", "靠手边的两个大按钮用于翻页。连续滚动区上滑看下文，下滑回看，松手即停。横滑可返回或前进。")
        case .zoom: return uiText("Tap or double-tap with two fingers to right-click. Slide two fingers to scroll or pinch to zoom.", "双指轻点或双指双击可打开右键菜单。双指滑动滚动，张开或捏合手指缩放。")
        case .voice: return uiText("Focus a text field, hold the mic and speak. Lift to finish. Change the default Fn shortcut under Voice.", "先点进输入框，再按住角落的麦克风说话，松手结束。默认映射到 Fn。其他输入法可在“语音”中设置。")
        }
    }
}

@MainActor final class LessonSelection: ObservableObject {
    @Published var topic: Lesson = .corner { didSet { if oldValue != topic { replay() } } }
    private(set) var progress = 1.0 { didSet { onFrame?(progress) } }
    var onFrame: ((Double) -> Void)?
    private var timer: Timer?
    func replay() {
        stop()
        guard !UIOptions.reducedMotion else { return }
        let start = ProcessInfo.processInfo.systemUptime
        progress = 0
        let timer = Timer(timeInterval: 1.0/45, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let t = (ProcessInfo.processInfo.systemUptime - start) / 1.45
                if t >= 1 || UIOptions.reducedMotion { self.stop() }
                else { self.progress = t }
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    func stop() {
        timer?.invalidate()
        timer = nil
        progress = 1
    }
}

struct GesturePane: View {
    @ObservedObject var model: LessonSelection
    @ObservedObject var voices: VoiceProfiles
    @AppStorage("sides") private var sides = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let tryIt: (Lesson) -> Void
    private var detail: String {
        guard model.topic == .voice else { return model.topic.tip }
        if !voices.visible { return uiText("The mic is hidden. Turn it on in Voice to use your input method from the corner.", "麦克风目前已隐藏。在“语音”里打开后，就能从屏幕下角触发输入法。") }
        return uiText("Focus a text field. ", "先点进输入框。") + voices.current.hint + uiText(" Set a shortcut for each input method in Voice.", "可在“语音”中为不同输入法设置快捷键。")
    }
    var body: some View {
        HStack(spacing: 0) {
            List(Lesson.allCases, selection: Binding<Lesson.ID?>(
                get: { model.topic.id }, set: { if let id = $0, let lesson = Lesson(rawValue: id) { model.topic = lesson } }
            )) { entry in
                Label(entry.title, systemImage: entry.symbol)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                    .contentShape(Rectangle())
                    .tag(entry.id)
            }
            .listStyle(.inset)
            .frame(width: 158)
            .scrollContentBackground(.hidden)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                LessonDiagram(model: model, topic: model.topic, left: sides == 1)
                    .frame(maxWidth: .infinity).frame(height: 204)
                    .accessibilityHidden(true)
                Text(model.topic.heading).font(.title3).fontWeight(.semibold).padding(.top, 14)
                Text(detail).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                Spacer(minLength: 6)
                HStack {
                    if !reduceMotion && !UIOptions.testingAccessibility {
                        Button { model.replay() } label: { Label(uiText("Replay", "重播"), systemImage: "arrow.counterclockwise") }
                    }
                    Spacer()
                    Button(model.topic == .voice && !voices.visible ? uiText("Voice Settings…", "语音设置…") : uiText("Try It", "试一试")) { tryIt(model.topic) }
                        .buttonStyle(.borderedProminent)
                }.controlSize(.large)
            }
            .padding(20)
        }.frame(width: Guide.size.width, height: Guide.size.height)
    }
}

private struct LessonDiagram: NSViewRepresentable {
    let model: LessonSelection
    let topic: Lesson
    let left: Bool
    func makeNSView(context: Context) -> Illustration {
        let view = Illustration()
        // Only the demonstration canvas needs a new frame, never the list or toolbar.
        model.onFrame = { [weak view] t in view?.progress = t; view?.needsDisplay = true }
        return view
    }
    func updateNSView(_ view: Illustration, context: Context) {
        view.topic = topic
        view.progress = model.progress
        view.left = left
        view.needsDisplay = true
    }
}

final class Illustration: NSView {
    var topic: Lesson = .corner
    var progress = 1.0
    var left = false
    var voiceLabel = ""
    var held = false
    override func draw(_ dirtyRect: NSRect) {
        let frame = bounds.insetBy(dx: 0.5, dy: 0.5)
        let blue = NSColor.controlAccentColor
        let surface = NSColor.controlBackgroundColor
        Ink.box(frame, 15, surface, UIOptions.border, width: 0.6)
        let c = bounds.center
        let sign: CGFloat = left ? 1 : -1
        let pad = CGRect(x: c.x-119, y: c.y-72, width: 238, height: 144)
        let delay: Double = topic == .drag ? 0.29 : 0.05
        let phase = min(1, max(0, (progress-delay)/(0.88-delay)))
        let t = phase*phase*(3-2*phase)
        func finger(_ p: CGPoint) {
            Ink.circle(p, 15, blue.withAlphaComponent(0.15), blue)
            Ink.circle(p, 6, blue, .white)
        }
        func line(_ a: CGPoint, _ b: CGPoint, _ color: NSColor) {
            let path = NSBezierPath()
            path.move(to: a)
            path.line(to: b)
            path.lineWidth = 2
            path.lineCapStyle = .round
            path.setLineDash([2,5], count: 2, phase: 0)
            color.setStroke()
            path.stroke()
        }
        func trail(_ a: CGPoint, _ b: CGPoint) {
            line(a,b,blue.withAlphaComponent(0.72))
            Ink.circle(a, 4, surface, blue)
            let pos = CGPoint(x: a.x+(b.x-a.x)*t, y: a.y+(b.y-a.y)*t)
            finger(pos)
        }
        if topic == .voice {
            let center = CGPoint(x: c.x, y: c.y + 14)
            let pressed = held || (voiceLabel.isEmpty && t > 0.17 && t < 0.89)
            let iconColor: NSColor = pressed ? .alternateSelectedControlTextColor : .labelColor
            Ink.shadowed {
                Ink.circle(center, 33, pressed ? .selectedContentBackgroundColor : .windowBackgroundColor, UIOptions.border)
            }
            Ink.symbol(pressed ? "mic.fill" : "mic", at: center, size: 28, color: iconColor)
            Ink.text(voiceLabel.isEmpty ? uiText("Voice Input", "语音输入") : voiceLabel,
                     at: CGPoint(x: c.x, y: c.y - 44), size: 13, weight: .medium)
            return
        }
        if topic == .corner {
            let start = CGPoint(x: c.x-sign*66, y: c.y-59)
            Ink.shadowed { Ink.circle(start, 22, .windowBackgroundColor, .separatorColor) }
            Ink.symbol("hand.tap", at: start, size: 17)
            let labels = [uiText("Pages", "翻页"),uiText("Trackpad", "触控板"),uiText("Switch Apps", "切换应用")]
            let symbols = ["book","cursorarrow","rectangle.on.rectangle"]
            for i in 0..<3 {
                let angle = CGFloat(i)*CGFloat.pi/4
                let end = CGPoint(x: start.x+cos(angle)*124*sign, y: start.y+sin(angle)*124)
                let from = CGPoint(x: start.x+cos(angle)*28*sign, y: start.y+sin(angle)*28)
                let to = CGPoint(x: end.x-cos(angle)*32*sign, y: end.y-sin(angle)*32)
                line(from, to, .tertiaryLabelColor)
                Ink.symbol(symbols[i], at: .init(x: end.x,y:end.y+8), size: 18, color: .labelColor)
                Ink.text(labels[i], at: .init(x: end.x,y:end.y-13), size: 12)
                if i == 0 { trail(from,to) }
            }
            return
        }
        Ink.box(pad, 15, NSColor.windowBackgroundColor, UIOptions.border)
        switch topic {
        case .pointer, .drag:
            let a = CGPoint(x: c.x-61, y: c.y-20)
            let b = CGPoint(x: c.x+42, y: c.y+20)
            let motion = CGPoint(x: a.x+(b.x-a.x)*t+24, y: a.y+(b.y-a.y)*t+18)
            if topic == .drag {
                Ink.symbol("doc.fill", at: motion, size: 24, color: blue)
                Ink.symbol("hand.draw.fill", at: .init(x: motion.x+12, y:motion.y-9), size: 17)
            } else { Ink.symbol("cursorarrow", at: motion, size: 21) }
            trail(a,b)
        case .scroll:
            let x = c.x - sign * 96
            Ink.box(.init(x: x-17, y: c.y-65, width: 34, height: 130), 10, blue.withAlphaComponent(0.1))
            for row in 0..<5 {
                let y = c.y-53 + CGFloat(row)*22 + 21*t
                let width: CGFloat = (row == 3 ? 90 : 124)
                Ink.box(.init(x: c.x+18*sign-62, y: y, width: width, height: 5), 2.5, NSColor.labelColor.withAlphaComponent(0.14))
            }
            trail(.init(x: x,y:c.y-42), .init(x:x,y:c.y+41))
        case .reader:
            let buttons = c.x - sign*66, scroll = c.x + sign*47
            for (i, label) in [uiText("Previous", "上一页"), uiText("Next", "下一页")].enumerated() {
                let y = c.y + (i == 0 ? 27 : -27)
                Ink.box(CGRect(x:buttons-42,y:y-23,width:84,height:46),11,
                        i == 0 ? surface : .selectedContentBackgroundColor, UIOptions.border)
                Ink.text(label, at: .init(x:buttons, y:y), size: 13,
                         color: i == 0 ? .labelColor : .alternateSelectedControlTextColor, weight: .medium)
            }
            Ink.text(uiText("Auto Scroll", "连续滚动"), at: .init(x:scroll, y:c.y-40), size: 12)
            trail(.init(x:scroll,y:c.y-10), .init(x:scroll,y:c.y+34))
        case .zoom:
            for d in [-1.0,1.0] {
                trail(.init(x:c.x+d*20,y:c.y+d*6),.init(x:c.x+d*77,y:c.y+d*28))
            }
        case .corner, .voice: break
        }
    }
}
