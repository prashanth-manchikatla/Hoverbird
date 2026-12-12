//
//  PermissionHealthTests.swift
//  HoverbirdTests
//
//  Permissions macOS switched off are noticed and named; a request's answer beats a stale status.
//

import EventKit
import Foundation
@testable import Hoverbird

let permissionHealthTests = TestSuite("Permission health", [
    test("a request's answer beats EventKit's stale class-level status") {
        // macOS 26: after requestFullAccessToReminders() said YES, the class-level status stayed .notDetermined.
        expectEqual(EventKitAccess.resolved(classStatus: { .notDetermined }, answered: true), .fullAccess)
        expectEqual(EventKitAccess.resolved(classStatus: { .fullAccess }, answered: false), .denied, "a later No wins too")
        expectEqual(EventKitAccess.resolved(classStatus: { .denied }, answered: nil), .denied, "no request this run: the class status")
        EventKitAccess.record(.reminder, granted: true)
        expectEqual(EventKitAccess.status(for: .reminder), .fullAccess)
        expect(EventKitAccess.hasFullAccessToReminders)
        EventKitAccess.forgetAnswers()
    },
    test("the setup screen ticks a row off as soon as macOS said yes") {
        expectEqual(PermissionState.answered(true, else: .notAsked), .granted)
        expectEqual(PermissionState.answered(false, else: .notAsked), .denied)
        expectEqual(PermissionState.answered(nil, else: .notAsked), .notAsked)
    },
    test("lost: permissions Hoverbird had and macOS switched off — never ones you didn't give") {
        let had: Set<String> = ["accessibility", "screenRecording", "camera"]
        let granted: [HoverbirdPermission: Bool] = [
            .accessibility: false, .screenRecording: true, .camera: false, .reminders: false, .microphone: false,
        ]
        expectEqual(PermissionHealth.lost(had: had, granted: granted), [.accessibility, .camera])
        expectEqual(PermissionHealth.lost(had: [], granted: granted), [], "a new install: nothing was lost")
        expectEqual(PermissionHealth.lost(had: had, granted: [.accessibility: true, .screenRecording: true, .camera: true]), [])
    },
    test("after Later, only a newly missing permission brings the alert back") {
        expect(PermissionHealth.worthAlerting(lost: [.camera], declined: []))
        expect(!PermissionHealth.worthAlerting(lost: [.camera], declined: ["camera"]), "you said Later to the camera")
        expect(PermissionHealth.worthAlerting(lost: [.camera, .accessibility], declined: ["camera"]), "Accessibility is new")
        expect(!PermissionHealth.worthAlerting(lost: [], declined: []))
    },
    test("a different signing key is noticed; a first run or an unreadable signature isn't") {
        expect(PermissionHealth.identityChanged(previous: "cert:1f22", current: "cert:824c"))
        expect(!PermissionHealth.identityChanged(previous: "cert:824c", current: "cert:824c"))
        expect(!PermissionHealth.identityChanged(previous: "", current: "cert:824c"), "first run with this check")
        expect(!PermissionHealth.identityChanged(previous: "cert:824c", current: ""), "couldn't read it")
        let sha1 = "cert:" + String(repeating: "a", count: 40), sha256 = "cert:" + String(repeating: "b", count: 64)
        expect(!PermissionHealth.identityChanged(previous: sha1, current: sha256), "the old SHA-1 form isn't another key")
        expect(PermissionHealth.identityChanged(previous: "adhoc:1234", current: sha256), "ad hoc → a real key")
        let mine = PermissionHealth.signingIdentity()
        expect(mine.hasPrefix("adhoc:") || mine.hasPrefix("cert:"), "this test binary's own signature: \(mine)")
    },
    test("what earlier versions noted counts as had") {
        expectEqual(PermissionHealth.seeded([], axWasGranted: true, screenWasGranted: false), ["accessibility"])
        expectEqual(PermissionHealth.seeded(["camera"], axWasGranted: true, screenWasGranted: true),
                    ["accessibility", "camera", "screenRecording"])
        expectEqual(PermissionHealth.seeded(["accessibility"], axWasGranted: true, screenWasGranted: false), ["accessibility"])
    },
    test("the alert names what's off, says what it's for, and why when the key changed") {
        expectEqual(PermissionHealth.names([.accessibility]), "Accessibility")
        expectEqual(PermissionHealth.names([.accessibility, .screenRecording]), "Accessibility and Screen Recording")
        expectEqual(PermissionHealth.names([.camera, .microphone, .reminders]), "Camera, Microphone and Reminders")
        let headline = PermissionHealth.headline(lost: [.accessibility], signatureChanged: false)
        expectEqual(headline, "macOS switched off Accessibility for Hoverbird")
        let text = PermissionHealth.explanation(lost: [.accessibility], signatureChanged: true)
        expect(text.contains("signed differently"), text)
        expect(text.contains("the Netflix poster"), "says what Accessibility is for: \(text)")
        expect(PermissionHealth.explanation(lost: [.camera, .microphone], signatureChanged: false).contains("them again"))
    },
    test("the alert stays a minute, and comes back half an hour later while the permission is still off") {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        expect(PermissionHealth.alertDue(now: now, lastShown: .distantPast), "not shown yet this run")
        expect(!PermissionHealth.alertDue(now: now, lastShown: now.addingTimeInterval(-29 * 60)), "shown 29 minutes ago")
        expect(PermissionHealth.alertDue(now: now, lastShown: now.addingTimeInterval(-30 * 60)), "half an hour ago")
        expect(PermissionHealth.alertShownFor >= 60, "long enough to read and reach: \(PermissionHealth.alertShownFor) s")
    },
])
