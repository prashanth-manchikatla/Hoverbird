//
//  IslandHeaderItemTests.swift
//  HoverbirdTests
//
//  The island's top-bar buttons: which ones show (Settings always, last), and how wide they are
//  so they always fit beside the notch.
//

import Foundation
@testable import Hoverbird

/// The room right of the notch on the user's MacBook Air: (680 − 2·(24 + 12) − 209) / 2 − 4.
private let airSide: CGFloat = 195.5

let islandHeaderItemTests = TestSuite("IslandHeaderItem", [
    test("Settings is the last button and can't be hidden") {
        expectEqual(IslandHeaderItem.allCases.last, .settings)
        expect(!IslandHeaderItem.settings.canHide)
        let everything = IslandHeaderItem.allCases.map(\.id)
        expectEqual(IslandHeaderItem.visible(hidden: everything, mirrorOn: true), [.settings])
    },
    test("hidden buttons are left out and the rest keep their order") {
        expectEqual(IslandHeaderItem.visible(hidden: ["lock", "windows"], mirrorOn: true),
                    [.pin, .awake, .calendar, .camera, .connectivity, .settings])
    },
    test("the camera button needs the mirror") {
        expect(!IslandHeaderItem.visible(hidden: [], mirrorOn: false).contains(.camera))
        expect(IslandHeaderItem.visible(hidden: [], mirrorOn: true).contains(.camera))
    },
    test("unknown ids are ignored") {
        expectEqual(IslandHeaderItem.visible(hidden: ["bogus", "settings"], mirrorOn: true), IslandHeaderItem.allCases)
    },
    test("buttons keep 26 pt while they fit, and all 8 still fit beside the notch") {
        for count in 1...8 {
            let w = IslandHeaderItem.buttonWidth(count: count, side: airSide, spacing: 1)
            expect(w <= 26 && w >= 20, "\(count) buttons: \(w) pt")
            expect(CGFloat(count) * w + CGFloat(count - 1) <= airSide, "\(count) buttons overflow at \(w) pt")
        }
        expectEqual(IslandHeaderItem.buttonWidth(count: 7, side: airSide, spacing: 1), 26)
        expectEqual(IslandHeaderItem.buttonWidth(count: 8, side: airSide, spacing: 1), 23)
    },
    test("never narrower than 20 pt") {
        expectEqual(IslandHeaderItem.buttonWidth(count: 30, side: airSide, spacing: 1), 20)
        expectEqual(IslandHeaderItem.buttonWidth(count: 0, side: airSide, spacing: 1), 26)
    },
])
