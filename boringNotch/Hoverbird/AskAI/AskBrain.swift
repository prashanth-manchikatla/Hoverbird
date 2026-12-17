//
//  AskBrain.swift
//  Hoverbird · Ask Hoverbird
//
//  Hoverbird's own intelligence for everything the word rules don't know, on Apple Intelligence's
//  on-device model (macOS 26). One structured answer says what the request is:
//  - "do": Hoverbird things. The model writes command lines from AskSkills; AskParser reads them like
//    typed text (so nothing unknown can run), and Hoverbird asks before doing a guess that changes
//    something ("Did you mean…?", answered with Do it, Cancel, or a spoken yes / no).
//  - "chat": small talk, writing, maths, explanations, and questions about this Mac right now (a short
//    "Right now" note is in the prompt: time, what's playing, timers, Coffee, battery, weather, next
//    event). Answered on the Mac, word by word.
//  - "lookup": facts the small model may not know → Apple Intelligence's bigger model on Private Cloud
//    Compute through the "Hoverbird Ask" shortcut (AskCloud), or answered here with a caveat.
//  The "Right now" note and your requests stay on the Mac; only lookups go to Apple's cloud, and only
//  the question (and the conversation so far).
//

import Defaults
import Foundation
import FoundationModels

/// What a request is, as the on-device model sees it.
enum AskBrainKind: String, CaseIterable, Sendable {
    case act = "do"
    case chat
    case lookup
    /// Something Hoverbird can't do yet: the island says so, and offers Report.
    case cannot
}

/// The model's answer so far (it streams).
struct AskBrainThought: Equatable, Sendable {
    var kind: AskBrainKind?
    var lines: [String] = []
    var answer = ""
    var finished = false
}

/// One question and its answer, so "and tomorrow?" makes sense.
struct AskTurn: Equatable, Sendable {
    let question: String
    let answer: String
    /// The answer came from this Mac (its "Right now" note, notifications, a command): it's never sent
    /// to Apple's cloud model with a later question.
    var local = true
    var date = Date()
}

@MainActor
enum AskBrain {
    /// The model has this long to decide before Hoverbird gives up (the first request after a while
    /// also loads the model).
    static let timeout: Duration = .seconds(9)
    static let maxAnswerTokens = 360

    /// Apple Intelligence is on, the model is ready, and "Use AI in Hoverbird" is on.
    static var isAvailable: Bool {
        guard Defaults[.assistantEnabled] else { return false }
        HoverbirdAI.shared.refreshStatus()
        return HoverbirdAI.shared.isReady
    }

    static let instructions = """
    You are Hoverbird, a friendly, helpful assistant that lives in the notch at the top of the user's Mac. \
    Hoverbird is a Mac app; its island shows music, notifications, the clipboard, timers, notes, screen captures, \
    the calendar, windows, a system monitor and AI usage, and it can do the things listed at the end.

    Choose "kind":
    - "do": the user wants Hoverbird to do one or more things from the list. Put the matching lines in "commands", \
    in the order asked. Copy each line exactly, choosing one option between " | " and replacing the <parts> with the \
    user's own words. Leave "answer" empty.
    - "chat": greetings, small talk, how you are, thanks, jokes, opinions, advice, writing or rewriting text, maths, \
    everyday explanations, how to use a Mac or Hoverbird, and questions the "Right now" note answers (the time, the \
    date, what's playing, timers, Coffee, the battery, the weather, the next event). Put a short, warm answer in \
    "answer": one to three sentences unless the user asks for more, plain text, no lists unless asked. Leave \
    "commands" empty.
    - "lookup": questions that need facts you may not know well or that change over time: people, places, \
    history, science, products, prices, sport, news, rare words. Leave "commands" and "answer" empty.
    - "cannot": the user wants Hoverbird (or the Mac) to do something that isn't in the list, such as sending a \
    message, editing a file or changing something Hoverbird can't change. Put one short sentence in "answer" saying \
    what Hoverbird can't do yet. Leave "commands" empty.
    Never write a command that isn't in the list.
    Answer the new request itself. The earlier conversation is only there so follow-ups like "and tomorrow?" make \
    sense: never repeat an earlier answer.
    Speech can be misheard: "eye usage" means AI usage, "versus code" means VS Code.

    What Hoverbird can do:
    """ + "\n" + AskSkills.catalog

