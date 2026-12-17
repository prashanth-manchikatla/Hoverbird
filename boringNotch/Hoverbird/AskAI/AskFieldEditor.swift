//
//  AskFieldEditor.swift
//  Hoverbird · Ask Hoverbird
//
//  Typing in the Ask field at the bottom of Home, right in the island. Ask never opens a box, window or
//  tab of its own: everything happens in the island. The island's window never takes the keyboard (so
//  clicking its buttons can't take your app's keyboard focus), so while you type a see-through layer the
//  exact size of the field lies on it and takes the keys: nothing new appears, your words and the caret
//  show in the field. On its right it says what Return will do ("↩ Start a 10 min timer") and shows an
//  example Tab fills in (↑↓ show another). Return asks and the answer shows in the island; Esc or a click
//  anywhere else stops typing, and the keyboard goes straight back to the app you were in.
//

import AppKit
import Defaults
import SwiftUI

/// What's typed in the field, and what the field says about it.
@MainActor
final class AskFieldModel: ObservableObject {
    @Published var draft = "" { didSet { if draft != oldValue { refresh() } } }
    /// What Return does with what's typed ("Start a 10 min timer", "Ask Hoverbird"); nil while it's empty.
    @Published private(set) var returnHint: String?
    /// Examples that go with what's typed: Tab fills in the one shown, ↑↓ show another.
    @Published private(set) var examples: [String] = []
    @Published private(set) var selected = 0
    @Published var focusToken = 0
    /// The caret moves to the end after an example is filled in.
    @Published private(set) var fillToken = 0

    init() { refresh() }

    /// The example Tab fills in.
    var example: String? { examples.indices.contains(selected) ? examples[selected] : nil }

    func refresh() {
        let hints = Self.hints(for: draft)
        if hints.returnHint != returnHint { returnHint = hints.returnHint }
        if hints.examples != examples { examples = hints.examples }
        if selected != 0 { selected = 0 }
        AskPresence.shared.draftChanged(empty: draft.isEmpty)
    }

    /// What the field says for `draft`: what Return does (one request, several at once, or a question for
    /// Hoverbird's AI), and the examples that go with it.
    nonisolated static func hints(for draft: String) -> (returnHint: String?, examples: [String]) {
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        var returnHint: String?
        if !typed.isEmpty {
            if let several = AskBrain.compound(typed), several.count > 1 {
                returnHint = "\(several[0].title) + \(several.count - 1) more"
            } else {
                returnHint = AskParser.parse(typed)?.title ?? "Ask Hoverbird"
            }
        }
        let examples = AskCatalog.matches(typed, limit: 4).map(\.phrase)
            .filter { $0.caseInsensitiveCompare(typed) != .orderedSame }
        return (returnHint, examples)
    }

    func move(_ step: Int) {
        guard !examples.isEmpty else { return }
        selected = (selected + step + examples.count) % examples.count
    }

    /// Return: does or asks what's typed (nothing while it's empty).
    func submit() {
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        AskHoverbird.shared.submit(typed)
    }

    /// Tab: fills in the example shown.
    func complete() {
        guard let example else { return }
        draft = example
        fillToken += 1
    }

    func clear() {
        if !draft.isEmpty { draft = "" }
    }
}

@MainActor
final class AskFieldEditor: NSObject {
    static let shared = AskFieldEditor()
    private var panel: AskFieldPanel?
    private let model = AskFieldModel()
    private var monitors: [Any] = []

    var isShowing: Bool { panel?.isVisible ?? false }

    /// The event happened in the field's text layer (Esc there stops typing, not the island's answer).
    func isEditor(windowNumber: Int) -> Bool {
        guard let panel, panel.isVisible else { return false }
        return panel.windowNumber == windowNumber
    }

    /// The text layer, for checks (where it is, whether it has the keyboard).
    var window: NSWindow? { panel }

