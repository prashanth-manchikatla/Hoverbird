//
//  HoverbirdAI.swift
//  Hoverbird · Assistant
//
//  One way in to AI for every Hoverbird feature (Smart Actions, Rubber Bird, and what comes next).
//  Today it runs Apple's on-device model (Foundation Models, macOS 26+): free, offline, and nothing
//  leaves the Mac. Other backends (your own Claude key, Apple's Private Cloud Compute on macOS 27)
//  can slot in behind the same calls later.
//
//  Idle cost: nothing. No model session exists until a feature asks for one; every call makes its
//  own session and lets it go when it's done.
//
//  The model is small (about 3 billion parameters) and its context is 4,096 tokens for the
//  instructions, the prompt and the answer together, so features cut long text with `fit`.
//

import Defaults
import Foundation

/// Whether Hoverbird can use AI right now, and if not, why, in words a person can act on.
enum AIStatus: Equatable, Sendable {
    case ready
    /// Settings › AI & Voice › "Use AI in Hoverbird" is off.
    case turnedOff
    case needsMacOS26
    case appleIntelligenceOff
    case notEligible
    case modelDownloading
    case unavailable(String)

    var isReady: Bool { self == .ready }

    var title: String {
        switch self {
        case .ready: return "Ready"
        case .turnedOff: return "Turned off"
        case .needsMacOS26: return "Needs macOS 26"
        case .appleIntelligenceOff: return "Apple Intelligence is off"
        case .notEligible: return "Not available on this Mac"
        case .modelDownloading: return "Getting ready"
        case .unavailable: return "Not available right now"
        }
    }

    var detail: String {
        switch self {
        case .ready:
            return "Apple's on-device model runs on this Mac. It's free, it works offline, and nothing you send it leaves your Mac."
        case .turnedOff:
            return "Hoverbird's AI features are off. Turn on “Use AI in Hoverbird” to use them."
        case .needsMacOS26:
            return "Apple's on-device model comes with macOS 26 Tahoe. Hoverbird's other features work as before."
        case .appleIntelligenceOff:
            return "Turn on Apple Intelligence in System Settings › Apple Intelligence & Siri, then come back."
        case .notEligible:
            return "Apple Intelligence needs a Mac with Apple silicon."
        case .modelDownloading:
            return "macOS is still downloading Apple's model. This happens once; try again in a few minutes."
        case .unavailable(let reason):
            return "Apple's on-device model isn't available (\(reason))."
        }
    }

    /// The fix is in System Settings (turn Apple Intelligence on, or wait for the download there).
    var opensSystemSettings: Bool { self == .appleIntelligenceOff || self == .modelDownloading }
}

/// What the text is, so the model applies the right safety filter.
enum AIPurpose: Sendable {
    /// Questions, conversation, anything the model writes itself.
    case general
    /// The user's own text being summarized, rewritten, translated or sorted. Apple's filter for this
    /// is less strict about the content of the text, which is what's being transformed.
    case transform
}

/// One field of a structured answer (see `HoverbirdAI.fill`).
struct AIField: Sendable, Equatable {
    let name: String
    let description: String
    var isList = false

    init(_ name: String, _ description: String, isList: Bool = false) {
        self.name = name
        self.description = description
        self.isList = isList
    }
}

/// A structured answer: text fields and list fields by name (missing ones are empty).
struct AIFilled: Sendable, Equatable {
    var text: [String: String] = [:]
    var lists: [String: [String]] = [:]
}

/// Every error from HoverbirdAI, already in plain words for the island.
struct AIError: LocalizedError, Equatable, Sendable {
    let message: String
    /// The user stopped it; show nothing.
    var isCancellation = false

    var errorDescription: String? { message }

    static func notReady(_ status: AIStatus) -> AIError { AIError(message: "\(status.title). \(status.detail)") }
    static let cancelled = AIError(message: "Stopped", isCancellation: true)
    static let tooLong = AIError(message: "That's too much text for Apple's on-device model at once. Try a shorter part.")
}

@MainActor
final class HoverbirdAI: ObservableObject {
    static let shared = HoverbirdAI()

    @Published private(set) var status: AIStatus = .needsMacOS26

    /// Roughly how many words fit in one request with room left for the answer (4,096 tokens in all;
    /// English is about 1.3 tokens a word).
    nonisolated static let wordsPerRequest = 1_600

    private init() {
        refreshStatus()
    }

    var isReady: Bool { status.isReady }

