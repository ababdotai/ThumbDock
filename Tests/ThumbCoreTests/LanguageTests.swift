import Foundation
import Testing
@testable import ThumbCore

struct LanguageTests {
    @Test func firstSupportedSystemLanguageWins() {
        let follow = InterfaceLanguage.system
        #expect(follow.resolved(preferred: ["zh-Hans-CN", "en"]) == .chinese)
        #expect(follow.resolved(preferred: ["fr-FR", "zh_Hant_TW", "en"]) == .chinese)
        #expect(follow.resolved(preferred: ["en-GB", "zh-Hans"]) == .english)
        #expect(follow.resolved(preferred: ["zhx", "fr"]) == .english)
        #expect(follow.resolved(preferred: []) == .english)
    }

    @Test func languageChoiceRoundTripsWithoutChangingOtherSettings() {
        let suite = "ThumbDockTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(0.85, forKey: "panelScaleV2")
        let key = InterfaceLanguage.preferenceKey
        defaults.set("unknown", forKey: key)
        #expect(InterfaceLanguage.preference(in: defaults) == .system)
        for choice in [InterfaceLanguage.chinese, .english, .system] {
            defaults.set(choice.rawValue, forKey: key)
            #expect(InterfaceLanguage.preference(in: defaults) == choice)
            #expect(defaults.double(forKey: "panelScaleV2") == 0.85)
        }
        #expect(InterfaceLanguage.chinese.resolved(preferred: ["en"]) == .chinese)
        #expect(InterfaceLanguage.english.resolved(preferred: ["zh-CN"]) == .english)
    }
}
