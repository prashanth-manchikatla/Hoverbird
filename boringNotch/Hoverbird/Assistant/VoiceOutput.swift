//
//  VoiceOutput.swift
//  Hoverbird · Assistant
//
//  Reads text aloud with the Mac's own voices (on-device). Picks a voice for the text's language,
//  and keeps nothing around once it's done speaking.
//

import AVFoundation
import Foundation
import NaturalLanguage

@MainActor
final class VoiceOutput: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = VoiceOutput()

    @Published private(set) var isSpeaking = false
    private var synthesizer: AVSpeechSynthesizer?

    private override init() { super.init() }

    func speak(_ text: String) {
        stop()
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let synth = AVSpeechSynthesizer()
        synth.delegate = self
        synthesizer = synth
        let utterance = AVSpeechUtterance(string: clean)
        utterance.voice = Self.voice(for: clean)
        isSpeaking = true
        synth.speak(utterance)
    }

    func stop() {
        synthesizer?.stopSpeaking(at: .immediate)
        synthesizer = nil
        isSpeaking = false
    }

    /// English uses the voice picked in System Settings (nil); other languages get a voice of their own.
    static func voice(for text: String) -> AVSpeechSynthesisVoice? {
        guard let language = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue, language != "en" else { return nil }
        let voices = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language == language || $0.language.hasPrefix(language + "-")
        }
        return voices.max { $0.quality.rawValue < $1.quality.rawValue }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished(synthesizer) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished(synthesizer) }
    }

    private func finished(_ synth: AVSpeechSynthesizer) {
        guard synthesizer === synth else { return }
        synthesizer = nil
        isSpeaking = false
    }
}
