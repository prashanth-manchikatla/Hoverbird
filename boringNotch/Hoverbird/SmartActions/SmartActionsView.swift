//
//  SmartActionsView.swift
//  Hoverbird · Smart Actions
//
//  The island view (inside the Clipboard tab while a piece of text is open):
//   ‹  Copied text · 342 words · "first line…"                         [🎙 Say] [⌨ Type] [×]
//   [Summarize] [Explain] [Translate ›] [Rewrite ›] [To-dos & dates]
//   ┌ result, streaming in ─────────────────────────────────────────────────────────────┐
//   └ [Copy] [Paste] [Read aloud] [Save to Notes]                                        ┘
//

import Defaults
import SwiftUI

struct SmartActionsView: View {
    @ObservedObject private var smart = SmartActions.shared
    @ObservedObject private var voice = VoiceInput.shared
    @Default(.voiceEnabled) private var voiceEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            header
            choices
            SmartResultCard()
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("smart.view")
    }

    @ViewBuilder
    private var header: some View {
        if let source = smart.source {
            HStack(spacing: 6) {
                SmartIconButton(symbol: "chevron.left", help: smart.action != nil || smart.picker != nil ? "Back" : "Back to Clipboard", id: "smart.back") {
                    withAnimation(.snappy) { smart.back() }
                }
                Image(systemName: source.symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(.gray)
                Text(source.label).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.88))
                if source.words > 0 {
                    Text("· \(source.words.formatted()) word\(source.words == 1 ? "" : "s")")
                        .font(.system(size: 10.5, weight: .medium)).foregroundStyle(.gray)
                }
                Text(AIFormat.oneLine(source.text, limit: 90))
                    .font(.system(size: 10.5)).foregroundStyle(.gray.opacity(0.85))
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 6)
                if voiceEnabled {
                    SmartPillButton(title: smart.isListening ? "Done" : "Say", symbol: smart.isListening ? "stop.fill" : "mic.fill",
                                    tint: smart.isListening ? .red : .white, help: "Say what to do with this text (or hold ⌃⌥T)",
                                    id: "smart.say") { smart.toggleVoice() }
                        .disabled(source.text.isEmpty)
                }
                SmartPillButton(title: "Type", symbol: "keyboard", tint: .white, help: "Type what to do with this text", id: "smart.type") {
                    smart.openTyping()
                }
                .disabled(source.text.isEmpty)
                SmartIconButton(symbol: "xmark", help: "Close", id: "smart.close") {
                    withAnimation(.snappy) { smart.close() }
                }
            }
            .frame(height: 22)
        }
    }

    @ViewBuilder
    private var choices: some View {
        HStack(spacing: 5) {
            switch smart.picker {
            case .translate?:
                Text("Into").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.gray)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(smart.translateChoices, id: \.self) { code in
                            SmartChip(title: SmartLanguages.name(of: code), symbol: nil,
                                      selected: smart.action == .translate(code), id: "smart.lang.\(code)") {
                                smart.run(.translate(code))
                            }
                        }
                    }
                }
            case .rewrite?:
                ForEach(RewriteStyle.allCases, id: \.self) { style in
                    SmartChip(title: style.label, symbol: style.symbol, selected: smart.action == .rewrite(style), id: "smart.rewrite.\(style.rawValue)") {
                        smart.run(.rewrite(style))
                    }
                }
                Spacer(minLength: 0)
            case nil:
                SmartChip(title: "Summarize", symbol: "text.redaction", selected: smart.action == .summarize, id: "smart.summarize") {
                    smart.run(.summarize)
                }
                SmartChip(title: "Explain", symbol: "lightbulb", selected: smart.action == .explain, id: "smart.explain") {
                    smart.run(.explain)
                }
                SmartChip(title: "Translate", symbol: "character.bubble", selected: isTranslate, more: true, id: "smart.translate") {
                    withAnimation(.snappy) { smart.picker = .translate }
                }
                SmartChip(title: "Rewrite", symbol: "pencil.line", selected: isRewrite, more: true, id: "smart.rewrite") {
                    withAnimation(.snappy) { smart.picker = .rewrite }
                }
                SmartChip(title: "To-dos & dates", symbol: "checklist", selected: smart.action == .extract, id: "smart.extract") {
                    smart.run(.extract)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 24)
        .disabled(smart.source?.text.isEmpty ?? true)
    }

    private var isTranslate: Bool {
        if case .translate? = smart.action { return true }
        return false
    }

    private var isRewrite: Bool {
        if case .rewrite? = smart.action { return true }
        return false
    }
}

