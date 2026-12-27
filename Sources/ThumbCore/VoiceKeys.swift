import Foundation
import CoreGraphics

public enum VoiceTrigger: String, Codable, CaseIterable, Sendable {
    case hold, tap, twice

    public var description: String {
        switch self {
        case .hold: return uiText("Hold", "按住")
        case .tap: return uiText("Tap", "单击")
        case .twice: return uiText("Double Tap", "双击")
        }
    }
}

public enum VoiceModifier: UInt16, CaseIterable, Codable, Sendable {
    case fn = 63, control = 59, option = 58, shift = 56, command = 55
    case rightControl = 62, rightOption = 61, rightShift = 60, rightCommand = 54

    public var title: String {
        switch self {
        case .fn: return "Fn"
        case .control: return "⌃"
        case .option: return "⌥"
        case .shift: return "⇧"
        case .command: return "⌘"
        case .rightControl: return uiText("Right ⌃", "右⌃")
        case .rightOption: return uiText("Right ⌥", "右⌥")
        case .rightShift: return uiText("Right ⇧", "右⇧")
        case .rightCommand: return uiText("Right ⌘", "右⌘")
        }
    }

    public var flags: CGEventFlags {
        switch self {
        case .fn: return .maskSecondaryFn
        case .control, .rightControl: return .maskControl
        case .option, .rightOption: return .maskAlternate
        case .shift, .rightShift: return .maskShift
        case .command, .rightCommand: return .maskCommand
        }
    }
}

public struct VoiceStroke: Equatable {
    public let code: CGKeyCode
    public let down: Bool
    public let modifiers: [VoiceModifier]
    public var flags: CGEventFlags { modifiers.reduce([]) { $0.union($1.flags) } }
}

/// Physical macOS virtual key codes. No text, microphone input or key monitoring.
public struct VoiceChord: Equatable, Codable, Sendable {
    public var modifiers: [VoiceModifier]
    public var key: CGKeyCode?

    public init(_ modifiers: [VoiceModifier], key: CGKeyCode? = nil) {
        self.modifiers = modifiers
        self.key = key
    }
    public static let fn = VoiceChord([.fn])

    public static var keys: [(String, [(CGKeyCode, String)])] { [
        (uiText("Common Keys", "常用键"), [(49,uiText("Space", "空格")), (48,"Tab"), (50,"`"), (43,","), (47,"."), (44,"/"), (41,";"), (39,"'"),
                    (33,"["), (30,"]"), (42,"\\"), (27,"−"), (24,"=")]),
        (uiText("Letters", "字母"), Array(zip([0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6] as [CGKeyCode],
                         "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)))),
        (uiText("Numbers", "数字"), Array(zip([29,18,19,20,21,23,22,26,28,25] as [CGKeyCode], "0123456789".map(String.init)))),
        (uiText("Function Keys", "功能键"), ([122,120,99,118,96,97,98,100,101,109,103,111,105,107,113,106,64,79,80,90] as [CGKeyCode])
            .enumerated().map { ($1, "F\($0 + 1)") })
    ] }
    public static func keyName(_ key: CGKeyCode) -> String? {
        keys.lazy.flatMap { $0.1 }.first { $0.0 == key }?.1
    }
    public var label: String {
        var names = modifiers.map(\.title)
        if let key, let name = Self.keyName(key) { names.append(name) }
        return names.joined(separator: " ")
    }
    public var valid: Bool {
        guard !modifiers.isEmpty || key != nil, Set(modifiers).count == modifiers.count else { return false }
        guard let key else { return true }
        guard Self.keyName(key) != nil else { return false }
        // A bare letter, space or punctuation would type into the current field.
        return !modifiers.isEmpty || Self.keys.last!.1.contains { $0.0 == key }
    }

    /// A key is released against the exact modifier state that was active at press.
    /// Reverse order also handles chords made entirely of modifier keys.
    public func strokes(down: Bool) -> [VoiceStroke] {
        guard valid else { return [] }
        var result: [VoiceStroke] = []
        var active: [VoiceModifier] = down ? [] : modifiers
        if !down, let key { result.append(.init(code: key, down: false, modifiers: active)) }
        for modifier in down ? modifiers : Array(modifiers.reversed()) {
            if down { active.append(modifier) } else { active.removeLast() }
            result.append(.init(code: modifier.rawValue, down: down, modifiers: active))
        }
        if down, let key { result.append(.init(code: key, down: true, modifiers: active)) }
        return result
    }
}

public struct VoiceProfile: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public var chord: VoiceChord
    public var trigger: VoiceTrigger
    public init(name: String, chord: VoiceChord, trigger: VoiceTrigger) {
        id = UUID()
        self.name = name
        self.chord = chord
        self.trigger = trigger
    }
    public var label: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Preserve the built-in names stored by previous releases. Never rewrite saved profiles.
        switch trimmed {
        case "微信输入法": return uiText("WeChat Input", "微信输入法")
        case "macOS 听写": return uiText("macOS Dictation", "macOS 听写")
        case "": return uiText("Custom", "自定义")
        default: return trimmed
        }
    }
    public var hint: String {
        switch trigger {
        case .hold: return uiText("Hold the mic for \(chord.label). Lift to release.", "按住麦克风会按下 \(chord.label)，松手时释放。")
        case .tap: return uiText("Tap the mic to send \(chord.label) once.", "轻点麦克风会发送一次 \(chord.label)。")
        case .twice: return uiText("Tap the mic to send \(chord.label) twice.", "轻点麦克风会连续发送两次 \(chord.label)。")
        }
    }
}
