//
//  AskIslandView.swift
//  Hoverbird · Ask Hoverbird
//
//  What the open island shows for Ask Hoverbird, in place of its section (about 640 × 128 pt):
//  listening (the bird, your words as you say them, and what they'll do), working it out, and the
//  result: done (one line per thing when several were asked), an answer to read (scrolls), a written
//  reply from Hoverbird's AI (shown as it's written, with where it came from and Copy), "did you
//  mean…?" before anything the AI guessed, or suggestions when it didn't understand. Silent: nothing
//  is spoken.
//

import Defaults
import SwiftUI

struct AskIslandView: View {
    @ObservedObject private var ask = AskHoverbird.shared
    @ObservedObject private var voice = VoiceInput.shared

    var body: some View {
        Group {
            switch ask.phase {
            case .idle:
                Color.clear
            case .listening(let handsFree):
                listening(handsFree: handsFree)
            case .thinking(let words):
                thinking(words)
            case .result(let outcome, let heard):
                switch outcome.style {
                case .answer: AskAnswerView(outcome: outcome, heard: heard)
                case .reply: AskReplyView(outcome: outcome)
                case .confirm: confirm(outcome, heard: heard)
                case .unknown: unknown(outcome, heard: heard)
                case .done, .info, .problem: result(outcome, heard: heard)
                case .camera: AskCameraView(heard: heard)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 112, maxHeight: 128, alignment: .topLeading)
        .contentShape(Rectangle())
        .onHover { AskHoverbird.shared.pointerChanged(inside: $0) }
        // Not on each new word of a reply being written: only when the view moves to something new.
        .animation(.smooth(duration: 0.18), value: ask.phaseKey)
    }

    // MARK: Listening

    private func listening(handsFree: Bool) -> some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.cyan.opacity(0.10 + Double(voice.level) * 0.35))
                    .frame(width: 62 + CGFloat(voice.level) * 14, height: 62 + CGFloat(voice.level) * 14)
                HummingbirdView(motion: .flutter(1.2), flutterOnHover: false)
                    .frame(width: 44, height: 44)
            }
            .frame(width: 80, height: 80)
            .animation(.easeOut(duration: 0.12), value: voice.level)
            VStack(alignment: .leading, spacing: 6) {
                Text(handsFree ? "Listening · press Right Option when you're done" : "Listening · let go of Right Option when you're done")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(voice.transcript.isEmpty ? "Say what you'd like…" : voice.transcript)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(voice.transcript.isEmpty ? Color.white.opacity(0.45) : Color.white)
                    .lineLimit(2)
                    .truncationMode(.head)
                if let next = ask.preview {
                    Label(next.title, systemImage: next.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.green)
                        .lineLimit(1)
                        .transition(.opacity)
                }
            }
            Spacer(minLength: 0)
            closeButton
        }
        .padding(.horizontal, 6)
    }

    // MARK: Working it out

    private func thinking(_ words: String) -> some View {
        HStack(spacing: 14) {
            BirdActivityIndicator(size: 26)
                .frame(width: 80)
            VStack(alignment: .leading, spacing: 5) {
                if !words.isEmpty {
                    Text("“\(words)”")
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(2)
                }
                Text(ask.thinkingNote)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            closeButton
        }
        .padding(.horizontal, 6)
    }

    // MARK: Done, info, problem

    private func result(_ outcome: AskOutcome, heard: String) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: outcome.symbol)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(AskStyle.color(for: outcome.style))
                .frame(width: 80)
            VStack(alignment: .leading, spacing: 4) {
                if !heard.isEmpty { heardLine(heard) }
                Text(outcome.title)
                    .font(.system(size: outcome.lines.isEmpty ? 18 : 15, weight: .semibold))
                    .lineLimit(2)
                if !outcome.lines.isEmpty {
                    // Several things at once: one line each.
                    ForEach(outcome.lines.prefix(4)) { line in
                        Label {
                            Text(line.detail.map { "\(line.text) · \($0)" } ?? line.text).lineLimit(1)
                        } icon: {
                            Image(systemName: line.symbol ?? "checkmark").foregroundStyle(AskStyle.color(for: line.tint))
                        }
                        .font(.system(size: 11.5))
                    }
                } else if let detail = outcome.detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(outcome.reportable ? 2 : 3)
                }
                if let id = outcome.reportable ? outcome.report : nil { AskReportRow(id: id).padding(.top, 2) }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                closeButton
                Spacer(minLength: 0)
                ForEach(outcome.buttons) { AskButtonView(button: $0) }
            }
        }
        .padding(.horizontal, 6)
    }

    // MARK: Did you mean…?

    private func confirm(_ outcome: AskOutcome, heard: String) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: outcome.symbol)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.yellow)
                .frame(width: 80)
            VStack(alignment: .leading, spacing: 4) {
                if !heard.isEmpty { heardLine(heard) }
                Text(outcome.title)
                    .font(.system(size: outcome.lines.isEmpty ? 16 : 15, weight: .semibold))
                    .lineLimit(2)
                ForEach(outcome.lines.prefix(4)) { line in
                    Label(line.text, systemImage: line.symbol ?? "circle")
                        .font(.system(size: 11.5))
                        .lineLimit(1)
                }
                if let detail = outcome.detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            VStack(spacing: 8) {
                Button("Do it") { AskHoverbird.shared.confirm() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                Button("Cancel") { AskHoverbird.shared.close() }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
            }
        }
        .padding(.horizontal, 6)
    }

    // MARK: Not understood

    private func unknown(_ outcome: AskOutcome, heard: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: outcome.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(outcome.title)
                    .font(.system(size: 15, weight: .semibold))
                if !heard.isEmpty {
                    Text("“\(heard)”")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                closeButton
            }
            if let detail = outcome.detail {
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                ForEach(Array(outcome.suggestions.enumerated()), id: \.offset) { _, command in
                    AskChip(symbol: command.symbol, title: command.title) {
                        AskHoverbird.shared.perform(.run(command))
                    }
                }
                ForEach(outcome.buttons) { AskButtonView(button: $0) }
            }
            if let id = outcome.reportable ? outcome.report : nil {
                AskReportRow(id: id)
            } else {
                Text("Hold Right Option and say it again, or type it in the Ask field below.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 6)
    }

    // MARK: Pieces

    private func heardLine(_ heard: String) -> some View {
        Text("“\(heard)”")
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
    }

    private var closeButton: some View {
        Button { AskHoverbird.shared.close() } label: {
            Image(systemName: "xmark.circle.fill").font(.system(size: 15))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("Close (Esc)")
    }
}

// MARK: - An answer to read

private struct AskAnswerView: View {
    let outcome: AskOutcome
    let heard: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: outcome.symbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AskStyle.color(for: .answer, symbol: outcome.symbol))
                Text(outcome.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                if let detail = outcome.detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                ForEach(outcome.buttons) { AskButtonView(button: $0) }
                Button { AskHoverbird.shared.close() } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Close (Esc)")
            }
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(outcome.lines) { line in
                        if line.isHeading {
                            Text(line.text.uppercased())
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)
                        } else {
                            AskLineView(line: line)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 6)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 6)
    }
}

