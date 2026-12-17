//
//  SmartActions.swift
//  Hoverbird · Smart Actions
//
//  Do something useful with text you copied or picked on screen, right in the island:
//  Summarize · Explain · Translate · Rewrite · To-dos & dates, or say / type your own instruction.
//
//  Ways in: the ✨ button on a Clipboard card (text, links, and images: their text is read first),
//  Capture › Ask about Screen (⌃⌥S), and hold ⌃⌥T to say what to do with what you copied last.
//  Everything runs on this Mac: Apple's on-device model (HoverbirdAI), Apple's on-device
//  translator, and on-device speech (VoiceInput).
//
//  Idle cost: none. State exists only while a piece of text is open here; work runs in one task that
//  is cancelled when you go back, pick another action, or close.
//

import AppKit
import Defaults
import SwiftUI

extension Defaults.Keys {
    static let smartActionsEnabled = Key<Bool>("smartActionsEnabled", default: true)
    /// Translate targets you used, newest first (shown first in the Translate row).
    static let smartActionsRecentLanguages = Key<[String]>("smartActionsRecentLanguages", default: [])
}

struct SmartSource: Equatable {
    enum Origin: Equatable { case clipboard, screen, image }

    let text: String
    let origin: Origin
    let words: Int

    init(text: String, origin: Origin) {
        self.text = text
        self.origin = origin
        words = text.split(whereSeparator: \.isWhitespace).count
    }

    var label: String {
        switch origin {
        case .clipboard: return "Copied text"
        case .screen: return "From the screen"
        case .image: return "Text in the image"
        }
    }

    var symbol: String {
        switch origin {
        case .clipboard: return "doc.on.clipboard"
        case .screen: return "text.viewfinder"
        case .image: return "photo"
        }
    }
}

enum SmartPicker: Equatable { case translate, rewrite }

enum SmartFix: Equatable { case downloadLanguage, appleIntelligence, microphone }

enum SmartPhase: Equatable {
    /// Pick an action.
    case choosing
    /// Say what to do.
    case listening
    case working(String)
    case done
    case failed(String, SmartFix?)

    var isWorking: Bool {
        if case .working = self { return true }
        return false
    }
}

struct SmartExtraction: Equatable {
    var todos: [String] = []
    var dates: [String] = []
    var people: [String] = []

    var isEmpty: Bool { todos.isEmpty && dates.isEmpty && people.isEmpty }

    var asText: String {
        var parts: [String] = []
        if !todos.isEmpty { parts.append("To-dos:\n" + todos.map { "• \($0)" }.joined(separator: "\n")) }
        if !dates.isEmpty { parts.append("Dates:\n" + dates.map { "• \($0)" }.joined(separator: "\n")) }
        if !people.isEmpty { parts.append("People:\n" + people.map { "• \($0)" }.joined(separator: "\n")) }
        return parts.joined(separator: "\n\n")
    }
}

@MainActor
final class SmartActions: ObservableObject {
    static let shared = SmartActions()

    @Published private(set) var source: SmartSource?
    /// A second row of choices (languages, rewrite styles).
    @Published var picker: SmartPicker?
    @Published private(set) var action: SmartAction?
    @Published private(set) var output = ""
    @Published private(set) var extraction: SmartExtraction?
    @Published private(set) var phase: SmartPhase = .choosing
    /// A line under the result ("From Spanish", "Only the first 1,600 words were used").
    @Published private(set) var note: String?
    @Published private(set) var addedTodos = false
    @Published private(set) var savedToNotes = false

    private var work: Task<Void, Never>?
    private var lastUsed = Date()
    /// Holding ⌃⌥T: let go before listening started → finish as soon as it does.
    private var releaseRequested = false

    static let voiceOwner = "smartActions"
    /// Coming back later starts fresh (the Clipboard strip), not on an old result.
    static let staleAfter: TimeInterval = 5 * 60

    private init() {}

    var isActive: Bool { source != nil }

    /// Smart Actions is on and this Mac can run it (macOS 26).
    static var isAvailable: Bool {
        guard Defaults[.assistantEnabled], Defaults[.smartActionsEnabled] else { return false }
        if #available(macOS 26.0, *) { return true }
        return false
    }

    // MARK: Starting

