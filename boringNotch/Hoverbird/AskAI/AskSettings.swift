//
//  AskSettings.swift
//  Hoverbird · Ask Hoverbird
//
//  The switches for Ask Hoverbird, shown in Settings › AI & Voice under Smart Actions: the key, the
//  Ask field on Home, and Apple's cloud model for questions of fact (set up with one click).
//

import Defaults
import SwiftUI

extension Defaults.Keys {
    /// Ask Hoverbird: the Ask field in Home and the voice key.
    static let askHoverbirdEnabled = Key<Bool>("askHoverbirdEnabled", default: true)
    /// Right Option: hold to talk, press twice to keep listening, once more to finish.
    static let askVoiceKeyEnabled = Key<Bool>("askVoiceKeyEnabled", default: true)
    /// A single tap of Right Option puts the caret in the Ask field at the bottom of Home.
    static let askTapToType = Key<Bool>("askTapToType", default: true)
}

struct AskSettingsSection: View {
    @Default(.askHoverbirdEnabled) private var enabled
    @Default(.askVoiceKeyEnabled) private var voiceKey
    @Default(.askTapToType) private var tapToType
    @Default(.askHomeField) private var homeField
    @Default(.askCloudEnabled) private var cloudEnabled
    @Default(.voiceEnabled) private var voiceEnabled
    @Default(.assistantEnabled) private var aiEnabled
    @ObservedObject private var cloud = AskCloud.shared
    @ObservedObject private var report = AskReport.shared

    var body: some View {
        Section {
            Toggle("Ask Hoverbird", isOn: $enabled)
            Toggle("Hold Right Option to talk", isOn: $voiceKey)
                .disabled(!enabled || !voiceEnabled)
            Toggle("Tap Right Option to type", isOn: $tapToType)
                .disabled(!enabled || !voiceKey)
            Toggle("Ask field at the bottom of Home", isOn: $homeField)
                .disabled(!enabled)
            if enabled && voiceKey && !voiceEnabled {
                Text("Voice is off above, so Right Option only puts the caret in the Ask field.")
                    .font(.caption).foregroundStyle(.orange)
            }
            if enabled && !aiEnabled {
                Text("“Use AI in Hoverbird” is off above, so Ask Hoverbird only does what its word rules know: no chat or questions.")
                    .font(.caption).foregroundStyle(.orange)
            }
        } header: {
            Text("Ask Hoverbird")
        } footer: {
            Text("Ask Hoverbird to do something (“start a 10 minute timer”, “show notifications”, “add buy milk to my to-dos”, “put Safari on the left and Notes on the right”, “open Safari”, “switch to Xcode”, “take a picture”, “turn on coffee and pause the music”) or ask it anything (“how are you?”, “what's playing?”, “write a polite reply saying I'm running late”). Hold Right Option, talk, and let go; press it twice to keep listening and once more when you're done. Or click the Ask field at the bottom of Home (or tap Right Option) and type right there. Ask lives in Home: you type there and the answers show there, and nothing opens beside the island. Hoverbird's own actions and chat are worked out on this Mac by Apple's on-device model; answers show in the island and nothing is spoken. If Hoverbird isn't sure what you meant, it asks before changing anything.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of: enabled) { AskHoverbird.shared.settingsChanged() }
        .onChange(of: voiceKey) { AskHoverbird.shared.settingsChanged() }
        .onChange(of: tapToType) { AskHoverbird.shared.settingsChanged() }
        .onChange(of: voiceEnabled) { AskHoverbird.shared.settingsChanged() }

        Section {
            Toggle("Send questions of fact to Apple's cloud model", isOn: $cloudEnabled)
                .disabled(!enabled || !aiEnabled)
            HStack(spacing: 8) {
                cloudStatus
                Spacer()
                switch cloud.setup {
                case .ready:
                    Button("Show in Shortcuts") { cloud.openInShortcuts() }
                case .checking, .adding:
                    ProgressView().controlSize(.small)
                default:
                    Button("Set Up…") { Task { await cloud.setUp() } }
                        .disabled(!enabled || !cloudEnabled)
                }
            }
            if cloud.setup == .adding {
                Text("Shortcuts opened “\(AskCloud.shortcutName)”. Click Add Shortcut there; Hoverbird notices by itself.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("Apple's cloud model")
        } footer: {
            Text("Questions of fact (people, places, science, history…) go to Apple Intelligence's larger model on Apple's Private Cloud Compute, the way Siri's own requests do. Apple doesn't let apps hand a question to Siri directly, so Hoverbird makes a tiny shortcut, “\(AskCloud.shortcutName)” (Apple's Use Model action), and Set Up opens it in Shortcuts for you to add with one click. Only the question, and earlier cloud questions in the same conversation, are sent: never your notifications, music, calendar, or anything else on this Mac. You can also say or type “set up Apple's cloud model”. Without it, those questions are answered on this Mac, with a note saying so. It can't browse the web, so live news, scores and prices aren't known.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .task { await cloud.refresh(force: true) }

        Section {
            HStack {
                Text(report.count == 1 ? "1 request kept" : "\(report.count) requests kept")
                Spacer()
                Button("Clear") { report.clear() }
                    .disabled(report.count == 0)
            }
            if !report.canReport {
                Text("This copy of Hoverbird was built without a way to send reports, so Report doesn't show.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("What Hoverbird can't do yet")
        } footer: {
            Text("When Hoverbird can't do something you ask, the island says so and offers Report. Each request it couldn't do is kept in a log on this Mac (the last \(AskReport.keep)): what you asked, whether you said or typed it, what went wrong, and Hoverbird's and macOS's versions. Never your notifications, clipboard or screen. Report sends that one request and the versions to Hoverbird's developer, only when you click it (or say “report that”), so a later version can do it. Nothing else leaves this Mac.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var cloudStatus: some View {
        switch cloud.setup {
        case .unknown, .checking:
            Label("Checking…", systemImage: "icloud").foregroundStyle(.secondary)
        case .missing:
            Label("Not set up", systemImage: "icloud.slash").foregroundStyle(.secondary)
        case .adding:
            Label("Waiting for Add Shortcut…", systemImage: "icloud.and.arrow.down").foregroundStyle(.secondary)
        case .ready:
            Label("Ready", systemImage: "checkmark.icloud").foregroundStyle(.green)
        case .failed(let why):
            Label(why, systemImage: "exclamationmark.icloud").foregroundStyle(.orange).lineLimit(2)
        }
    }
}
