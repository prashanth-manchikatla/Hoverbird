//
//  AISessionViews.swift
//  Hoverbird · AI Usage
//
//  Sessions in the island's AI tab:
//    • Overview's middle card: the sessions that are running (with their names), then recent ones.
//    • Tasks: every session with its numbers.
//    • Tap a session: everything about it — tokens, cost, calls, active time, models, each prompt
//      and what it cost, every call, the tools it used, the files it edited, commands, pages,
//      subagents, errors, thinking time (Claude Code, from its transcript, read when you open it).
//  "Hide prompts, commands and project names" (the eye button) keeps text private; numbers stay.
//

import AppKit
import Defaults
import SwiftUI

// MARK: - Labels

enum AISessionText {
    /// "Session 8d45" — what a session is called while details are hidden.
    static func shortID(_ id: String) -> String { String(id.prefix(4)) }

    static func title(_ session: AISessionRecord, hide: Bool) -> String {
        hide ? "\(session.provider.name) session \(shortID(session.id))" : session.displayTitle
    }

    static func title(_ agent: AIAgent, hide: Bool) -> String {
        hide ? "\(agent.provider.name) session \(shortID(agent.sessionID ?? agent.id))" : agent.title
    }

    /// The session's own name ("downloads-0f"), hidden with the other details (it carries the folder name).
    static func name(_ name: String?, hide: Bool) -> String? {
        guard !hide, let name, !name.isEmpty else { return nil }
        return name
    }
}

/// A session's name as a small tag.
struct AINameTag: View {
    let name: String
    var large = false

    var body: some View {
        Text(name)
            .font(.system(size: large ? 9.5 : 8.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white.opacity(0.75))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(Capsule().fill(Color.white.opacity(0.1)))
    }
}

// MARK: - Overview: sessions card

/// The running sessions (newest activity first), then recent ones. Tap one to see it in detail.
struct AISessionsCard: View {
    let agents: [AIAgent]
    let recent: [AISessionRecord]
    let open: (String) -> Void
    @Default(.aiHideDetails) private var hide

    var body: some View {
        AICard(padding: 6) {
            if agents.isEmpty && recent.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("No sessions yet").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                    Text("Claude Code, Codex, Gemini and Grok sessions appear here with their names — tap one for its prompts, calls, tools and files.")
                        .font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.45)).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(agents) { agent in
                            AIAgentRow(agent: agent, onOpen: agent.sessionID.map { id in { open(id) } })
                        }
                        if !recent.isEmpty {
                            Text("RECENT").font(.system(size: 7.5, weight: .bold)).foregroundStyle(.white.opacity(0.35))
                                .padding(.top, agents.isEmpty ? 0 : 2)
                            ForEach(recent) { session in
                                AIRecentSessionRow(session: session, hide: hide) { open(session.id) }
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct AIRecentSessionRow: View {
    let session: AISessionRecord
    let hide: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 5) {
                Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1).frame(width: 6, height: 6)
                Text(AISessionText.title(session, hide: hide))
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                if let name = AISessionText.name(session.name, hide: hide) { AINameTag(name: name) }
                Spacer(minLength: 2)
                Text("\(AIFormat.tokens(session.totals.tokens.total)) · \(AIFormat.ago(session.end))")
                    .font(.system(size: 8.5, weight: .medium).monospacedDigit()).foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1).fixedSize()
            }
            .padding(.vertical, 1).padding(.horizontal, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(hovering ? 0.07 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Show this session")
        .accessibilityIdentifier("ai.session.\(session.id)")
    }
}

// MARK: - Tasks: every session

struct AISessionList: View {
    let sessions: [AISessionRecord]
    let agents: [AIAgent]
    let open: (String) -> Void
    @Default(.aiHideDetails) private var hide
    @Default(.aiShowCosts) private var showCosts