    /// Cheap: asks macOS whether the model is there. Call it when an AI screen appears.
    func refreshStatus() {
        let next: AIStatus
        if !Defaults[.assistantEnabled] {
            next = .turnedOff
        } else if #available(macOS 26.0, *) {
            next = OnDeviceModel.status()
        } else {
            next = .needsMacOS26
        }
        if next != status { status = next }
    }

    /// Longest answer by default, in tokens. Without a cap a small model can run on until the whole
    /// 4K context is used (seen in testing with text that tried to give it instructions).
    nonisolated static let defaultMaxAnswerTokens = 1_000

    /// One answer, streamed: each element is the whole answer so far.
    /// `steady`: always pick the likeliest words (greedy sampling) — for edits that must follow the
    /// instruction exactly (rewrites), at the cost of variety.
    func stream(_ prompt: String, instructions: String, purpose: AIPurpose = .general,
                maxAnswerTokens: Int = HoverbirdAI.defaultMaxAnswerTokens, steady: Bool = false) -> AsyncThrowingStream<String, Error> {
        refreshStatus()
        guard isReady else { return Self.failing(.notReady(status)) }
        if #available(macOS 26.0, *) {
            return OnDeviceModel.stream(prompt: prompt, instructions: instructions, purpose: purpose,
                                        maxAnswerTokens: maxAnswerTokens, steady: steady)
        }
        return Self.failing(.notReady(.needsMacOS26))
    }

    /// One answer, all at once.
    func respond(_ prompt: String, instructions: String, purpose: AIPurpose = .general,
                 maxAnswerTokens: Int = HoverbirdAI.defaultMaxAnswerTokens) async throws -> String {
        var last = ""
        for try await snapshot in stream(prompt, instructions: instructions, purpose: purpose, maxAnswerTokens: maxAnswerTokens) { last = snapshot }
        return last
    }

    /// A structured answer: the model fills in named fields (a line of text, or a list of lines).
    /// E.g. [AIField("todos", "Each task to do", isList: true), AIField("summary", "One sentence")].
    func fill(_ fields: [AIField], prompt: String, instructions: String, purpose: AIPurpose = .general) async throws -> AIFilled {
        refreshStatus()
        guard isReady else { throw AIError.notReady(status) }
        guard #available(macOS 26.0, *) else { throw AIError.notReady(.needsMacOS26) }
        return try await OnDeviceModel.fill(fields, prompt: prompt, instructions: instructions, purpose: purpose)
    }

    /// A chat that remembers earlier turns (Rubber Bird). It trims itself when the context fills up.
    func conversation(instructions: String, purpose: AIPurpose = .general) -> AIConversation {
        AIConversation(instructions: instructions, purpose: purpose)
    }

    /// Cuts `text` to about `maxWords` words (and a matching number of characters, for languages
    /// written without spaces). Returns whether anything was cut.
    nonisolated static func fit(_ text: String, maxWords: Int) -> (text: String, wasCut: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let maxCharacters = maxWords * 7
        var words = 0
        var inWord = false
        var cut: String.Index?
        var index = trimmed.startIndex
        var characters = 0
        while index < trimmed.endIndex {
            let isSpace = trimmed[index].isWhitespace
            if !isSpace && !inWord {
                words += 1
                if words > maxWords { cut = index; break }
            }
            inWord = !isSpace
            characters += 1
            if characters > maxCharacters { cut = index; break }
            index = trimmed.index(after: index)
        }
        guard let cut else { return (trimmed, false) }
        return (String(trimmed[..<cut]).trimmingCharacters(in: .whitespacesAndNewlines), true)
    }

    nonisolated static func failing(_ error: AIError) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish(throwing: error) }
    }
}

/// A multi-turn chat with the model. Keeps the turns itself, so when the 4K context fills up it
/// starts a fresh model session that carries the instructions and the last few turns.
@MainActor
final class AIConversation {
    let instructions: String
    let purpose: AIPurpose
    private(set) var history: [(user: String, reply: String)] = []
    /// The live model session (a LanguageModelSession on macOS 26), made on first use.
    private var session: AnyObject?

    init(instructions: String, purpose: AIPurpose) {
        self.instructions = instructions
        self.purpose = purpose
    }

    /// Loads the model ahead of the first question, so the first answer comes faster.
    func prewarm() {
        guard HoverbirdAI.shared.isReady else { return }
        if #available(macOS 26.0, *) { liveSession().prewarm() }
    }

    func send(_ userText: String) async throws -> String {
        var last = ""
        for try await snapshot in stream(userText) { last = snapshot }
        return last
    }

    func stream(_ userText: String) -> AsyncThrowingStream<String, Error> {
        HoverbirdAI.shared.refreshStatus()
        guard HoverbirdAI.shared.isReady else { return HoverbirdAI.failing(.notReady(HoverbirdAI.shared.status)) }
        guard #available(macOS 26.0, *) else { return HoverbirdAI.failing(.notReady(.needsMacOS26)) }
        return AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                var retried = false
                while true {
                    do {
                        var reply = ""
                        let options = OnDeviceModel.options(maxAnswerTokens: HoverbirdAI.defaultMaxAnswerTokens)
                        for try await snapshot in self.liveSession().streamResponse(to: userText, options: options) {
                            reply = snapshot.content
                            continuation.yield(reply)
                        }
                        self.history.append((userText, reply))
                        continuation.finish()
                        return
                    } catch {
                        let mapped = OnDeviceModel.map(error)
                        if mapped == .tooLong && !retried {
                            // Context full: start over with the instructions and the latest turns.
                            retried = true
                            self.session = nil
                            continue
                        }
                        continuation.finish(throwing: mapped)
                        return
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Forget the turns (the next message starts a new chat).
    func reset() {
        history.removeAll()
        session = nil
    }

    @available(macOS 26.0, *)
    private func liveSession() -> OnDeviceModel.Session {
        if let existing = session as? OnDeviceModel.Session { return existing }
        let made = OnDeviceModel.session(instructions: instructionsWithRecentTurns(), purpose: purpose)
        session = made
        return made
    }

    /// The instructions, plus the last turns when a fresh session has to take over a long chat.
    private func instructionsWithRecentTurns() -> String {
        guard !history.isEmpty else { return instructions }
        let recent = history.suffix(3).map { "User: \(HoverbirdAI.fit($0.user, maxWords: 120).text)\nYou: \(HoverbirdAI.fit($0.reply, maxWords: 60).text)" }
        return instructions + "\n\nThe conversation so far (latest turns):\n" + recent.joined(separator: "\n")
    }
}
