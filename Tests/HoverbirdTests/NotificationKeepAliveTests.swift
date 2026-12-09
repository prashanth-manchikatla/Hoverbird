//
//  NotificationKeepAliveTests.swift
//  HoverbirdTests
//
//  Slack (and other chat apps you pick) kept open, hidden, so their messages reach the island:
//  the default, Slack's background launch mode, and when an app is (re)opened.
//  Pure values only; nothing here opens an app or writes preferences.
//

import Defaults
import Foundation
@testable import Hoverbird

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func open(keptOpen: Bool = true, running: Bool = false, poweringOff: Bool = false,
                  recent: [TimeInterval] = []) -> Bool {
    NotificationKeepAlive.shouldOpen(keptOpen: keptOpen, running: running, poweringOff: poweringOff,
                                     recentOpens: recent.map { now.addingTimeInterval(-$0) }, now: now)
}

let notificationKeepAliveTests = TestSuite("NotificationKeepAlive", [
    test("Slack is kept open by default and opens in its own background mode") {
        let slack = NotificationKeepAlive.known.first { $0.bundleID == "com.tinyspeck.slackmacgap" }
        expectNotNil(slack)
        expectEqual(slack?.arguments ?? [], ["--startup"])
        expectEqual(Defaults.Keys.keepAppsOpenForNotifications.defaultValue, ["com.tinyspeck.slackmacgap"])
        expectEqual(Set(NotificationKeepAlive.known.map(\.bundleID)).count, NotificationKeepAlive.known.count,
                    "no app listed twice")
    },

    test("opens a closed app you picked; never a running one, one you didn't pick, or during shutdown") {
        expect(open())
        expect(!open(running: true))
        expect(!open(keptOpen: false))
        expect(!open(poweringOff: true))
    },

    test("an app that keeps quitting is left alone: at most 3 opens in 10 minutes") {
        expect(!open(recent: [500, 300, 60]))
        expect(open(recent: [300, 60]))
        expect(open(recent: [3600, 1800, 700]), "opens older than 10 minutes don't count")
    },
])