    var body: some View {
        AICard(padding: 6) {
            if sessions.isEmpty {
                Text("No sessions yet — every Claude Code, Codex, Gemini or Grok session shows up here with what it used.")
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                let running = Dictionary(agents.compactMap { a in a.sessionID.map { ($0, a) } }, uniquingKeysWith: { a, _ in a })
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 3) {
                        ForEach(sessions.prefix(150)) { session in
                            AISessionListRow(session: session, agent: running[session.id], hide: hide, showCosts: showCosts) {
                                open(session.id)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct AISessionListRow: View {
    let session: AISessionRecord
    let agent: AIAgent?
    let hide: Bool
    let showCosts: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                if let agent { AIStatusDot(status: agent.status) } else {
                    Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1).frame(width: 6, height: 6)
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(AISessionText.title(session, hide: hide))
                            .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        if let name = AISessionText.name(session.name ?? agent?.name, hide: hide) { AINameTag(name: name) }
                        Spacer(minLength: 4)
                        Text(numbers).font(.system(size: 9, weight: .semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1).fixedSize()
                    }
                    Text(details).font(.system(size: 9)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(hovering ? 0.7 : 0.3))
            }
            .padding(.vertical, 2).padding(.horizontal, 3)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(hovering ? 0.08 : 0.03)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityIdentifier("ai.sessions.\(session.id)")
    }

    private var numbers: String {
        var parts = ["\(AIFormat.tokens(session.totals.tokens.total)) tok"]
        if showCosts, session.totals.cost > 0 { parts.append("≈\(AIFormat.cost(session.totals.cost))") }
        return parts.joined(separator: " · ")
    }

    private var details: String {
        var parts: [String] = []
        if let agent { parts.append(agent.status.label) } else { parts.append("ended \(AIFormat.ago(session.end))") }
        if !hide { parts.append(session.project) }
        if let host = session.host { parts.append(host) }
        parts.append("\(session.taskCount) prompt\(session.taskCount == 1 ? "" : "s")")
        parts.append("\(session.totals.requests) calls")
        parts.append("active \(AIFormat.duration(session.activeSeconds))")
        if let model = session.models.first { parts.append(AIFormat.model(model)) }
        parts.append("started \(AIFormat.clock(session.start))")
        return parts.joined(separator: " · ")
    }
}

// MARK: - One session

@MainActor
final class AISessionDetailModel: ObservableObject {
    let sessionID: String
    @Published private(set) var detail: AISessionDetail?
    @Published private(set) var insight: AISessionInsight?
    @Published private(set) var loaded = false
    private var lastLoad = Date.distantPast
    private var pending = false

    init(sessionID: String) { self.sessionID = sessionID }

    func load() {
        lastLoad = Date()
        let id = sessionID
        AIUsageEngine.shared.sessionDetail(id) { [weak self] detail in
            guard let self else { return }
            self.detail = detail
            self.loaded = true
            guard detail?.session.provider == .claude else { return }
            ClaudeSessionInspector.shared.inspect(sessionID: id) { [weak self] insight in
                self?.insight = insight
            }
        }
    }

    /// New numbers arrived: refresh a session that's still going, at most every 3 s.
    func snapshotChanged(running: Bool) {
        guard loaded, !pending else { return }
        let recent = detail.map { Date().timeIntervalSince($0.session.end) < 600 } ?? false
        guard running || recent else { return }
        pending = true
        let wait = max(0.2, 3 - Date().timeIntervalSince(lastLoad))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            self?.pending = false
            self?.load()
        }
    }
}

struct AISessionDetailView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case prompts = "Prompts", calls = "Calls", tools = "Tools", files = "Files"
        var id: String { rawValue }
    }

    let sessionID: String
    let compact: Bool
    let back: () -> Void

    @StateObject private var model: AISessionDetailModel
    @ObservedObject private var store = AIUsageStore.shared
    @Default(.aiHideDetails) private var hide
    @Default(.aiShowCosts) private var showCosts
    @State private var pane: Pane = .prompts

    init(sessionID: String, compact: Bool, back: @escaping () -> Void) {
        self.sessionID = sessionID
        self.compact = compact
        self.back = back
        _model = StateObject(wrappedValue: AISessionDetailModel(sessionID: sessionID))
    }

    private var agent: AIAgent? { store.snapshot.agents.first { $0.sessionID == sessionID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            header
            if let detail = model.detail {
                HStack(alignment: .top, spacing: 6) {
                    usageCard(detail).frame(width: compact ? 150 : 170)
                    paneCard(detail).frame(maxWidth: .infinity)
                    if !compact { infoCard(detail).frame(width: 150) }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                AIEmptyState(symbol: model.loaded ? "questionmark.circle" : "hourglass",
                             title: model.loaded ? "This session isn't in the logs any more" : "Reading the session…",
                             detail: model.loaded ? "Hoverbird keeps the last 35 days." : nil)
            }
        }
        .onAppear { model.load() }
        .onChange(of: store.snapshot.generated) { _, _ in model.snapshotChanged(running: agent != nil) }
        .onDisappear { ClaudeSessionInspector.shared.forget() }
        .accessibilityElement(children: .contain) // its own id; the buttons inside keep theirs
        .accessibilityIdentifier("ai.session-detail")
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 5) {
            Button(action: back) {
                HStack(spacing: 2) {
                    Image(systemName: "chevron.left").font(.system(size: 9, weight: .bold))
                    Text("Sessions").font(.system(size: 9.5, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.8))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(Color.white.opacity(0.1)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ai.session-detail.back")

            if let agent { AIStatusDot(status: agent.status) }
            if let detail = model.detail {
                Image(systemName: detail.session.provider.symbol).font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(detail.session.provider.tint)
                Text(AISessionText.title(detail.session, hide: hide))
                    .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                if let name = AISessionText.name(detail.session.name ?? agent?.name, hide: hide) { AINameTag(name: name) }
            }
            Spacer(minLength: 4)
            HStack(spacing: 2) {
                ForEach(Pane.allCases) { p in
                    Button { withAnimation(.smooth(duration: 0.2)) { pane = p } } label: {
                        Text(p.rawValue)
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(pane == p ? .white : .white.opacity(0.5))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(pane == p ? 0.16 : 0)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ai.session-detail.pane.\(p.rawValue.lowercased())")
                }
            }
            .padding(2)
            .background(Capsule().fill(Color.white.opacity(0.06)))
        }
        .frame(height: 18)
    }

    // MARK: Usage

    private func usageCard(_ d: AISessionDetail) -> some View {
        let t = d.session.totals
        return AICard(padding: 6) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(AIFormat.tokens(t.tokens.total))
                        .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(.white)
                    Text("tokens").font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                }
                Text(costLine(d)).font(.system(size: 9).monospacedDigit()).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                Text("in \(AIFormat.tokens(t.tokens.input)) · out \(AIFormat.tokens(t.tokens.output)) · cache \(AIFormat.tokens(t.tokens.cacheRead + t.tokens.cacheWrite))")
                    .font(.system(size: 9).monospacedDigit()).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                    .help("Input \(t.tokens.input) · output \(t.tokens.output) (thinking \(t.tokens.reasoning)) · cache read \(t.tokens.cacheRead) · cache write \(t.tokens.cacheWrite)")
                if d.timeline.contains(where: { $0 > 0 }) {
                    AISparkline(values: d.timeline.map(Double.init), tint: d.session.provider.tint)
                        .frame(height: 14).padding(.vertical, 1)
                        .help("Tokens over the session, \(AIFormat.clock(d.session.start)) – \(AIFormat.clock(d.session.end))")
                }
                Text(d.byModel.prefix(3).map { "\(AIFormat.model($0.model)) \($0.totals.requests)" }.joined(separator: " · "))
                    .font(.system(size: 8.5, weight: .medium)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                    .help(d.byModel.map { "\(AIFormat.model($0.model)): \($0.totals.requests) calls, \(AIFormat.tokens($0.totals.tokens.total)) tokens" }.joined(separator: "\n"))
            }
        }
    }

    private func costLine(_ d: AISessionDetail) -> String {
        let t = d.session.totals
        var parts = ["\(t.requests) calls"]
        if showCosts, t.cost > 0 { parts.insert("≈\(AIFormat.cost(t.cost)) at API prices", at: 0) }
        if let share = d.shareOfToday { parts.append("\(Int((share * 100).rounded()))% of today") }
        return parts.joined(separator: " · ")
    }

    // MARK: Panes

    private func paneCard(_ d: AISessionDetail) -> some View {
        AICard(padding: 6) {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 3) {
                    switch pane {
                    case .prompts: prompts(d)
                    case .calls: calls(d)
                    case .tools: toolsPane(d)
                    case .files: filesPane(d)
                    }
                }
            }
            .id(pane) // each pane is a fresh list (no rows carried over, starts at the top)
        }
    }

    @ViewBuilder
    private func prompts(_ d: AISessionDetail) -> some View {
        if d.tasks.isEmpty {
            note("No prompts in this session yet.")
        } else {
            ForEach(Array(d.tasks.reversed().prefix(200))) { task in
                VStack(alignment: .leading, spacing: 0) {
                    Text(hide ? "Prompt hidden" : task.prompt)
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.9)).lineLimit(2)
                    Text(taskStats(task)).font(.system(size: 8.5, weight: .medium).monospacedDigit()).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
                .help(hide ? "" : task.prompt)
            }
        }
    }

