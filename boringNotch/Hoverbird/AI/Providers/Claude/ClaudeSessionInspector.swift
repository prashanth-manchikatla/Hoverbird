//
//  ClaudeSessionInspector.swift
//  Hoverbird · AI Usage · Claude
//
//  What one Claude Code session did, read from its transcript for the island's session view:
//  the tools it used, the files it edited, the commands it ran, the pages it read, its subagents,
//  errors, interruptions, compactions and thinking time.
//
//  It runs only while you look at that session, on its own queue, and reads only what was appended
//  since the last look (the same byte-level filter as the log reader, so most rows skip JSON parsing).
//  Closing the session view forgets everything it read.
//

import Foundation

final class ClaudeSessionInspector: @unchecked Sendable {
    static let shared = ClaudeSessionInspector()

    init() {}

    private let queue = DispatchQueue(label: "app.hoverbird.ai-session", qos: .utility)

    // The session being looked at (queue only).
    private var sessionID: String?
    private var path: String?
    private var cursor = AIFileCursor()
    private var tools: [String: Int] = [:]
    private var edited: [String: Int] = [:]
    private var read = Set<String>()
    private var seenToolIDs = Set<String>()
    private var thinkingCounted = Set<String>()
    private var commands: [String] = []
    private var pages: [String] = []
    private var searches: [String] = []
    private var toolErrors = 0
    private var apiErrors = 0
    private var interruptions = 0
    private var compactions = 0
    private var thinkingMs: Double = 0
    private var permissionMode: String?
    private var effort: String?
    private var version: String?
    private var lastPrompt: String?