    func begin(text: String, origin: SmartSource.Origin, openIsland: Bool = false) {
        stopEverything()
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            IslandActivityHub.shared.showPill(.info(symbol: "sparkles", text: "No text to work with", tint: .orange), duration: 2.2)
            return
        }
        source = SmartSource(text: clean, origin: origin)
        clearResult()
        phase = .choosing
        lastUsed = Date()
        HoverbirdAI.shared.refreshStatus()
        // What you did last: hovering the island later opens Clipboard, where the choices wait.
        IslandContextRouter.shared.started(in: .clipboard)
        if openIsland { NotificationCenter.default.post(name: .islandOpenTab, object: NotchViews.clipboard) }
    }

    /// From a Clipboard card. Images: their text is read first (on-device OCR).
    func begin(item: ClipItem) {
        switch item.kind {
        case .text, .link, .color:
            begin(text: item.text ?? "", origin: .clipboard)
        case .image:
            guard let image = ClipboardManager.shared.fullImage(for: item) else { return }
            stopEverything()
            source = SmartSource(text: "", origin: .image)
            clearResult()
            phase = .working("Reading the image…")
            work = Task { @MainActor in
                let text = await Task.detached(priority: .userInitiated) { ScreenTools.readText(in: image) }.value
                guard !Task.isCancelled else { return }
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.source = nil
                    self.phase = .choosing
                    IslandActivityHub.shared.showPill(.info(symbol: "photo", text: "No text in that image", tint: .orange), duration: 2.2)
                } else {
                    self.source = SmartSource(text: text, origin: .image)
                    self.phase = .choosing
                }
            }
        case .file:
            break
        }
    }

    // MARK: Running an action

    func run(_ action: SmartAction) {
        guard let source, !source.text.isEmpty else { return }
        cancelWork()
        cancelVoice()
        picker = nil
        clearResult()
        self.action = action
        lastUsed = Date()
        if case .translate(let code) = action { remember(language: code) }
        phase = .working(Self.workingLabel(for: action))
        let text = source.text
        work = Task { @MainActor in await self.perform(action, on: text) }
    }

    private func perform(_ action: SmartAction, on text: String) async {
        switch action {
        case .translate(let code):
            let (input, cut) = HoverbirdAI.fit(text, maxWords: action.maxWords)
            let outcome = await SmartTranslator.translate(input, to: code) { [weak self] partial in
                guard let self, self.action == action else { return }
                self.output = partial
            }
            guard !Task.isCancelled, self.action == action else { return }
            switch outcome {
            case .translated(let translated, let from):
                output = translated
                note = cut ? "From \(from) · only the first \(action.maxWords.formatted()) words" : "From \(from)"
                phase = .done
            case .alreadyIn(let name):
                phase = .failed("This is already in \(name).", nil)
            case .needsDownload(let pair):
                phase = .failed("\(pair) needs a one-time download for Apple's translator (System Settings › General › Language & Region › Translation Languages).", .downloadLanguage)
            case .unsupported(let message), .failed(let message):
                phase = .failed(message, nil)
            }

        case .extract:
            guard aiReady() else { return }
            let (input, cut) = HoverbirdAI.fit(text, maxWords: action.maxWords)
            do {
                let filled = try await HoverbirdAI.shared.fill(
                    [AIField("todos", "Each task someone has to do, as a short to-do line that starts with a verb.", isList: true),
                     AIField("dates", "Each date, deadline, time or event, with what happens then, e.g. \"Fri 20 Dec, 3 pm: design review\".", isList: true),
                     AIField("people", "Each person, team or organisation mentioned, by name.", isList: true)],
                    prompt: SmartPrompts.prompt(for: action, text: input),
                    instructions: SmartPrompts.instructions(for: action), purpose: .transform)
                guard !Task.isCancelled, self.action == action else { return }
                let found = SmartExtraction(todos: filled.lists["todos"] ?? [], dates: filled.lists["dates"] ?? [],
                                            people: filled.lists["people"] ?? [])
                extraction = found
                output = found.isEmpty ? "No to-dos, dates or names in this text." : found.asText
                if cut { note = "Only the first \(action.maxWords.formatted()) words were used." }
                phase = .done
            } catch {
                fail(error, for: action)
            }

        case .summarize where (source?.words ?? 0) > action.maxWords:
            await summarizeLong(text)

        case .summarize, .explain, .rewrite, .custom:
            guard aiReady() else { return }
            let (input, cut) = HoverbirdAI.fit(text, maxWords: action.maxWords)
            if cut { note = "Only the first \(action.maxWords.formatted()) words were used." }
            do {
                let words = input.split(whereSeparator: \.isWhitespace).count
                for try await partial in HoverbirdAI.shared.stream(SmartPrompts.prompt(for: action, text: input),
                                                                  instructions: SmartPrompts.instructions(for: action),
                                                                  purpose: .transform,
                                                                  maxAnswerTokens: SmartPrompts.maxAnswerTokens(for: action, words: words),
                                                                  steady: SmartPrompts.isSteady(action)) {
                    guard !Task.isCancelled, self.action == action else { return }
                    output = SmartPrompts.clean(partial)
                }
                guard !Task.isCancelled, self.action == action else { return }
                output = SmartPrompts.clean(output)
                phase = output.isEmpty ? .failed("The model didn't answer. Try again.", nil) : .done
            } catch {
                fail(error, for: action)
            }
        }
    }

    /// Long text: a few bullet points per part, then one summary of the parts.
    private func summarizeLong(_ text: String) async {
        guard aiReady() else { return }
        let action = SmartAction.summarize
        let all = Self.split(text, wordsPerPart: 1_200)
        let parts = Array(all.prefix(8))
        if all.count > parts.count { note = "Summarized the first \((1_200 * parts.count).formatted()) words." }
        var notes: [String] = []
        for (index, part) in parts.enumerated() {
            phase = .working("Reading part \(index + 1) of \(parts.count)…")
            do {
                var partNotes = ""
                for try await partial in HoverbirdAI.shared.stream("<text>\n\(part)\n</text>", instructions: SmartPrompts.partInstructions,
                                                                  purpose: .transform, maxAnswerTokens: 250, steady: true) {
                    partNotes = partial
                }
                notes.append(SmartPrompts.clean(partNotes))
            } catch {
                fail(error, for: action)
                return
            }
            guard !Task.isCancelled, self.action == action else { return }
        }
        phase = .working("Putting it together…")
        let joined = HoverbirdAI.fit(notes.joined(separator: "\n"), maxWords: HoverbirdAI.wordsPerRequest).text
        do {
            for try await partial in HoverbirdAI.shared.stream("<text>\n\(joined)\n</text>",
                                                              instructions: SmartPrompts.combineInstructions, purpose: .transform,
                                                              maxAnswerTokens: 450, steady: true) {
                guard !Task.isCancelled, self.action == action else { return }
                output = SmartPrompts.clean(partial)
            }
            guard !Task.isCancelled, self.action == action else { return }
            output = SmartPrompts.clean(output)
            phase = .done
        } catch {
            fail(error, for: action)
        }
    }

    // MARK: Voice and typing

    var isListening: Bool { VoiceInput.shared.owner == Self.voiceOwner && VoiceInput.shared.isListening }

    func toggleVoice() {
        if isListening { finishVoice() } else { startVoice() }
    }

    func startVoice() {
        guard source != nil, !source!.text.isEmpty else { return }
        cancelWork()
        picker = nil
        clearResult()
        releaseRequested = false
        phase = .listening
        lastUsed = Date()
        Task { @MainActor in
            let started = await VoiceInput.shared.start(owner: Self.voiceOwner, pauseAfter: 1.8) { [weak self] in
                self?.finishVoice()
            }
            guard self.phase == .listening else { return }
            if !started {
                if case .failed(let message) = VoiceInput.shared.state {
                    let fix: SmartFix? = message.contains("Microphone") ? .microphone : nil
                    self.phase = .failed(message, fix)
                } else {
                    self.phase = .choosing
                }
            } else if self.releaseRequested {
                self.finishVoice()
            }
        }
    }

    /// Stop listening and do what was said.
    func finishVoice() {
        guard phase == .listening else { return }
        guard VoiceInput.shared.state == .listening else {
            // Still starting (e.g. ⌃⌥T tapped, not held): finish once it's listening.
            releaseRequested = true
            return
        }
        phase = .working("Got it…")
        Task { @MainActor in
            let said = await VoiceInput.shared.stop()
            guard self.phase == .working("Got it…") else { return }
            guard let action = SmartIntent.action(for: said) else {
                self.phase = .failed("Didn't catch that. Press the microphone and try again.", nil)
                return
            }
            self.run(action)
        }
    }

    /// Hold ⌃⌥T: talk about what you copied last (or the text already open here).
    func holdToTalkBegan() {
        guard Self.isAvailable, Defaults[.voiceEnabled] else { return }
        if isListening { return }
        if source == nil || phase.isWorking {
            guard let latest = ClipboardManager.shared.items.first(where: { $0.kind == .text || $0.kind == .link }),
                  let text = latest.text, !text.isEmpty else {
                IslandActivityHub.shared.showPill(.info(symbol: "doc.on.clipboard", text: "Copy some text first, then hold ⌃⌥T", tint: .orange), duration: 2.6)
                return
            }
            begin(text: text, origin: .clipboard)
        }
        NotificationCenter.default.post(name: .islandOpenTab, object: NotchViews.clipboard)
        startVoice()
    }

    func holdToTalkEnded() {
        guard phase == .listening else { return }
        finishVoice()
    }

    func openTyping() {
        guard source != nil else { return }
        cancelVoice()
        if phase == .listening { phase = .choosing }
        SmartPromptPanelController.shared.show()
    }

    /// From the typing panel.
    func submitTyped(_ instruction: String) {
        let clean = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let action = SmartIntent.action(for: clean) else { return }
        run(action)
        NotificationCenter.default.post(name: .islandOpenTab, object: NotchViews.clipboard)
    }

    // MARK: Result buttons

    func copyResult() {
        guard !output.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(output, forType: .string)
    }

    /// Copies, closes the island and pastes into the app you were in (needs Accessibility).
    func pasteResult() {
        copyResult()
        guard AXIsProcessTrusted() else {
            IslandActivityHub.shared.showPill(.info(symbol: "doc.on.clipboard", text: "Copied: press ⌘V to paste", tint: .white), duration: 2.4)
            return
        }
        NotificationCenter.default.post(name: .islandCloseAll, object: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            let src = CGEventSource(stateID: .combinedSessionState)
            let down = CGEvent(keyboardEventSource: src, virtualKey: 0x09, keyDown: true)
            let up = CGEvent(keyboardEventSource: src, virtualKey: 0x09, keyDown: false)
            down?.flags = .maskCommand
            up?.flags = .maskCommand
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
    }

    func toggleReadAloud() {
        if VoiceOutput.shared.isSpeaking { VoiceOutput.shared.stop() } else { VoiceOutput.shared.speak(output) }
    }

    func saveToNotes() {
        guard !output.isEmpty, !savedToNotes else { return }
        let store = NotesStore.shared
        let heading = action.map { "\($0.title) · \(Date().formatted(date: .abbreviated, time: .shortened))" } ?? "Smart Actions"
        let entry = heading + "\n" + output
        store.note = store.note.isEmpty ? entry : store.note + "\n\n" + entry
        savedToNotes = true
    }

    func addTodos() {
        guard let todos = extraction?.todos, !todos.isEmpty, !addedTodos else { return }
        for todo in todos { NotesStore.shared.add(todo) }
        addedTodos = true
    }

    func fix(_ fix: SmartFix) {
        switch fix {
        case .downloadLanguage: SmartTranslator.openTranslationLanguages()
        case .appleIntelligence: AssistantSettingsView.openAppleIntelligenceSettings()
        case .microphone: AssistantSettingsView.openMicrophoneSettings()
        }
    }

    // MARK: Leaving

    /// Back: from a result to the actions; from the actions to the Clipboard strip.
    func back() {
        if picker != nil {
            picker = nil
        } else if action != nil || phase != .choosing {
            stopEverything()
            clearResult()
            phase = .choosing
        } else {
            close()
        }
    }

    func close() {
        stopEverything()
        clearResult()
        source = nil
        phase = .choosing
    }

    /// Opening the Clipboard tab much later starts fresh.
    func expireIfStale() {
        guard isActive, !phase.isWorking, !isListening, Date().timeIntervalSince(lastUsed) > Self.staleAfter else { return }
        close()
    }

    // MARK: Helpers

    var translateChoices: [String] {
        var seen = Set<String>()
        return (Defaults[.smartActionsRecentLanguages] + SmartLanguages.common).filter { seen.insert($0).inserted }
    }

    private func remember(language code: String) {
        var recent = Defaults[.smartActionsRecentLanguages].filter { $0 != code }
        recent.insert(code, at: 0)
        Defaults[.smartActionsRecentLanguages] = Array(recent.prefix(4))
    }

    private func aiReady() -> Bool {
        let ai = HoverbirdAI.shared
        ai.refreshStatus()
        guard ai.isReady else {
            phase = .failed(AIError.notReady(ai.status).message, ai.status.opensSystemSettings ? .appleIntelligence : nil)
            return false
        }
        return true
    }

    private func fail(_ error: Error, for action: SmartAction) {
        guard self.action == action else { return }
        let aiError = error as? AIError
        if aiError?.isCancellation == true || error is CancellationError { return }
        phase = .failed(aiError?.message ?? error.localizedDescription, nil)
    }

    private func clearResult() {
        action = nil
        output = ""
        extraction = nil
        note = nil
        addedTodos = false
        savedToNotes = false
    }

    private func cancelWork() {
        work?.cancel()
        work = nil
    }

    private func cancelVoice() {
        releaseRequested = false
        if VoiceInput.shared.owner == Self.voiceOwner { VoiceInput.shared.cancel() }
    }

    private func stopEverything() {
        cancelWork()
        cancelVoice()
        picker = nil
        if VoiceOutput.shared.isSpeaking { VoiceOutput.shared.stop() }
    }

    static func workingLabel(for action: SmartAction) -> String {
        switch action {
        case .summarize: return "Summarizing…"
        case .explain: return "Explaining…"
        case .translate(let code): return "Translating into \(SmartLanguages.name(of: code))…"
        case .rewrite: return "Rewriting…"
        case .extract: return "Finding to-dos and dates…"
        case .custom: return "Working on it…"
        }
    }

    /// Splits text into parts of about `wordsPerPart` words.
    nonisolated static func split(_ text: String, wordsPerPart: Int) -> [String] {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return [] }
        return stride(from: 0, to: words.count, by: wordsPerPart).map { start in
            words[start..<min(start + wordsPerPart, words.count)].joined(separator: " ")
        }
    }
}
