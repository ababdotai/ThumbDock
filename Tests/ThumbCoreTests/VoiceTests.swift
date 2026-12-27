import Foundation
import CoreGraphics
import Testing
@testable import ThumbCore

struct VoiceTests {
    @Test func fnHasOneMatchedPair() {
        let profile = VoiceProfile(name: "微信输入法", chord: .fn, trigger: .hold)
        let down = profile.chord.strokes(down: true)
        let up = profile.chord.strokes(down: false)
        #expect(down.count == 1 && up.count == 1)
        #expect(down.first?.code == 63 && down.first?.down == true)
        #expect(down.first?.flags == .maskSecondaryFn)
        #expect(up.first?.code == 63 && up.first?.down == false && up.first?.flags == [])
    }
    @Test func rightSideAndReversedRelease() {
        let chord = VoiceChord([.rightControl, .rightOption], key: 49)
        let presses = chord.strokes(down: true)
        let releases = chord.strokes(down: false)
        #expect(presses.map(\.code) == [62, 61, 49])
        #expect(releases.map(\.code) == [49, 61, 62])
        #expect(presses.last?.flags == [.maskControl, .maskAlternate])
        #expect(releases.first?.modifiers == [.rightControl, .rightOption])
        #expect(releases[1].flags == .maskControl)
        #expect(releases[2].flags == [])
        #expect(chord.label == uiText("Right ⌃ Right ⌥ Space", "右⌃ 右⌥ 空格"))
    }
    @Test func modifiersOnlyAndBothSides() {
        let both = VoiceChord([.option, .rightOption])
        let release = both.strokes(down: false)
        #expect(release.first?.code == 61 && release.first?.flags == .maskAlternate)
        #expect(release.last?.code == 58 && release.last?.flags == [])
    }
    @Test func invalidChordsCannotType() {
        for chord in [VoiceChord([]), VoiceChord([], key: 49), VoiceChord([], key: 0),
                      VoiceChord([.fn,.fn]), VoiceChord([.shift], key: 999)] {
            #expect(!chord.valid && chord.strokes(down: true).isEmpty && chord.strokes(down: false).isEmpty)
        }
        #expect(VoiceChord([], key: 111).valid)
        #expect(VoiceChord([.control,.option], key: 9).label == "⌃ ⌥ V")
    }
    @Test func keyTableIsUniqueAndRoundTrips() throws {
        let all = VoiceChord.keys.flatMap { $0.1 }
        #expect(Set(all.map(\.0)).count == all.count)
        for (code,name) in all {
            #expect(VoiceChord.keyName(code) == name)
            #expect(VoiceModifier(rawValue: code) == nil)
        }
        for trigger in VoiceTrigger.allCases {
            let input = VoiceProfile(name: "语音输入", chord: VoiceChord([.rightCommand], key: 49), trigger: trigger)
            let data = try JSONEncoder().encode(input)
            #expect(try JSONDecoder().decode(VoiceProfile.self, from: data) == input)
        }
    }
    @Test(arguments: VoiceModifier.allCases) func everyModifierHasABalancedRelease(_ mod: VoiceModifier) {
        let chord = VoiceChord([mod])
        #expect(chord.strokes(down: true).first?.flags == mod.flags)
        #expect(chord.strokes(down: false).first?.flags == [])
    }
}