    private static let keep = 40
    private static let assistantTag = Array(#""type":"assistant""#.utf8)
    private static let userTag = Array(#""type":"user""#.utf8)
    private static let toolResultTag = Array(#""tool_use_id""#.utf8)
    private static let errorTag = Array(#""is_error":true"#.utf8)
    private static let lastPromptTag = Array(#""type":"last-prompt""#.utf8)

    /// Reads what's new in the session's transcript; delivers the insight on the main queue (nil if
    /// there's no transcript).
    func inspect(sessionID: String, completion: @escaping (AISessionInsight?) -> Void) {
        queue.async { [self] in
            if self.sessionID != sessionID { reset(to: sessionID) }
            guard let path = path ?? Self.locate(sessionID) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let insight = update(sessionID: sessionID, path: path)
            DispatchQueue.main.async { completion(insight) }
        }
    }

    /// Reads what was appended to `path` since the last call for this session (on the queue; tests
    /// call it directly).
    func update(sessionID: String, path: String) -> AISessionInsight {
        if self.sessionID != sessionID || (self.path != nil && self.path != path) { reset(to: sessionID) }
        self.path = path
        AIFileReader.readNewLines(path, cursor: &cursor, restarted: { [self] in clearCounts() }) { line in
            handle(line)
        }
        return build(path: path)
    }

    /// The session view closed: drop what was read.
    func forget() {
        queue.async { [self] in reset(to: nil) }
    }

    // MARK: Reading (queue)

    private func reset(to id: String?) {
        sessionID = id
        path = nil
        cursor = AIFileCursor()
        clearCounts()
    }

    private func clearCounts() {
        tools = [:]; edited = [:]; read = []; seenToolIDs = []; thinkingCounted = []
        commands = []; pages = []; searches = []
        toolErrors = 0; apiErrors = 0; interruptions = 0; compactions = 0; thinkingMs = 0
        permissionMode = nil; effort = nil; version = nil; lastPrompt = nil
    }

    private func handle(_ line: Data) {
        if AIFileReader.contains(line, Self.assistantTag) {
            assistant(line)
        } else if AIFileReader.contains(line, Self.userTag) {
            if AIFileReader.contains(line, Self.toolResultTag) {
                // Tool results can be huge; only parse the ones that report an error.
                if AIFileReader.contains(line, Self.errorTag) { toolResult(line) }
            } else {
                user(line)
            }
        } else if AIFileReader.contains(line, Self.lastPromptTag) {
            if let row = AIJSON.object(line), let text = row["lastPrompt"] as? String, !text.isEmpty {
                lastPrompt = AIFormat.oneLine(text, limit: 300)
            }
        }
    }

    private func assistant(_ line: Data) {
        guard let row = AIJSON.object(line), row["type"] as? String == "assistant" else { return }
        if let v = row["version"] as? String { version = v }
        if let e = row["effort"] as? String, !e.isEmpty { effort = e }
        if (row["isApiErrorMessage"] as? Bool) == true { apiErrors += 1 }
        let message = row["message"] as? [String: Any] ?? [:]
        if let ms = AIJSON.double(row["thinkingDurationMs"]), ms > 0 {
            let key = (message["id"] as? String) ?? (row["uuid"] as? String) ?? UUID().uuidString
            if thinkingCounted.insert(key).inserted { thinkingMs += ms }
        }
        guard let blocks = message["content"] as? [[String: Any]] else { return }
        for block in blocks where block["type"] as? String == "tool_use" {
            guard let rawName = block["name"] as? String else { continue }
            let id = (block["id"] as? String) ?? UUID().uuidString
            guard seenToolIDs.insert(id).inserted else { continue }
            let name = rawName.hasPrefix("mcp__") ? (rawName.components(separatedBy: "__").last ?? rawName) : rawName
            tools[name, default: 0] += 1
            let input = block["input"] as? [String: Any] ?? [:]
            let file = (input["file_path"] ?? input["notebook_path"] ?? input["path"]) as? String
            switch rawName {
            case "Edit", "Write", "MultiEdit", "NotebookEdit":
                if let file { edited[file, default: 0] += 1 }
            case "Read":
                if let file { read.insert(file) }
            case "Bash":
                if let c = input["command"] as? String { push(&commands, AIFormat.oneLine(c, limit: 140)) }
            case "WebFetch":
                if let u = input["url"] as? String { push(&pages, URL(string: u)?.host ?? AIFormat.oneLine(u, limit: 60)) }
            case "WebSearch":
                if let q = input["query"] as? String { push(&searches, AIFormat.oneLine(q, limit: 80)) }
            default:
                break
            }
        }
    }

    private func toolResult(_ line: Data) {
        guard let row = AIJSON.object(line), row["type"] as? String == "user",
              let blocks = (row["message"] as? [String: Any])?["content"] as? [[String: Any]] else { return }
        toolErrors += blocks.filter { $0["type"] as? String == "tool_result" && ($0["is_error"] as? Bool) == true }.count
    }

    private func user(_ line: Data) {
        guard let row = AIJSON.object(line), row["type"] as? String == "user" else { return }
        if let mode = row["permissionMode"] as? String, !mode.isEmpty { permissionMode = mode }
        if (row["isCompactSummary"] as? Bool) == true { compactions += 1; return }
        let content = (row["message"] as? [String: Any])?["content"]
        var texts: [String] = []
        if let s = content as? String { texts = [s] }
        if let blocks = content as? [[String: Any]] { texts = blocks.compactMap { $0["text"] as? String } }
        if texts.contains(where: { $0.hasPrefix("[Request interrupted by user") }) { interruptions += 1 }
    }

    private func push(_ list: inout [String], _ value: String) {
        guard !value.isEmpty else { return }
        list.append(value)
        if list.count > Self.keep { list.removeFirst(list.count - Self.keep) }
    }

    private func build(path: String) -> AISessionInsight {
        var i = AISessionInsight()
        i.tools = tools.map { AISessionInsight.Count(name: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
        i.filesEdited = edited.map { AISessionInsight.Count(name: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
        i.filesRead = read.count
        i.commands = commands.reversed()
        i.webPages = pages.reversed()
        i.searches = searches.reversed()
        i.subagents = Self.subagents(transcript: path)
        i.toolErrors = toolErrors
        i.apiErrors = apiErrors
        i.interruptions = interruptions
        i.compactions = compactions
        i.thinkingSeconds = thinkingMs / 1000
        i.permissionMode = permissionMode
        i.effort = effort
        i.version = version
        i.lastPrompt = lastPrompt
        i.transcriptPath = path
        i.transcriptBytes = cursor.offset
        return i
    }

    // MARK: Files

    /// ~/.claude/projects/<project>/<session>.jsonl (Claude Desktop nests it deeper).
    static func locate(_ sessionID: String) -> String? {
        let fm = FileManager.default
        let file = sessionID + ".jsonl"
        let roots = ClaudeCodeIngestor().roots
        for root in roots {
            guard let projects = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
            for project in projects {
                let candidate = root.appendingPathComponent(project).appendingPathComponent(file).path
                if fm.fileExists(atPath: candidate) { return candidate }
            }
        }
        return AIFiles.enumerate(roots, since: .distantPast) { $0 == file }.first
    }

    /// The subagents it spawned (<session>/subagents/agent-*.meta.json).
    static func subagents(transcript: String) -> [AISessionInsight.Subagent] {
        let dir = URL(fileURLWithPath: transcript).deletingPathExtension().appendingPathComponent("subagents")
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [] }
        var out: [(AISessionInsight.Subagent, Date)] = []
        for file in files where file.hasSuffix(".meta.json") {
            let url = dir.appendingPathComponent(file)
            guard let data = try? Data(contentsOf: url), let meta = AIJSON.object(data) else { continue }
            let modified = AIFileReader.stat(url.path)?.modified ?? .distantPast
            out.append((AISessionInsight.Subagent(
                id: file, type: meta["agentType"] as? String ?? "agent",
                detail: AIFormat.oneLine(meta["description"] as? String ?? "", limit: 80),
                model: meta["model"] as? String, finished: (meta["finished"] as? Bool) ?? true), modified))
        }
        return out.sorted { $0.1 > $1.1 }.map(\.0)
    }
}
