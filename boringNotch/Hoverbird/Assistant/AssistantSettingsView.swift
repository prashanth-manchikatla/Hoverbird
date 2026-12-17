//
//  AssistantSettingsView.swift
//  Hoverbird · Assistant
//
//  Settings › AI & Voice: Apple's on-device model, talking to Hoverbird, then one section per
//  feature that uses them (Smart Actions; Rubber Bird adds its own).
//

import AppKit
import Defaults
import Speech
import SwiftUI

struct AssistantSettingsView: View {
    @ObservedObject private var ai = HoverbirdAI.shared
    @ObservedObject private var voice = VoiceInput.shared
    @Default(.assistantEnabled) private var aiEnabled
    @Default(.voiceEnabled) private var voiceEnabled
    @Default(.voiceLocale) private var voiceLocale
    @Default(.voiceMicrophone) private var voiceMicrophone
    @State private var readiness: VoiceReadiness?
    @State private var languages: [Locale] = []

    var body: some View {
        Form {
            Section {
                Toggle("Use AI in Hoverbird", isOn: $aiEnabled)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: ai.isReady ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(ai.isReady ? .green : .orange)
                        .font(.system(size: 16))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ai.status.title)
                        Text(ai.status.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if ai.status.opensSystemSettings {
                        Button("Open Settings") { Self.openAppleIntelligenceSettings() }
                    }
                }
            } header: {
                Text("Apple's on-device AI")
            } footer: {
                Text("Hoverbird uses the model built into macOS. It runs on this Mac, costs nothing, works offline, and nothing you give it leaves your Mac. It's small, so it's good at short jobs (summaries, rewrites, questions) rather than long reasoning.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Talk to Hoverbird", isOn: $voiceEnabled)
                Picker("Language", selection: $voiceLocale) {
                    Text("Automatic (\(VoiceInput.displayName(of: VoiceInput.preferredLocaleIgnoringSetting())))").tag("")
                    ForEach(languages, id: \.identifier) { locale in
                        Text(VoiceInput.displayName(of: locale)).tag(locale.identifier)
                    }
                }
                .disabled(!voiceEnabled)
                Picker("Microphone", selection: $voiceMicrophone) {
                    Text("This Mac's microphone").tag(VoiceMicrophone.mac.rawValue)
                    Text(VoiceMicrophone.systemInputName().map { "System default (\($0))" } ?? "System default")
                        .tag(VoiceMicrophone.system.rawValue)
                }
                .disabled(!voiceEnabled)
                if let readiness, readiness != .ready {
                    Label(readiness.message, systemImage: readiness.canStart ? "arrow.down.circle" : "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(readiness.canStart ? Color.secondary : Color.orange)
                    if readiness == .micDenied {
                        Button("Open Microphone Settings") { Self.openMicrophoneSettings() }
                    }
                }
                VoiceTryRow()
                    .disabled(!voiceEnabled)
            } header: {
                Text("Voice")
            } footer: {
                Text("Speech is turned into text on this Mac by Apple's recognizer. Hoverbird never records or keeps audio, and the microphone is only on while you talk (macOS shows its orange dot then). This Mac's microphone keeps Bluetooth earbuds out of call mode, so your music stays clear and listening starts at once. English first; more languages later.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            SmartActionsSettingsSection()
            NotificationsAISettingsSection()

            AskSettingsSection()
        }
        .formStyle(.grouped)
        .navigationTitle("AI & Voice")
        .onAppear { ai.refreshStatus() }
        .onChange(of: aiEnabled) {
            ai.refreshStatus()
            SmartActions.updateShortcuts()
        }
        .task(id: "\(voiceEnabled)|\(voiceLocale)") {
            readiness = await voice.readiness()
            languages = await VoiceInput.englishLocales()
        }
        .onDisappear {
            if voice.owner == "settingsTest" { voice.cancel() }
        }
    }

    static func openAppleIntelligenceSettings() {
        let urls = ["x-apple.systempreferences:com.apple.Siri-Settings.extension", "x-apple.systempreferences:"]
        for raw in urls {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) { return }
        }
    }

    static func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// "Try voice": talk and watch the words appear, to check the microphone and language.
private struct VoiceTryRow: View {
    @ObservedObject private var voice = VoiceInput.shared
    private var testing: Bool { voice.owner == "settingsTest" && voice.isListening }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(testing ? "Stop" : "Try voice") {
                    Task {
                        if testing { await voice.stop() } else { await voice.start(owner: "settingsTest") }
                    }
                }
                if testing {
                    VoiceLevelBars(level: voice.level, tint: .accentColor)
                        .frame(width: 34, height: 14)
                    Text("Listening…").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            if case .failed(let message) = voice.state {
                Text(message).font(.caption).foregroundStyle(.orange)
            } else if !voice.transcript.isEmpty, voice.owner == "settingsTest" || !voice.isListening {
                Text("“\(voice.transcript)”").font(.callout).textSelection(.enabled)
            }
        }
    }
}

/// A small level meter (five bars) for anything that listens.
struct VoiceLevelBars: View {
    let level: Float
    var tint: Color = .white

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(0..<5, id: \.self) { index in
                let shape: [CGFloat] = [0.45, 0.75, 1, 0.75, 0.45]
                let height = max(0.18, min(1, CGFloat(level) * shape[index] * 1.25))
                Capsule()
                    .fill(tint)
                    .frame(maxHeight: .infinity)
                    .scaleEffect(x: 1, y: height, anchor: .center)
            }
        }
        .animation(.easeOut(duration: 0.08), value: level)
    }
}

extension VoiceInput {
    /// This Mac's English if it has one, else US English (what "Automatic" means).
    static func preferredLocaleIgnoringSetting() -> Locale {
        let current = Locale.current
        return current.language.languageCode?.identifier == "en" ? current : Locale(identifier: "en_US")
    }

    /// The English variants on-device speech supports (English first, as the user chose).
    static func englishLocales() async -> [Locale] {
        guard #available(macOS 26.0, *) else { return [] }
        let supported = await SpeechTranscriber.supportedLocales
        return supported
            .filter { $0.language.languageCode?.identifier == "en" }
            .sorted { displayName(of: $0) < displayName(of: $1) }
    }
}
