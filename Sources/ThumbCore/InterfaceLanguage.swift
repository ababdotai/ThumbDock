import Foundation
import Synchronization

/// Keep the user's choice separate from the language currently on screen.
public enum InterfaceLanguage: String, CaseIterable, Sendable {
    case system
    case english = "en"
    case chinese = "zh-Hans"

    public static let preferenceKey = "interfaceLanguage"

    public static func preference(in defaults: UserDefaults = .standard) -> Self {
        Self(rawValue: defaults.string(forKey: preferenceKey) ?? "") ?? .system
    }

    public func resolved(preferred: [String] = Locale.preferredLanguages) -> Self {
        guard self == .system else { return self }
        for language in preferred {
            switch language.lowercased().prefix(while: { $0 != "-" && $0 != "_" }) {
            case "zh": return .chinese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }

    private static let active = Mutex(InterfaceLanguage.preference().resolved())
    public static var current: Self { active.withLock { $0 } }

    @MainActor
    public func activate() {
        let language = resolved()
        Self.active.withLock { $0 = language }
    }
}

/// Evaluate only the chosen text, including any nested interpolations.
public func uiText(_ english: @autoclosure () -> String, _ chinese: @autoclosure () -> String) -> String {
    InterfaceLanguage.current == .chinese ? chinese() : english()
}
