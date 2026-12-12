//
//  UpdateDetailsView.swift
//  Hoverbird
//
//  Settings › About › Updates, right under "Check for New Releases": what's new in the release on
//  offer (every release since yours), and Update Now just below it — which installs it and restarts
//  (UpdateInstaller: downloaded ready-made, or built from source for a copy you built yourself). While
//  it works it shows each step in the same place; Settings can be closed meanwhile (the update carries
//  on) and opened again from the island, the menu bar or Settings › About.
//
//  (It used to be a separate window. Hoverbird runs without a Dock icon, and that window opened behind
//  other apps or on another Space, so Update Now was nowhere to be seen; Settings brings itself forward.)
//

import AppKit
import Defaults
import SwiftUI

struct UpdateDetailsView: View {
    let release: UpdateChecker.Release
    @ObservedObject private var updates = UpdateChecker.shared
    @ObservedObject private var installer = UpdateInstaller.shared
    @Default(.skippedUpdate) private var skippedUpdate

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Hoverbird \(release.version) is available")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Link("View on GitHub", destination: release.page).font(.system(size: 12))
            }
            Text("What's New").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            ScrollView {
                ReleaseNotesView(markdown: release.notes)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(height: 220)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.1)))
            .accessibilityIdentifier("updates.notes")
            status
            buttons
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var status: some View {
        switch installer.phase {
        case .idle:
            VStack(alignment: .leading, spacing: 4) {
                if updates.availableReplacesChanges {
                    Label("Your build has changes that aren't in this release; updating replaces them.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                switch UpdateInstaller.method {
                case .download:
                    Text("Update Now downloads Hoverbird \(release.version)\(release.zipSize > 0 ? " (\(ByteCountFormatter.string(fromByteCount: Int64(release.zipSize), countStyle: .file)))" : "") from GitHub, checks it's signed with Hoverbird's release key and restarts into it — usually under a minute. Your settings and permissions stay as they are.")
                case .build:
                    Text("You built this copy yourself, so Update Now downloads this release's source, checks it's signed by Hoverbird's developer, builds it on this Mac in the background (a few minutes) and restarts Hoverbird when it's ready.")
                    if !FileManager.default.fileExists(atPath: UpdatePaths.keychain.path) {
                        Text("The first time, macOS asks for your login password once, so later updates keep Hoverbird's permissions.")
                    }
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        case .running, .waitingToRestart:
            UpdateProgressView()
        case .needsTools:
            notice("hammer", .orange,
                   "Building Hoverbird needs Apple's Command Line Tools (a free download from Apple). Install them; the update carries on by itself when they're ready.")
        case .needsSigningFolder:
            notice("signature", .orange,
                   "This Mac has a Hoverbird signing identity, but Hoverbird doesn't know where its password is. Choose the folder you build Hoverbird from (it has a .signing folder) so the update keeps Hoverbird's permissions — or build without it, and grant the permissions again afterwards.")
        case .failed(let step, let message):
            notice("exclamationmark.octagon", .red, "\(step.title) didn't work. \(message)")
        }
    }

    private func notice(_ symbol: String, _ tint: Color, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(tint)
            Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        HStack(spacing: 10) {
            switch installer.phase {
            case .idle:
                if !updates.availableReplacesChanges, skippedUpdate != release.version {
                    Button("Skip This Version") { updates.skip(release) }
                        .help("The island won't offer \(release.version) again; it stays here.")
                }
                Spacer()
                Button("Update Now") { installer.start(release) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("update.now")
            case .running(let step):
                Button("Show Log") { UpdateInstaller.showLog() }
                Spacer()
                Button("Cancel") { installer.cancel() }.disabled(step == .install)
            case .waitingToRestart:
                Button("Show Log") { UpdateInstaller.showLog() }
                Spacer()
                Button("Cancel") { installer.cancel() }
                Button("Restart Now") { installer.restartImmediately() }
                    .buttonStyle(.borderedProminent)
            case .needsTools:
                Spacer()
                Button("Not Now") { installer.reset() }
                Button("Install Command Line Tools") { installer.installDeveloperTools() }
                    .buttonStyle(.borderedProminent)
            case .needsSigningFolder:
                Button("Build Without It") { installer.buildWithoutSigning() }
                Spacer()
                Button("Not Now") { installer.reset() }
                Button("Choose Folder…") { installer.chooseSigningFolder() }
                    .buttonStyle(.borderedProminent)
            case .failed:
                Button("Show Log") { UpdateInstaller.showLog() }
                Spacer()
                Button("Dismiss") { installer.reset() }
                Button("Try Again") { installer.retry() }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}


/// The steps of a running update, ticked off as they finish.
struct UpdateProgressView: View {
    @ObservedObject private var installer = UpdateInstaller.shared

    private var steps: [UpdateInstaller.Step] {
        UpdateInstaller.Step.steps(for: UpdateInstaller.method, settingUpSigning: installer.setsUpSigning)
    }

    private var current: UpdateInstaller.Step {
        switch installer.phase {
        case .running(let step): return step
        default: return .install
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(steps, id: \.self) { step in
                HStack(spacing: 8) {
                    Group {
                        if step < current || isWaiting {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        } else if step == current {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "circle").foregroundStyle(.tertiary)
                        }
                    }
                    .frame(width: 16, height: 16)
                    Text(step.title)
                        .font(.system(size: 12, weight: step == current && !isWaiting ? .semibold : .regular))
                    if step == .build, step == current, let started = installer.buildStarted {
                        Spacer()
                        TimelineView(.periodic(from: started, by: 1)) { context in
                            Text(Self.elapsed(context.date.timeIntervalSince(started)))
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Text(statusLine)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .padding(.leading, 24)
        }
    }

    private var isWaiting: Bool {
        if case .waitingToRestart = installer.phase { return true }
        return false
    }

    private var statusLine: String {
        if case .waitingToRestart(let reason) = installer.phase {
            return "Ready. Hoverbird restarts into the new version when \(reason)."
        }
        if current == .build, installer.detail.hasPrefix("Compiling Hoverbird") {
            return installer.detail + " — the longest part"
        }
        return installer.detail
    }

    static func elapsed(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Release notes as GitHub writes them: headings, bullets (with wrapped lines) and paragraphs,
/// with inline bold, code and links.
struct ReleaseNotesView: View {
    let markdown: String

    enum Block: Equatable {
        case heading(String)
        case bullet(String)
        case paragraph(String)
    }

    var body: some View {
        let blocks = Self.blocks(markdown)
        VStack(alignment: .leading, spacing: 6) {
            if blocks.isEmpty {
                Text("The release notes are on GitHub.").foregroundStyle(.secondary)
            }
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let text):
                    Text(Self.inline(text)).font(.system(size: 13, weight: .semibold)).padding(.top, 4)
                case .bullet(let text):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•").foregroundStyle(.secondary)
                        Text(Self.inline(text))
                    }
                case .paragraph(let text):
                    Text(Self.inline(text))
                }
            }
        }
        .font(.system(size: 12))
        .textSelection(.enabled)
    }

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    /// Splits Markdown into blocks; continuation lines join their bullet or paragraph.
    static func blocks(_ markdown: String) -> [Block] {
        var blocks: [Block] = []
        var open: Block?
        func flush() {
            if let block = open { blocks.append(block) }
            open = nil
        }
        for raw in markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("<!--") {
                flush()
            } else if line.hasPrefix("#") {
                flush()
                let title = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                if !title.isEmpty { blocks.append(.heading(title)) }
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") {
                flush()
                open = .bullet(String(line.dropFirst(2)))
            } else {
                switch open {
                case .bullet(let text): open = .bullet(text + " " + line)
                case .paragraph(let text): open = .paragraph(text + " " + line)
                default: open = .paragraph(line)
                }
            }
            if blocks.count > 300 { break }
        }
        flush()
        return blocks
    }
}
