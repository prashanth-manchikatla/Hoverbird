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
//

import AppKit
import Combine
import Defaults

extension Defaults.Keys {
    /// Settings › AI & Voice › Ask Hoverbird: harder questions go to Apple's cloud model (when the shortcut is set up).
    static let askCloudEnabled = Key<Bool>("askCloudEnabled", default: true)
}

struct AskCloudError: LocalizedError, Equatable {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
final class AskCloud: ObservableObject {
    static let shared = AskCloud()
    static let shortcutName = "Hoverbird Ask"
    /// How long a cloud answer may take.
    static let timeout: TimeInterval = 40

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

    /// Apple Intelligence's cloud model's answer to `prompt`. Throws AskCloudError.
    func ask(_ prompt: String) async throws -> String {
        let name = Self.shortcutName
        let timeout = Self.timeout
        let result = await Task.detached(priority: .userInitiated) { () -> Result<String, AskCloudError> in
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
            let run = ShortcutsManager.shortcutsTool(["run", name, "--input-path", input.path, "--output-path", output.path,
                                                     "--output-type", "public.plain-text"], timeout: timeout)
            if run.status == -2 { return .failure(AskCloudError(message: "Apple's cloud model took too long.")) }
            guard run.status == 0 else {
                let why = run.err.isEmpty ? "the shortcut stopped (\(run.status))" : run.err
                return .failure(AskCloudError(message: "The “\(name)” shortcut didn't answer: \(why)"))
            }
            let answer = ((try? String(contentsOf: output, encoding: .utf8)) ?? run.out)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return answer.isEmpty ? .failure(AskCloudError(message: "Apple's cloud model sent back nothing.")) : .success(answer)
        }.value
        switch result {
        case .success(let answer):
            return Self.tidy(answer)
        case .failure(let error):
            if error.message.contains("couldn’t find") || error.message.contains("couldn't find") || error.message.contains("not found") {
                setup = .missing
            }
            throw error
        }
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

    /// What goes to the cloud: the question, earlier cloud questions and answers in this conversation, and
    /// today's date. Nothing else: answers that came from this Mac (local turns) stay here.
    nonisolated static func prompt(question: String, history: [AskTurn], date: Date) -> String {
        let history = history.filter { !$0.local }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE d MMMM yyyy"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        var text = """
        You are the assistant inside Hoverbird, a Mac app. Answer the question directly and briefly: at most \
        four sentences, plain text, no markdown. If it depends on live information you can't know (today's news, \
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

    /// Markdown the model sometimes adds, removed for the island.
    nonisolated static func tidy(_ answer: String) -> String {
        var text = answer.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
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
