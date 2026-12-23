//
//  AskHoverbird.swift
//  Hoverbird · Ask Hoverbird
//
//  Puts Ask Hoverbird together. Everything happens in the island: Ask never opens a box, window or tab
//  of its own.
//  - the Right Option key (AskKey) and typing in the Ask field at the bottom of Home (AskHomeField,
//    AskFieldEditor): click the field, or tap the key, to put the caret there. Ask lives in Home: there's
//    no Ask button or section anywhere else, and answers show in Home too
//  - listening (VoiceInput, owner "askHoverbird"), silent: nothing is ever spoken back
//  - understanding, fastest first: a "yes" / "no" to "Did you mean…?"; several requests in one sentence
//    (AskBrain.compound); AskParser's word rules (instant); questions about notifications and messages go
//    to the Notifications AI (NotificationAssistant); then Hoverbird's AI (AskBrain, on Apple's
//    on-device model), which decides what the request is: something for Hoverbird to do (it asks before
//    a guess that changes something), something to chat about (answered on the Mac, shown as it's
//    written), or a question of fact (Apple Intelligence's cloud model through AskCloud when it's set up,
//    else answered on the Mac)
//  - doing it (AskRunner) and showing the result in Home (AskIslandView, in place of Home's cards; from
//    another section the island switches to Home for it), which steps aside by itself: done → closes (or
//    goes back to the section you were on); answers stay while you read them;
//    Esc closes it. The last few questions are remembered for five minutes, so "and tomorrow?" works.
//

import AppKit
import Combine
import Defaults
import SwiftUI

/// What the island itself needs from Ask Hoverbird: whether the Ask view shows, and the Ask field at the
/// bottom of Home (typing in it, or about to). ContentView and the field watch only this, so the island
/// doesn't redraw with each word of an answer being written (AskIslandView does).
@MainActor
final class AskPresence: ObservableObject {
    static let shared = AskPresence()
    /// Home shows the Ask view instead of its cards.
    @Published fileprivate(set) var presenting = false
    /// You're typing in Home's Ask field (AskFieldEditor lies on it); Home shows the field even when
    /// Settings hides it.
    @Published fileprivate(set) var typing = false
    /// Nothing typed yet: the field still shows its placeholder.
    @Published private(set) var draftEmpty = true
    /// What's typed, shown by the field itself when the text layer on it can't be seen there (AskFieldEditor
    /// checks); nil while the text layer shows it, as it should.
    @Published private(set) var fieldText: String?
    /// Each Home field on screen (one per island), to put the caret in.
    private var anchors: [WeakAnchor] = []

    private init() {}

    func draftChanged(empty: Bool) {
        if draftEmpty != empty { draftEmpty = empty }
    }

    func setFieldText(_ text: String?) {
        if fieldText != text { fieldText = text }
    }

    func register(_ anchor: AskAnchor) {
        anchors.removeAll { $0.anchor == nil || $0.anchor === anchor }
        anchors.append(WeakAnchor(anchor: anchor))
    }

    /// Where a Home field is on screen (the one on the pointer's screen first), if one shows.
    func fieldFrame() -> NSRect? {
        let frames = anchors.compactMap { $0.anchor?.shownScreenFrame }.filter { $0.width > 60 && $0.height > 10 }
        if let screen = NSScreen.underPointer, let here = frames.first(where: { screen.frame.intersects($0) }) { return here }
        return frames.first
    }

    private struct WeakAnchor {
        weak var anchor: AskAnchor?
    }
}

@MainActor
final class AskHoverbird: ObservableObject {
    static let shared = AskHoverbird()
    static let voiceOwner = "askHoverbird"
    /// An answer nobody looked at closes after this long.
    static let unreadAnswerTimeout: Double = 25
    /// Earlier questions count for this long ("and tomorrow?").
    static let conversationMemory: TimeInterval = 300
    /// A spoken or typed "yes" still answers "Did you mean…?" for this long.
    static let confirmWindow: TimeInterval = 90
    static let workingOut = "Working it out…"

    enum Phase: Equatable {
        case idle
        /// Listening; `handsFree` = started with two presses (ends with one more press).
        case listening(handsFree: Bool)
        /// Working out what to do with these words.
        case thinking(String)
        /// What happened, or the answer, and what was heard or typed.
        case result(AskOutcome, heard: String)
    }

    @Published private(set) var phase: Phase = .idle {
        didSet { updateLock() }
    }
    /// Home shows the Ask view instead of its cards.
    @Published private(set) var presenting = false {
        didSet {
            guard presenting != oldValue else { return }
            if !presenting { sectionBefore = nil }
            AskPresence.shared.presenting = presenting
            if presenting { installEscape() } else { removeEscape() }
            updateLock()
        }
    }
    /// While listening: what the words so far would do, so you know before you let go.
    @Published private(set) var preview: AskCommand?
    /// What the bird is doing while it works ("Thinking…", "Asking Apple Intelligence…").
    @Published private(set) var thinkingNote = AskHoverbird.workingOut
    /// You're typing in Home's Ask field: the island stays open around it.
    @Published private(set) var typing = false {
        didSet {
            guard typing != oldValue else { return }
            AskPresence.shared.typing = typing
            updateLock()
        }
    }

