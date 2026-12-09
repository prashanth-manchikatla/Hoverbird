//
//  AISessionDetailTests.swift
//  HoverbirdTests
//
//  AI Usage › one session in detail: the numbers (AIUsageAggregator.detail, which must agree with the
//  session list) and what the session did, read from its transcript (ClaudeSessionInspector).
//  Synthetic JSONL in a temporary folder only — never your real ~/.claude logs.
//

import Foundation
@testable import Hoverbird

private let transcript = [
    #"{"type":"user","uuid":"u1","promptId":"p1","sessionId":"s9","timestamp":"2026-11-20T10:00:00.000Z","cwd":"/work/app","entrypoint":"claude-vscode","permissionMode":"default","origin":{"kind":"human"},"message":{"role":"user","content":"Add a settings page"}}"#,
    #"{"type":"assistant","requestId":"r1","sessionId":"s9","version":"2.1.329","effort":"high","thinkingDurationMs":1500,"timestamp":"2026-11-20T10:00:05.000Z","message":{"id":"m1","model":"claude-opus-5-5","usage":{"input_tokens":100,"output_tokens":50,"cache_read_input_tokens":1000},"content":[{"type":"thinking","thinking":""}]}}"#,
    #"{"type":"assistant","requestId":"r1","sessionId":"s9","thinkingDurationMs":1500,"timestamp":"2026-11-20T10:00:06.000Z","message":{"id":"m1","model":"claude-opus-5-5","usage":{"input_tokens":100,"output_tokens":50,"cache_read_input_tokens":1000},"content":[{"type":"tool_use","id":"t1","name":"Edit","input":{"file_path":"/work/app/Settings.swift"}}]}}"#,
    #"{"type":"assistant","requestId":"r1","sessionId":"s9","timestamp":"2026-11-20T10:00:06.500Z","message":{"id":"m1","model":"claude-opus-5-5","usage":{"input_tokens":100,"output_tokens":50,"cache_read_input_tokens":1000},"content":[{"type":"tool_use","id":"t1","name":"Edit","input":{"file_path":"/work/app/Settings.swift"}}]}}"#,
    #"{"type":"user","uuid":"u2","sessionId":"s9","timestamp":"2026-11-20T10:00:07.000Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","is_error":true,"content":"old_string not found"}]}}"#,
    #"{"type":"assistant","requestId":"r2","sessionId":"s9","timestamp":"2026-11-20T10:00:10.000Z","message":{"id":"m2","model":"claude-opus-5-5","usage":{"input_tokens":10,"output_tokens":20},"content":[{"type":"tool_use","id":"t2","name":"Edit","input":{"file_path":"/work/app/Settings.swift"}},{"type":"tool_use","id":"t3","name":"Read","input":{"file_path":"/work/app/App.swift"}},{"type":"tool_use","id":"t4","name":"Bash","input":{"command":"swift   test"}},{"type":"tool_use","id":"t5","name":"WebFetch","input":{"url":"https://developer.apple.com/docs"}},{"type":"tool_use","id":"t6","name":"WebSearch","input":{"query":"SwiftUI Form"}},{"type":"tool_use","id":"t7","name":"mcp__github__create_pr","input":{}}]}}"#,
    #"{"type":"user","uuid":"u3","promptId":"p1","sessionId":"s9","timestamp":"2026-11-20T10:00:20.000Z","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user for tool use]"}]}}"#,
    #"{"type":"assistant","requestId":"r3","sessionId":"s9","isApiErrorMessage":true,"timestamp":"2026-11-20T10:00:21.000Z","message":{"id":"m3","model":"<synthetic>","usage":{"input_tokens":0,"output_tokens":0},"content":[{"type":"text","text":"API Error"}]}}"#,
    #"{"type":"user","uuid":"u4","promptId":"p2","sessionId":"s9","timestamp":"2026-11-20T10:05:00.000Z","cwd":"/work/app","origin":{"kind":"human"},"message":{"role":"user","content":"Now the tests"}}"#,
    #"{"type":"assistant","requestId":"r4","sessionId":"s9","timestamp":"2026-11-20T10:06:00.000Z","message":{"id":"m4","model":"claude-sonnet-5-5","usage":{"input_tokens":5,"output_tokens":5}}}"#,
    #"{"type":"last-prompt","sessionId":"s9","lastPrompt":"Now the tests"}"#,
    #"{"type":"ai-title","sessionId":"s9","aiTitle":"Settings page"}"#,
].joined(separator: "\n") + "\n"

