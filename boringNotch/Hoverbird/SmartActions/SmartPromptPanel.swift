//
//  SmartPromptPanel.swift
//  Hoverbird · Smart Actions
//
//  "Type": a small glass panel under the notch for typing your own instruction (the island never
//  takes the keyboard, so it can't steal focus from your app). Return runs it and the island opens
//  on the result; Esc or a click elsewhere closes it. Same pattern as the Notes panel.
//

import AppKit
import KeyboardShortcuts
import Defaults
import SwiftUI

final class SmartPromptPanelController: NSObject {
    static let shared = SmartPromptPanelController()
    private var panel: SmartPromptPanel?
    private let model = SmartPromptModel()
    private var clickMonitor: Any?
    static let size = NSSize(width: 470, height: 156)

    /// Smart Actions: your own instruction for the text.
    @MainActor
    func show() {
        show(title: "What should Hoverbird do with this text?",
             placeholder: "e.g. turn this into a polite email to my manager",
             preview: SmartActions.shared.source.map { AIFormat.oneLine($0.text, limit: 120) } ?? "") { text in
            SmartActions.shared.submitTyped(text)
        }
    }

    /// The same panel for any AI feature (Notifications' ✨…): its question, an example, and where the text goes.
    @MainActor
    func show(title: String, placeholder: String, preview: String, onSubmit: @escaping @MainActor (String) -> Void) {
        model.title = title
        model.placeholder = placeholder
        model.onSubmit = onSubmit
        if panel == nil {
            let p = SmartPromptPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                                     styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
            p.isFloatingPanel = true
            p.level = .floating
            p.hidesOnDeactivate = false
            p.becomesKeyOnlyIfNeeded = false
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            p.title = "Hoverbird Smart Actions"
            let host = NSHostingView(rootView: SmartPromptView(model: model)
                .frame(width: Self.size.width, height: Self.size.height, alignment: .top))
            host.sizingOptions = []
            host.frame = NSRect(origin: .zero, size: Self.size)
            p.contentView = host
            panel = p
        }
        guard let panel else { return }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens[0]
        panel.setFrame(NSRect(x: screen.frame.midX - Self.size.width / 2, y: screen.visibleFrame.maxY - Self.size.height - 10,
                              width: Self.size.width, height: Self.size.height), display: false)
        NotificationCenter.default.post(name: .islandCloseAll, object: nil)
        model.preview = preview
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.16; panel.animator().alphaValue = 1 }
        model.focusToken += 1
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
                MainActor.assumeIsolated { SmartPromptPanelController.shared.close() }
            }
        }
    }

    @MainActor
    func close() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.14; panel.animator().alphaValue = 0 }) {
            panel.orderOut(nil)
        }
    }
}

final class SmartPromptPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { MainActor.assumeIsolated { SmartPromptPanelController.shared.close() } }
}

final class SmartPromptModel: ObservableObject {
    @Published var focusToken = 0
    @Published var preview = ""
    @Published var title = ""
    @Published var placeholder = ""
    var onSubmit: (@MainActor (String) -> Void)?
}

private struct SmartPromptView: View {
    @ObservedObject var model: SmartPromptModel
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(model.title, systemImage: "sparkles").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { SmartPromptPanelController.shared.close() } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 15)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Close (Esc)")
            }
            if !model.preview.isEmpty {
                Text(model.preview).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            TextField(model.placeholder, text: $draft)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(submit)
            HStack {
                Text("Return to run · Esc to close").font(.system(size: 10.5)).foregroundStyle(.tertiary)
                Spacer()
                Button("Run", action: submit).keyboardShortcut(.defaultAction).disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.ultraThinMaterial))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 0.6))
        .padding(6)
        .preferredColorScheme(.dark)
        .onChange(of: model.focusToken) { focused = true }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { focused = true } }
    }

    private func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        SmartPromptPanelController.shared.close()
        MainActor.assumeIsolated { model.onSubmit?(text) }
    }
}

// MARK: - Settings › AI & Voice › Smart Actions

struct SmartActionsSettingsSection: View {
    @Default(.smartActionsEnabled) private var enabled

    var body: some View {
        Section {
            Toggle("Smart Actions", isOn: $enabled)
            KeyboardShortcuts.Recorder("Ask about a screen area:", name: .smartActionsScreen)
                .disabled(!enabled)
            KeyboardShortcuts.Recorder("Hold to talk about what you copied:", name: .smartActionsTalk)
                .disabled(!enabled)
        } header: {
            Text("Smart Actions")
        } footer: {
            Text("Summarize, explain, translate or rewrite text you copied or picked on screen, or pull out its to-dos and dates. Use the ✨ button on a Clipboard card, Capture › Ask about Screen, or hold ⌃⌥T and say what to do (“translate this to Hindi”, “make it a polite email”). Translate uses Apple's on-device translator: download a language once in System Settings › General › Language & Region › Translation Languages.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of: enabled) { SmartActions.updateShortcuts() }
    }
}

extension SmartActions {
    /// The shortcuts only hold their keys while Smart Actions is on.
    static func updateShortcuts() {
        let names: [KeyboardShortcuts.Name] = [.smartActionsScreen, .smartActionsTalk]
        if isAvailable { KeyboardShortcuts.enable(names) } else { KeyboardShortcuts.disable(names) }
    }

    static func registerShortcuts() {
        KeyboardShortcuts.onKeyDown(for: .smartActionsScreen) {
            guard SmartActions.isAvailable else { return }
            ScreenTools.askAboutScreen()
        }
        KeyboardShortcuts.onKeyDown(for: .smartActionsTalk) { SmartActions.shared.holdToTalkBegan() }
        KeyboardShortcuts.onKeyUp(for: .smartActionsTalk) { SmartActions.shared.holdToTalkEnded() }
        updateShortcuts()
    }
}
