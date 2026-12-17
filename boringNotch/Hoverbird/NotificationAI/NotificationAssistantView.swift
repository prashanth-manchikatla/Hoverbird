//
//  NotificationAssistantView.swift
//  Hoverbird · AI in Notifications
//
//  Inside the Notifications card while the ✨ is open:
//   ‹ ✨ What do you want to do?  “summarize Alex”                    [🎙 Say] [⌨ Type] [×]
//   [Summarize all] [Important first] [Read one by one] [Unread] [Mark all read] [Clear all]
//   Opened from inside a notification, it's about that one:
//   [Summarize this] [Explain] [Read aloud] [Mark read] [Open in Slack] [Delete] [All notifications]
//   then the answer, a list, one notification at a time, "Delete 5?", or "Marked 3 as read · Undo".
//

import Defaults
import SwiftUI

struct NotificationAssistantView: View {
    @ObservedObject private var assistant = NotificationAssistant.shared
    @ObservedObject private var mirror = NotificationMirror.shared
    @Default(.voiceEnabled) private var voiceEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("nai.view")
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 6) {
            SmartIconButton(symbol: "chevron.left", help: assistant.phase == .choosing ? "Back to notifications" : "Back", id: "nai.back") {
                withAnimation(.snappy) { assistant.back() }
            }
            Image(systemName: "sparkles").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.blue)
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.88)).lineLimit(1)
                .layoutPriority(1)
                .accessibilityIdentifier("nai.title")
            if !assistant.asked.isEmpty {
                Text("“\(assistant.asked)”").font(.system(size: 10.5)).foregroundStyle(.gray).lineLimit(1).truncationMode(.tail)
                    .accessibilityIdentifier("nai.asked")
            }
            Spacer(minLength: 4)
            if voiceEnabled {
                SmartPillButton(title: assistant.isListening ? "Done" : "Say", symbol: assistant.isListening ? "stop.fill" : "mic.fill",
                                tint: assistant.isListening ? .red : .white, help: "Say what to do with your notifications",
                                id: "nai.say") { assistant.toggleVoice() }
            }
            SmartPillButton(title: "Type", symbol: "keyboard", tint: .white, help: "Type what to do with your notifications", id: "nai.type") {
                assistant.openTyping()
            }
            SmartIconButton(symbol: "xmark", help: "Close", id: "nai.close") {
                withAnimation(.snappy) { assistant.close() }
            }
        }
        .frame(height: 22)
    }

    private var title: String {
        switch assistant.phase {
        case .choosing, .listening:
            if let note = assistant.scoped { return "What about this \(note.appName) notification?" }
            return "What do you want to do?"
        default: return assistant.heading.isEmpty ? "Notifications AI" : assistant.heading
        }
    }

    // MARK: Body

    @ViewBuilder
    private var content: some View {
        switch assistant.phase {
        case .choosing:
            choosing
        case .listening:
            NAIListening()
        case .working(let label):
            if assistant.output.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(.white)
                    Text(label).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                }
                .accessibilityIdentifier("nai.working")
            } else {
                NAIAnswer()
            }
        case .answer:
            NAIAnswer()
        case .list:
            NAIList()
        case .reader:
            NAIReader()
        case .confirm:
            confirm
        case .done(let message):
            done(message)
        case .failed(let message, let fix):
            VStack(alignment: .leading, spacing: 6) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("nai.error")
                if let fix {
                    SmartPillButton(title: fix == .microphone ? "Open Microphone Settings" : "Open Apple Intelligence Settings",
                                    symbol: "gearshape", tint: .white, id: "nai.fix") { assistant.fix(fix) }
                }
            }
        }
    }

    @ViewBuilder
    private var choosing: some View {
        if let note = assistant.scoped {
            scopedChoosing(note)
        } else {
            allChoosing
        }
    }

    /// Opened from inside a notification: everything here is about that one.
    private func scopedChoosing(_ note: MirroredNotification) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    SmartChip(title: "Summarize this", symbol: "text.redaction", id: "nai.summarizeThis") { assistant.handle(text: "summarize this") }
                    SmartChip(title: "Explain", symbol: "questionmark.bubble", id: "nai.explainThis") { assistant.handle(text: "explain this") }
                    SmartChip(title: "Read aloud", symbol: "speaker.wave.2", id: "nai.readThis") { assistant.handle(text: "read this aloud") }
                    if note.isRead {
                        SmartChip(title: "Mark unread", symbol: "envelope.badge", id: "nai.markThis") { assistant.handle(text: "mark this as unread") }
                    } else {
                        SmartChip(title: "Mark read", symbol: "envelope.open", id: "nai.markThis") { assistant.handle(text: "mark this as read") }
                    }
                    SmartChip(title: "Open in \(note.appName)", symbol: "arrow.up.forward.app", id: "nai.openThis") { assistant.handle(text: "open this") }
                    SmartChip(title: "Delete", symbol: "trash", id: "nai.deleteThis") { assistant.handle(text: "delete this") }
                    SmartChip(title: "All notifications", symbol: "tray.full", id: "nai.widen") {
                        withAnimation(.snappy) { assistant.widenScope() }
                    }
                }
                .padding(.horizontal, 1)
            }
            .frame(height: 22)
            // Which one this is about.
            Text(note.title.isEmpty || note.title == note.appName ? note.body : "\(note.title): \(note.body)")
                .font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                .accessibilityIdentifier("nai.scope")
            Text("Or say or type anything about it: “what does it want?”, “is it important?”, “mark it read”, “delete it”. Say “all” for every notification.")
                .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("nai.hint")
        }
    }

    private var allChoosing: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    SmartChip(title: "Summarize all", symbol: "text.redaction", id: "nai.summarize") { assistant.handle(text: "summarize all") }
                    SmartChip(title: "Important first", symbol: "flag", id: "nai.prioritize") { assistant.handle(text: "prioritize") }
                    SmartChip(title: "Read one by one", symbol: "rectangle.stack", id: "nai.read") { assistant.handle(text: "read them one by one") }
                    SmartChip(title: "Unread", symbol: "circle.fill", id: "nai.unread") { assistant.handle(text: "show unread") }
                    SmartChip(title: "Mark all read", symbol: "envelope.open", id: "nai.markAllRead") { assistant.markAllRead() }
                    SmartChip(title: "Clear all", symbol: "xmark", id: "nai.clearAll") { assistant.handle(text: "clear all") }
                }
                .padding(.horizontal, 1)
            }
            .frame(height: 22)
            Text("Or say or type anything: “summarize messages from Alex”, “read the important ones”, “explain the last one”, “mark everything from Amazon as read”, “delete this one”.")
                .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("nai.hint")
        }
    }

    private var confirm: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(assistant.pendingDeleteText, systemImage: "trash")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                .accessibilityIdentifier("nai.confirmText")
            Text("They're cleared here and in Notification Center, and can't be brought back.")
                .font(.system(size: 10.5)).foregroundStyle(.gray).lineLimit(2)
            HStack(spacing: 6) {
                SmartPillButton(title: "Delete \(assistant.pendingDeleteCount)", symbol: "trash", tint: .red, id: "nai.confirmDelete") {
                    withAnimation(.smooth) { assistant.confirmDelete() }
                }
                SmartPillButton(title: "Cancel", symbol: "xmark", tint: .white, id: "nai.cancelDelete") { assistant.cancelDelete() }
            }
        }
    }

    private func done(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(message, systemImage: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                .labelStyle(NAIGreenIconLabel())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("nai.done")
            HStack(spacing: 6) {
                if assistant.canUndo {
                    SmartPillButton(title: "Undo", symbol: "arrow.uturn.backward", tint: .yellow, id: "nai.undo") { assistant.undo() }
                }
                SmartPillButton(title: "Something else", symbol: "sparkles", tint: .white, id: "nai.again") {
                    withAnimation(.snappy) { assistant.back() }
                }
            }
        }
    }
}