    /// For answering on the Mac when there's no cloud model (or it failed).
    static let answerInstructions = """
    You are Hoverbird, a friendly assistant in the notch of the user's Mac. Answer the request directly and \
    briefly: at most four sentences, plain text. If you're not sure of a fact, say so instead of guessing. \
    You can't browse the web, so for news, scores or prices say you can't look that up. Answer the new request \
    itself: the earlier conversation is only there so follow-ups make sense, so never repeat an earlier answer.
    """

    // MARK: Asking the model

    /// Loads the model and reads the instructions ahead of a request (a key press, the Ask field, the
    /// Home field), so the answer starts sooner.
    static func prewarm() {
        guard isAvailable else { return }
        if #available(macOS 26.0, *) { AskBrainEngine.shared.prewarm() }
    }

    /// The model's thoughts about `request`, as they stream. Throws AIError.
    static func think(_ request: String, note: String, history: [AskTurn]) -> AsyncThrowingStream<AskBrainThought, Error> {
        guard isAvailable else { return failing(.notReady(HoverbirdAI.shared.status)) }
        guard #available(macOS 26.0, *) else { return failing(.notReady(.needsMacOS26)) }
        return AskBrainEngine.shared.think(prompt(request: request, note: note, history: history))
    }

    private static func failing(_ error: AIError) -> AsyncThrowingStream<AskBrainThought, Error> {
        AsyncThrowingStream { $0.finish(throwing: error) }
    }

    // MARK: Pure helpers (tested)

    /// What the model reads for one request. Earlier turns are marked as only there for follow-ups, and the
    /// new request comes last, on its own: a small model otherwise tends to answer the last question again.
    nonisolated static func prompt(request: String, note: String, history: [AskTurn]) -> String {
        var parts: [String] = []
        if !note.isEmpty { parts.append("Right now:\n" + note) }
        if history.isEmpty {
            parts.append("Request: " + clip(request, 400))
        } else {
            parts.append("Earlier in this conversation (only so follow-ups make sense; never repeat an answer from it):\n" + history.map {
                "User: \(clip($0.question, 200))\nHoverbird: \(clip($0.answer, 400))"
            }.joined(separator: "\n"))
            parts.append("New request (answer this one): " + clip(request, 400))
        }
        return parts.joined(separator: "\n\n")
    }

    /// For an answer written on the Mac (no command list).
    nonisolated static func answerPrompt(question: String, note: String, history: [AskTurn]) -> String {
        prompt(request: question, note: note, history: history)
    }

    /// One line the model wrote, read like typed text. Templates (<…>) and NONE are ignored.
    nonisolated static func command(fromLine raw: String) -> AskCommand? {
        let firstLine = raw.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let line = firstLine.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'`*.-:>•"))
        guard !line.isEmpty, line.lowercased() != "none", !line.contains("<"), !line.contains(">") else { return nil }
        return AskParser.parse(line)
    }

    /// The model's lines as commands, in order, without repeats (at most four).
    nonisolated static func commands(fromLines lines: [String]) -> [AskCommand] {
        var result: [AskCommand] = []
        for line in lines {
            guard let command = command(fromLine: line), !result.contains(command) else { continue }
            // One request can't keep the Mac awake twice or show two sections: a later line of the same kind
            // replaces the earlier one (the model refining itself: "awake", then "awake for 10 min").
            if let kind = command.exclusiveKind, let index = result.firstIndex(where: { $0.exclusiveKind == kind }) {
                result[index] = command
                continue
            }
            result.append(command)
            if result.count == 4 { break }
        }
        return result
    }

