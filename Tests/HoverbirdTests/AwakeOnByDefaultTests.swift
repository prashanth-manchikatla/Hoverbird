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

    // MARK: Lid-close sleep left off by an earlier run (asked in the island, never waited on)

    test("lid-close sleep not turned off by Hoverbird → nothing to do or ask") {
        expectEqual(AwakeManager.lidSleepAtLaunch(disabledByUs: false, sleepDisabledNow: true, keepOffChosen: false,
                                                  batteryTooLow: false), .nothing,
                    "someone else's pmset disablesleep is not Hoverbird's to undo")
        expectEqual(AwakeManager.lidSleepAtLaunch(disabledByUs: false, sleepDisabledNow: false, keepOffChosen: true,
                                                  batteryTooLow: false), .nothing)
    },
    test("sleep is already back on → the old note is forgotten, no question") {
        expectEqual(AwakeManager.lidSleepAtLaunch(disabledByUs: true, sleepDisabledNow: false, keepOffChosen: false,
                                                  batteryTooLow: false), .forget)
        expectEqual(AwakeManager.lidSleepAtLaunch(disabledByUs: true, sleepDisabledNow: false, keepOffChosen: true,
                                                  batteryTooLow: true), .forget)
    },
    test("still off → Awake carries on with the lid closed and the island asks once") {
        expectEqual(AwakeManager.lidSleepAtLaunch(disabledByUs: true, sleepDisabledNow: true, keepOffChosen: false,
                                                  batteryTooLow: false), .carryOnAndAsk)
    },
    test("Keep It Off chosen before → carries on without asking again") {
        expectEqual(AwakeManager.lidSleepAtLaunch(disabledByUs: true, sleepDisabledNow: true, keepOffChosen: true,
                                                  batteryTooLow: false), .carryOn)
    },
    test("on a battery at or below the cut-off → only asks (Awake would stop at once and ask for the password)") {
        expectEqual(AwakeManager.lidSleepAtLaunch(disabledByUs: true, sleepDisabledNow: true, keepOffChosen: false,
                                                  batteryTooLow: true), .ask)
        expectEqual(AwakeManager.lidSleepAtLaunch(disabledByUs: true, sleepDisabledNow: true, keepOffChosen: true,
                                                  batteryTooLow: true), .ask)
    },
    test("battery too low = on battery, at or below a cut-off above 0, level already read") {
        expect(AwakeManager.batteryTooLow(pluggedIn: false, batteryLevel: 15, cutoff: 15))
        expect(!AwakeManager.batteryTooLow(pluggedIn: false, batteryLevel: 16, cutoff: 15))
        expect(!AwakeManager.batteryTooLow(pluggedIn: true, batteryLevel: 5, cutoff: 15), "plugged in")
        expect(!AwakeManager.batteryTooLow(pluggedIn: false, batteryLevel: 5, cutoff: 0), "cut-off 0 = never")
        expect(!AwakeManager.batteryTooLow(pluggedIn: false, batteryLevel: 0, cutoff: 15), "not read yet")
    },
    test("the question is a card in the island: hidden over the lock screen, opens nothing on hover, never a bubble") {
        expect(!IslandLockScreen.allowsWhileLocked(.lidSleepQuestion), "its buttons are for when you're at the Mac")
        expect(IslandCompactActivity.lidSleepQuestion.keepsIslandClosedOnHover)
        expect(IslandContextRouter.routesFirst(.lidSleepQuestion))
        expect(!IslandCompactActivity.lidSleepQuestion.showsOverFullScreen, "waits for the film like the update offer")
        expectEqual(AwakeManager.lidSleepQuestionShownFor, 60)
    },
    test("Keep It Off is remembered under its own key, off by default") {
        expectEqual(Defaults.Keys.awakeLidSleepKeepOff.name, "awakeLidSleepKeepOff")
        expectEqual(Defaults.Keys.awakeLidSleepKeepOff.defaultValue, false)
        expect(IslandLidSleepQuestionView.explanation.contains("administrator password"),
               "says Restore Sleep needs the password before you press it")
    },
])