private struct NAIGreenIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            configuration.icon.foregroundStyle(.green)
            configuration.title
        }
    }
}

// MARK: - Listening

private struct NAIListening: View {
    @ObservedObject private var voice = VoiceInput.shared

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            VoiceLevelBars(level: voice.level, tint: .red)
                .frame(width: 26, height: 16)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(voice.transcript.isEmpty ? "Listening… e.g. “summarize the unread ones” or “mark all from WhatsApp as read”." : "“\(voice.transcript)”")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                Text("Pause when you're done, or press Done.").font(.system(size: 10)).foregroundStyle(.gray)
            }
        }
        .accessibilityIdentifier("nai.listening")
    }
}

// MARK: - Answer (summary, explanation)

private struct NAIAnswer: View {
    @ObservedObject private var assistant = NotificationAssistant.shared
    @ObservedObject private var mirror = NotificationMirror.shared // its changes redraw this
    @ObservedObject private var speaker = VoiceOutput.shared
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ScrollView(.vertical, showsIndicators: true) {
                Text(assistant.output)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.95))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("nai.output")
            }
            .frame(maxHeight: .infinity)
            if assistant.phase == .answer {
                let about = assistant.picked
                let unread = about.filter { !$0.isRead }.count
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        SmartPillButton(title: speaker.isSpeaking ? "Stop" : "Read aloud", symbol: speaker.isSpeaking ? "stop.fill" : "speaker.wave.2",
                                        tint: .white, help: "Read this aloud", id: "nai.readAloud") { assistant.toggleReadAloud() }
                        SmartPillButton(title: copied ? "Copied" : "Copy", symbol: copied ? "checkmark" : "doc.on.doc", tint: copied ? .green : .white,
                                        id: "nai.copy") {
                            assistant.copyOutput()
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                        }
                        if about.count > 1 {
                            SmartPillButton(title: "Show \(about.count)", symbol: "list.bullet", tint: .white, id: "nai.showThem") {
                                assistant.readOneByOne()
                            }
                        } else if about.count == 1 {
                            SmartPillButton(title: "Show it", symbol: "text.bubble", tint: .white, id: "nai.showThem") {
                                assistant.readOneByOne()
                            }
                        }
                        if unread > 0 {
                            SmartPillButton(title: unread == 1 ? "Mark read" : "Mark \(unread) read", symbol: "envelope.open", tint: .blue,
                                            id: "nai.markShown") { assistant.markShown(read: true) }
                        }
                    }
                }
                .frame(height: 20)
            }
        }
    }
}

