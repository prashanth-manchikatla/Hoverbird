//
//  UpdateWindow.swift
//  Hoverbird
//
//  The update window: what's new in the release, and Update Now — which installs it and restarts
//  (UpdateInstaller: downloaded ready-made, or built from source for a copy you built yourself) — or
//  Later (offered again in three days) / Skip This Version. While it works it shows each step; it can be
//  closed meanwhile (the update carries on) and opened again from Settings › About or the menu bar.
//

import AppKit
import SwiftUI

@MainActor
enum UpdateWindow {
    private static var window: NSWindow?

    static func show() {
        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 600),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Update Hoverbird"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.identifier = NSUserInterfaceItemIdentifier("UpdateWindow")
        window.contentView = NSHostingView(rootView: UpdateView { UpdateWindow.close() })
        window.center()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    static func close() {
        window?.close()
        window = nil
    }
}

struct UpdateView: View {
    let close: () -> Void
    @ObservedObject private var updates = UpdateChecker.shared
    @ObservedObject private var installer = UpdateInstaller.shared

    /// The release being installed, else the one on offer.
    private var release: UpdateChecker.Release? { installer.release.flatMap { installer.phase == .idle ? nil : $0 } ?? updates.available }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if let release {
                notes(release)
                status(release)
                buttons(release)
            } else {
                Text("You have the latest version of Hoverbird.")
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                HStack {
                    Spacer()
                    Button("Close", action: close).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 34)
        .padding(.bottom, 20)
        .frame(width: 520, height: 600)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 60, height: 60)
            VStack(alignment: .leading, spacing: 3) {
                Text(release == nil ? "Hoverbird is up to date" : "A new version of Hoverbird is available")
                    .font(.system(size: 17, weight: .semibold))
                if let release {
                    Text("Hoverbird \(release.version) · you have \(UpdateChecker.currentDescription)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private func notes(_ release: UpdateChecker.Release) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("What's New").font(.system(size: 13, weight: .semibold))
                Spacer()
                Link("View on GitHub", destination: release.page).font(.system(size: 12))
            }
            ScrollView {
                ReleaseNotesView(markdown: release.notes)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.1)))
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private func status(_ release: UpdateChecker.Release) -> some View {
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
    private func buttons(_ release: UpdateChecker.Release) -> some View {
        HStack(spacing: 10) {
            switch installer.phase {
            case .idle:
                if !updates.availableReplacesChanges {
                    Button("Skip This Version") {
                        updates.skip(release)
                        close()
                    }
                    .help("The island won't offer \(release.version) again; Settings › About still has it.")
                }
                Spacer()
                Button("Later") {
                    updates.later()
                    close()
                }
                .keyboardShortcut(.cancelAction)
                .help("Reminds you again in three days")
                Button("Update Now") { installer.start(release) }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("update.now")
            case .running(let step):
                Button("Show Log") { UpdateInstaller.showLog() }
                Spacer()
                Button("Cancel") { installer.cancel() }.disabled(step == .install)
                Button("Hide", action: close)
                    .keyboardShortcut(.defaultAction)
                    .help("The update carries on; Settings › About shows it.")
            case .waitingToRestart:
                Button("Show Log") { UpdateInstaller.showLog() }
                Spacer()
                Button("Cancel") { installer.cancel() }
                Button("Restart Now") { installer.restartImmediately() }.keyboardShortcut(.defaultAction)
            case .needsTools:
                Spacer()
                Button("Later") {
                    installer.reset()
                    close()
                }
                Button("Install Command Line Tools") { installer.installDeveloperTools() }.keyboardShortcut(.defaultAction)
            case .needsSigningFolder:
                Button("Build Without It") { installer.buildWithoutSigning() }
                Spacer()
                Button("Later") {
                    installer.reset()
                    close()
                }
                Button("Choose Folder…") { installer.chooseSigningFolder() }.keyboardShortcut(.defaultAction)
            case .failed:
                Button("Show Log") { UpdateInstaller.showLog() }
                Spacer()
                Button("Close") {
                    installer.reset()
                    close()
                }
                Button("Try Again") { installer.retry() }.keyboardShortcut(.defaultAction)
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