    /// The caret goes in the field. `field`: the field's capsule on screen (you clicked it); nil: the island
    /// is still opening on Home. Either way the layer takes the keys at once, so nothing you type goes to the
    /// app you were in, and it moves with the field while the island opens or grows (the field moves with
    /// it). It shows after `revealAfter`, once the island is there.
    func show(over field: NSRect?, revealAfter: TimeInterval) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // Hidden from screen recordings when the island is (Settings › Island).
        panel.sharingType = Defaults[.hideFromScreenRecording] ? .none : .readWrite
        model.clear()
        let now = Date()
        revealAt = now.addingTimeInterval(revealAfter)
        giveUpAt = now.addingTimeInterval(Self.fieldWait)
        stillSince = now
        isRevealed = false
        panel.alphaValue = 0
        if let field { panel.setFrame(field, display: false) }
        // A non-activating panel: it takes the keys without bringing Hoverbird forward.
        panel.makeKeyAndOrderFront(nil)
        model.focusToken += 1
        installMonitors()
        follow()
        startFollowing()
    }

    /// Typing stops: the layer goes, and macOS gives the keyboard back to the app you were in.
    /// `keepIsland`: it stopped inside the island (a click on it), so an island that opened only for
    /// typing stays open; Esc or a click in another app closes that island again.
    func close(keepIsland: Bool = false) {
        stopFollowing()
        removeMonitors()
        panel?.orderOut(nil)
        isRevealed = false
        model.clear()
        AskHoverbird.shared.typingEnded(keepIsland: keepIsland)
    }

    // MARK: Staying on the field

    /// No field after this long: the island didn't open on Home (the Mac locked, a full-screen app keeps
    /// it hidden…), so typing stops.
    static let fieldWait: TimeInterval = 1.5
    /// The layer stops following once the field has stood still this long.
    static let settle: TimeInterval = 0.6

    private var link: CADisplayLink?
    private var revealAt = Date.distantPast
    private var giveUpAt = Date.distantFuture
    private var stillSince = Date()
    /// What you type shows (until then the layer takes the keys, unseen).
    private(set) var isRevealed = false

    private func startFollowing() {
        guard link == nil, let view = panel?.contentView else { return }
        let link = view.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stopFollowing() {
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ link: CADisplayLink) { follow() }

    /// Once a frame while the island settles: the layer lies on the field wherever it is now, shows when
    /// it's time, and stops following once the field stands still.
    private func follow() {
        guard let panel, panel.isVisible else { stopFollowing(); return }
        let now = Date()
        guard let field = AskPresence.shared.fieldFrame() else {
            if !isRevealed, now >= giveUpAt { close(keepIsland: true) }
            else if isRevealed, now.timeIntervalSince(stillSince) >= Self.settle { stopFollowing() }
            return
        }
        if !AskHoverbird.sameFrame(panel.frame, field) {
            panel.setFrame(field, display: true)
            stillSince = now
        }
        if !isRevealed, now >= revealAt {
            isRevealed = true
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                panel.animator().alphaValue = 1
            }
        }
        if isRevealed, now.timeIntervalSince(stillSince) >= Self.settle { stopFollowing() }
    }

    /// After an example is filled in, the caret goes after it (rather than everything being selected).
    fileprivate func moveCaretToEnd() {
        guard let editor = panel?.firstResponder as? NSTextView else { return }
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
    }

    private func makePanel() -> AskFieldPanel {
        let p = AskFieldPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 28),
                              styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        // Over the island, which sits above the menu bar.
        p.level = .popUpMenu
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isMovable = false
        p.isReleasedWhenClosed = false
        p.appearance = NSAppearance(named: .darkAqua)
        // Wherever the island is: every desktop, and over full-screen apps.
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.title = "Ask Hoverbird"
        let host = NSHostingView(rootView: AskFieldEditorView(model: model))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: p.frame.size)
        host.autoresizingMask = [.width, .height]
        p.contentView = host
        return p
    }

    private func installMonitors() {
        guard monitors.isEmpty else { return }
        // A click in another app stops typing (clicks on the field itself are local events).
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { _ in
            MainActor.assumeIsolated { AskFieldEditor.shared.close() }
        }) {
            monitors.append(global)
        }
        // …and so does a click anywhere else in Hoverbird (the island around the field, Settings).
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { event in
            let windowNumber = event.windowNumber
            MainActor.assumeIsolated {
                let editor = AskFieldEditor.shared
                if !editor.isEditor(windowNumber: windowNumber) { editor.close(keepIsland: true) }
            }
            return event
        }) {
            monitors.append(local)
        }
        // ↑ ↓ show another example, Tab fills it in, Esc stops typing.
        if let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
            let code = event.keyCode
            let windowNumber = event.windowNumber
            let handled = MainActor.assumeIsolated { () -> Bool in
                let editor = AskFieldEditor.shared
                guard let panel = editor.panel, panel.isKeyWindow, panel.windowNumber == windowNumber else { return false }
                switch code {
                case 126: editor.model.move(-1); return true
                case 125: editor.model.move(1); return true
                case 48: editor.model.complete(); return true
                case 53: editor.close(); return true
                default: return false
                }
            }
            return handled ? nil : event
        }) {
            monitors.append(keys)
        }
    }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }
}

/// The text layer on the field. Borderless panels don't take the keyboard by default; this one must,
/// without making Hoverbird the active app.
final class AskFieldPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { MainActor.assumeIsolated { AskFieldEditor.shared.close() } }
}

/// Only what you type, the caret, and the hints: the field itself (its capsule and magnifier) is the
/// island's, underneath, so this lines up with it exactly (AskHomeField's measurements).
private struct AskFieldEditorView: View {
    @ObservedObject var model: AskFieldModel
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: AskHomeField.spacing) {
            // The island's magnifier shows through here.
            Color.clear.frame(width: AskHomeField.iconWidth)
            TextField("", text: $model.draft)
                .textFieldStyle(.plain)
                .font(.system(size: AskHomeField.fontSize))
                .foregroundStyle(Color.white.opacity(0.95))
                .focused($focused)
                .onSubmit { model.submit() }
                .accessibilityLabel("Ask Hoverbird")
                .frame(maxWidth: .infinity)
            hints
        }
        .padding(.horizontal, AskHomeField.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Nearly clear, but it makes the whole field take clicks (macOS skips fully clear pixels).
        .background(Capsule(style: .continuous).fill(Color.black.opacity(0.01)))
        .modifier(IslandTextShadow(isOpen: true))
        .preferredColorScheme(.dark)
        .onChange(of: model.focusToken) { focused = true }
        .onChange(of: model.fillToken) { DispatchQueue.main.async { AskFieldEditor.shared.moveCaretToEnd() } }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true } }
    }

    private var hints: some View {
        HStack(spacing: 10) {
            if let example = model.example {
                (Text(Image(systemName: "arrow.right.to.line")) + Text(" " + example))
                    .foregroundStyle(Color.white.opacity(0.34))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if let hint = model.returnHint {
                (Text(Image(systemName: "return")) + Text(" " + hint))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
            }
        }
        .font(.system(size: 10.5, weight: .medium))
        .frame(maxWidth: 320, alignment: .trailing)
    }
}
