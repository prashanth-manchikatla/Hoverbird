//
//  AskCloud.swift
//  Hoverbird · Ask Hoverbird
//
//  Apple Intelligence's bigger model, on Apple's Private Cloud Compute, for questions that need facts
//  (AskBrain's "lookup"). Apple doesn't let apps call Siri or this model directly; the one way in is the
//  Shortcuts action "Use Model". So Hoverbird makes a tiny shortcut, "Hoverbird Ask" (Use Model with the
//  shortcut's input, then Stop and Output), signs it with the `shortcuts` tool, and opens it once so you
//  can click Add Shortcut (macOS asks before any app adds a shortcut). Set Up… in Settings › AI & Voice
//  or saying "set up Apple's cloud model" does it. After that a question runs
//  `shortcuts run "Hoverbird Ask"` and the answer shows in the island.
//  Only the question and earlier cloud questions in the same conversation are sent; never the "Right now"
//  note, notifications, answers that came from this Mac, or anything else on it. Files used on the way are
//  owner-only and deleted at once.
//  A run that fails is tried once more after 2 s: Apple's privacy relay sometimes turns a request away with
//  "Invalid client request" while its settings are out of date, and macOS fetches new ones right after
//  (seen 2026-12-17). Shortcuts then shows its own error banner about the run; the island hides that
//  banner (Hoverbird has answered another way) and closes it.
//

import AppKit
import Combine
import Defaults

extension Defaults.Keys {
    /// Settings › AI & Voice › Ask Hoverbird: harder questions go to Apple's cloud model (when the shortcut is set up).
    static let askCloudEnabled = Key<Bool>("askCloudEnabled", default: true)
}

struct AskCloudError: LocalizedError, Equatable {
    enum Kind: Equatable, Sendable {
        /// The "Hoverbird Ask" shortcut isn't in Shortcuts.
        case missing
        case timedOut
        /// The shortcut stopped with an error (Apple's cloud turned the request away, no network…).
        case failed
        /// It ran but sent back no text.
        case empty
        /// Hoverbird couldn't prepare the question or the shortcut.
        case local
    }
    var kind: Kind = .local
    let message: String
    var errorDescription: String? { message }

    init(_ kind: Kind = .local, message: String) {
        self.kind = kind
        self.message = message
    }
}

@MainActor
final class AskCloud: ObservableObject {
    static let shared = AskCloud()
    static let shortcutName = "Hoverbird Ask"
    /// How long a cloud answer may take.
    static let timeout: TimeInterval = 40
    /// A failed run is tried once more after this long (macOS has fetched the relay's new settings by then).
    static let retryDelay: Duration = .seconds(2)
    /// For this long after a run, a Shortcuts error banner about "Hoverbird Ask" is Hoverbird's own.
    static let ownBannerWindow: TimeInterval = 30
    static let shortcutsBundleID = "com.apple.shortcuts"
    /// Runs the `shortcuts` tool (arguments, timeout). Replaceable only so tests can stand in for it.
    nonisolated(unsafe) static var tool: @Sendable ([String], TimeInterval) -> (status: Int32, out: String, err: String) = {
        ShortcutsManager.shortcutsTool($0, timeout: $1)
    }

    enum Setup: Equatable {
        case unknown
        case checking
        case missing
        /// The shortcut opened in Shortcuts; waiting for Add Shortcut.
        case adding
        case ready
        case failed(String)
    }

    @Published private(set) var setup: Setup = .unknown
    private var lastCheck: Date = .distantPast
    /// When Hoverbird last started or finished a run of the shortcut.
    private(set) var lastRun: Date?
    private var watchTask: Task<Void, Never>?

    private init() {}

    /// Set up and switched on: lookups go to the cloud.
    var isReady: Bool { setup == .ready && Defaults[.askCloudEnabled] }

    // MARK: Is the shortcut there?

