//
//  IslandContextRouter.swift
//  Hoverbird
//
//  Which section the island opens to when you hover it: the one that goes with what you did last.
//    • You copied something → Clipboard.
//    • Media started playing, or you switched to the app that's playing → Home.
//    • An AI agent started on your prompt, or you switched to the app it runs in → AI Usage.
//    • You took a screenshot or a recording → Capture. A download finished → Shelf.
//    • You picked a tab yourself → that tab.
//  The newest of these wins. A one-off action (a copy, a screenshot, a tab you picked) counts for
//  `actionWindow`; playing media counts while it plays; a working agent counts while it works.
//  Something urgent in the closed island (a banner, a ringing timer, an agent that needs you, the
//  Theater offer) still opens its own section first, and when nothing recent applies the island
//  opens the way it always did (Remember last tab, a running timer, …).
//
//  Event-driven: it only listens to things Hoverbird already watches. Nothing polls.
//

import AppKit
import Combine
import Defaults

/// One thing you did, and the section that goes with it.
struct IslandContextEvent: Equatable {
    enum Source: String {
        case copy, capture, download, media, ai, app, visit
    }

    var section: NotchViews
    var source: Source
    var time: Date
    /// For `.app`: the app you switched to.
    var bundleID: String?
}

/// What's true at the moment the island opens (for the pure decision below).
struct IslandContextState {
    var now: Date
    var mediaPlaying: Bool
    /// An AI agent is working or waiting for you.
    var aiBusy: Bool
    var frontmostBundleID: String?
    /// Sections the island can show right now (visible tabs, header sections that are on).
    var available: Set<NotchViews>
}

@MainActor
final class IslandContextRouter {
    static let shared = IslandContextRouter()

    /// How long a one-off action (a copy, a screenshot, a tab you picked) keeps its section.
    nonisolated static let actionWindow: TimeInterval = 10 * 60
    /// A pause shorter than this (the next track, a seek) isn't "you started playing".
    nonisolated static let replayGap: TimeInterval = 4
    nonisolated static let maxEvents = 16

    private(set) var events: [IslandContextEvent] = []
    private var cancellables = Set<AnyCancellable>()
    private var started = false
    private var pausedAt: Date?
    private var wasPlaying = false
    private var workingIDs = Set<String>()
    private var lastClip: (id: UUID, date: Date)?
    /// The section the island just opened to by itself (so that isn't counted as you picking it).
    private var lastAuto: (section: NotchViews, time: Date)?

    private init() {}