    private func taskStats(_ t: AITaskRecord) -> String {
        var parts = [AIFormat.clock(t.start), AIFormat.duration(t.duration), "\(AIFormat.tokens(t.totals.tokens.total)) tok", "\(t.totals.requests) calls"]
        if t.subagentCalls > 0 { parts.append("\(t.subagentCalls) by subagents") }
        if showCosts, t.totals.cost > 0 { parts.append("≈\(AIFormat.cost(t.totals.cost))") }
        return parts.joined(separator: " · ")
    }

    private static let callTime: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("j:mm:ss"); return f }()

    @ViewBuilder
    private func calls(_ d: AISessionDetail) -> some View {
        if d.calls.isEmpty {
            note("No calls yet.")
        } else {
            ForEach(Array(d.calls.prefix(300).enumerated()), id: \.offset) { _, r in
                HStack(spacing: 6) {
                    Text(Self.callTime.string(from: r.time)).frame(width: 54, alignment: .leading).foregroundStyle(.white.opacity(0.5))
                    Text(AIFormat.model(r.model) + (r.isSubagent ? " ·sub" : "")).frame(width: 74, alignment: .leading).foregroundStyle(.white.opacity(0.85))
                    Text("in \(AIFormat.tokens(r.tokens.input)) · out \(AIFormat.tokens(r.tokens.output)) · cache \(AIFormat.tokens(r.tokens.cacheRead + r.tokens.cacheWrite))")
                        .foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    Spacer(minLength: 4)
                    if showCosts, let c = r.cost { Text("≈\(AIFormat.cost(c))").foregroundStyle(.white.opacity(0.55)) }
                }
                .font(.system(size: 9, weight: .medium).monospacedDigit())
                .frame(height: 14)
            }
            if d.calls.count > 300 { note("+\(d.calls.count - 300) older calls (AI Usage window › Log)") }
        }
    }

