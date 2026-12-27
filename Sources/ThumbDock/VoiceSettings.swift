import AppKit
import SwiftUI
import ThumbCore

@MainActor final class VoiceProfiles: ObservableObject {
    private struct Settings: Codable {
        var visible = true
        var profiles: [VoiceProfile] = [
            VoiceProfile(name: "微信输入法", chord: .fn, trigger: .hold),
            VoiceProfile(name: "macOS 听写", chord: .fn, trigger: .twice)
        ]
        var current = 0
        var valid: Bool {
            profiles.indices.contains(current) && profiles.allSatisfy { $0.chord.valid }
                && Set(profiles.map(\.id)).count == profiles.count
        }
    }
    @Published var edit: VoiceDraft?
    @Published var confirmDelete = false
    let trial = TrialInput()
    private static let key = "voiceProfiles.v1"
    private let defaults: UserDefaults?
    @Published private var state: Settings
    var onChange: () -> Void = {}
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(Settings.self, from: data), saved.valid { state = saved }
        else { state = Settings() }
    }
    var visible: Bool {
        get { state.visible }
        set { state.visible = newValue; persist() }
    }
    var profiles: [VoiceProfile] { state.profiles }
    var current: VoiceProfile { profiles[state.current] }
    func select(_ id: UUID) {
        guard let slot = profiles.firstIndex(where: { $0.id == id }), slot != state.current else { return }
        state.current = slot
        trial.clear()
        persist()
    }
    func save(_ profile: VoiceProfile) {
        guard profile.chord.valid else { return }
        var updated = state
        if let slot = profiles.firstIndex(where: { $0.id == profile.id }) {
            updated.profiles[slot] = profile
            updated.current = slot
        } else {
            updated.profiles.append(profile)
            updated.current = updated.profiles.count - 1
        }
        state = updated
        persist()
    }
    func removeCurrent() {
        guard profiles.count > 1 else { return }
        var next = state
        next.profiles.remove(at: next.current)
        next.current = max(0, next.current - 1)
        state = next
        persist()
    }
    private func persist() {
        if let data = try? JSONEncoder().encode(state) { defaults?.set(data, forKey: Self.key) }
        onChange()
    }
}