private let more = [
    #"{"type":"user","uuid":"u5","sessionId":"s9","isCompactSummary":true,"timestamp":"2026-11-20T10:07:00.000Z","message":{"role":"user","content":"Summary"}}"#,
    #"{"type":"assistant","requestId":"r5","sessionId":"s9","timestamp":"2026-11-20T10:08:00.000Z","message":{"id":"m5","model":"claude-sonnet-5-5","usage":{"input_tokens":5,"output_tokens":5},"content":[{"type":"tool_use","id":"t8","name":"Write","input":{"file_path":"/work/app/Tests.swift"}}]}}"#,
].joined(separator: "\n") + "\n"

let aiSessionDetailTests = TestSuite("AI session detail", [
    test("the session's numbers match the session list") {
        let folder = try TemporaryFolder()
        defer { folder.cleanUp() }
        let file = try folder.file("s9.jsonl", contents: transcript)
        let db = AIUsageDB()
        var cursor = AIFileCursor()
        ClaudeCodeIngestor().ingest(path: file.path, cursor: &cursor, into: db)
        db.names["s9"] = "work-9f"

        let now = AIDate.parse("2026-11-22T12:00:00.000Z")!
        let snapshot = AIUsageAggregator.build(db: db, detected: [.claude], live: [:], agents: [], extra: [], now: now)
        let listed = expectNotNil(snapshot.sessions.first { $0.id == "s9" })
        let detail = expectNotNil(AIUsageAggregator.detail(sessionID: "s9", db: db, now: now))
        guard let listed, let detail else { return }

        expectEqual(detail.session.totals, listed.totals, "same totals as the list")
        expectEqual(detail.session.taskCount, 2)
        expectEqual(detail.session.title, "Settings page")
        expectEqual(detail.session.name, "work-9f", "the name seen while it ran")
        expectEqual(listed.name, "work-9f")
        expectEqual(detail.tasks.map(\.prompt), ["Add a settings page", "Now the tests"], "oldest first")
        expectEqual(detail.calls.count, 3, "m1 once, m2, m4 (the API error row isn't a call)")
        expectEqual(detail.calls.first?.model, "claude-sonnet-5-5", "newest first")
        expectEqual(detail.byModel.map(\.model).sorted(), ["claude-opus-5-5", "claude-sonnet-5-5"])
        expectEqual(detail.timeline.reduce(0, +), detail.session.totals.tokens.total, "the chart adds up")
        expectEqual(detail.timeline.count, 24)
        expectNil(detail.shareOfToday, "it didn't run today")
        expectNil(AIUsageAggregator.detail(sessionID: "nope", db: db, now: now))
    },
    test("share of today") {
        let today = AIDate.parse("2026-11-20T09:00:00.000Z")!
        let db = AIUsageDB()
        for (key, session, tokens) in [("a", "s1", 300), ("b", "s2", 100)] {
            var t = AITokens(); t.input = tokens
            db.requests[key] = AIRequestRecord(provider: .claude, time: today, model: "claude-opus-5-5", tokens: t, sessionID: session)
            db.touchSession(.claude, id: session, time: today)
        }
        let detail = AIUsageAggregator.detail(sessionID: "s1", db: db, now: today.addingTimeInterval(60))
        expectClose(detail?.shareOfToday ?? 0, 0.75)
    },
    test("what the session did: tools, files, commands, web, errors, thinking") {
        let folder = try TemporaryFolder()
        defer { folder.cleanUp() }
        let file = try folder.file("s9.jsonl", contents: transcript)
        let inspector = ClaudeSessionInspector()
        let i = inspector.update(sessionID: "s9", path: file.path)

        expectEqual(i.tools.first, AISessionInsight.Count(name: "Edit", count: 2), "t1 once (written twice) + t2")
        expectEqual(Set(i.tools.map(\.name)), ["Edit", "Read", "Bash", "WebFetch", "WebSearch", "create_pr"])
        expectEqual(i.filesEdited, [AISessionInsight.Count(name: "/work/app/Settings.swift", count: 2)])
        expectEqual(i.filesRead, 1)
        expectEqual(i.commands, ["swift test"])
        expectEqual(i.webPages, ["developer.apple.com"])
        expectEqual(i.searches, ["SwiftUI Form"])
        expectEqual(i.toolErrors, 1)
        expectEqual(i.apiErrors, 1)
        expectEqual(i.interruptions, 1)
        expectEqual(i.compactions, 0)
        expectClose(i.thinkingSeconds, 1.5, accuracy: 0.001, "one reply's thinking, counted once")
        expectEqual(i.effort, "high")
        expectEqual(i.version, "2.1.329")
        expectEqual(i.permissionMode, "default")
        expectEqual(i.lastPrompt, "Now the tests")
        expectEqual(i.transcriptPath, file.path)
    },
    test("reading again only adds what was appended; another session starts over") {
        let folder = try TemporaryFolder()
        defer { folder.cleanUp() }
        let file = try folder.file("s9.jsonl", contents: transcript)
        let inspector = ClaudeSessionInspector()
        _ = inspector.update(sessionID: "s9", path: file.path)
        let same = inspector.update(sessionID: "s9", path: file.path)
        expectEqual(same.tools.first?.count, 2, "nothing new: nothing counted twice")

        let handle = try FileHandle(forWritingTo: file)
        handle.seekToEndOfFile()
        handle.write(more.data(using: .utf8)!)
        try handle.close()
        let grown = inspector.update(sessionID: "s9", path: file.path)
        expectEqual(grown.compactions, 1)
        expectEqual(grown.filesEdited.count, 2)
        expectEqual(grown.tools.first { $0.name == "Write" }?.count, 1)
        expectEqual(grown.tools.first { $0.name == "Edit" }?.count, 2)

        let other = try folder.file("s10.jsonl", contents: more)
        let fresh = inspector.update(sessionID: "s10", path: other.path)
        expectNil(fresh.tools.first { $0.name == "Edit" }, "a different session doesn't keep the old counts")
        expectEqual(fresh.compactions, 1)
    },
    test("subagents come from the session's meta files") {
        let folder = try TemporaryFolder()
        defer { folder.cleanUp() }
        let file = try folder.file("s9.jsonl", contents: transcript)
        let dir = folder.url.appendingPathComponent("s9/subagents")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try #"{"agentType":"Explore","description":"Find the settings code","model":"claude-haiku-5-5","finished":true}"#
            .write(to: dir.appendingPathComponent("agent-a.meta.json"), atomically: true, encoding: .utf8)
        try #"{"agentType":"web-fetch","description":"Read docs","finished":false}"#
            .write(to: dir.appendingPathComponent("agent-b.meta.json"), atomically: true, encoding: .utf8)
        let i = ClaudeSessionInspector().update(sessionID: "s9", path: file.path)
        expectEqual(i.subagents.count, 2)
        expectEqual(Set(i.subagents.map(\.type)), ["Explore", "web-fetch"])
        expectEqual(i.subagents.filter { !$0.finished }.map(\.type), ["web-fetch"])
    },
    test("hidden details keep numbers but not names") {
        var session = AISessionRecord(id: "abcdef12", provider: .claude, title: "Secret project", project: "secret",
                                      cwd: "/x/secret", start: Date(), end: Date())
        session.name = "secret-ab"
        expectEqual(AISessionText.title(session, hide: false), "Secret project")
        expectEqual(AISessionText.title(session, hide: true), "Claude session abcd")
        expectEqual(AISessionText.name(session.name, hide: false), "secret-ab")
        expectNil(AISessionText.name(session.name, hide: true))
    },
])
