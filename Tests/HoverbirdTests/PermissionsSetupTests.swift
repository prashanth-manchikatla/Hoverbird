//
//  PermissionsSetupTests.swift
//  HoverbirdTests
//
//  "Allow Hoverbird" (one screen, one Allow All): how macOS's own statuses map to a row's state,
//  what counts as done, and the order permissions are asked in. Pure values only; nothing here asks
//  macOS for anything.
//

import AVFoundation
import CoreBluetooth
import CoreLocation
import EventKit
import Foundation
@testable import Hoverbird

let permissionsSetupTests = TestSuite("PermissionsSetup", [
    test("camera, microphone, calendars, reminders, Bluetooth: allowed / not asked / refused") {
        expectEqual(PermissionState.from(av: .authorized), .granted)
        expectEqual(PermissionState.from(av: .notDetermined), .notAsked)
        expectEqual(PermissionState.from(av: .denied), .denied)
        expectEqual(PermissionState.from(av: .restricted), .denied)
        expectEqual(PermissionState.from(ek: .fullAccess), .granted)
        expectEqual(PermissionState.from(ek: .writeOnly), .denied, "Hoverbird reads events; write-only isn't enough")
        expectEqual(PermissionState.from(ek: .notDetermined), .notAsked)
        expectEqual(PermissionState.from(ek: .denied), .denied)
        expectEqual(PermissionState.from(bluetooth: .allowedAlways), .granted)
        expectEqual(PermissionState.from(bluetooth: .notDetermined), .notAsked)
        expectEqual(PermissionState.from(bluetooth: .denied), .denied)
    },

    test("location: allowed, not asked, refused — and nothing to ask while Location Services is off") {
        expectEqual(PermissionState.from(location: .authorizedAlways, servicesEnabled: true), .granted)
        expectEqual(PermissionState.from(location: .notDetermined, servicesEnabled: true), .notAsked)
        expectEqual(PermissionState.from(location: .denied, servicesEnabled: true), .denied)
        if case .later = PermissionState.from(location: .notDetermined, servicesEnabled: false) {} else {
            expect(false, "Location Services off must not count as missing")
        }
    },

    test("control other apps: decided per running app; none running → asked on first use") {
        let ok = noErr, refused = AutomationTarget.refused
        let notAsked = AutomationTarget.notAsked, gone = AutomationTarget.notRunning
        expectEqual(PermissionState.from(automation: [ok, ok, gone]), .granted)
        expectEqual(PermissionState.from(automation: [ok, notAsked]), .notAsked)
        expectEqual(PermissionState.from(automation: [ok, refused, notAsked]), .denied)
        if case .later = PermissionState.from(automation: [gone, gone]) {} else { expect(false, "nothing running") }
        if case .later = PermissionState.from(automation: []) {} else { expect(false, "no targets") }
    },

    test("done = allowed or nothing to ask now; asking, refused and not asked are not done") {
        expect(PermissionState.granted.isSettled)
        expect(PermissionState.later("x").isSettled)
        expect(!PermissionState.denied.isSettled)
        expect(!PermissionState.notAsked.isSettled)
        expect(!PermissionState.asking.isSettled)
    },

    test("Allow All asks every permission once: dialogs first, the System Settings switches last") {
        let order = HoverbirdPermission.askingOrder
        expectEqual(Set(order), Set(HoverbirdPermission.allCases), "every permission is asked")
        expectEqual(order.count, HoverbirdPermission.allCases.count, "none twice")
        expectEqual(Array(order.suffix(2)), [.accessibility, .screenRecording])
        expect(order.dropLast(2).allSatisfy { !$0.usesSystemSettingsSwitch })
        for permission in order {
            expectNotNil(permission.settingsURL, "\(permission) has a System Settings page")
            expect(!permission.title.isEmpty && !permission.detail.isEmpty, "\(permission) is described")
        }
    },
])