// MARK: - A written reply from Hoverbird's AI

private struct AskReplyView: View {
    let outcome: AskOutcome

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 7) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.cyan)
                Text("“\(outcome.title)”")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                if outcome.isStreaming {
                    BirdActivityIndicator(size: 12)
                        .frame(width: 18, height: 14)
                } else if let source = outcome.source {
                    Label(source.label, systemImage: source.symbol)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .help(source == .mac ? "Answered by Apple Intelligence's on-device model, on this Mac"
                                             : "Answered by Apple Intelligence on Apple's Private Cloud Compute")
                }
                ForEach(outcome.buttons) { AskButtonView(button: $0) }
                Button { AskHoverbird.shared.close() } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Close (Esc)")
            }
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(outcome.reply ?? "")
                        .font(.system(size: 14.5))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let caveat = outcome.caveat, !outcome.isStreaming {
                        Label(caveat, systemImage: "info.circle")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let id = outcome.reportable && !outcome.isStreaming ? outcome.report : nil { AskReportRow(id: id) }
                }
                .padding(.trailing, 6)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 6)
    }
}

private struct AskLineView: View {
    let line: AskLine
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let symbol = line.symbol {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(AskStyle.color(for: line.tint))
                    .frame(width: 16)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(line.text)
                    .font(.system(size: 12, weight: line.tint == .important ? .semibold : .regular))
                    .foregroundStyle(line.tint == .dim ? Color.white.opacity(0.6) : Color.white)
                    .lineLimit(1)
                if let detail = line.detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            if let trailing = line.trailing {
                Text(trailing)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(line.tint == .good ? Color.green : Color.gray)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(hovering && line.action != nil ? Color.white.opacity(0.08) : Color.clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if let action = line.action { AskHoverbird.shared.perform(action) } }
        .help(line.action == nil ? "" : "Open")
    }
}

private struct AskButtonView: View {
    let button: AskButton

    var body: some View {
        AskChip(symbol: button.symbol, title: button.title) { AskHoverbird.shared.perform(button.action) }
    }
}

private struct AskChip: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(hovering ? 0.2 : 0.12)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

enum AskStyle {
    static func color(for style: AskOutcome.Style, symbol: String = "") -> Color {
        switch style {
        case .done: return .green
        case .info: return .white
        case .answer: return symbol.contains("exclamationmark") ? .orange : (symbol.contains("badge") ? .orange : .white)
        case .reply: return .cyan
        case .problem: return .orange
        case .confirm: return .yellow
        case .unknown: return .gray
        case .camera: return .white
        }
    }

    static func color(for tint: AskTint) -> Color {
        switch tint {
        case .normal: return .white
        case .important: return .orange
        case .warning: return .orange
        case .good: return .green
        case .dim: return .gray
        }
    }
}
