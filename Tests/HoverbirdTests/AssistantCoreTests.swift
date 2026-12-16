//
//  AssistantCoreTests.swift
//  HoverbirdTests
//
//  The shared AI + voice core (Assistant/): fitting text to Apple's on-device model's 4K context,
//  joining speech pieces, the default voice language. (The model and the microphone themselves are
//  tested live, not here.)
//

import Foundation
import Defaults
@testable import Hoverbird

let assistantCoreTests = TestSuite("AssistantCore", [
    test("the Mac's microphone is used unless you pick the system's (earbuds stay out of call mode)") {
        let buds = VoiceMicrophone.Device(id: 90, builtIn: false, hasInput: true)
        let macSpeakers = VoiceMicrophone.Device(id: 72, builtIn: true, hasInput: false)
        let macMic = VoiceMicrophone.Device(id: 66, builtIn: true, hasInput: true)
        expectEqual(VoiceMicrophone.choose(.mac, from: [buds, macSpeakers, macMic]), 66)
        expectEqual(VoiceMicrophone.choose(.system, from: [buds, macSpeakers, macMic]), nil)
        // No built-in microphone (lid closed with a display): the system's input, rather than not listening.
        expectEqual(VoiceMicrophone.choose(.mac, from: [buds, macSpeakers]), nil)
        expectEqual(VoiceMicrophone(rawValue: Defaults.Keys.voiceMicrophone.defaultValue), .mac)
    },
    test("fit keeps short text whole") {
        let (text, cut) = HoverbirdAI.fit("  one two three  ", maxWords: 10)
        expectEqual(text, "one two three")
        expect(!cut, "nothing should be cut")
    },
    test("fit cuts at a word boundary after maxWords words") {
        let (text, cut) = HoverbirdAI.fit("a b c d e f", maxWords: 4)
        expectEqual(text, "a b c d")
        expect(cut, "should report the cut")
    },
    test("fit also limits text without spaces (e.g. Chinese)") {
        let long = String(repeating: "字", count: 1_000)
        let (text, cut) = HoverbirdAI.fit(long, maxWords: 10)
        expect(cut, "should be cut")
        expect(text.count <= 70, "about 7 characters per word allowed, got \(text.count)")
    },
    test("speech pieces join with one space") {
        guard #available(macOS 26.0, *) else { return }
        expectEqual(SpeechEngine.join("", "Hello"), "Hello")
        expectEqual(SpeechEngine.join("Hello", "world"), "Hello world")
        expectEqual(SpeechEngine.join("Hello ", "world"), "Hello world")
        expectEqual(SpeechEngine.join("Hello", " world"), "Hello world")
    },
    test("Automatic voice language is English") {
        let locale = VoiceInput.preferredLocaleIgnoringSetting()
        expectEqual(locale.language.languageCode?.identifier, "en")
    },

    test("AI errors read as plain words, and Stopped is silent") {
        expect(AIError.cancelled.isCancellation, "cancel is marked")
        expect(AIError.notReady(.appleIntelligenceOff).message.contains("Apple Intelligence"), "says what's off")
        expect(AIStatus.appleIntelligenceOff.opensSystemSettings, "offers System Settings")
        expect(!AIStatus.ready.opensSystemSettings, "nothing to fix when ready")
    },
    test("voice readiness: only ready / needs-download can start") {
        expect(VoiceReadiness.ready.canStart, "ready")
        expect(VoiceReadiness.needsDownload("English").canStart, "downloads on start")
        expect(!VoiceReadiness.micMuted.canStart, "muted mic")
        expect(!VoiceReadiness.micDenied.canStart, "no permission")
        expect(VoiceReadiness.micMuted.message.contains("⌃⌥M"), "says how to unmute")
    },
])