    private let key = AskKey()
    private var started = false
    /// The microphone is on for Ask (maybe quietly: armed, not shown yet).
    private var micOn = false
    private var quiet = false
    private var voiceProblem: String?
    private var releaseRequested = false
    private var generation = 0
    /// Each request (typed, spoken or a button) gets a number; closing or asking again makes older ones stale,
    /// so a slow answer never pops up after you closed it or moved on.
    private var request = 0
    private var openIslands = Set<String>()
    private var islandWasOpen = false
    /// The section the open island showed before it switched to Home for Ask; it goes back there after.
    private var sectionBefore: NotchViews?
    private var presentedScreen: String?
    /// The screen whose island you're typing in.
    private var typingScreen: String?
    /// The island was closed and opened only so you could type (a tap of Right Option): it closes again
    /// when you stop typing, or after the answer.
    private var islandOpenedForAsk = false
    /// Return was pressed: the field closes for the answer, not because you stopped.
    private var submitting = false
    /// Apple's cloud model's set-up, as last seen (a pill says when Add Shortcut was clicked).
    private var lastCloudSetup: AskCloud.Setup = .unknown
    private var pointerInside = false
    private var pointerVisited = false
    private var closeTask: Task<Void, Never>?
    private var escapeMonitors: [Any] = []
    private var cancellables = Set<AnyCancellable>()
    /// The conversation so far (the last few questions and answers).
    private var turns: [AskTurn] = []
    /// "Did you mean…?" waiting for an answer; it outlives the listening view, so "yes" can answer it.
    private var awaitingConfirm: (commands: [AskCommand], heard: String, date: Date)?
    /// Stops the AI request in flight (closing, or asking something else).
    private var stopWork: (() -> Void)?
    /// The request being handled was spoken (for the can't-do log).
    private var lastSpoken = false
    /// When Ask last went to another app or full-screen Space: "next one" / "previous one" then mean the
    /// next full-screen app, not the next song.
    private var lastSwitchAt: Date?

    private init() {}

    var isEnabled: Bool { Defaults[.askHoverbirdEnabled] }

    /// Changes when the Ask view moves to something new, not with each word of an answer being written
    /// (the view animates on this).
    var phaseKey: String {
        switch phase {
        case .idle: return "idle"
        case .listening(let handsFree): return "listening \(handsFree)"
        case .thinking: return "thinking"
        case .result(let outcome, _): return "result \(outcome.style) \(outcome.title)"
        }
    }

    // MARK: Start and settings