    func start() {
        guard !started else { return }
        started = true

        // Copies (new items and old ones copied again both move to the top with a fresh date).
        lastClip = ClipboardManager.shared.items.first.map { ($0.id, $0.date) }
        ClipboardManager.shared.$items
            .dropFirst()
            .sink { [weak self] items in
                MainActor.assumeIsolated { self?.clipboardChanged(items.first) }
            }
            .store(in: &cancellables)

        // Screenshots, recordings and downloads announce themselves with a pill.
        IslandActivityHub.shared.$pill
            .compactMap { $0 }
            .sink { [weak self] pill in
                MainActor.assumeIsolated { self?.pillShown(pill) }
            }
            .store(in: &cancellables)

        // Media.
        wasPlaying = MusicManager.shared.isPlaying
        if wasPlaying { record(.home, .media) }
        MusicManager.shared.$isPlaying
            .removeDuplicates()
            .receive(on: DispatchQueue.main) // MusicManager isn't main-actor bound
            .sink { [weak self] playing in
                MainActor.assumeIsolated { self?.playingChanged(playing) }
            }
            .store(in: &cancellables)

        // AI agents that start working (you gave one a prompt).
        workingIDs = Set(AIUsageStore.shared.workingAgents.map(\.id))
        AIUsageStore.shared.$workingAgents
            .sink { [weak self] agents in
                MainActor.assumeIsolated { self?.workingChanged(agents) }
            }
            .store(in: &cancellables)

        // The window you're in (NSWorkspace posts on its own notification center).
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundle = app?.bundleIdentifier
            let pid = app?.processIdentifier
            MainActor.assumeIsolated { self?.appActivated(bundle, pid: pid) }
        }
    }

    // MARK: Asking

    /// The section for what you did last, or nil to open the island the usual way.
    func suggestedSection(now: Date = Date()) -> NotchViews? {
        guard Defaults[.islandSmartSections] else { return nil }
        let state = IslandContextState(
            now: now,
            mediaPlaying: MusicManager.shared.isPlaying,
            aiBusy: !AIUsageStore.shared.workingAgents.isEmpty || AIUsageStore.shared.attention != nil,
            frontmostBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            available: Self.availableSections())
        return Self.choose(from: events, state: state)
    }

    /// The island opened to `section` by itself.
    func opened(_ section: NotchViews) {
        lastAuto = (section, Date())
    }

    /// You started something that lives in `section` from outside the island (Smart Actions from ⌃⌥S):
    /// the next time the island opens, it opens there.
    func started(in section: NotchViews) {
        record(section, .visit)
    }

    /// The section changed while the island was open: you picked it (unless the island just opened to it).
    func visited(_ section: NotchViews) {
        if let auto = lastAuto, auto.section == section, Date().timeIntervalSince(auto.time) < 1.5 { return }
        record(section, .visit)
    }

    // MARK: The decision (pure, tested)

    /// Something urgent in the closed island that opens its own section before anything you did.
    nonisolated static func routesFirst(_ activity: IslandCompactActivity) -> Bool {
        switch activity {
        case .recording, .recordingCountdown, .timerRinging, .pill, .banner, .theaterSuggestion,
             .updateOffer, .permissionAlert, .lidSleepQuestion, .meetingAlert, .calendarSoon, .aiAttention:
            return true
        case .cameraRecording, .timer, .order, .iPhoneActivity, .stopwatch, .monitor, .aiWorking,
             .aiUsage, .micMuted, .focus, .awake, .music:
            return false
        }
    }

    /// The newest event that still counts, if its section can be shown.
    nonisolated static func choose(from events: [IslandContextEvent], state: IslandContextState) -> NotchViews? {
        let counting = events.filter { event in
            guard state.available.contains(event.section) else { return false }
            let age = state.now.timeIntervalSince(event.time)
            guard age > -5 else { return false } // clock moved back; ignore
            switch event.source {
            case .media:
                return state.mediaPlaying
            case .ai:
                return state.aiBusy || age <= actionWindow
            case .app:
                // The player's app only means Home while something plays.
                if event.section == .home, !state.mediaPlaying { return false }
                return state.frontmostBundleID == event.bundleID || age <= actionWindow
            case .copy, .capture, .download, .visit:
                return age <= actionWindow
            }
        }
        return counting.max { $0.time < $1.time }?.section
    }

    /// Adds an event, keeping only the newest one per source and section.
    nonisolated static func adding(_ event: IslandContextEvent, to events: [IslandContextEvent]) -> [IslandContextEvent] {
        var out = events.filter { !($0.source == event.source && $0.section == event.section) }
        out.append(event)
        if out.count > maxEvents { out.removeFirst(out.count - maxEvents) }
        return out
    }

    /// Apps whose windows mean "AI" on their own.
    nonisolated static let aiApps: Set<String> = [
        "com.anthropic.claudefordesktop", "com.openai.chat", "ai.perplexity.mac",
    ]

    /// Apps an agent can run in (AIAgent.host → bundle ids).
    nonisolated static func agentHost(of bundleID: String) -> String? {
        let hosts: [String: Set<String>] = [
            "VS Code": ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium"],
            "Cursor": ["com.todesktop.230313mzl4w4u92"],
            "Windsurf": ["com.exafunction.windsurf"],
            "Terminal": ["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty",
                         "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm"],
            "Claude Desktop": ["com.anthropic.claudefordesktop"],
        ]
        if bundleID.hasPrefix("com.jetbrains.") { return "JetBrains" }
        return hosts.first { $0.value.contains(bundleID) }?.key
    }

    // MARK: Listening

    private func record(_ section: NotchViews, _ source: IslandContextEvent.Source, bundleID: String? = nil) {
        events = Self.adding(IslandContextEvent(section: section, source: source, time: Date(), bundleID: bundleID), to: events)
    }

    private func clipboardChanged(_ first: ClipItem?) {
        guard let first else { return }
        defer { lastClip = (first.id, first.date) }
        if let last = lastClip, last.id == first.id, last.date == first.date { return } // pinned, deleted, …
        guard Date().timeIntervalSince(first.date) < 5 else { return }
        record(.clipboard, .copy)
    }

    private func pillShown(_ pill: IslandPill) {
        switch pill.kind {
        case .captureSaved: record(.capture, .capture)
        case .download: record(.shelf, .download)
        default: break
        }
    }

    private func playingChanged(_ playing: Bool) {
        defer { wasPlaying = playing }
        guard playing != wasPlaying else { return }
        if !playing { pausedAt = Date(); return }
        if let pausedAt, Date().timeIntervalSince(pausedAt) < Self.replayGap { return } // next track, a seek
        record(.home, .media)
    }

    private func workingChanged(_ agents: [AIAgent]) {
        let ids = Set(agents.map(\.id))
        if !ids.subtracting(workingIDs).isEmpty { record(.ai, .ai) }
        workingIDs = ids
    }

    private func appActivated(_ bundleID: String?, pid: pid_t?) {
        guard let bundleID, pid != getpid() else { return }
        if Self.aiApps.contains(bundleID) {
            record(.ai, .app, bundleID: bundleID)
        } else if let host = Self.agentHost(of: bundleID), agentRecentlyActive(in: host) {
            record(.ai, .app, bundleID: bundleID)
        } else if MusicManager.shared.isPlaying, MusicManager.shared.bundleIdentifier == bundleID {
            record(.home, .app, bundleID: bundleID)
        }
    }

    /// An agent in that app is working, waiting for you, or did something in the last half hour.
    private func agentRecentlyActive(in host: String) -> Bool {
        let now = Date()
        return AIUsageStore.shared.snapshot.agents.contains { agent in
            guard agent.host == host else { return false }
            if agent.status == .working || agent.status == .needsYou { return true }
            if now.timeIntervalSince(agent.statusSince) < 30 * 60 { return true }
            if let a = agent.lastActivity, now.timeIntervalSince(a.time) < 30 * 60 { return true }
            return false
        }
    }

    private static func availableSections() -> Set<NotchViews> {
        var out = Set(visibleTabs().map(\.view))
        let hidden = Set(Defaults[.islandHiddenHeaderButtons])
        let header: [(IslandHeaderItem, NotchViews)] = [(.calendar, .calendar), (.connectivity, .connectivity), (.windows, .windows)]
        for (item, view) in header where !hidden.contains(item.rawValue) { out.insert(view) }
        return out
    }
}
