//
//  AskFieldVisibilityTests.swift
//  HoverbirdTests
//
//  What you type in Home's Ask field must be seen. In 1.3.1 the words were sometimes invisible while
//  Return still asked the right thing: the see-through text layer that takes the keys (AskFieldEditor)
//  had the words, but it wasn't what showed on the field. Now it checks, with each word and twice a
//  second, that it is what shows there; if it isn't for a moment, the field shows the words itself.
//  These tests cover that decision and its clean-up (the window checks are tested live).
//

import Foundation
@testable import Hoverbird

let askFieldVisibilityTests = TestSuite("AskFieldVisibility", [
    test("seen: nothing to do, and the field doesn't show the words itself") {
        let now = Date()
        let next = AskFieldEditor.afterCheck(seen: true, unseenSince: nil, now: now)
        expect(next.unseenSince == nil)
        expect(!next.fieldShowsText)
    },

    test("unseen for a moment (drawing, sliding into place): not yet") {
        let now = Date()
        let first = AskFieldEditor.afterCheck(seen: false, unseenSince: nil, now: now)
        expectEqual(first.unseenSince, now)
        expect(!first.fieldShowsText)
        let soon = AskFieldEditor.afterCheck(seen: false, unseenSince: now,
                                             now: now.addingTimeInterval(AskFieldEditor.unseenGrace - 0.05))
        expectEqual(soon.unseenSince, now)
        expect(!soon.fieldShowsText)
    },

    test("unseen for the grace time: the field shows the words") {
        let now = Date()
        let next = AskFieldEditor.afterCheck(seen: false, unseenSince: now,
                                             now: now.addingTimeInterval(AskFieldEditor.unseenGrace + 0.01))
        expectEqual(next.unseenSince, now, "it counts from the first time it couldn't be seen")
        expect(next.fieldShowsText)
    },

    test("seen again: the field stops showing the words and the count starts over") {
        let now = Date()
        let next = AskFieldEditor.afterCheck(seen: true, unseenSince: now.addingTimeInterval(-5),
                                             now: now)
        expect(next.unseenSince == nil)
        expect(!next.fieldShowsText)
    },

    test("the grace is short, so words never go unseen for long") {
        expect(AskFieldEditor.unseenGrace > 0)
        expect(AskFieldEditor.unseenGrace <= 0.5)
        expect(AskFieldEditor.checkEvery <= 0.5)
    },

    test("typing stops: the field goes back to its placeholder") {
        let presence = AskPresence.shared
        presence.setFieldText("what's the weather")
        expectEqual(presence.fieldText, "what's the weather")
        AskFieldEditor.shared.close()
        expect(presence.fieldText == nil)
    },

    test("a field that isn't in a window on screen has no place for the text layer") {
        let anchor = AskAnchor()
        expect(anchor.shownScreenFrame == nil)
        expect(AskPresence.shared.fieldFrame() == nil, "no Home field shows in the tests")
    },
])
