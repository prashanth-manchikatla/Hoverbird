//
//  ClaudeLogTests.swift
//  HoverbirdTests
//
//  AI Usage › reading Claude Code transcripts, with a small synthetic JSONL file in a temporary
//  folder (never your real ~/.claude logs).
//

import Foundation
@testable import Hoverbird

/// One synthetic session: a prompt, a reply written as two rows (same id → counted once), a tool
/// result, a <synthetic> row, an unknown model with a limit event, a meta row, a /command prompt,
/// a background-task notification, a subagent call, and the title / cost rows.
private let transcript = [
    #"{"type":"user","uuid":"u1","promptId":"p1","sessionId":"s1","timestamp":"2026-11-20T10:00:00.000Z","cwd":"/work/hoverbird","entrypoint":"claude-vscode","origin":{"kind":"human"},"message":{"role":"user","content":"Fix the login bug"}}"#,
    #"{"type":"assistant","requestId":"req1","sessionId":"s1","timestamp":"2026-11-20T10:00:05.000Z","cwd":"/work/hoverbird","message":{"id":"msg1","model":"claude-opus-5-5","usage":{"input_tokens":100,"output_tokens":50,"cache_read_input_tokens":1000,"cache_creation":{"ephemeral_5m_input_tokens":200,"ephemeral_1h_input_tokens":0}},"content":[{"type":"text","text":"Looking"}]}}"#,
    #"{"type":"assistant","requestId":"req1","sessionId":"s1","timestamp":"2026-11-20T10:00:06.000Z","message":{"id":"msg1","model":"claude-opus-5-5","usage":{"input_tokens":100,"output_tokens":50,"cache_read_input_tokens":1000,"cache_creation":{"ephemeral_5m_input_tokens":200,"ephemeral_1h_input_tokens":0}},"content":[{"type":"tool_use","name":"Edit","input":{"file_path":"/work/hoverbird/Login.swift"}}]}}"#,
    #"{"type":"user","uuid":"u2","sessionId":"s1","timestamp":"2026-11-20T10:00:07.000Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}"#,
    #"{"type":"assistant","requestId":"req2","sessionId":"s1","timestamp":"2026-11-20T10:00:08.000Z","message":{"id":"msg2","model":"<synthetic>","usage":{"input_tokens":0,"output_tokens":0}}}"#,
    #"{"type":"assistant","requestId":"req3","sessionId":"s1","timestamp":"2026-11-20T10:00:09.000Z","quotaLimits":{"status":"rejected","rateLimitType":"five_hour"},"message":{"id":"msg3","model":"mystery-model","usage":{"input_tokens":10,"output_tokens":5}}}"#,
    #"{"type":"user","uuid":"u3","isMeta":true,"sessionId":"s1","timestamp":"2026-11-20T10:00:10.000Z","message":{"role":"user","content":"<local-command-stdout>done</local-command-stdout>"}}"#,
    #"{"type":"user","uuid":"u4","promptId":"p2","sessionId":"s1","timestamp":"2026-11-20T10:01:00.000Z","cwd":"/work/hoverbird","origin":{"kind":"human"},"message":{"role":"user","content":"<command-name>/review</command-name>\n<command-args>PR 12</command-args>"}}"#,
    #"{"type":"user","uuid":"u5","sessionId":"s1","timestamp":"2026-11-20T10:02:00.000Z","origin":{"kind":"task-notification"},"message":{"role":"user","content":"Background task finished"}}"#,
    #"{"type":"assistant","requestId":"req4","sessionId":"s1","isSidechain":true,"timestamp":"2026-11-20T10:01:30.000Z","message":{"id":"msg4","model":"claude-haiku-4-5","usage":{"input_tokens":1000,"output_tokens":100}}}"#,
    #"{"type":"ai-title","sessionId":"s1","aiTitle":"Login fix"}"#,
    #"{"type":"cost-state","sessionId":"s1","totalCostUSD":0.5}"#,
].joined(separator: "\n") + "\n"

private func ingest(_ path: String, into db: AIUsageDB, cursor: inout AIFileCursor) {
    ClaudeCodeIngestor().ingest(path: path, cursor: &cursor, into: db)
}