    @ViewBuilder
    private func toolsPane(_ d: AISessionDetail) -> some View {
        if d.session.provider != .claude {
            note("\(d.session.provider.name) doesn't log its tool use in a form Hoverbird reads yet.")
        } else if let insight = model.insight {
            if insight.tools.isEmpty { note("No tools used yet.") }
            let top = max(1, insight.tools.first?.count ?? 1)
            ForEach(insight.tools) { tool in
                HStack(spacing: 6) {
                    Text(tool.name).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                        .frame(width: 92, alignment: .leading).lineLimit(1)
                    GeometryReader { geo in
                        Capsule().fill(d.session.provider.tint.opacity(0.75))
                            .frame(width: max(3, geo.size.width * Double(tool.count) / Double(top)), height: 5)
                            .frame(maxHeight: .infinity, alignment: .center)
                    }
                    Text("\(tool.count)").font(.system(size: 9, weight: .semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.7))
                        .frame(width: 30, alignment: .trailing)
                }
                .frame(height: 13)
            }
            if !insight.commands.isEmpty {
                section("COMMANDS")
                if hide { note("\(insight.commands.count) recent commands (hidden)") } else {
                    ForEach(Array(insight.commands.prefix(20).enumerated()), id: \.offset) { _, c in mono(c) }
                }
            }
            if !insight.webPages.isEmpty || !insight.searches.isEmpty {
                section("WEB")
                if hide { note("\(insight.webPages.count) pages · \(insight.searches.count) searches (hidden)") } else {
                    ForEach(Array(insight.searches.prefix(10).enumerated()), id: \.offset) { _, q in mono("search · " + q) }
                    ForEach(Array(insight.webPages.prefix(10).enumerated()), id: \.offset) { _, p in mono("page · " + p) }
                }
            }
        } else {
            note("Reading the transcript…")
        }
    }

    @ViewBuilder
    private func filesPane(_ d: AISessionDetail) -> some View {
        if d.session.provider != .claude {
            note("\(d.session.provider.name) doesn't log the files it touched in a form Hoverbird reads yet.")
        } else if let insight = model.insight {
            Text("\(insight.filesEdited.count) edited · \(insight.filesRead) read")
                .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
            if hide {
                note("File names are hidden.")
            } else {
                ForEach(insight.filesEdited.prefix(120)) { file in
                    HStack(spacing: 6) {
                        Image(systemName: "pencil").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.45))
                        Text(URL(fileURLWithPath: file.name).lastPathComponent)
                            .font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                        Text(Self.folder(file.name)).font(.system(size: 8.5)).foregroundStyle(.white.opacity(0.4)).lineLimit(1).truncationMode(.head)
                        Spacer(minLength: 4)
                        Text("×\(file.count)").font(.system(size: 9, weight: .semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
                    }
                    .frame(height: 13)
                    .help(file.name)
                }
            }
        } else {
            note("Reading the transcript…")
        }
    }