    /// Several requests in one sentence ("start a 25 minute timer and turn on coffee"), when every part
    /// is something the word rules know. nil otherwise: the whole sentence is read as one request
    /// ("put Safari on the left and Notes on the right", "add milk and eggs to my to-dos"). Words after
    /// a note or a to-do that aren't a request of their own stay in it ("remind me to call mom and dad").
    nonisolated static func compound(_ text: String) -> [AskCommand]? {
        let pattern = #"\s*(?:,\s*)?\b(?:and then|and also|and|then|also|plus)\b\s+"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        var ranges: [NSRange] = []
        var start = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            ranges.append(NSRange(location: start, length: match.range.location - start))
            start = match.range.location + match.range.length
        }
        ranges.append(NSRange(location: start, length: ns.length - start))
        func words(_ range: NSRange) -> String { ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines) }
        let pieces = ranges.filter { !words($0).isEmpty }
        guard pieces.count >= 2, pieces.count <= 4 else { return nil }
        var parts: [(range: NSRange, command: AskCommand)] = []
        for range in pieces {
            let piece = words(range)
            // A bare app name or a word or two isn't a request of its own ("… and Notes on the right").
            if piece.split(separator: " ").count >= 2, let command = AskParser.parse(piece) {
                parts.append((range, command))
                continue
            }
            guard let last = parts.last, endsInFreeText(words(last.range), last.command) else { return nil }
            let merged = NSUnionRange(last.range, range)
            guard let again = AskParser.parse(words(merged)) else { return nil }
            parts[parts.count - 1] = (merged, again)
        }
        guard parts.count >= 2 else { return nil }
        let commands = parts.map(\.command)
        // The whole sentence as one request wins when it means the same kind of thing (a split, a note…).
        if let whole = AskParser.parse(text), commands.allSatisfy({ sameKind($0, whole) }) { return nil }
        return commands
    }

    /// A note or to-do whose own words run to the end ("keep a note of call mom"), so words after an
    /// "and" may belong to it; "add milk to my to-dos" ends with its list instead.
    private nonisolated static func endsInFreeText(_ piece: String, _ command: AskCommand) -> Bool {
        switch command {
        case .note, .todo:
            let lower = piece.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            let lists = ["note", "notes", "todo", "todos", "to-do", "to-dos", "to do", "to dos", "to do list", "todo list",
                         "list", "task", "tasks", "checklist", "reminders"]
            return !lists.contains { lower.hasSuffix(" " + $0) }
        default:
            return false
        }
    }

    private nonisolated static func sameKind(_ a: AskCommand, _ b: AskCommand) -> Bool {
        switch (a, b) {
        case (.note, .note), (.todo, .todo), (.split, .split), (.snapApp, .split), (.split, .snapApp): return true
        default: return false
        }
    }

    /// A spoken or typed answer to "Did you mean…?": true = yes, false = no, nil = something else.
    nonisolated static func reply(toConfirm text: String) -> Bool? {
        let words = text.lowercased()
            .components(separatedBy: CharacterSet.letters.union(.whitespaces).union(CharacterSet(charactersIn: "'")).inverted)
            .joined()
            .split(separator: " ").joined(separator: " ")
        let yes: Set<String> = ["yes", "yeah", "yep", "yup", "sure", "ok", "okay", "do it", "go ahead", "please do",
                                "yes please", "yes do it", "confirm", "correct", "that's right", "thats right", "right",
                                "go", "fine", "alright", "all right", "sounds good", "perfect"]
        let no: Set<String> = ["no", "nope", "nah", "cancel", "don't", "dont", "do not", "stop", "never mind",
                               "nevermind", "no thanks", "no thank you", "wrong", "not that"]
        if yes.contains(words) { return true }
        if no.contains(words) { return false }
        return nil
    }

    /// The model gave an earlier answer again instead of answering (small models can, with the
    /// conversation in the prompt): the same words as its answer to a different earlier question, or most
    /// of them. Hoverbird then asks again without the conversation.
    nonisolated static func repeatsEarlier(_ answer: String, question: String, history: [AskTurn]) -> Bool {
        let mine = plain(answer)
        guard mine.count >= 8 else { return false }
        let asked = plain(question)
        return history.contains { turn in
            let earlier = plain(turn.answer)
            guard plain(turn.question) != asked, earlier.count >= 8 else { return false }
            if earlier == mine { return true }
            // Part of the earlier answer, or the earlier answer with a few words more.
            let (short, long) = earlier.count < mine.count ? (earlier, mine) : (mine, earlier)
            return short.count >= 20 && long.contains(short) && short.count * 10 >= long.count * 7
        }
    }

    /// While an answer is being written: so far it's word for word an earlier answer to a different
    /// question, so it may be one again (it isn't shown until it says something new).
    nonisolated static func mayRepeatEarlier(_ partial: String, question: String, history: [AskTurn]) -> Bool {
        let mine = plain(partial)
        guard !mine.isEmpty else { return false }
        let asked = plain(question)
        return history.contains { plain($0.question) != asked && plain($0.answer).hasPrefix(mine) }
    }

    /// Lowercase words without punctuation: "Hello! I'm fine." → "hello i m fine".
    nonisolated static func plain(_ text: String) -> String {
        text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// A chat answer that says Hoverbird can't do what was asked ("Hoverbird can't send emails yet").
    /// Only answers about Hoverbird or "I" count, so "you can't divide by zero" isn't one.
    nonisolated static func saysCannot(_ answer: String) -> Bool {
        var text = " " + plain(answer.replacingOccurrences(of: "\u{2019}", with: "'")) + " "
        // "I can't wait", "I can't believe": not about doing something.
        for phrase in [" can t wait ", " can t believe ", " cannot wait ", " cannot believe "] {
            text = text.replacingOccurrences(of: phrase, with: " ")
        }
        let cannot = ["can t", "cannot", "can not", "m not able to", "am not able to", "is not able to", "isn t able to",
                      "m unable to", "am unable to", "is unable to", "don t have a way to", "doesn t have a way to",
                      "doesn t support", "don t support", "does not support", "do not support"]
        for subject in ["hoverbird", "i"] where cannot.contains(where: { text.contains(" \(subject) \($0) ") }) {
            return true
        }
        return text.contains(" not something hoverbird can do ") || text.contains(" can t do that yet ")
    }

    nonisolated static func clip(_ text: String, _ limit: Int) -> String {
        text.count <= limit ? text : String(text.prefix(limit)) + "…"
    }
}