// MARK: - A list (prioritized or filtered)

private struct NAIList: View {
    @ObservedObject private var assistant = NotificationAssistant.shared
    @ObservedObject private var mirror = NotificationMirror.shared // its changes redraw this

    var body: some View {
        let notes = assistant.picked
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(notes) { note in
                        NAIRow(note: note, ranked: assistant.ranked) { assistant.read(from: note.id) }
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .accessibilityIdentifier("nai.list")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    SmartPillButton(title: "One by one", symbol: "rectangle.stack", tint: .white, id: "nai.oneByOne") { assistant.readOneByOne() }
                    if notes.contains(where: { !$0.isRead }) {
                        SmartPillButton(title: "Mark these read", symbol: "envelope.open", tint: .blue, id: "nai.markShown") {
                            assistant.markShown(read: true)
                        }
                    }
                    SmartPillButton(title: "Delete these", symbol: "trash", tint: .red, id: "nai.deleteShown") { assistant.deleteShown() }
                }
            }
            .frame(height: 20)
        }
    }
}

private struct NAIRow: View {
    let note: MirroredNotification
    let ranked: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        let rating = NotificationPriority.rate(note)
        Button(action: open) {
            HStack(spacing: 6) {
                if ranked { NAIPriorityTag(rating: rating) }
                NAIIcon(note: note, size: 13)
                Text(rowText)
                    .font(.system(size: 10.5, weight: note.isRead ? .regular : .semibold))
                    .foregroundStyle(.white.opacity(note.isRead ? 0.6 : 0.92))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if !note.isRead { Circle().fill(Color.blue).frame(width: 5, height: 5) }
            }
            .padding(.horizontal, 6)
            .frame(height: 19)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(hovering ? 0.1 : 0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityIdentifier("nai.row")
    }

    private var rowText: String {
        let title = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let lead = title.isEmpty || title == note.appName ? note.appName : title
        return "\(lead) — \(AIFormat.oneLine(note.body, limit: 120))"
    }
}

private struct NAIPriorityTag: View {
    let rating: NotificationPriority.Rating

    var body: some View {
        Text(rating.reason)
            .font(.system(size: 8.5, weight: .bold))
            .padding(.horizontal, 5)
            .frame(height: 13)
            .background(Capsule().fill(tint.opacity(0.25)))
            .foregroundStyle(tint)
            .fixedSize()
    }

