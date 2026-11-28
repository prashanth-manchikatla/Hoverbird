//
//  PrivacyTests.swift
//  HoverbirdTests
//
//  What Hoverbird shows over the lock screen, what the shareable diagnostics may contain, how
//  its files are protected, and how one-time codes are copied.
//

import AppKit
import SwiftUI
@testable import Hoverbird

private func mode(_ url: URL) -> Int {
    ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int) ?? -1
}

let lockScreenTests = TestSuite("Lock screen", [
    test("privacy indicators, timers and music still show over the lock screen") {
        let allowed: [IslandCompactActivity] = [.recording, .cameraRecording, .recordingCountdown(3), .micMuted,
                                                .timerRinging, .timer, .stopwatch, .focus, .awake, .music, .monitor]
        for activity in allowed { expect(IslandLockScreen.allowsWhileLocked(activity), "\(activity)") }
        expect(IslandLockScreen.allowsWhileLocked(.pill(IslandPill(kind: .awake(on: true, detail: "1 h"), duration: 2))))
    },
    test("nothing personal shows over the lock screen") {
        let banner = IslandBanner(appName: "Messages", bundleID: nil, title: "Mum", body: "Your OTP is 123456",
                                  isFromIPhone: true, symbol: nil)
        let hidden: [IslandCompactActivity] = [
            .banner(banner), .order(UUID()), .iPhoneActivity("uber"), .calendarSoon("doctor"),
            .aiAttention("agent"), .aiWorking, .aiUsage,
            .pill(IslandPill(kind: .copied("a secret"), duration: 2)),
            .pill(IslandPill(kind: .info(symbol: "qrcode", text: "Copied the code: 123456", tint: .white), duration: 2)),
            .pill(IslandPill(kind: .device(name: "Someone's AirPods", symbol: "airpods", battery: "80%"), duration: 2)),
        ]
        for activity in hidden { expect(!IslandLockScreen.allowsWhileLocked(activity), "\(activity)") }
    },
])

let diagnosticsRedactionTests = TestSuite("Diagnostics redaction", [
    test("names, the Wi-Fi network and devices are masked") {
        let text = "Battery: Alex's AirPods Pro L=80% · ssid=HomeWiFi-5G · Alexs-MacBook-Air · alex"
        let out = DiagnosticsRedactor.redact(text, secrets: ["Alex's AirPods Pro", "HomeWiFi-5G", "Alexs-MacBook-Air", "alex"])
        for leaked in ["Alex", "HomeWiFi", "MacBook-Air"] { expect(!out.contains(leaked), "\(leaked) in: \(out)") }
        expect(out.contains("L=80%"), out)
    },
    test("e-mail addresses, phone numbers and long numbers are masked") {
        let out = DiagnosticsRedactor.redact("mail a.b+c@example.co.in, call +91 98765 43210, code 482913, order 1234", secrets: [])
        for leaked in ["a.b+c@example.co.in", "98765", "43210", "482913", "1234"] { expect(!out.contains(leaked), "\(leaked) in: \(out)") }
    },
    test("element frames stay readable, text inside the line doesn't") {
        let out = DiagnosticsRedactor.redact("AXGroup id=x frame=(0,38 1710x1074) value=\"OTP 556677\"", secrets: [])
        expect(out.contains("frame=(0,38 1710x1074)"), out)
        expect(!out.contains("556677"), out)
    },
    test("thousands of frames all come back") {
        let text = (0..<1500).map { "AXCell frame=(\($0),0 10x10)" }.joined(separator: "\n")
        let out = DiagnosticsRedactor.redact(text, secrets: [])
        expect(out.contains("frame=(1499,0 10x10)"), String(out.suffix(80)))
        expectEqual(out.components(separatedBy: "\n").count, 1500)
    },
    test("Notification Center's tree keeps only its structure") {
        let dump = """
        AXGroup subrole=AXNotificationCenterBanner id=9F1B desc="Messages, Mum, Your OTP is 123456" frame=(10,10 300x80)
          AXStaticText id=title value="Mum" frame=(20,20 100x20)
          AXButton title="Close" attrs=[AXRole,AXTitle]
        """
        let out = DiagnosticsRedactor.structureOnly(dump)
        for leaked in ["Mum", "123456", "Close", "Messages"] { expect(!out.contains(leaked), "\(leaked) in: \(out)") }
        for kept in ["subrole=AXNotificationCenterBanner", "id=9F1B", "id=title", "frame=(10,10 300x80)",
                     "attrs=[AXRole,AXTitle]", "‹text hidden›"] {
            expect(out.contains(kept), "\(kept) missing in: \(out)")
        }
    },
    test("text that looks like structure can't sneak through") {
        let out = DiagnosticsRedactor.structureOnly("AXStaticText value=\"frame=(1,1 1x1) id=leak 424242\" frame=(5,5 50x50)")
        expect(!out.contains("leak"), out)
        expect(!out.contains("424242"), out)
        expect(out.hasSuffix("frame=(5,5 50x50)"), out)
    },
    test("only the playing app's playback menus are listed") {
        expect(DiagnosticsRedactor.playbackMenus.contains("Controls"))
        for personal in ["History", "Bookmarks", "Window"] {
            expect(!DiagnosticsRedactor.playbackMenus.contains(personal), personal)
        }
    },
    test("a notification with a line break leaks nothing from its second line") {
        let dump = "AXGroup subrole=AXNotificationCenterBanner desc=\"Messages, Mum, Code is\nZX81QK, don't share\" frame=(1,2 3x4)\n  AXButton title=\"Close\""
        let out = DiagnosticsRedactor.structureOnly(dump)
        for leaked in ["ZX81QK", "share", "Mum", "Close"] { expect(!out.contains(leaked), "\(leaked) in: \(out)") }
        expect(out.contains("subrole=AXNotificationCenterBanner"), out)
    },
    test("IP addresses are masked; only real geometry escapes the number rule") {
        let out = DiagnosticsRedactor.redact("tunnel 100.64.12.7 via fe80::1c2a:3bff:fe4d:5e6f · frame=(482913) frame=(0,38 1710x1074)", secrets: [])
        for leaked in ["100.64.12.7", "fe80::1c2a", "482913"] { expect(!out.contains(leaked), "\(leaked) in: \(out)") }
        expect(out.contains("frame=(0,38 1710x1074)"), out)
    },
])

