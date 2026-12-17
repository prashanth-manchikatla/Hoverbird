//
//  AwakeOnByDefaultTests.swift
//  HoverbirdTests
//
//  Settings › Awake › "On by default": the rule for turning Awake on when Hoverbird starts.
//

import Defaults
import Foundation
@testable import Hoverbird

let awakeOnByDefaultTests = TestSuite("Awake on by default", [
    test("off → Awake doesn't start at launch") {
        expect(!AwakeManager.shouldStartAtLaunch(onByDefault: false, alreadyActive: false, pluggedIn: true,
                                                 batteryLevel: 80, cutoff: 15))
    },
    test("on → starts at launch (plugged in, or on a battery above the cut-off)") {
        expect(AwakeManager.shouldStartAtLaunch(onByDefault: true, alreadyActive: false, pluggedIn: true,
                                                batteryLevel: 5, cutoff: 15))
        expect(AwakeManager.shouldStartAtLaunch(onByDefault: true, alreadyActive: false, pluggedIn: false,
                                                batteryLevel: 60, cutoff: 15))
    },
    test("battery level not read yet (0) doesn't block the start") {
        expect(AwakeManager.shouldStartAtLaunch(onByDefault: true, alreadyActive: false, pluggedIn: false,
                                                batteryLevel: 0, cutoff: 15))
    },
    test("on battery at or below the cut-off → waits (it would stop at once)") {
        expect(!AwakeManager.shouldStartAtLaunch(onByDefault: true, alreadyActive: false, pluggedIn: false,
                                                 batteryLevel: 15, cutoff: 15))
        expect(AwakeManager.shouldStartAtLaunch(onByDefault: true, alreadyActive: false, pluggedIn: false,
                                                batteryLevel: 10, cutoff: 0), "cut-off 0 = never stops")
    },
    test("already on (e.g. a timed session) → left alone") {
        expect(!AwakeManager.shouldStartAtLaunch(onByDefault: true, alreadyActive: true, pluggedIn: true,
                                                 batteryLevel: 80, cutoff: 15))
    },
    test("the setting is separate from Turn On and off by default") {
        expectEqual(Defaults.Keys.awakeOnByDefault.name, "awakeOnByDefault")
        expectEqual(Defaults.Keys.awakeOnByDefault.defaultValue, false)
    },
])