    private var tint: Color {
        switch rating.level {
        case .high: return .orange
        case .normal: return .blue
        case .low: return .gray
        }
    }
}

private struct NAIIcon: View {
    let note: MirroredNotification
    var size: CGFloat = 14

    var body: some View {
        if let id = note.bundleID, let icon = AppIconAsNSImage(for: id) {
            Image(nsImage: icon).resizable().frame(width: size, height: size)
        } else {
            Image(systemName: note.isFromIPhone ? "iphone.gen3" : "bell.fill")
                .font(.system(size: size * 0.62)).foregroundStyle(.gray).frame(width: size, height: size)
        }
    }
}

// MARK: - One at a time

private struct NAIReader: View {
    @ObservedObject private var assistant = NotificationAssistant.shared
    @ObservedObject private var mirror = NotificationMirror.shared // its changes redraw this
    @ObservedObject private var speaker = VoiceOutput.shared

    var body: some View {
        let total = assistant.picked.count
        if let note = assistant.current {
            let rating = NotificationPriority.rate(note)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    NAIIcon(note: note, size: 14)
                    Text(note.appName).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                    if rating.level != .normal { NAIPriorityTag(rating: rating) }
                    Spacer(minLength: 4)
                    if !note.isRead { Text("Unread").font(.system(size: 9, weight: .bold)).foregroundStyle(.blue) }
                    Text(NotificationAssistant.age(of: note, now: Date())).font(.system(size: 9.5)).foregroundStyle(.gray).lineLimit(1)
                    Text("\(min(assistant.index + 1, total)) of \(total)")
                        .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                        .accessibilityIdentifier("nai.position")
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        if !note.title.isEmpty && note.title != note.appName {
                            Text(note.title).font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                                .accessibilityIdentifier("nai.readerTitle")
                        }
                        Text(note.body).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("nai.readerBody")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        SmartIconButton(symbol: "chevron.left", help: "Previous", id: "nai.previous") { assistant.previous() }
                            .disabled(assistant.index == 0)
                            .opacity(assistant.index == 0 ? 0.4 : 1)
                        SmartIconButton(symbol: "chevron.right", help: "Next", id: "nai.next") { assistant.next() }
                            .disabled(assistant.index >= total - 1)
                            .opacity(assistant.index >= total - 1 ? 0.4 : 1)
                        SmartPillButton(title: "Explain", symbol: "lightbulb", tint: .white, help: "What is this about?", id: "nai.explain") {
                            assistant.explainCurrent()
                        }
                        SmartPillButton(title: speaker.isSpeaking ? "Stop" : "Read aloud", symbol: speaker.isSpeaking ? "stop.fill" : "speaker.wave.2",
                                        tint: .white, id: "nai.readAloud") { assistant.toggleReadAloud() }
                        SmartPillButton(title: note.isRead ? "Unread" : "Mark read", symbol: note.isRead ? "envelope.badge" : "envelope.open",
                                        tint: .blue, id: "nai.toggleRead") { assistant.toggleReadCurrent() }
                        SmartPillButton(title: "Open", symbol: "arrow.up.forward.app", tint: .white, id: "nai.open") { assistant.openCurrent() }
                        SmartPillButton(title: "Delete", symbol: "trash", tint: .red, id: "nai.delete") {
                            withAnimation(.smooth) { assistant.deleteCurrent() }
                        }
                    }
                }
                .frame(height: 20)
            }
            .accessibilityIdentifier("nai.reader")
        } else {
            Text("That notification is gone.").font(.system(size: 11)).foregroundStyle(.gray)
        }
    }
}

// MARK: - Settings › AI & Voice

struct NotificationsAISettingsSection: View {
    @Default(.notificationsAIEnabled) private var enabled

    var body: some View {
        Section {
            Toggle("AI in Notifications", isOn: $enabled)
                .onChange(of: enabled) { if !enabled { NotificationAssistant.shared.close() } }
        } header: {
            Text("Notifications")
        } footer: {
            Text("The ✨ AI button in the Notifications tab. Say or type what you want: “summarize everything”, “what did Alex say?”, “read the important ones one by one”, “explain the last one”, “mark all from Amazon as read”, “delete this one”. Showing, marking and deleting work instantly; summaries and explanations use Apple's on-device model. Reading never marks anything read, marking can be undone, and deleting more than one asks first.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
