//
//  AskHomeField.swift
//  Hoverbird · Ask Hoverbird
//
//  The Ask field at the bottom of Home, under the player. Home grows by the field's row
//  (askHomeFieldRowHeight, sizing/matters.swift), so the player, its controls and its card keep their
//  size and place; other sections keep their height. Click it and type right there: the caret and your
//  words show in the field (AskFieldEditor lies on it while you type), and the answer shows in the island.
//  A tap of Right Option puts the caret here too. Settings › AI & Voice › Ask
//  Hoverbird can hide the field; it still shows while you type.
//

import AppKit
import Defaults
import SwiftUI

extension Defaults.Keys {
    /// The Ask field at the bottom of Home.
    static let askHomeField = Key<Bool>("askHomeField", default: true)
}

struct AskHomeField: View {
    /// The field's measurements, which the text layer (AskFieldEditor) lines up with.
    static let inset: CGFloat = 12
    static let iconWidth: CGFloat = 16
    static let spacing: CGFloat = 8
    static let fontSize: CGFloat = 12.5

    /// Shown (and Home taller) while Ask Hoverbird is on and the Mac isn't locked: when Settings shows the
    /// field, or while you type (also after a tap of Right Option).
    @MainActor static var isShown: Bool {
        let presence = AskPresence.shared
        return Defaults[.askHoverbirdEnabled] && (Defaults[.askHomeField] || presence.typing)
            && !IslandLockScreen.shared.isLocked
    }

    @ObservedObject private var ask = AskPresence.shared
    @Default(.askVoiceKeyEnabled) private var voiceKey
    @Default(.voiceEnabled) private var voiceEnabled
    @State private var hovering = false
    @State private var anchor = AskAnchor()

    var body: some View {
        let typing = ask.typing
        Button {
            AskHoverbird.shared.startTyping(over: anchor.screenFrame)
        } label: {
            HStack(spacing: Self.spacing) {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: Self.iconWidth)
                    .foregroundStyle(Color.white.opacity(typing || hovering ? 0.85 : 0.5))
                // While you type, your words show here instead (from the text layer on top).
                Text("Ask Hoverbird anything…")
                    .font(.system(size: Self.fontSize))
                    .lineLimit(1)
                    .foregroundStyle(Color.white.opacity(hovering && !typing ? 0.85 : 0.5))
                    .opacity(typing && !ask.draftEmpty ? 0 : 1)
                Spacer(minLength: 8)
                if voiceKey && voiceEnabled && !typing {
                    Label("Hold Right ⌥ to talk", systemImage: "mic.fill")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.35))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, Self.inset)
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background(Capsule(style: .continuous).fill(Color.white.opacity(typing || hovering ? 0.13 : 0.08)))
            .overlay(Capsule(style: .continuous)
                .stroke(Color.white.opacity(typing ? 0.3 : (hovering ? 0.24 : 0.12)), lineWidth: typing ? 0.8 : 0.6))
            .background(AskAnchorView(anchor: anchor))
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .onAppear { AskPresence.shared.register(anchor) }
        .help("Ask Hoverbird: type what you'd like, or hold Right Option and say it")
        .accessibilityLabel("Ask Hoverbird")
        .frame(height: askHomeFieldRowHeight, alignment: .bottom)
    }
}

/// Where a view is on screen, read when it's needed (no state changes while laying out).
@MainActor
final class AskAnchor {
    fileprivate weak var view: NSView?

    var screenFrame: NSRect? {
        guard let view, let window = view.window else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }
}

private struct AskAnchorView: NSViewRepresentable {
    let anchor: AskAnchor

    func makeNSView(context: Context) -> NSView {
        let view = AskAnchorNSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        anchor.view = nsView
    }
}

/// Takes no clicks: the field (a button) above it does.
private final class AskAnchorNSView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