let claudeLogTests = TestSuite("Claude Code logs", [
    test("counts each reply once and prices it") {
        let folder = try TemporaryFolder()
        defer { folder.cleanUp() }
        let file = try folder.file("s1.jsonl", contents: transcript)
        let db = AIUsageDB()
        var cursor = AIFileCursor()
        ingest(file.path, into: db, cursor: &cursor)

        expectEqual(db.requests.count, 3, "msg1 once, msg3, msg4 — the <synthetic> row is skipped")
        let reply = expectNotNil(db.requests["claude|msg1|req1"])
        expectEqual(reply?.tokens.input, 100)
        expectEqual(reply?.tokens.cacheRead, 1000)
        expectEqual(reply?.tokens.cacheWrite5m, 200)
        expectEqual(reply?.taskID, "p1", "credited to the prompt that was running")
        expectEqual(reply?.time, AIDate.parse("2026-11-20T10:00:05.000Z"), "keeps the first row's time")
        expectClose(reply?.cost ?? -1, (100 * 4 + 50 * 20 + 1000 * 0.20 + 200 * 5) / 1_000_000)
        let unknown = expectNotNil(db.requests["claude|msg3|req3"])
        expectNil(unknown?.cost ?? nil, "unknown model: no price")
        let sub = expectNotNil(db.requests["claude|msg4|req4"])
        expectEqual(sub?.isSubagent, true)
        expectNil(sub?.taskID ?? nil, "subagent calls are matched to tasks later, by time")
    },
    test("only prompts you typed become tasks") {
        let folder = try TemporaryFolder()
        defer { folder.cleanUp() }
        let file = try folder.file("s1.jsonl", contents: transcript)
        let db = AIUsageDB()
        var cursor = AIFileCursor()
        ingest(file.path, into: db, cursor: &cursor)

        expectEqual(db.tasks.keys.sorted(), ["p1", "p2"], "tool results, meta rows and notifications aren't tasks")
        expectEqual(db.tasks["p1"]?.prompt, "Fix the login bug")
        expectEqual(db.tasks["p2"]?.prompt, "/review PR 12", "a slash command reads as the command")
    },
    test("session details: project, host, title, cost, last activity, limit event") {
        let folder = try TemporaryFolder()
        defer { folder.cleanUp() }
        let file = try folder.file("s1.jsonl", contents: transcript)
        let db = AIUsageDB()
        var cursor = AIFileCursor()
        ingest(file.path, into: db, cursor: &cursor)

        expectEqual(db.sessions["s1"]?.project, "hoverbird")
        expectEqual(db.sessions["s1"]?.host, "VS Code")
        expectEqual(db.titles["s1"], "Login fix")
        expectEqual(db.reportedCosts["s1"], 0.5)
        expectEqual(db.activity["s1"]?.text, "Edit · Login.swift")
        expectEqual(db.limitEvents.values.first?.status, "rejected")
    },
    test("reading again is idempotent; the cursor only reads what was appended") {
        let folder = try TemporaryFolder()
        defer { folder.cleanUp() }
        let file = try folder.file("s1.jsonl", contents: transcript)
        let db = AIUsageDB()
        var cursor = AIFileCursor()
        ingest(file.path, into: db, cursor: &cursor)
        let size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.uint64Value
        expectEqual(Optional(cursor.offset), size, "the cursor is at the end of the file")

        var fresh = AIFileCursor()
        ingest(file.path, into: db, cursor: &fresh)
        expectEqual(db.requests.count, 3, "a full re-read adds nothing")
        expectEqual(db.tasks.count, 2)

        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        handle.write(Data((#"{"type":"assistant","requestId":"req5","sessionId":"s1","timestamp":"2026-11-20T10:03:00.000Z","message":{"id":"msg5","model":"claude-opus-5-5","usage":{"input_tokens":1,"output_tokens":1}}}"# + "\n").utf8))
        try handle.close()
        ingest(file.path, into: db, cursor: &cursor)
        expectEqual(db.requests.count, 4, "the appended reply is read")
        expectEqual(db.requests["claude|msg5|req5"]?.taskID, "p2", "the cursor remembers the running task")
    },
    test("prompt text: skips IDE context, keeps what you typed") {
        let blocks: [[String: Any]] = [
            ["type": "text", "text": "<ide_opened_file>The user opened Login.swift</ide_opened_file>"],
            ["type": "text", "text": "  Why does   this crash?  "],
        ]
        expectEqual(ClaudeCodeIngestor.promptText(blocks, explicitlyHuman: true), "Why does this crash?")
        let onlyContext: [[String: Any]] = [["type": "text", "text": "<system-reminder>x</system-reminder>"]]
        expectEqual(ClaudeCodeIngestor.promptText(onlyContext, explicitlyHuman: true), "Prompt")
        expectNil(ClaudeCodeIngestor.promptText(onlyContext, explicitlyHuman: false))
        expectNil(ClaudeCodeIngestor.promptText("Caveat: the messages below were generated…", explicitlyHuman: false))
    },
])