private struct SmartResultCard: View {
    @ObservedObject private var smart = SmartActions.shared
    @ObservedObject private var voice = VoiceInput.shared
    @ObservedObject private var ai = HoverbirdAI.shared
    @ObservedObject private var speaker = VoiceOutput.shared
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if smart.phase == .done { buttons }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.06)))
    }

    @ViewBuilder
    private var content: some View {
        switch smart.phase {
        case .choosing:
            VStack(alignment: .leading, spacing: 4) {
                Text("Pick an action, or press **Say** and tell Hoverbird what to do: “make this a polite email”, “translate it to Hindi”, “what does this error mean?”")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                if !ai.isReady {
                    Label(ai.status == .appleIntelligenceOff ? "Apple Intelligence is off, so only Translate works for now." : "\(ai.status.title): only Translate works for now.",
                          systemImage: "exclamationmark.circle")
                        .font(.system(size: 10.5, weight: .medium)).foregroundStyle(.orange)
                }
            }
        case .listening:
            HStack(alignment: .top, spacing: 9) {
                VoiceLevelBars(level: voice.level, tint: .red)
                    .frame(width: 26, height: 16)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(voice.transcript.isEmpty ? "Listening… say what to do with this text." : "“\(voice.transcript)”")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                    Text("Pause when you're done, or press Done.").font(.system(size: 10)).foregroundStyle(.gray)
                }
            }
            .accessibilityIdentifier("smart.listening")
        case .working(let label):
            if smart.output.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(.white)
                    Text(label).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                }
                .accessibilityIdentifier("smart.working")
            } else {
                resultText
            }
        case .done:
            resultText
        case .failed(let message, let fix):
            VStack(alignment: .leading, spacing: 6) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("smart.error")
                if let fix {
                    SmartPillButton(title: fixTitle(fix), symbol: "gearshape", tint: .white, help: "", id: "smart.fix") { smart.fix(fix) }
                }
            }
        }
    }

    private var resultText: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 4) {
                if let action = smart.action {
                    HStack(spacing: 4) {
                        Image(systemName: action.symbol).font(.system(size: 9.5, weight: .bold))
                        Text(action.title).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                        if smart.phase.isWorking { ProgressView().controlSize(.mini).tint(.white).padding(.leading, 2) }
                        if let note = smart.note {
                            Text("· \(note)").font(.system(size: 10)).lineLimit(1)
                        }
                    }
                    .foregroundStyle(.gray)
                }
                Text(smart.output)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.95))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("smart.output")
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 5) {
            SmartPillButton(title: copied ? "Copied" : "Copy", symbol: copied ? "checkmark" : "doc.on.doc", tint: copied ? .green : .white,
                            help: "Copy the result", id: "smart.copy") {
                smart.copyResult()
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
            }
            SmartPillButton(title: "Paste", symbol: "arrow.down.doc", tint: .white, help: "Paste the result into the app you were using", id: "smart.paste") {
                smart.pasteResult()
            }
            SmartPillButton(title: speaker.isSpeaking ? "Stop" : "Read aloud", symbol: speaker.isSpeaking ? "stop.fill" : "speaker.wave.2",
                            tint: .white, help: "Read the result aloud", id: "smart.read") { smart.toggleReadAloud() }
            if let todos = smart.extraction?.todos, !todos.isEmpty {
                SmartPillButton(title: smart.addedTodos ? "Added" : "Add \(todos.count) to-do\(todos.count == 1 ? "" : "s")",
                                symbol: smart.addedTodos ? "checkmark" : "plus", tint: smart.addedTodos ? .green : .yellow,
                                help: "Add these to-dos to Hoverbird Notes", id: "smart.addTodos") { smart.addTodos() }
            } else {
                SmartPillButton(title: smart.savedToNotes ? "Saved" : "Save to Notes", symbol: smart.savedToNotes ? "checkmark" : "note.text.badge.plus",
                                tint: smart.savedToNotes ? .green : .white, help: "Add the result to your note in Hoverbird Notes",
                                id: "smart.save") { smart.saveToNotes() }
            }
            Spacer(minLength: 0)
        }
        .frame(height: 22)
    }

    private func fixTitle(_ fix: SmartFix) -> String {
        switch fix {
        case .downloadLanguage: return "Open Translation Languages"
        case .appleIntelligence: return "Open Apple Intelligence Settings"
        case .microphone: return "Open Microphone Settings"
        }
    }
}

// MARK: - Small controls

struct SmartChip: View {
    let title: String
    let symbol: String?
    var selected = false
    var more = false
    var id = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
                Text(title).font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
                if more { Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).opacity(0.7) }
            }
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(Capsule().fill(Color.white.opacity(selected ? 0.22 : (hovering ? 0.14 : 0.07))))
            .foregroundStyle(selected ? .white : .white.opacity(0.85))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .accessibilityIdentifier(id)
    }
}

struct SmartPillButton: View {
    let title: String
    let symbol: String
    var tint: Color = .white
    var help: String = ""
    var id = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 9.5, weight: .bold))
                Text(title).font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(Color.white.opacity(hovering ? 0.18 : 0.1)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .help(help)
        .accessibilityIdentifier(id)
    }
}

struct SmartIconButton: View {
    let symbol: String
    var help: String = ""
    var id = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.white.opacity(0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityIdentifier(id)
    }
}
