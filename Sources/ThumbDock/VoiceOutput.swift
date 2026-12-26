import AppKit
import ThumbCore

/// Keep the original chord until its matching release. No assumptions about
/// whether a third-party app is recording or how it processes the shortcut.
@MainActor final class VoiceOutput {
    private let output: Output
    var mayStart: () -> Bool = { true }
    private(set) var held: VoiceChord?
    private var sequence: Task<Void, Never>?
    init(_ output: Output) { self.output = output }
    private func press(_ chord: VoiceChord) {
        guard chord.valid, mayStart() else { return }
        held = chord
        chord.strokes(down: true).forEach { output.sendVoice($0) }
    }
    private func release() {
        guard let chord = held else { return }
        held = nil
        chord.strokes(down: false).forEach { output.sendVoice($0) }
    }
    func cancel() {
        sequence?.cancel()
        sequence = nil
        release()
    }
    func begin(_ profile: VoiceProfile) {
        cancel()
        if profile.trigger == .hold { press(profile.chord) }
    }
    func finish(_ profile: VoiceProfile) {
        cancel()
        guard profile.trigger != .hold, profile.chord.valid else { return }
        press(profile.chord)
        sequence = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: 45_000_000)
                try Task.checkCancellation()
                self?.release()
                if profile.trigger == .twice {
                    try await Task.sleep(nanoseconds: 85_000_000)
                    try Task.checkCancellation()
                    self?.press(profile.chord)
                    try await Task.sleep(nanoseconds: 45_000_000)
                    try Task.checkCancellation()
                    self?.release()
                }
                self?.sequence = nil
            } catch { /* cancel() has already released the original chord. */ }
        }
    }
}