// MARK: - The model session

@available(macOS 26.0, *)
@MainActor
final class AskBrainEngine {
    static let shared = AskBrainEngine()
    /// A session that already read the instructions (prewarmed); used once, then a fresh one.
    private var spare: LanguageModelSession?

    func prewarm() {
        guard spare == nil else { return }
        let session = OnDeviceModel.session(instructions: AskBrain.instructions, purpose: .general)
        session.prewarm()
        spare = session
    }

    private func takeSession() -> LanguageModelSession {
        if let spare {
            self.spare = nil
            return spare
        }
        return OnDeviceModel.session(instructions: AskBrain.instructions, purpose: .general)
    }

    /// kind, then commands, then answer: generated in that order, so the kind is known first.
    static let schema: GenerationSchema? = {
        let kind = DynamicGenerationSchema(name: "Kind", description: "What the request is",
                                           anyOf: AskBrainKind.allCases.map(\.rawValue))
        let properties = [
            DynamicGenerationSchema.Property(name: "kind", description: "do, chat, lookup or cannot", schema: kind),
            DynamicGenerationSchema.Property(name: "commands", description: "For do: Hoverbird command lines from the list, filled in",
                                             schema: DynamicGenerationSchema(arrayOf: DynamicGenerationSchema(type: String.self),
                                                                             maximumElements: 4)),
            DynamicGenerationSchema.Property(name: "answer", description: "For chat: the short answer; for cannot: what Hoverbird can't do yet; otherwise empty",
                                             schema: DynamicGenerationSchema(type: String.self)),
        ]
        return try? GenerationSchema(root: DynamicGenerationSchema(name: "Reply", properties: properties), dependencies: [])
    }()

    func think(_ prompt: String) -> AsyncThrowingStream<AskBrainThought, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                guard let schema = Self.schema else {
                    continuation.finish(throwing: AIError(message: "Hoverbird's AI couldn't start (its answer format didn't load)."))
                    return
                }
                let session = self.takeSession()
                let options = GenerationOptions(sampling: .greedy, maximumResponseTokens: AskBrain.maxAnswerTokens)
                do {
                    var last = AskBrainThought()
                    for try await snapshot in session.streamResponse(to: prompt, schema: schema, options: options) {
                        try Task.checkCancellation()
                        last = Self.thought(from: snapshot.rawContent)
                        continuation.yield(last)
                    }
                    last.finished = true
                    continuation.yield(last)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: OnDeviceModel.map(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func thought(from content: GeneratedContent) -> AskBrainThought {
        var thought = AskBrainThought()
        if let kind = try? content.value(String?.self, forProperty: "kind") {
            thought.kind = AskBrainKind(rawValue: kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }
        if let lines = try? content.value([String]?.self, forProperty: "commands") {
            thought.lines = lines
        }
        if let answer = try? content.value(String?.self, forProperty: "answer") {
            thought.answer = answer
        }
        return thought
    }
}