    func start() {
        guard !started else { return }
        started = true
        key.isHandsFree = { [weak self] in self?.phase == .listening(handsFree: true) }
        key.onEvent = { [weak self] event in self?.keyEvent(event) }
        VoiceInput.shared.$transcript
            .receive(on: RunLoop.main)
            .sink { [weak self] words in MainActor.assumeIsolated { self?.heardSoFar(words) } }
            .store(in: &cancellables)
        BoringViewCoordinator.shared.$currentView
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.sectionChanged() } }
            .store(in: &cancellables)
        // "Set up Apple's cloud model": a pill in the island when Add Shortcut was clicked in Shortcuts.
        // The camera: it only takes a picture while its mirror shows in the island.
        AskCamera.shared.previewShowing = { [weak self] in self?.cameraShowing ?? false }
        AskCamera.shared.onFinish = { [weak self] stage in self?.cameraFinished(stage) }
        AskCloud.shared.$setup
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] setup in MainActor.assumeIsolated { self?.cloudSetupChanged(setup) } }
            .store(in: &cancellables)
        // The key needs Accessibility; when it's granted later, start watching again so it works at once.
        NotificationCenter.default.publisher(for: .accessibilityAuthorizationChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.key.stop()
                    self?.settingsChanged()
                }
            }
            .store(in: &cancellables)
        settingsChanged()
    }

    func settingsChanged() {
        if isEnabled && Defaults[.askVoiceKeyEnabled] { key.start() } else { key.stop() }
        if !isEnabled {
            cancelListening()
            AskFieldEditor.shared.close()
            endPresenting()
        }
    }

    private func cloudSetupChanged(_ setup: AskCloud.Setup) {
        defer { lastCloudSetup = setup }
        guard lastCloudSetup == .adding, setup == .ready else { return }
        IslandActivityHub.shared.showPill(.info(symbol: "checkmark.icloud", text: "Apple's cloud model is ready", tint: .green),
                                          duration: 3)
    }

    // MARK: The key

    private func keyEvent(_ event: AskKey.Event) {
        guard isEnabled, !IslandLockScreen.shared.isLocked else { return }
        let voice = Defaults[.voiceEnabled]
        let tapToType = Defaults[.askTapToType]
        switch event {
        case .armed:
            // You're about to ask: Hoverbird's AI reads its instructions meanwhile, so it answers sooner.
            AskBrain.prewarm()
            if voice { startListening(handsFree: false, quietly: true) }
        case .holding:
            if voice { showListening(handsFree: false) }
        case .released:
            if voice { finishListening() } else if tapToType { startTyping() }
        case .cancelled:
            cancelListening()
        case .doubleTap:
            if voice { startListening(handsFree: true, quietly: false) } else if tapToType { startTyping() }
        case .finish:
            finishListening()
        case .singleTap:
            if tapToType { startTyping() }
        }
    }

    // MARK: Typing in the Ask field

    /// Puts the caret in the Ask field at the bottom of Home. `field`: the field on screen (you clicked
    /// it); nil (a tap of Right Option): the island opens on Home, under the pointer. The caret takes the
    /// keys at once, so nothing you type goes to the app you were in, and what you type shows in the field
    /// once the island is open. Nothing opens besides the island.
    func startTyping(over field: NSRect? = nil) {
        guard isEnabled, !IslandLockScreen.shared.isLocked else { return }
        // Already typing: a tap of Right Option keeps what's typed.
        if field == nil, typing { return }
        // Typing instead of talking: the island stays open for the field.
        cancelListening(endingView: false)
        AskBrain.prewarm()
        if let field, field.width > 60, field.height > 10 {
            // You clicked the field: the island is open.
            islandOpenedForAsk = false
            beginTyping(over: field, revealAfter: 0)
            return
        }
        islandOpenedForAsk = openIslands.isEmpty
        // Typing first, so Home opens with its field (even when Settings hides it) and the island stays open.
        beginTyping(over: nil, revealAfter: islandOpenedForAsk ? Self.islandOpening : 0)
        NotificationCenter.default.post(name: .islandOpenTab, object: NotchViews.home)
    }

    /// How long a closed island takes to open (what you type shows after that).
    static let islandOpening: TimeInterval = 0.32

    nonisolated static func sameFrame(_ a: NSRect, _ b: NSRect) -> Bool {
        abs(a.minX - b.minX) < 0.5 && abs(a.minY - b.minY) < 0.5 && abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5
    }

    private func beginTyping(over field: NSRect?, revealAfter: TimeInterval) {
        let screen = field.flatMap { field in NSScreen.screens.first { $0.frame.intersects(field) } } ?? NSScreen.underPointer
        typingScreen = screen?.displayUUID
        typing = true
        AskFieldEditor.shared.show(over: field, revealAfter: revealAfter)
    }

    /// Typing stopped (AskFieldEditor: Return, Esc, a click elsewhere, the island closing). `keepIsland`:
    /// it stopped inside the island (a click on it, another section), so the island stays as it is.
    func typingEnded(keepIsland: Bool) {
        typing = false
        typingScreen = nil
        guard islandOpenedForAsk, !submitting else { return }
        islandOpenedForAsk = false
        // Opened only for typing (a tap of Right Option), and you stopped: it closes again.
        if !keepIsland && !presenting { NotificationCenter.default.post(name: .islandCloseAll, object: nil) }
    }

    /// Return in the Ask field.
    func submit(_ text: String) {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        submitting = !typed.isEmpty
        AskFieldEditor.shared.close()
        submitting = false
        guard !typed.isEmpty else { return }
        // What you typed is answered in the island: it stays open.
        cancelListening(endingView: false)
        Task { @MainActor in await self.handle(typed) }
    }

    // MARK: Listening

    /// Talking instead of typing: the caret leaves the field.
    private func stopTyping() {
        if typing { AskFieldEditor.shared.close() }
    }

    private func startListening(handsFree: Bool, quietly: Bool) {
        // Quietly (Right Option just went down): it may still be a key combination, like Right Option + E
        // for "é" while you type, so typing only stops once listening shows (showListening).
        if !quietly { stopTyping() }
        closeTask?.cancel()
        if !quietly { request += 1 }
        generation += 1
        let mine = generation
        releaseRequested = false
        voiceProblem = nil
        preview = nil
        micOn = true
        quiet = quietly
        if !quietly { showListening(handsFree: handsFree) }
        Task { @MainActor in
            let ok = await VoiceInput.shared.start(owner: Self.voiceOwner)
            guard mine == self.generation, self.micOn else { return }
            guard ok else {
                self.micOn = false
                var message = "Hoverbird couldn't start listening."
                if case .failed(let why) = VoiceInput.shared.state { message = why }
                self.voiceProblem = message
                if !self.quiet { self.show(.problem("Can't listen right now", message), heard: "") }
                return
            }
            if self.releaseRequested { self.finishListening() }
        }
    }

    private func showListening(handsFree: Bool) {
        quiet = false
        stopTyping()
        if let problem = voiceProblem {
            voiceProblem = nil
            show(.problem("Can't listen right now", problem), heard: "")
            return
        }
        guard micOn else { return }
        // The listening view takes the mirror's place: a video stops (and is kept), a countdown is cancelled.
        AskCamera.shared.endEarly()
        // Talking again: whatever was still being worked out is old now.
        request += 1
        cancelWork()
        phase = .listening(handsFree: handsFree)
        present()
    }

    private func finishListening() {
        guard micOn else { return }
        guard VoiceInput.shared.owner == Self.voiceOwner else {
            micOn = false
            endPresenting()
            return
        }
        guard VoiceInput.shared.state == .listening else {
            // Still starting: finish as soon as it listens.
            releaseRequested = true
            return
        }
        micOn = false
        let mine = generation
        showThinking(VoiceInput.shared.transcript)
        Task { @MainActor in
            let said = await VoiceInput.shared.stop()
            guard mine == self.generation, case .thinking = self.phase else { return }
            await self.handle(said, spoken: true)
        }
    }

    /// Listening stops (a quiet microphone too). If the listening view shows, `endingView` says what
    /// happens to it: it goes away (endPresenting: the island closes, or shows its section again), or it
    /// steps aside and the island stays as it is (you're typing in the Ask field).
    private func cancelListening(endingView: Bool = true) {
        guard case .listening = phase else {
            stopMic()
            return
        }
        // Neither calls back here: they stop the microphone themselves.
        if endingView { endPresenting() } else { stepAside() }
    }

    /// The microphone stops and what it heard so far is dropped. Nothing else changes.
    private func stopMic() {
        generation += 1
        releaseRequested = false
        if micOn, VoiceInput.shared.owner == Self.voiceOwner { VoiceInput.shared.cancel() }
        micOn = false
        quiet = false
        preview = nil
    }

    private func heardSoFar(_ words: String) {
        guard case .listening = phase, VoiceInput.shared.owner == Self.voiceOwner else { return }
        let next = words.isEmpty ? nil : AskParser.parse(words)
        if next != preview { preview = next }
    }

    // MARK: Understanding and doing

    private func handle(_ text: String, spoken: Bool = false) async {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        lastSpoken = spoken
        // "Stop" while the camera records: the video ends and is kept, and the island shows it.
        if AskCamera.shared.isRecording, Self.stopsCamera(said) {
            AskCamera.shared.stop()
            return
        }
        preview = nil
        cancelWork()
        request += 1
        let mine = request
        guard !said.isEmpty else {
            show(AskOutcome(style: .unknown, symbol: "ear.trianglebadge.exclamationmark", title: "Didn't catch that",
                            detail: "Hold Right Option, say what you'd like, then let go.",
                            suggestions: AskCatalog.suggestions(for: ""), closeAfter: 6), heard: "")
            return
        }
        // "Yes" / "no" to "Did you mean…?".
        if let waiting = awaitingConfirm, Date().timeIntervalSince(waiting.date) < Self.confirmWindow,
           let yes = AskBrain.reply(toConfirm: said) {
            awaitingConfirm = nil
            if yes { await runAll(waiting.commands, heard: waiting.heard, request: mine) } else { endPresenting() }
            return
        }
        awaitingConfirm = nil
        // Several requests the word rules know, in one sentence ("start a timer and turn on coffee").
        if let commands = AskBrain.compound(said) {
            await runAll(commands, heard: said, request: mine)
            return
        }
        let available = NotificationAssistant.isAvailable
        if var command = AskParser.parse(said) {
            if Self.goesToNotificationsAI(command, said: said, available: available) {
                handOverToNotificationsAI(said)
                return
            }
            // "next one" right after going to a full-screen app means the next full-screen app.
            if let step = Self.fullScreenStep(after: command, said: said, lastSwitch: lastSwitchAt) { command = .fullScreen(step) }
            // "open the pod bay doors": no app has that name, so Hoverbird's AI works out what it is.
            if !Self.appKnown(for: command), AskBrain.isAvailable {
                await think(said, request: mine)
                return
            }
            await run(command, heard: said, request: mine)
            return
        }
        if Self.goesToNotificationsAI(nil, said: said, available: available) {
            handOverToNotificationsAI(said)
            return
        }
        await think(said, request: mine)
    }

    /// Questions about notifications and messages go to the Notifications AI (NotificationAssistant), which
    /// summarizes, ranks, reads, explains, marks and clears them. A plain "show notifications" stays a jump
    /// to the section, and anything else the word rules know stays here (a note or to-do that mentions a
    /// message, a timer…). `available`: NotificationAssistant.isAvailable (AI and Notifications AI on).
    nonisolated static func goesToNotificationsAI(_ command: AskCommand?, said: String, available: Bool) -> Bool {
        guard available, NotificationIntent.isAboutNotifications(said) else { return false }
        switch command {
        case nil, .ask(.notificationsBrief)?, .ask(.lastMessages)?:
            return true
        case .open(.notifications)?:
            // "Show the unread ones", "show messages from Alex", "show the last one": the Notifications AI
            // picks them out ("open notifications" is just the section).
            let pick = NotificationIntent.parse(said).pick
            return !pick.filters.isEmpty || (pick.position != nil && pick.position != .current)
        default:
            return false
        }
    }

    /// The Notifications AI takes the request: the Notifications tab opens with its result in the card, and
    /// the Ask view steps aside without closing the island.
    private func handOverToNotificationsAI(_ said: String) {
        closeTask?.cancel()
        cancelWork()
        awaitingConfirm = nil
        preview = nil
        phase = .idle
        presenting = false
        islandOpenedForAsk = false
        NotificationAssistant.shared.handle(text: said, openIsland: true)
    }

    private func run(_ command: AskCommand, heard: String, request asked: Int? = nil) async {
        let mine: Int
        if let asked { mine = asked } else { request += 1; mine = request }
        if command == .dismiss {
            endPresenting()
            return
        }
        switch command {
        case .switchApp, .fullScreen: lastSwitchAt = Date()
        default: break
        }
        if case .ask = command {
            // Answers can take a moment (a fresh Mac reading): show the bird working meanwhile.
            showThinking(heard)
        }
        let outcome = await AskRunner.run(command)
        guard mine == request else { return } // closed, or something else was asked meanwhile
        if !heard.isEmpty && outcome.style != .confirm { remember(heard, outcome.summary, local: true) }
        show(outcome, heard: heard)
    }

    /// Several commands from one request, in order (anything that takes over the screen or the island
    /// last), with one result for all of them.
    private func runAll(_ commands: [AskCommand], heard: String, request mine: Int) async {
        let todo = commands.filter { $0 != .dismiss }
        guard todo.count > 1 else {
            if let only = todo.first ?? commands.first { await run(only, heard: heard, request: mine) }
            return
        }
        if todo.contains(where: { if case .ask = $0 { return true } else { return false } }) { showThinking(heard) }
        var results: [(command: AskCommand, outcome: AskOutcome)] = []
        for command in todo.filter({ !$0.takesOver }) + todo.filter(\.takesOver) {
            results.append((command, await AskRunner.run(command)))
            guard mine == request else { return }
        }
        let outcome = AskRunner.combine(results)
        if !heard.isEmpty && outcome.style != .confirm { remember(heard, outcome.summary, local: true) }
        show(outcome, heard: heard)
    }

    /// "Do it" on "Did you mean…?".
    func confirm() {
        guard case .result(let outcome, let heard) = phase, !outcome.pending.isEmpty else { return }
        awaitingConfirm = nil
        request += 1
        let mine = request
        Task { @MainActor in await self.runAll(outcome.pending, heard: heard, request: mine) }
    }

    /// A button or a line in the result.
    func perform(_ action: AskAction) {
        switch action {
        case .run(let command):
            Task { @MainActor in await self.run(command, heard: "") }
        case .open(let section):
            show(AskOutcome(style: .done, symbol: section.symbol, title: section.title, opens: section.notchView), heard: "")
        case .openNotification(let id):
            guard let note = NotificationMirror.shared.recent.first(where: { $0.id == id }) else { return }
            endPresenting()
            NotificationMirror.shared.open(note)
        case .openSettings(let page):
            Task { @MainActor in await self.run(.openSettings(page), heard: "") }
        case .copy(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            IslandActivityHub.shared.showPill(.info(symbol: "doc.on.doc", text: "Copied", tint: .white), duration: 1.6)
        }
    }

    // MARK: Hoverbird's AI

    /// Everything the word rules don't know: the on-device model decides what it is.
    private func think(_ said: String, request mine: Int) async {
        guard AskBrain.isAvailable else {
            // A question still gets Apple Intelligence's answer: its cloud model, when that's set up.
            if AskBrain.isInfoRequest(said), Defaults[.askCloudEnabled] {
                await lookup(said, note: "", history: recentTurns(), request: mine)
            } else {
                show(notUnderstood(said), heard: said)
            }
            return
        }
        showThinking(said, note: "Thinking…")
        let note = AskNow.note()
        let history = recentTurns()
        let result = await brainThought(said, note: note, history: history, request: mine)
        guard mine == request else { return }
        switch result {
        case .success(let thought):
            await act(on: thought, said: said, note: note, history: history, request: mine)
        case .failure(let error):
            if let partial = currentReplyText, !partial.isEmpty {
                finishReply(said, partial, source: .mac, caveat: "The answer was cut short.", local: true)
            } else if AskBrain.isInfoRequest(said) {
                // The model on this Mac couldn't decide in time: a question goes to Apple Intelligence anyway.
                await lookup(said, note: note, history: history, request: mine)
            } else if error is CancellationError {
                show(.problem("Hoverbird's AI took too long", "Try again in a moment, or ask in fewer words."), heard: said)
            } else {
                show(.problem("Hoverbird's AI couldn't answer", Self.message(for: error)), heard: said)
            }
        }
    }

    private func act(on thought: AskBrainThought, said: String, note: String, history: [AskTurn], request mine: Int) async {
        switch thought.kind {
        case .act?:
            // An app the model made up ("open fooapp") isn't offered.
            let commands = AskBrain.commands(fromLines: thought.lines).filter(Self.appKnown)
            if commands.isEmpty, AskBrain.isInfoRequest(said) {
                await lookup(said, note: note, history: history, request: mine)
            } else if commands.isEmpty {
                show(notUnderstood(said), heard: said)
            } else if commands.contains(where: \.changesSomething) {
                askFirst(commands, heard: said)
            } else {
                await runAll(commands, heard: said, request: mine)
            }
        case .chat?:
            let answer = AskCloud.tidy(thought.answer)
            if answer.isEmpty {
                await answerHere(said, note: note, history: history, caveat: nil, request: mine, cloudNext: true)
            } else if AskBrain.isInfoRequest(said), AskBrain.isNonAnswer(answer) {
                // "I can't look that up" / "I don't know": Apple's cloud model answers the question instead.
                await lookup(said, note: note, history: history, request: mine)
            } else if AskBrain.repeatsEarlier(answer, question: said, history: history) {
                // The model gave an earlier answer again: it's asked once more, without the conversation.
                await answerHere(said, note: note, history: [], caveat: nil, request: mine)
            } else {
                finishReply(said, answer, source: .mac, caveat: nil, local: true)
            }
        case .lookup?:
            await lookup(said, note: note, history: history, request: mine)
        case .cannot? where AskBrain.isInfoRequest(said), nil where AskBrain.isInfoRequest(said):
            // A question is never "can't do": Apple Intelligence answers it.
            await lookup(said, note: note, history: history, request: mine)
        case .cannot?:
            show(cantDo(said, why: AskCloud.tidy(thought.answer)), heard: said)
        case nil:
            show(notUnderstood(said), heard: said)
        }
    }

    /// The on-device model's decision about `said`. A chat answer shows in the island while it's being
    /// written. Gives up after AskBrain.timeout (later once an answer is coming in).
    private func brainThought(_ said: String, note: String, history: [AskTurn], request mine: Int) async -> Result<AskBrainThought, Error> {
        let stream = AskBrain.think(said, note: note, history: history)
        let question = AskBrain.isInfoRequest(said)
        let work = Task { @MainActor [weak self] () -> Result<AskBrainThought, Error> in
            var last = AskBrainThought()
            do {
                for try await thought in stream {
                    guard let self, mine == self.request, !Task.isCancelled else { throw CancellationError() }
                    last = thought
                    if thought.kind == .chat {
                        let text = AskCloud.tidy(thought.answer)
                        // Not shown while it's word for word an earlier answer (it may be a repeat), or while a
                        // question's answer says it can't (Apple's cloud model is asked next).
                        if !text.isEmpty, !AskBrain.mayRepeatEarlier(text, question: said, history: history),
                           !(question && AskBrain.isNonAnswer(text)) {
                            self.showReply(question: said, text: text, source: .mac, streaming: true)
                        }
                    }
                    // A question of fact: the rest of this answer isn't needed.
                    if thought.kind == .lookup { break }
                }
                if Task.isCancelled { throw CancellationError() }
                return .success(last)
            } catch {
                return .failure(error)
            }
        }
        stopWork = { work.cancel() }
        let watchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(for: AskBrain.timeout)
            if Task.isCancelled { return }
            if self?.isReplyStreaming == true {
                try? await Task.sleep(for: .seconds(20))
                if Task.isCancelled { return }
            }
            work.cancel()
        }
        let result = await work.value
        watchdog.cancel()
        return result
    }

    /// A question of fact: Apple Intelligence's cloud model when it's set up (only the question and earlier
    /// cloud questions go; a failed run is tried once more), else Apple Intelligence on this Mac, with a
    /// short note saying so. The cloud's own error text is never shown.
    private func lookup(_ question: String, note: String, history: [AskTurn], request mine: Int) async {
        let cloud = AskCloud.shared
        if Defaults[.askCloudEnabled], cloud.setup == .unknown {
            await cloud.refresh()
            guard mine == request else { return }
        }
        var caveat: String?
        var cloudTried = false
        if cloud.isReady {
            cloudTried = true
            showThinking(question, note: "Asking Apple Intelligence…")
            do {
                let answer = try await cloud.ask(AskCloud.prompt(question: question, history: history, date: Date()))
                guard mine == request else { return }
                finishReply(question, answer, source: .cloud, caveat: nil, local: false)
                return
            } catch {
                guard mine == request else { return }
                caveat = Self.cloudFallbackNote(for: error)
            }
        } else if Defaults[.askCloudEnabled] {
            caveat = "Answered by Apple Intelligence on this Mac. For questions like this, set up Apple's cloud model in Settings › AI & Voice."
        }
        guard AskBrain.isAvailable else {
            show(.problem("Apple Intelligence couldn't answer", cloudTried
                ? "Apple's cloud model didn't answer, and Apple's model on this Mac isn't ready. Try again in a moment."
                : "Apple's model on this Mac isn't ready, and Apple's cloud model is off or not set up (Settings › AI & Voice)."),
                 heard: question)
            return
        }
        await answerHere(question, note: note, history: history, caveat: caveat, request: mine)
    }

    /// The note under an answer from this Mac when Apple's cloud model didn't answer.
    nonisolated static func cloudFallbackNote(for error: Error) -> String {
        switch (error as? AskCloudError)?.kind {
        case .missing?:
            return "The “\(AskCloud.shortcutName)” shortcut is missing (Settings › AI & Voice › Set Up…), so Apple Intelligence on this Mac answered."
        case .timedOut?:
            return "Apple's cloud model was slow, so Apple Intelligence on this Mac answered."
        default:
            return "Apple's cloud model didn't answer this time, so Apple Intelligence on this Mac answered."
        }
    }

    /// An answer written by the on-device model, shown as it's written.
    /// `cloudNext`: a question the model here fails on goes to Apple's cloud model (not when the cloud was
    /// already asked).
    private func answerHere(_ question: String, note: String, history: [AskTurn], caveat: String?, request mine: Int,
                            cloudNext: Bool = false) async {
        showThinking(question, note: "Thinking…")
        let prompt = AskBrain.answerPrompt(question: question, note: note, history: history)
        let stream = HoverbirdAI.shared.stream(prompt, instructions: AskBrain.answerInstructions, purpose: .general,
                                               maxAnswerTokens: AskBrain.maxAnswerTokens, steady: true)
        let work = Task { @MainActor [weak self] () -> Result<String, Error> in
            var last = ""
            do {
                for try await text in stream {
                    guard let self, mine == self.request, !Task.isCancelled else { throw CancellationError() }
                    last = text
                    let shown = AskCloud.tidy(text)
                    if !shown.isEmpty, !AskBrain.mayRepeatEarlier(shown, question: question, history: history) {
                        self.showReply(question: question, text: shown, source: .mac, streaming: true, caveat: caveat)
                    }
                }
                if Task.isCancelled { throw CancellationError() }
                return .success(last)
            } catch {
                return .failure(error)
            }
        }
        stopWork = { work.cancel() }
        let watchdog = Task { @MainActor in
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled { work.cancel() }
        }
        let result = await work.value
        watchdog.cancel()
        guard mine == request else { return }
        switch result {
        case .success(let text) where !history.isEmpty && AskBrain.repeatsEarlier(AskCloud.tidy(text), question: question, history: history):
            // An earlier answer again: once more, without the conversation.
            await answerHere(question, note: note, history: [], caveat: caveat, request: mine, cloudNext: cloudNext)
        case .success(let text) where cloudNext && AskBrain.isInfoRequest(question) && AskBrain.isNonAnswer(AskCloud.tidy(text)):
            await lookup(question, note: note, history: history, request: mine)
        case .success(let text) where !AskCloud.tidy(text).isEmpty:
            finishReply(question, AskCloud.tidy(text), source: .mac, caveat: caveat, local: true)
        case .failure where cloudNext && AskBrain.isInfoRequest(question) && (currentReplyText ?? "").isEmpty:
            await lookup(question, note: note, history: history, request: mine)
        case .failure(let error) where !(error is CancellationError) && (currentReplyText ?? "").isEmpty:
            show(.problem("Hoverbird's AI couldn't answer", Self.message(for: error)), heard: question)
        default:
            if let partial = currentReplyText, !partial.isEmpty {
                finishReply(question, partial, source: .mac, caveat: "The answer was cut short.", local: true)
            } else {
                show(.problem("No answer this time", "Hoverbird's AI didn't answer in time. Try again."), heard: question)
            }
        }
    }

    /// "Did you mean…?" before doing a guess that changes something: Do it, Cancel, or say yes / no.
    private func askFirst(_ commands: [AskCommand], heard: String) {
        var outcome = AskOutcome(style: .confirm, symbol: commands.count == 1 ? commands[0].symbol : "list.bullet",
                                 title: commands.count == 1 ? "Did you mean: \(commands[0].title)?" : "Did you mean these \(commands.count) things?",
                                 detail: "Hoverbird wasn't sure, so it asks first. Say “yes” or click Do it.", pending: commands)
        if commands.count > 1 { outcome.lines = commands.map { AskLine(symbol: $0.symbol, text: $0.title) } }
        show(outcome, heard: heard)
    }

    /// Neither the word rules nor Hoverbird's AI found anything to do: "Hoverbird can't do that yet", with
    /// the suggestions, and Report (the request is kept in the can't-do log).
    private func notUnderstood(_ said: String) -> AskOutcome {
        var outcome = AskOutcome(style: .unknown, symbol: "questionmark.bubble", title: "Hoverbird can't do that yet",
                                 detail: "Try one of these:", suggestions: AskCatalog.suggestions(for: said))
        var why = "No word rule matched, and Hoverbird's AI found nothing in its list"
        if !AskBrain.isAvailable {
            outcome.detail = Defaults[.assistantEnabled]
                ? "To chat and answer questions, Hoverbird needs Apple's on-device model (\(HoverbirdAI.shared.status.title.lowercased())). Or try:"
                : "To chat and answer questions, turn on “Use AI in Hoverbird” in Settings › AI & Voice. Or try:"
            outcome.buttons = [AskButton(title: "AI settings", symbol: "gearshape", action: .openSettings("Assistant"))]
            why = "No word rule matched (Hoverbird's AI was off or not ready)"
        }
        outcome.cantDo = AskCantDo(understood: "Nothing Hoverbird knows", reason: why)
        return outcome
    }

    /// Hoverbird's AI says this is something Hoverbird can't do yet: its one-line reason, the suggestions,
    /// and Report.
    private func cantDo(_ said: String, why: String) -> AskOutcome {
        let reason = why.trimmingCharacters(in: .whitespacesAndNewlines)
        var outcome = AskOutcome(style: .unknown, symbol: "hand.raised", title: "Hoverbird can't do that yet",
                                 detail: reason.isEmpty ? "Try one of these:" : AskBrain.clip(reason, 160),
                                 suggestions: AskCatalog.suggestions(for: said))
        outcome.cantDo = AskCantDo(understood: "Something Hoverbird can't do", reason: reason.isEmpty ? "Hoverbird's AI said it can't do this yet" : reason)
        return outcome
    }

    /// The app a command names is on this Mac (or is a section of the island), and a shortcut has a real
    /// name (the AI sometimes writes "run shortcut shortcut"). Other commands: true.
    static func appKnown(for command: AskCommand) -> Bool {
        switch command {
        case .openApp(let name), .switchApp(let name), .quitApp(let name, _, _):
            return AskAppFinder.isHoverbird(name) || AskAppFinder.find(name) != nil || AskAppFinder.findRunning(name) != nil
                || AskParser.section(named: name) != nil
        case .runShortcut(let name):
            let generic: Set<String> = ["shortcut", "a shortcut", "the shortcut", "my shortcut", "shortcut name", "name", "it", "that", "this"]
            return !generic.contains(name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))
        default:
            return true
        }
    }

    /// "next", "next one", "previous one" within two minutes of going to another app or full-screen Space.
    static func fullScreenStep(after command: AskCommand, said: String, lastSwitch: Date?, now: Date = Date()) -> AskFullScreenStep? {
        guard let lastSwitch, now.timeIntervalSince(lastSwitch) < 120, case .media(let media) = command else { return nil }
        let words = AskWords.prepare(said)
        let next = ["next", "next 1", "the next 1", "next app", "next window"]
        let previous = ["previous", "previous 1", "the previous 1", "prev", "previous app", "previous window", "last 1", "the last 1"]
        if media == .next, next.contains(words) { return .next }
        if media == .previous, previous.contains(words) { return .previous }
        return nil
    }

    /// Words that end a camera video early ("stop", "stop recording", "that's enough").
    static func stopsCamera(_ said: String) -> Bool {
        ["stop", "stop it", "stop recording", "stop the recording", "stop the video", "stop video", "stop the camera",
         "end the video", "end it", "finish", "done", "that is enough", "enough", "cut", "stop now", "end recording"]
            .contains(AskWords.prepare(said))
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private func cancelWork() {
        stopWork?()
        stopWork = nil
    }

    // MARK: The conversation

    private func remember(_ question: String, _ answer: String, local: Bool) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !a.isEmpty else { return }
        turns = Array((recentTurns() + [AskTurn(question: q, answer: a, local: local)]).suffix(3))
    }

    /// The last few turns, if the last one was recent; older ones are forgotten.
    private func recentTurns() -> [AskTurn] {
        guard let last = turns.last, Date().timeIntervalSince(last.date) < Self.conversationMemory else {
            turns.removeAll()
            return []
        }
        return turns
    }

    // MARK: Showing it in the island

    private func showThinking(_ words: String, note: String = AskHoverbird.workingOut) {
        // A new request: the last answer's close timer mustn't close this one.
        closeTask?.cancel()
        if thinkingNote != note { thinkingNote = note }
        phase = .thinking(words)
        present()
    }

    /// A request Hoverbird couldn't do goes into the can't-do log (once), so Report can send it.
    private func logCantDo(_ outcome: inout AskOutcome, heard: String) {
        guard let cantDo = outcome.cantDo, outcome.report == nil, !heard.isEmpty else { return }
        outcome.report = AskReport.shared.log(request: heard, spoken: lastSpoken, cantDo: cantDo)
        // It stays while you decide whether to report it.
        if AskReport.shared.canReport, outcome.closeAfter != nil { outcome.closeAfter = nil }
    }

    /// A written answer in the island; while it's being written, each new word updates it in place.
    private func showReply(question: String, text: String, source: AskReplySource, streaming: Bool, caveat: String? = nil) {
        var outcome = AskOutcome.reply(question: question, text: text, source: source, streaming: streaming, caveat: caveat)
        // A finished answer from the Mac's model saying Hoverbird can't do it: Report shows under it.
        if !streaming, source == .mac, AskBrain.saysCannot(text) {
            outcome.cantDo = AskCantDo(understood: "A chat answer", reason: "Hoverbird's AI answered that it can't do this yet")
            logCantDo(&outcome, heard: question)
        }
        if presenting, case .result(let shown, _) = phase, shown.style == .reply, shown.title == question {
            phase = .result(outcome, heard: question)
            if !streaming { scheduleClose(outcome) }
            return
        }
        show(outcome, heard: question)
    }

    private func finishReply(_ question: String, _ text: String, source: AskReplySource, caveat: String?, local: Bool) {
        showReply(question: question, text: text, source: source, streaming: false, caveat: caveat)
        remember(question, text, local: local)
    }

    private var currentReplyText: String? {
        if case .result(let outcome, _) = phase, outcome.style == .reply { return outcome.reply }
        return nil
    }

    private var isReplyStreaming: Bool {
        if case .result(let outcome, _) = phase { return outcome.isStreaming }
        return false
    }

    private func show(_ outcome: AskOutcome, heard: String) {
        var outcome = outcome
        logCantDo(&outcome, heard: heard)
        closeTask?.cancel()
        if outcome.style != .camera, !AskCamera.shared.isBusy { AskCamera.shared.reset() }
        if outcome.getsOutOfTheWay {
            // A screenshot or recording is starting: the capture closes the island itself.
            phase = .idle
            presenting = false
            islandOpenedForAsk = false
            return
        }
        if let tab = outcome.opens {
            // The section you asked for is yours now: it stays open like any section.
            phase = .idle
            presenting = false
            islandOpenedForAsk = false
            NotificationCenter.default.post(name: .islandOpenTab, object: tab)
            return
        }
        // "Do it?" can also be answered by saying "yes" or "no" (handle).
        if outcome.style == .confirm, !outcome.pending.isEmpty { awaitingConfirm = (outcome.pending, heard, Date()) }
        phase = .result(outcome, heard: heard)
        present()
        scheduleClose(outcome)
    }

    private func present() {
        if !presenting {
            // An island opened only so you could type closes again after the answer.
            islandWasOpen = !openIslands.isEmpty && !islandOpenedForAsk
            islandOpenedForAsk = false
            pointerVisited = false
            pointerInside = false
            presentedScreen = Defaults[.showOnAllDisplays] ? NSScreen.underPointer?.displayUUID : nil
            let section = BoringViewCoordinator.shared.currentView
            sectionBefore = islandWasOpen && section != .home ? section : nil
            presenting = true
        }
        // Ask lives in Home: the island opens there, under the pointer, and the Ask view shows in place of
        // Home's cards (an island open on another section switches to Home, and goes back after).
        NotificationCenter.default.post(name: .islandOpenTab, object: NotchViews.home)
    }

    private func scheduleClose(_ outcome: AskOutcome) {
        closeTask?.cancel()
        let isAnswer = outcome.closeAfter == nil
        let delay = outcome.closeAfter ?? Self.unreadAnswerTimeout
        // The camera's view stays until its photo or video is done (cameraFinished schedules the close).
        if outcome.style == .camera && AskCamera.shared.isBusy { return }
        closeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled, self.presenting else { return }
            // Being read, still being written, or you're typing in the field: it stays.
            if self.pointerInside || self.typing || self.isReplyStreaming || AskCamera.shared.isBusy { return }
            if isAnswer && self.pointerVisited { return }
            self.endPresenting()
        }
    }

    /// The Ask view goes away: the island closes, or shows its section again if it was open before.
    func endPresenting() {
        closeTask?.cancel()
        // The mirror goes away with the Ask view: a video stops (kept), a countdown is cancelled.
        AskCamera.shared.endEarly()
        AskCamera.shared.reset()
        cancelWork()
        request += 1
        awaitingConfirm = nil
        // Not cancelListening(): with the listening view showing, it comes back here.
        if case .listening = phase { stopMic() }
        phase = .idle
        guard presenting else { return }
        let back = sectionBefore
        presenting = false
        if !islandWasOpen && !typing {
            NotificationCenter.default.post(name: .islandCloseAll, object: nil)
        } else if let back, !typing, BoringViewCoordinator.shared.currentView == .home {
            // The island was open on another section: it goes back there.
            BoringViewCoordinator.shared.currentView = back
        }
    }

    /// The close button and Esc.
    func close() { endPresenting() }

    // MARK: Hooks from the island

    /// ContentView reports each island opening and closing (one island per screen).
    func islandDidChange(open: Bool, screen: String?) {
        let id = screen ?? ""
        if open { openIslands.insert(id) } else { openIslands.remove(id) }
        guard !open else { return }
        if typing, (typingScreen ?? "") == id || typingScreen == nil { AskFieldEditor.shared.close(keepIsland: true) }
        if openIslands.isEmpty { islandOpenedForAsk = false }
        if openIslands.isEmpty { AskCamera.shared.endEarly() }
        guard presenting else { return }
        if let presentedScreen, presentedScreen != id { return }
        closeTask?.cancel()
        switch phase {
        case .listening, .thinking:
            // Still talking or working: the island comes back with the result.
            presenting = false
        case .result(let outcome, _) where outcome.isStreaming:
            // An answer still being written comes back with the island.
            presenting = false
        default:
            awaitingConfirm = nil
            phase = .idle
            presenting = false
        }
    }

    /// The Ask view reports the pointer over it.
    func pointerChanged(inside: Bool) {
        pointerInside = inside
        if inside { pointerVisited = true }
    }

    /// Another section was picked in the island: Ask, which lives in Home, steps aside.
    private func sectionChanged() {
        guard BoringViewCoordinator.shared.currentView != .home else { return }
        if typing { AskFieldEditor.shared.close(keepIsland: true) }
        guard presenting else { return }
        stepAside()
    }

    /// The Ask view steps aside (listening stops too) and the island stays as it is: it doesn't close or
    /// change section.
    private func stepAside() {
        AskCamera.shared.endEarly()
        if case .listening = phase { stopMic() }
        closeTask?.cancel()
        cancelWork()
        request += 1
        awaitingConfirm = nil
        phase = .idle
        presenting = false
    }

    // MARK: The camera

    /// The camera's view shows in an open island right now (Home, Ask presenting a camera result).
    private var cameraShowing: Bool {
        guard presenting, !openIslands.isEmpty, BoringViewCoordinator.shared.currentView == .home,
              case .result(let outcome, _) = phase else { return false }
        return outcome.style == .camera
    }

    /// The photo or video is saved (or it failed): the island shows it for a while, then steps aside.
    private func cameraFinished(_ stage: AskCamera.Stage) {
        guard cameraShowing, case .result(var outcome, let heard) = phase else { return }
        if case .saved(_, let isVideo) = stage { remember(heard.isEmpty ? outcome.title : heard, isVideo ? "Video saved" : "Photo saved", local: true) }
        outcome.closeAfter = 12
        scheduleClose(outcome)
        updateLock()
    }

    /// Keeps the island open under the pointer while listening, working, writing an answer, or while you
    /// type in Home's field (ContentView's close rules).
    private func updateLock() {
        var busy = typing
        if presenting && AskCamera.shared.isBusy { busy = true }
        if presenting {
            switch phase {
            case .listening, .thinking: busy = true
            case .result(let outcome, _): busy = busy || outcome.isStreaming
            case .idle: break
            }
        }
        if IslandInteractionLock.shared.askActive != busy { IslandInteractionLock.shared.askActive = busy }
    }

    // MARK: Esc

    private func installEscape() {
        guard escapeMonitors.isEmpty else { return }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == 53 else { return }
            MainActor.assumeIsolated { self?.escape() }
        }) {
            escapeMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == 53 else { return event }
            let windowNumber = event.windowNumber
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.presenting else { return false }
                // Esc while typing in the field stops typing first (AskFieldEditor).
                if AskFieldEditor.shared.isEditor(windowNumber: windowNumber) { return false }
                self.escape()
                return true
            }
            return handled ? nil : event
        }) {
            escapeMonitors.append(local)
        }
    }

    private func removeEscape() {
        escapeMonitors.forEach(NSEvent.removeMonitor)
        escapeMonitors.removeAll()
    }

    /// Esc: the same as the close button (endPresenting stops listening too).
    private func escape() { endPresenting() }
}

#if HOVERBIRD_TESTS
// Only in the tests' build (Scripts/test.sh compiles with -D HOVERBIRD_TESTS); the app has none of this.
// The state the listening view shows in, without the microphone, and the private ways to stop it.
extension AskHoverbird {
    func testShowListening(handsFree: Bool, islandWasOpen: Bool, sectionBefore: NotchViews? = nil) {
        self.islandWasOpen = islandWasOpen
        islandOpenedForAsk = false
        phase = .listening(handsFree: handsFree)
        presenting = true
        self.sectionBefore = sectionBefore
    }

    func testKey(_ event: AskKey.Event) { keyEvent(event) }
    func testEscape() { escape() }
    func testSectionChanged() { sectionChanged() }
    /// What clicking the Ask field (startTyping) and Return (submit) do to listening.
    func testStopListeningForTyping() { cancelListening(endingView: false) }
}
#endif