    /// Looks for "Hoverbird Ask" among your shortcuts (at most every 30 s unless `force`).
    func refresh(force: Bool = false) async {
        if !force, setup == .ready || setup == .checking, Date().timeIntervalSince(lastCheck) < 30 { return }
        // A shortcut that's ready stays usable while it's checked again.
        if setup != .adding && setup != .ready { setup = .checking }
        lastCheck = Date()
        let found = await Task.detached(priority: .utility) { () -> Bool? in
            let result = ShortcutsManager.shortcutsTool(["list"], timeout: 10)
            guard result.status == 0 else { return nil }
            return result.out.split(whereSeparator: \.isNewline)
                .contains { $0.trimmingCharacters(in: .whitespaces) == AskCloud.shortcutName }
        }.value
        switch found {
        case true?: setup = .ready
        case false?: if setup != .adding { setup = .missing }
        case nil: if setup != .adding { setup = .failed("Couldn't read your shortcuts.") }
        }
    }

    // MARK: Asking

    /// Apple Intelligence's cloud model's answer to `prompt`, tried a second time if the first run fails
    /// quickly. Throws AskCloudError.
    func ask(_ prompt: String) async throws -> String {
        // An empty prompt makes Shortcuts ask for one in a dialog of its own.
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AskCloudError(message: "There was no question to send.")
        }
        var attempt = 0
        while true {
            let started = Date()
            lastRun = started
            let result = await Self.runOnce(prompt)
            lastRun = Date()
            switch result {
            case .success(let answer):
                return Self.tidy(answer)
            case .failure(let error):
                if error.kind == .missing { setup = .missing }
                guard Self.shouldRetry(error, attempt: attempt, elapsed: Date().timeIntervalSince(started)) else { throw error }
                attempt += 1
                try? await Task.sleep(for: Self.retryDelay)
                if Task.isCancelled { throw error }
            }
        }
    }

    /// One run of the shortcut, off the main thread.
    private nonisolated static func runOnce(_ prompt: String) async -> Result<String, AskCloudError> {
        let name = Self.shortcutName
        let limit = Self.timeout
        let runTool = Self.tool
        return await Task.detached(priority: .userInitiated) { () -> Result<String, AskCloudError> in
            let fm = FileManager.default
            let folder = fm.temporaryDirectory.appendingPathComponent("hoverbird-ask-\(UUID().uuidString)", isDirectory: true)
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            } catch {
                return .failure(AskCloudError(message: "Couldn't prepare the question."))
            }
            defer { try? fm.removeItem(at: folder) }
            let input = folder.appendingPathComponent("question.txt")
            let output = folder.appendingPathComponent("answer.txt")
            do {
                try prompt.write(to: input, atomically: true, encoding: .utf8)
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: input.path)
            } catch {
                return .failure(AskCloudError(message: "Couldn't prepare the question."))
            }
            let run = runTool(["run", name, "--input-path", input.path, "--output-path", output.path,
                               "--output-type", "public.plain-text"], limit)
            let answer = (try? String(contentsOf: output, encoding: .utf8)) ?? run.out
            return AskCloud.outcome(status: run.status, err: run.err, answer: answer)
        }.value
    }

    // MARK: Hoverbird's own Shortcuts banners

    /// Shortcuts' error banner about a run Hoverbird just made (Hoverbird answered another way).
    func ownsErrorBanner(bundleID: String?, appName: String, title: String, body: String) -> Bool {
        Self.isOwnErrorBanner(bundleID: bundleID, appName: appName, title: title, body: body, lastRun: lastRun, now: Date())
    }

    // MARK: Setting it up (one click in Shortcuts)

    /// Makes the shortcut, signs it, and hands it to Shortcuts, where macOS asks once to Add Shortcut (no
    /// app can add one without that); then watches for it. Settings' Set Up… and "set up Apple's cloud
    /// model" both come here.
    func setUp() async {
        watchTask?.cancel()
        setup = .checking
        switch await Self.makeSignedShortcut() {
        case .failure(let error):
            setup = .failed(error.message)
        case .success(let file):
            setup = .adding
            NSWorkspace.shared.open(file)
            watchForShortcut(cleanUp: file.deletingLastPathComponent())
        }
    }

    /// The "Hoverbird Ask" shortcut signed by macOS, in an owner-only folder of its own (the caller deletes
    /// the folder; on failure it's already gone).
    nonisolated static func makeSignedShortcut() async -> Result<URL, AskCloudError> {
        await Task.detached(priority: .userInitiated) { () -> Result<URL, AskCloudError> in
            let fm = FileManager.default
            let folder = fm.temporaryDirectory.appendingPathComponent("hoverbird-shortcut-\(UUID().uuidString)", isDirectory: true)
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                let unsigned = folder.appendingPathComponent("unsigned.shortcut")
                let data = try PropertyListSerialization.data(fromPropertyList: AskCloud.workflow(), format: .binary, options: 0)
                try data.write(to: unsigned)
                let signed = folder.appendingPathComponent("\(AskCloud.shortcutName).shortcut")
                var sign = ShortcutsManager.shortcutsTool(["sign", "--mode", "people-who-know-me", "--input", unsigned.path,
                                                           "--output", signed.path], timeout: 30)
                if sign.status != 0 {
                    sign = ShortcutsManager.shortcutsTool(["sign", "--mode", "anyone", "--input", unsigned.path,
                                                           "--output", signed.path], timeout: 30)
                }
                guard sign.status == 0, fm.fileExists(atPath: signed.path) else {
                    try? fm.removeItem(at: folder)
                    return .failure(AskCloudError(message: "macOS wouldn't sign the shortcut\(sign.err.isEmpty ? "" : ": \(sign.err)")."))
                }
                try? fm.removeItem(at: unsigned)
                return .success(signed)
            } catch {
                try? fm.removeItem(at: folder)
                return .failure(AskCloudError(message: "Couldn't make the shortcut (\(error.localizedDescription))."))
            }
        }.value
    }

    /// Checks every 2 s (for 3 minutes) whether you clicked Add Shortcut.
    private func watchForShortcut(cleanUp folder: URL) {
        watchTask?.cancel()
        watchTask = Task { @MainActor [weak self] in
            for _ in 0..<90 {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled else { return }
                await self.refresh(force: true)
                if self.setup == .ready { break }
            }
            try? FileManager.default.removeItem(at: folder)
            guard let self else { return }
            if self.setup == .adding { self.setup = .missing }
        }
    }

    func openInShortcuts() {
        let name = Self.shortcutName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "shortcuts://open-shortcut?name=\(name)") { NSWorkspace.shared.open(url) }
    }

    // MARK: Pure helpers (tested)

    /// What a finished `shortcuts run` means. The tool's own error text never reaches the island.
    nonisolated static func outcome(status: Int32, err: String, answer: String) -> Result<String, AskCloudError> {
        if status == -2 { return .failure(AskCloudError(.timedOut, message: "Apple's cloud model took too long.")) }
        guard status == 0 else {
            let lower = err.lowercased()
            if lower.contains("couldn’t find") || lower.contains("couldn't find") || lower.contains("not found") {
                return .failure(AskCloudError(.missing, message: "The “\(shortcutName)” shortcut isn't in Shortcuts any more."))
            }
            return .failure(AskCloudError(.failed, message: "Apple's cloud model didn't answer this time."))
        }
        let text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? .failure(AskCloudError(.empty, message: "Apple's cloud model sent back nothing.")) : .success(text)
    }

    /// The first run failed quickly with an error a second run can fix (not a missing shortcut, not a
    /// run that already took long).
    nonisolated static func shouldRetry(_ error: AskCloudError, attempt: Int, elapsed: TimeInterval) -> Bool {
        attempt == 0 && elapsed < 15 && (error.kind == .failed || error.kind == .empty)
    }

    /// A banner from the Shortcuts app naming the "Hoverbird Ask" shortcut, within ownBannerWindow of
    /// Hoverbird's own run. Anything else is someone else's notification and passes through.
    nonisolated static func isOwnErrorBanner(bundleID: String?, appName: String, title: String, body: String,
                                             lastRun: Date?, now: Date) -> Bool {
        guard let lastRun else { return false }
        let since = now.timeIntervalSince(lastRun)
        guard since >= -1, since <= ownBannerWindow else { return false }
        let fromShortcuts = bundleID.map { $0 == shortcutsBundleID }
            ?? (appName.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("Shortcuts") == .orderedSame)
        guard fromShortcuts else { return false }
        return title.localizedCaseInsensitiveContains(shortcutName) || body.localizedCaseInsensitiveContains(shortcutName)
    }

    /// What goes to the cloud: the question, earlier cloud questions and answers in this conversation, and
    /// today's date. Nothing else: answers that came from this Mac (local turns) stay here.
    nonisolated static func prompt(question: String, history: [AskTurn], date: Date) -> String {
        let history = history.filter { !$0.local }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE d MMMM yyyy"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        var text = """
        You are the assistant inside Hoverbird, a Mac app. Answer the question directly and briefly: at most \
        four sentences, plain text, no markdown. Give the most useful answer you can. Never make up a phone \
        number, email address or street address: if you aren't sure of one, say so and where to find it (for \
        example the official website). If it depends on live information you can't know (today's news, \
        scores, prices), say so in one sentence. Today is \(formatter.string(from: date)).
        """
        if !history.isEmpty {
            text += "\n\nEarlier in this conversation:\n" + history.map {
                "User: \(AskBrain.clip($0.question, 200))\nAssistant: \(AskBrain.clip($0.answer, 400))"
            }.joined(separator: "\n")
        }
        text += "\n\nQuestion: " + AskBrain.clip(question, 600)
        return text
    }

    /// Markdown the model sometimes adds, removed for the island. A link "[louvre.fr](https://www.louvre.fr)"
    /// becomes its address; "[the museum's site](https://…)" becomes "the museum's site (https://…)".
    nonisolated static func tidy(_ answer: String) -> String {
        var text = answer
        if let link = try? NSRegularExpression(pattern: #"\[([^\]\n]{1,200})\]\((https?://[^)\s]{1,500})\)"#) {
            for match in link.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
                guard let whole = Range(match.range, in: text), let label = Range(match.range(at: 1), in: text),
                      let address = Range(match.range(at: 2), in: text) else { continue }
                let name = String(text[label]), url = String(text[address])
                text.replaceSubrange(whole, with: url.lowercased().contains(name.lowercased()) ? url : "\(name) (\(url))")
            }
        }
        text = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
        text = text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            var line = String(line)
            while line.hasPrefix("#") { line.removeFirst() }
            return line.trimmingCharacters(in: .whitespaces)
        }.joined(separator: "\n")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The "Hoverbird Ask" shortcut: Use Model (the shortcut's input as the prompt), then Stop and Output
    /// its response. The model "Apple Intelligence" is Private Cloud Compute, the value Apple's own sample
    /// shortcuts use (the model on the Mac would be "Apple Intelligence on Device").
    nonisolated static func workflow() -> [String: Any] {
        let modelStep = "5D0C6F7E-2B1A-4E8D-9C3F-7A6B5E4D3C21"
        let placeholder = "\u{FFFC}"
        let askModel: [String: Any] = [
            "WFWorkflowActionIdentifier": "is.workflow.actions.askllm",
            "WFWorkflowActionParameters": [
                "UUID": modelStep,
                "WFGenerativeResultType": "Text",
                "WFLLMModel": "Apple Intelligence",
                "WFLLMPrompt": [
                    "Value": ["attachmentsByRange": ["{0, 1}": ["Type": "ExtensionInput"]], "string": placeholder],
                    "WFSerializationType": "WFTextTokenString",
                ] as [String: Any],
            ] as [String: Any],
        ]
        let output: [String: Any] = [
            "WFWorkflowActionIdentifier": "is.workflow.actions.output",
            "WFWorkflowActionParameters": [
                "WFOutput": [
                    "Value": ["attachmentsByRange": ["{0, 1}": ["OutputName": "Response", "OutputUUID": modelStep, "Type": "ActionOutput"]],
                              "string": placeholder],
                    "WFSerializationType": "WFTextTokenString",
                ] as [String: Any],
            ] as [String: Any],
        ]
        return [
            "WFWorkflowActions": [askModel, output],
            "WFWorkflowClientVersion": "4018.0.4",
            "WFWorkflowHasOutputFallback": false,
            "WFWorkflowHasShortcutInputVariables": true,
            "WFWorkflowIcon": ["WFWorkflowIconGlyphNumber": 61699, "WFWorkflowIconStartColor": 946986751] as [String: Any],
            "WFWorkflowImportQuestions": [Any](),
            "WFWorkflowInputContentItemClasses": ["WFStringContentItem", "WFRichTextContentItem", "WFGenericFileContentItem"],
            "WFWorkflowMinimumClientVersion": 900,
            "WFWorkflowMinimumClientVersionString": "900",
            "WFWorkflowOutputContentItemClasses": ["WFStringContentItem"],
            "WFWorkflowTypes": [Any](),
            "WFQuickActionSurfaces": [Any](),
        ]
    }
}
