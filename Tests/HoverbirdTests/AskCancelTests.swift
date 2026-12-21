//
//  AskCancelTests.swift
//  HoverbirdTests
//
//  Stopping Ask while it listens. In 1.3.0, every way of stopping it while the listening view showed
//  (Esc, the close button, Right Option cancelled, another section, the Ask field, Ask turned off) went
//  round between cancelListening() and endPresenting() until Hoverbird crashed. Each test puts Ask in
//  the listening state (no microphone: AskHoverbird's test-only hook), stops it one way, and checks
//  that it stopped once, with the island doing what that way means: closing, going back to the
//  section it was on, or staying open.
//

import Defaults
import Foundation
@testable import Hoverbird

/// Counts the island's "close all" requests while a test runs.
@MainActor
private final class CloseRequests {
    private(set) var count = 0
    private var token: NSObjectProtocol?

    init() {
        token = NotificationCenter.default.addObserver(forName: .islandCloseAll, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.count += 1 }
        }
    }

    func stop() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
    }
}

@MainActor
private func expectStopped(_ ask: AskHoverbird, file: StaticString = #fileID, line: UInt = #line) {
    expectEqual(ask.phase, .idle, file: file, line: line)
    expect(!ask.presenting, "the listening view is gone", file: file, line: line)
}

let askCancelTests = TestSuite("AskCancel", [
    test("Esc while listening: listening stops and the island closes, once") {
        let ask = AskHoverbird.shared
        let closes = CloseRequests()
        defer { closes.stop() }
        ask.testShowListening(handsFree: true, islandWasOpen: false)
        ask.testEscape()
        expectStopped(ask)
        expectEqual(closes.count, 1)
    },

    test("the close button while listening: listening stops and the island closes, once") {
        let ask = AskHoverbird.shared
        let closes = CloseRequests()
        defer { closes.stop() }
        ask.testShowListening(handsFree: true, islandWasOpen: false)
        ask.close()
        expectStopped(ask)
        expectEqual(closes.count, 1)
    },

    test("Right Option cancelled (another key joined in) while listening: the island closes, once") {
        let ask = AskHoverbird.shared
        let closes = CloseRequests()
        defer { closes.stop() }
        ask.testShowListening(handsFree: false, islandWasOpen: false)
        ask.testKey(.cancelled)
        expectStopped(ask)
        expectEqual(closes.count, 1)
    },

    test("Esc while listening in an island that was open on another section: it goes back there") {
        let ask = AskHoverbird.shared
        let coordinator = BoringViewCoordinator.shared
        let closes = CloseRequests()
        defer {
            closes.stop()
            coordinator.currentView = .home
        }
        coordinator.currentView = .home
        ask.testShowListening(handsFree: true, islandWasOpen: true, sectionBefore: .timers)
        ask.testEscape()
        expectStopped(ask)
        expectEqual(closes.count, 0)
        expectEqual(coordinator.currentView, .timers)
    },

    test("another section picked while listening: Ask steps aside and the island stays open there") {
        let ask = AskHoverbird.shared
        let coordinator = BoringViewCoordinator.shared
        let closes = CloseRequests()
        defer {
            closes.stop()
            coordinator.currentView = .home
        }
        ask.testShowListening(handsFree: true, islandWasOpen: false)
        coordinator.currentView = .shelf
        ask.testSectionChanged()
        expectStopped(ask)
        expectEqual(closes.count, 0)
        expectEqual(coordinator.currentView, .shelf)
    },

    test("clicking the Ask field or pressing Return while listening: listening stops, the island stays open") {
        let ask = AskHoverbird.shared
        let closes = CloseRequests()
        defer { closes.stop() }
        ask.testShowListening(handsFree: true, islandWasOpen: false)
        ask.testStopListeningForTyping()
        expectStopped(ask)
        expectEqual(closes.count, 0)
    },

    test("Ask turned off while listening: listening stops and the island closes") {
        let ask = AskHoverbird.shared
        let closes = CloseRequests()
        defer {
            closes.stop()
            Defaults[.askHoverbirdEnabled] = true
            ask.settingsChanged()
        }
        ask.testShowListening(handsFree: true, islandWasOpen: false)
        Defaults[.askHoverbirdEnabled] = false
        ask.settingsChanged()
        expectStopped(ask)
        expectEqual(closes.count, 1)
    },

    test("not listening: a cancelled Right Option closes nothing") {
        let ask = AskHoverbird.shared
        let closes = CloseRequests()
        defer { closes.stop() }
        expectStopped(ask)
        ask.testKey(.cancelled)
        expectStopped(ask)
        expectEqual(closes.count, 0)
    },
])