let privateFilesTests = TestSuite("Private files", [
    test("tightening removes group and everyone access and keeps yours") {
        let folder = try TemporaryFolder()
        defer { folder.cleanUp() }
        let images = folder.url.appendingPathComponent("images", isDirectory: true)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        let history = try folder.file("clipboard.json", contents: "{}")
        let tool = try folder.file("tool", contents: "#!/bin/sh\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: history.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: images.path)
        IslandFiles.tighten(folder.url)
        expectEqual(mode(history), 0o600)
        expectEqual(mode(tool), 0o700, "an executable stays executable for you")
        expectEqual(mode(images), 0o700)
        expectEqual(mode(folder.url), 0o700)
    },
    test("writePrivate replaces a world-readable file with an owner-only one") {
        let folder = try TemporaryFolder()
        defer { folder.cleanUp() }
        let file = try folder.file("diagnostics.txt", contents: "old")
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        expect(IslandFiles.writePrivate(Data("new".utf8), to: file))
        expectEqual(mode(file), 0o600)
        let text = try String(contentsOf: file, encoding: .utf8)
        expectEqual(text, "new")
    },
])

let concealedCopyTests = TestSuite("Concealed copies", [
    test("a one-time code is marked, so clipboard histories (Hoverbird's too) skip it") {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("app.hoverbird.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        NotificationMirror.write("482913", concealed: true, to: pasteboard)
        let types = Set((pasteboard.types ?? []).map(\.rawValue))
        expect(types.contains("org.nspasteboard.ConcealedType"), "\(types)")
        expect(types.contains("org.nspasteboard.TransientType"), "\(types)")
        expectEqual(pasteboard.string(forType: .string), "482913")
        expect(!types.isDisjoint(with: ClipboardManager.skipTypes), "Hoverbird's clipboard history skips it")
    },
    test("an ordinary copy isn't marked") {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("app.hoverbird.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        NotificationMirror.write("hello", concealed: false, to: pasteboard)
        let types = Set((pasteboard.types ?? []).map(\.rawValue))
        expect(types.isDisjoint(with: ClipboardManager.skipTypes), "\(types)")
        expectEqual(pasteboard.string(forType: .string), "hello")
    },
])

let securityMiscTests = TestSuite("Security odds and ends", [
    test("Awake runs only its two fixed administrator commands") {
        expectEqual(AwakeManager.PrivilegedCommand.keepAwakeWithLidClosed.appleScript,
                    "do shell script \"/usr/bin/pmset -a disablesleep 1\" with administrator privileges")
        expectEqual(AwakeManager.PrivilegedCommand.sleepWithLidClosed.appleScript,
                    "do shell script \"/usr/bin/pmset -a disablesleep 0\" with administrator privileges")
        expectEqual(AwakeManager.PrivilegedCommand.allCases.count, 2)
    },
    test("http artwork addresses are asked for over HTTPS") {
        expectEqual(ImageService.secure(URL(string: "http://i.scdn.co/image/ab67616d")!).absoluteString, "https://i.scdn.co/image/ab67616d")
        expectEqual(ImageService.secure(URL(string: "https://example.com/a.png")!).absoluteString, "https://example.com/a.png")
    },
    test("Open Link only opens web and mail links") {
        expectNil(NotificationMirror.firstLink(in: "Tap shortcuts://run-shortcut?name=Wipe now"))
        expectEqual(NotificationMirror.firstLink(in: "shortcuts://x first, then https://example.com/ok")?.host, "example.com")
        expectEqual(NotificationMirror.firstLink(in: "write to help@example.com")?.scheme, "mailto")
    },
    test("Shelf › Compress zips a file whose name starts with -") {
        let folder = try TemporaryFolder()
        defer { folder.cleanUp() }
        let tricky = try folder.file("-T", contents: "x")
        let archive = await TemporaryFileStorageService.shared.createZip(from: [tricky])
        expectNotNil(archive, "zip read the name as an option")
        if let archive {
            expect(FileManager.default.fileExists(atPath: archive.path))
            try? FileManager.default.removeItem(at: archive.deletingLastPathComponent())
        }
    },
])