/// The native field owns its text for the lifetime of a single test. End
/// editing and clear the field itself, even while its SwiftUI tab is detached.
@MainActor final class TrialInput: NSObject, ObservableObject, NSTextFieldDelegate {
    let field = NSTextField()
    @Published private(set) var empty = true
    override init() {
        super.init()
        field.delegate = self
        field.isBordered = false
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.isAutomaticTextCompletionEnabled = false
        field.font = .systemFont(ofSize: 13)
        reloadLanguage()
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    func reloadLanguage() {
        field.setAccessibilityLabel(uiText("Voice test field", "语音试用输入框"))
    }
    func controlTextDidChange(_ obj: Notification) {
        let now = (field.currentEditor()?.string ?? field.stringValue).isEmpty
        if now != empty { empty = now }
    }
    func clear() {
        if let editor = field.currentEditor() {
            editor.string = ""
            editor.undoManager?.removeAllActions(withTarget: editor)
            field.abortEditing()
        }
        field.stringValue = ""
        if !empty { empty = true }
    }
}
private struct TrialField: NSViewRepresentable {
    let trial: TrialInput
    let hold: Bool
    func makeNSView(context: Context) -> NSTextField { trial.field }
    func updateNSView(_ view: NSTextField, context: Context) {
        view.placeholderString = hold ? uiText("Click here, then hold the corner mic to speak", "点这里，再按住下角的麦克风试说") : uiText("Click here, then tap the corner mic to speak", "点这里，再轻点下角的麦克风试说")
    }
}
private struct TrialRow: View {
    @ObservedObject var trial: TrialInput
    let hold: Bool
    var body: some View {
        HStack(spacing: 10) {
            TrialField(trial: trial, hold: hold).frame(maxWidth: .infinity, minHeight: 23)
            Button(uiText("Clear", "清空")) { trial.clear() }.disabled(trial.empty)
        }.padding(.vertical, 2)
    }
}

struct VoicePane: View {
    @ObservedObject var voices: VoiceProfiles
    let tryIt: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Toggle(uiText("Show the corner mic", "在屏幕下角显示麦克风"),
                           isOn: Binding(get: { voices.visible }, set: { voices.visible = $0 }))
                        .toggleStyle(.switch)
                } footer: {
                    Text(uiText("Focus a text field first. Your input method handles recording and transcription.", "先点进输入框，再操作麦克风。录音和转写由输入法处理。"))
                }
                Section {
                    HStack {
                        Picker(uiText("Shortcut profile", "快捷键方案"), selection: Binding(get: { voices.current.id }, set: { voices.select($0) })) {
                            ForEach(voices.profiles) { p in Text(p.label).tag(p.id) }
                        }
                        Button {
                            voices.edit = VoiceDraft(VoiceProfile(name: "", chord: .fn, trigger: .hold))
                        } label: { Image(systemName: "plus").frame(width: 18, height: 17) }
                        .accessibilityLabel(uiText("Add Profile", "添加方案")).help(uiText("Add Profile", "添加方案"))
                        Button { voices.confirmDelete = true } label: { Image(systemName: "minus").frame(width: 18, height: 17) }
                            .disabled(voices.profiles.count < 2)
                            .accessibilityLabel(uiText("Remove Current Profile", "移除当前方案")).help(uiText("Remove Current Profile", "移除当前方案"))
                    }
                    LabeledContent(uiText("Shortcut", "快捷键")) {
                        Text(voices.current.chord.label).fontWeight(.medium)
                        Button(uiText("Edit…", "编辑…")) { voices.edit = VoiceDraft(voices.current) }
                    }
                    Picker(uiText("Trigger", "发送方式"), selection: Binding(get: { voices.current.trigger }, set: { trigger in
                        var current = voices.current
                        current.trigger = trigger
                        voices.save(current)
                    })) {
                        ForEach(VoiceTrigger.allCases, id: \.rawValue) { action in Text(action.description).tag(action) }
                    }.pickerStyle(.segmented)
                } footer: {
                    Text(voices.current.hint + uiText(" Match your input method’s settings.", "请确保与输入法的设置一致。"))
                }
                Section {
                    TrialRow(trial: voices.trial, hold: voices.current.trigger == .hold)
                } header: {
                    Text(uiText("Test Voice Input", "试用输入法"))
                } footer: {
                    Text(uiText("Leaving this tab clears the field. If Fn fails, try the same key combination in both apps.", "离开本页会清空文字。若 Fn 无效，可在两边改用同一组组合键。"))
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            HStack {
                Text(uiText("Practice shows keystrokes without recording.", "模拟时只显示按键状态，不会录音。")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(uiText("Simulate Keys", "模拟按键"), action: tryIt).controlSize(.large).disabled(!voices.visible)
            }
            .padding(.horizontal, 19)
            .padding(.bottom, 16)
        }
        .frame(width: Guide.size.width, height: Guide.size.height)
        .sheet(item: $voices.edit) { draft in
            VoiceEditor(draft: draft) { updated in
                if let updated { voices.save(updated) }
                voices.edit = nil
            }
        }
        .alert(uiText("Remove “\(voices.current.label)”?", "移除“\(voices.current.label)”？"), isPresented: $voices.confirmDelete) {
            Button(uiText("Cancel", "取消"), role: .cancel) {}
            Button(uiText("Remove", "移除"), role: .destructive) { voices.removeCurrent() }
        } message: { Text(uiText("This only removes the ThumbDock shortcut profile.", "仅移除 ThumbDock 中的快捷键方案。")) }
    }
}

/// A touch-only shortcut editor. No global keyboard listener and no need to
/// trigger dictation while choosing a key.
final class VoiceDraft: ObservableObject, Identifiable {
    @Published var profile: VoiceProfile
    private let original: VoiceProfile
    init(_ profile: VoiceProfile) {
        original = profile
        self.profile = profile
        if !profile.name.isEmpty { self.profile.name = profile.label }
    }