    // MARK: Info

    private func infoCard(_ d: AISessionDetail) -> some View {
        let s = d.session
        let insight = model.insight
        return AICard(padding: 6) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    if let agent {
                        TimelineView(.periodic(from: .now, by: agent.status == .working ? 1 : 30)) { context in
                            info(agent.status.label, AIFormat.duration(context.date.timeIntervalSince(agent.statusSince)), tint: agent.status.color)
                        }
                        if agent.status == .needsYou, let why = agent.waitingFor { info("Waiting for", why, tint: .orange) }
                        if !hide, agent.status == .working, let a = agent.lastActivity ?? d.lastActivity { info("Doing", a.text) }
                    } else {
                        info("Ended", AIFormat.ago(s.end))
                    }
                    info("Started", AIFormat.clock(s.start))
                    info("Ran", "\(AIFormat.duration(s.end.timeIntervalSince(s.start))) · active \(AIFormat.duration(s.activeSeconds))")
                    info("Prompts", "\(s.taskCount)")
                    if !hide { info("Project", s.project) }
                    if !hide, let branch = s.branch { info("Branch", branch) }
                    if let host = s.host { info("In", host) }
                    if let cost = s.reportedCost, showCosts { info("Tool's cost", AIFormat.cost(cost)) }
                    if let insight {
                        let running = insight.subagents.filter { !$0.finished }.count
                        if !insight.subagents.isEmpty {
                            info("Subagents", "\(insight.subagents.count)" + (running > 0 ? " · \(running) running" : ""))
                                .help(insight.subagents.map { "\($0.type): \(hide ? "" : $0.detail)\($0.finished ? "" : " (running)")" }.joined(separator: "\n"))
                        }
                        if insight.thinkingSeconds >= 1 { info("Thinking", AIFormat.duration(insight.thinkingSeconds)) }
                        if insight.toolErrors > 0 { info("Tool errors", "\(insight.toolErrors)", tint: .orange) }
                        if insight.apiErrors > 0 { info("API errors", "\(insight.apiErrors)", tint: .orange) }
                        if insight.interruptions > 0 { info("Stopped by you", "\(insight.interruptions)") }
                        if insight.compactions > 0 { info("Compacted", "\(insight.compactions)×") }
                        if let effort = insight.effort { info("Effort", effort) }
                        if let mode = insight.permissionMode { info("Mode", mode) }
                        if let v = insight.version { info("Version", v) }
                    }
                    if d.limitHits > 0 { info("Limit hit", "\(d.limitHits)×", tint: .red) }
                    info("ID", AISessionText.shortID(s.id) + "…").help(s.id)
                    HStack(spacing: 4) {
                        if let host = s.host, let app = AIAgentRow.appURL(host) {
                            smallButton("arrow.up.forward.app", "Show \(host)") { NSWorkspace.shared.open(app) }
                        }
                        if let path = insight?.transcriptPath {
                            smallButton("doc.text.magnifyingglass", "Show the session's log file in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                            }
                        }
                        smallButton("arrow.up.left.and.arrow.down.right", "Open AI Usage (every table, CSV export)") {
                            AIUsageWindowController.shared.show()
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    // MARK: Bits

    private func info(_ label: String, _ value: String, tint: Color = .white) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.white.opacity(0.4)).lineLimit(1).fixedSize()
            Spacer(minLength: 2)
            Text(value).font(.system(size: 9, weight: .semibold).monospacedDigit()).foregroundStyle(tint.opacity(0.85)).lineLimit(1)
        }
    }

    private func smallButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                .frame(width: 22, height: 18)
                .background(Capsule().fill(Color.white.opacity(0.1)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5)).fixedSize(horizontal: false, vertical: true)
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.system(size: 7.5, weight: .bold)).foregroundStyle(.white.opacity(0.35)).padding(.top, 3)
    }

    private func mono(_ text: String) -> some View {
        Text(text).font(.system(size: 9, design: .monospaced)).foregroundStyle(.white.opacity(0.75)).lineLimit(1).truncationMode(.middle)
            .help(text)
    }

    /// "~/Downloads/Hoverbird/boringNotch" for a file in it.
    static func folder(_ path: String) -> String {
        let dir = URL(fileURLWithPath: path).deletingLastPathComponent().path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return dir.hasPrefix(home) ? "~" + dir.dropFirst(home.count) : dir
    }
}
