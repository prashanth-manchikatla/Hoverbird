//
//  IslandContextRouterTests.swift
//  HoverbirdTests
//
//  Which section a hover opens (IslandContextRouter.choose): the newest thing you did that still
//  counts — a copy for ten minutes, media while it plays, an agent while it works, the app you're in.
//  Pure values only; nothing here reads or writes preferences.
//

import Foundation
@testable import Hoverbird

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let everything: Set<NotchViews> = [.home, .clipboard, .capture, .shelf, .ai, .timers, .notifications, .calendar]

private func event(_ section: NotchViews, _ source: IslandContextEvent.Source, ago seconds: TimeInterval,
                   bundle: String? = nil) -> IslandContextEvent {
    IslandContextEvent(section: section, source: source, time: now.addingTimeInterval(-seconds), bundleID: bundle)
}

private func state(playing: Bool = false, aiBusy: Bool = false, front: String? = nil,
                   available: Set<NotchViews> = everything) -> IslandContextState {
    IslandContextState(now: now, mediaPlaying: playing, aiBusy: aiBusy, frontmostBundleID: front, available: available)
}

let islandContextRouterTests = TestSuite("IslandContextRouter", [
    test("a copy after media started opens Clipboard; media after a copy opens Home") {
        let copyThenNothing = [event(.home, .media, ago: 600), event(.clipboard, .copy, ago: 20)]
        expectEqual(IslandContextRouter.choose(from: copyThenNothing, state: state(playing: true)), .clipboard)
        let mediaAfterCopy = [event(.clipboard, .copy, ago: 120), event(.home, .media, ago: 30)]
        expectEqual(IslandContextRouter.choose(from: mediaAfterCopy, state: state(playing: true)), .home)
    },
    test("a copy counts for ten minutes, then playing media takes over") {
        let events = [event(.home, .media, ago: 3_600), event(.clipboard, .copy, ago: IslandContextRouter.actionWindow + 5)]
        expectEqual(IslandContextRouter.choose(from: events, state: state(playing: true)), .home)
        expectNil(IslandContextRouter.choose(from: events, state: state(playing: false)),
                  "nothing recent and nothing playing: open the usual way")
    },
    test("media only counts while it plays") {
        let events = [event(.home, .media, ago: 5)]
        expectEqual(IslandContextRouter.choose(from: events, state: state(playing: true)), .home)
        expectNil(IslandContextRouter.choose(from: events, state: state(playing: false)))
    },
    test("an agent at work keeps AI Usage, however long ago it started") {
        let events = [event(.home, .media, ago: 7_200), event(.ai, .ai, ago: 3_000)]
        expectEqual(IslandContextRouter.choose(from: events, state: state(playing: true, aiBusy: true)), .ai)
        expectEqual(IslandContextRouter.choose(from: events, state: state(playing: true, aiBusy: false)), .home,
                    "the agent finished long ago: back to the media")
        let fresh = [event(.home, .media, ago: 7_200), event(.ai, .ai, ago: 60)]
        expectEqual(IslandContextRouter.choose(from: fresh, state: state(playing: true, aiBusy: false)), .ai,
                    "it just finished: still what you did last")
    },
    test("the app you're in counts while you stay in it") {
        let vsCode = "com.microsoft.VSCode"
        let events = [event(.clipboard, .copy, ago: 2_000), event(.ai, .app, ago: 1_800, bundle: vsCode)]
        expectEqual(IslandContextRouter.choose(from: events, state: state(front: vsCode)), .ai)
        expectNil(IslandContextRouter.choose(from: events, state: state(front: "com.apple.finder")),
                  "you left it a while ago")
        let copiedInIt = events + [event(.clipboard, .copy, ago: 10)]
        expectEqual(IslandContextRouter.choose(from: copiedInIt, state: state(front: vsCode)), .clipboard,
                    "copying in the AI app is newer")
    },
    test("the player's app means Home only while something plays") {
        let player = "com.apple.Safari.WebApp.ABC"
        let events = [event(.home, .app, ago: 30, bundle: player)]
        expectEqual(IslandContextRouter.choose(from: events, state: state(playing: true, front: player)), .home)
        expectNil(IslandContextRouter.choose(from: events, state: state(playing: false, front: player)))
    },
    test("a tab you picked is what you did last") {
        let events = [event(.ai, .ai, ago: 300), event(.timers, .visit, ago: 60)]
        expectEqual(IslandContextRouter.choose(from: events, state: state(aiBusy: true)), .timers)
    },
    test("a section that can't be shown is skipped for the next newest") {
        let events = [event(.clipboard, .copy, ago: 100), event(.shelf, .download, ago: 10)]
        var available = everything
        available.remove(.shelf)
        expectEqual(IslandContextRouter.choose(from: events, state: state(available: available)), .clipboard)
    },
    test("nothing recorded: open the usual way") {
        expectNil(IslandContextRouter.choose(from: [], state: state(playing: true, aiBusy: true)))
    },
    test("events keep the newest per source and section, and stay few") {
        var events: [IslandContextEvent] = []
        events = IslandContextRouter.adding(event(.clipboard, .copy, ago: 50), to: events)
        events = IslandContextRouter.adding(event(.clipboard, .copy, ago: 10), to: events)
        events = IslandContextRouter.adding(event(.clipboard, .visit, ago: 5), to: events)
        expectEqual(events.count, 2)
        expectEqual(events.first { $0.source == .copy }?.time, now.addingTimeInterval(-10))
        let views: [NotchViews] = [.home, .shelf, .clipboard, .capture, .notifications, .timers, .calendar, .connectivity,
                                   .windows, .shortcuts, .monitor, .ai, .notes]
        for (i, view) in views.enumerated() {
            for source in [IslandContextEvent.Source.visit, .app] {
                events = IslandContextRouter.adding(event(view, source, ago: Double(100 - i)), to: events)
            }
        }
        expectEqual(events.count, IslandContextRouter.maxEvents)
        expectEqual(events.last?.section, .notes, "the newest is kept")
    },
    test("urgent island activities open their own section first") {
        expect(IslandContextRouter.routesFirst(.timerRinging))
        expect(IslandContextRouter.routesFirst(.aiAttention("a")))
        expect(IslandContextRouter.routesFirst(.recording))
        expect(IslandContextRouter.routesFirst(.calendarSoon("e")))
        expect(!IslandContextRouter.routesFirst(.timer), "a running timer doesn't beat what you just did")
        expect(!IslandContextRouter.routesFirst(.aiWorking))
        expect(!IslandContextRouter.routesFirst(.music))
        expect(!IslandContextRouter.routesFirst(.iPhoneActivity("x")))
    },
    test("apps agents run in") {
        expectEqual(IslandContextRouter.agentHost(of: "com.microsoft.VSCode"), "VS Code")
        expectEqual(IslandContextRouter.agentHost(of: "com.apple.Terminal"), "Terminal")
        expectEqual(IslandContextRouter.agentHost(of: "com.googlecode.iterm2"), "Terminal")
        expectEqual(IslandContextRouter.agentHost(of: "com.jetbrains.intellij"), "JetBrains")
        expectNil(IslandContextRouter.agentHost(of: "com.apple.Safari"))
        expect(IslandContextRouter.aiApps.contains("com.anthropic.claudefordesktop"))
    },
])