    var result: VoiceProfile {
        var value = profile
        let name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
        value.name = name == original.label ? original.name : String(name.prefix(28))
        return value
    }
}

struct VoiceEditor: View {
    @ObservedObject var draft: VoiceDraft
    private var profile: VoiceProfile {
        get { draft.profile }
        nonmutating set { draft.profile = newValue }
    }
    let finish: (VoiceProfile?) -> Void
    private func modifier(_ mod: VoiceModifier, name: String) -> some View {
        let binding = Binding<Bool>(get: { profile.chord.modifiers.contains(mod) }, set: { selected in
            if selected { profile.chord.modifiers.append(mod) }
            else { profile.chord.modifiers.removeAll { $0 == mod } }
        })
        return Toggle(isOn: binding) {
            Text(mod.title)
                .font(.system(size: 15, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: 42, height: 24)
        }
        .toggleStyle(.button)
        .help(name).accessibilityLabel(name)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(uiText("Voice Shortcut", "语音快捷键")).font(.title3).fontWeight(.semibold)
            TextField(uiText("Profile name", "方案名称"), text: $draft.profile.name, prompt: Text(uiText("Input method or voice tool", "输入法或语音工具名称")))
                .textFieldStyle(.roundedBorder).controlSize(.large)
            VStack(alignment: .leading, spacing: 8) {
                Text(uiText("Modifiers", "修饰键")).fontWeight(.medium)
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                    GridRow {
                        modifier(.fn, name: "Fn")
                        modifier(.control, name: uiText("Left Control", "左 Control"))
                        modifier(.option, name: uiText("Left Option", "左 Option"))
                        modifier(.shift, name: uiText("Left Shift", "左 Shift"))
                        modifier(.command, name: uiText("Left Command", "左 Command"))
                    }
                    GridRow {
                        Color.clear.frame(width: 1, height: 1)
                        modifier(.rightControl, name: uiText("Right Control", "右 Control"))
                        modifier(.rightOption, name: uiText("Right Option", "右 Option"))
                        modifier(.rightShift, name: uiText("Right Shift", "右 Shift"))
                        modifier(.rightCommand, name: uiText("Right Command", "右 Command"))
                    }
                }
                Text(uiText("Select one or more. Click again to deselect.", "可多选。再点一次取消选择。")).font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Text(uiText("Extra key", "其他按键"))
                Spacer()
                Menu(profile.chord.key.flatMap { VoiceChord.keyName($0) } ?? uiText("None", "无")) {
                    Button(uiText("None", "无")) { profile.chord.key = nil }
                    Divider()
                    ForEach(VoiceChord.keys.indices, id: \.self) { index in
                        let section = VoiceChord.keys[index]
                        Menu(section.0) {
                            ForEach(section.1, id: \.0) { code, label in
                                Button(label) { profile.chord.key = code }
                            }
                        }
                    }
                }.controlSize(.large).accessibilityLabel(uiText("Extra key", "其他按键"))
            }
            HStack {
                Text(uiText("Trigger", "发送方式"))
                Spacer()
                Picker(uiText("Trigger", "发送方式"), selection: $draft.profile.trigger) {
                    ForEach(VoiceTrigger.allCases, id: \.rawValue) { action in Text(action.description).tag(action) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            Text(profile.chord.valid ? profile.hint : uiText("Choose a modifier or function key to avoid typing a character.", "请选择修饰键或功能键，以免直接输入文字。"))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(uiText("Cancel", "取消")) { finish(nil) }.keyboardShortcut(.cancelAction)
                Button(uiText("Save", "存储")) {
                    finish(draft.result)
                }.disabled(!profile.chord.valid).keyboardShortcut(.defaultAction)
            }.controlSize(.large)
        }
        .frame(width: 360)
        .padding(24)
    }
}
