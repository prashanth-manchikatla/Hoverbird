//
//  FeatureRegressionTests.swift
//  HoverbirdTests
//
//  Features that work today, pinned so a later change can't quietly break them: moving a title
//  into the Theater at the same second (Prime Video, Netflix, JioHotstar), reading Netflix's
//  player, the picture modes, the live video mirror noticing a frozen picture, timers, Awake and
//  its keyboard shortcut, batteries and connection speeds.
//

import AppKit
import CoreVideo
import Defaults
import Foundation
import KeyboardShortcuts
import SwiftUI
@testable import Hoverbird

/// A solid BGRA picture (what ScreenCaptureKit hands the mirror), optionally with one bright square.
private func picture(gray: UInt8, width: Int = 384, height: Int = 216, square: (x: Int, y: Int, size: Int)? = nil) -> CVPixelBuffer? {
    var buffer: CVPixelBuffer?
    guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess,
          let pb = buffer else { return nil }
    CVPixelBufferLockBaseAddress(pb, [])
    defer { CVPixelBufferUnlockBaseAddress(pb, []) }
    guard let base = CVPixelBufferGetBaseAddress(pb) else { return nil }
    let rowBytes = CVPixelBufferGetBytesPerRow(pb)
    let ptr = base.assumingMemoryBound(to: UInt8.self)
    for y in 0..<height {
        for x in 0..<width {
            let p = ptr + y * rowBytes + x * 4
            var v = gray
            if let s = square, x >= s.x, x < s.x + s.size, y >= s.y, y < s.y + s.size { v = 255 }
            p[0] = v; p[1] = v; p[2] = v; p[3] = 255
        }
    }
    return pb
}

let featureRegressionTests = TestSuite("FeatureRegression", [
    // MARK: Cinema — the same title, at the same second, in the Theater

    test("Prime Video app → its website's title at your second (autoplay)") {
        let url = CinemaTheater.appTitleURL(bundleID: "com.amazon.aiv.AIVApp",
                                            contentID: "amzn1.dv.gti.4fef4b7d-9ad9-4cbb-a79e-1ef700edc0f6", position: 149.7)
        expectEqual(url?.absoluteString,
                    "https://www.primevideo.com/detail/amzn1.dv.gti.4fef4b7d-9ad9-4cbb-a79e-1ef700edc0f6/?autoplay=1&t=149")
        // Only Prime Video's own app and its own title ids.
        expectNil(CinemaTheater.appTitleURL(bundleID: "com.netflix.app", contentID: "amzn1.dv.gti.x", position: 1))
        expectNil(CinemaTheater.appTitleURL(bundleID: "com.amazon.aiv.AIVApp", contentID: "978328", position: 1))
        expectNil(CinemaTheater.appTitleURL(bundleID: "com.amazon.aiv.AIVApp", contentID: "amzn1.dv.gti.a/../evil", position: 1))
        expectNil(CinemaTheater.appTitleURL(bundleID: "com.amazon.aiv.AIVApp", contentID: nil, position: 1))
    },
    test("Netflix's watch address carries the second; other pages are left as they are") {
        let watch = URL(string: "https://www.netflix.com/watch/82647423?trackId=1")!
        let moved = CinemaTheater.startingAt(watch, seconds: 7155.4)
        expect(moved.absoluteString.contains("t=7155"), moved.absoluteString)
        expect(moved.absoluteString.contains("trackId=1"))
        expect(CinemaTheater.startsAtTime(moved))
        // An earlier t= is replaced, not repeated.
        let twice = CinemaTheater.startingAt(moved, seconds: 60)
        expectEqual(URLComponents(url: twice, resolvingAgainstBaseURL: false)?.queryItems?.filter { $0.name == "t" }.count, 1)
        expect(twice.absoluteString.contains("t=60"))
        // The first seconds, and other sites (moved there by a seek instead), stay unchanged.
        expectEqual(CinemaTheater.startingAt(watch, seconds: 3), watch)
        let hotstar = URL(string: "https://www.hotstar.com/in/movies/lokah/1271499938/watch")!
        expectEqual(CinemaTheater.startingAt(hotstar, seconds: 900), hotstar)
        expect(!CinemaTheater.startsAtTime(hotstar))
    },
    test("a sign-in box left open in the address isn't part of the page") {
        let login = URL(string: "https://www.hotstar.com/in/movies/lokah/1271499938/watch#mp-login")!
        expectEqual(CinemaTheater.withoutSignInMark(login).absoluteString, "https://www.hotstar.com/in/movies/lokah/1271499938/watch")
        let section = URL(string: "https://www.primevideo.com/detail/x/#episodes")!
        expectEqual(CinemaTheater.withoutSignInMark(section), section)
    },
    test("Netflix's player: title id, clock text and seek-bar units") {
        expectEqual(NetflixPageReader.videoID(in: URL(string: "https://www.netflix.com/watch/82647423?t=10")!), "82647423")
        expectNil(NetflixPageReader.videoID(in: URL(string: "https://www.netflix.com/browse")!))
        expectNil(NetflixPageReader.videoID(in: URL(string: "https://www.netflix.com/watch/abc")!))
        expect(NetflixPageReader.isTime("1:07:25"))
        expect(NetflixPageReader.isTime("42:10"))
        expect(NetflixPageReader.isTime("-3:05"))
        expect(!NetflixPageReader.isTime("E3"))
        expect(!NetflixPageReader.isTime("The 1:10 Train"))
        // The seek bar counts milliseconds ("4667676", described as "4667 of 8712").
        let ms = NetflixPageReader.seconds(value: 4_667_676, max: 8_712_000, desc: "4667 of 8712")
        expectEqual(Int(ms.0), 4667)
        expectEqual(Int(ms.1), 8712)
        let s = NetflixPageReader.seconds(value: 300, max: 6000, desc: "300 of 6000")
        expectEqual(Int(s.1), 6000)
        expectEqual(NetflixTitlePage.cleanTitle("Watch Stranger Things | Netflix Official Site"), "Stranger Things")
    },
    test("picture modes go Fit → Fill → Smart → Stretch → Fit; Smart is the default") {
        expectEqual(CinemaPictureMode.fit.next, .fill)
        expectEqual(CinemaPictureMode.fill.next, .smart)
        expectEqual(CinemaPictureMode.smart.next, .stretch)
        expectEqual(CinemaPictureMode.stretch.next, .fit)
        expectEqual(Defaults.Keys.cinemaPictureMode.defaultValue, .smart)
        expect(Defaults.Keys.cinemaSuggestTheater.defaultValue, "the Theater offer is on unless turned off")
    },

    // MARK: Live video — a frozen picture shows the artwork instead

    test("the mirror tells a frozen picture from a moving one") {
        guard let dark = picture(gray: 56), let same = picture(gray: 56), let moved = picture(gray: 56, square: (40, 40, 120)) else {
            fail("couldn't make test pictures"); return
        }
        let a = LiveVideoSession.lumaGrid(dark)
        expectEqual(a.count, 135)
        expect(a.allSatisfy { $0 == 56 }, "brightness read from BGRA")
        expect(LiveVideoSession.isSamePicture(a, LiveVideoSession.lumaGrid(same)), "same picture")
        expect(!LiveVideoSession.isSamePicture(a, LiveVideoSession.lumaGrid(moved)), "something moved")
        // A few pixels changing (a progress bar, the pointer) still counts as the same picture.
        var noisy = a
        noisy[3] = 60; noisy[70] = 52
        expect(LiveVideoSession.isSamePicture(a, noisy))
        // Nothing to compare yet: never "frozen".
        expect(!LiveVideoSession.isSamePicture([], a))
        expectEqual(LiveVideoSession.stillAfter, 1.5)
    },

    // MARK: Timers and Awake

    test("timer clocks: m:ss, h:mm:ss, tenths, a countdown never shows 0:00 early") {
        expectEqual(IslandTimerManager.clock(0), "0:00")
        expectEqual(IslandTimerManager.clock(65), "1:05")
        expectEqual(IslandTimerManager.clock(3_725), "1:02:05")
        expectEqual(IslandTimerManager.clock(5.47, showTenths: true), "0:05.4")
        expectEqual(IslandTimerManager.clock(-3), "0:00")
        expectEqual(IslandTimerManager.countdown(0.2), "0:01")
        expectEqual(IslandTimerManager.durationLabel(minutes: 5), "5 min")
        expectEqual(IslandTimerManager.durationLabel(minutes: 60), "1 hr")
        expectEqual(IslandTimerManager.durationLabel(minutes: 90), "1 hr 30 min")
    },
    test("Awake (coffee): ⌃⌥A turns it on or off, and the time left reads short") {
        let shortcut = KeyboardShortcuts.Name.toggleAwake.defaultShortcut
        expectEqual(shortcut, KeyboardShortcuts.Shortcut(.a, modifiers: [.control, .option]))
        expectEqual(shortcut.map { "\($0)" }, "⌃⌥A")
        let now = Date()
        expectEqual(AwakeManager.shortRemaining(until: now.addingTimeInterval(2 * 3600), now: now), "2h")
        expectEqual(AwakeManager.shortRemaining(until: now.addingTimeInterval(90 * 60), now: now), "1h 30m")
        expectEqual(AwakeManager.shortRemaining(until: now.addingTimeInterval(61), now: now), "2m")
        expectEqual(AwakeManager.shortRemaining(until: now.addingTimeInterval(42), now: now), "42s")
        expectEqual(AwakeManager.presets.map(\.minutes), [15, 30, 60, 120, 240, 480])
    },

    // MARK: Batteries and connections

    test("battery colours: red under 20 %, orange under 30 %, green ring while charging") {
        expectEqual(BatteryColors.text(15), .red)
        expectEqual(BatteryColors.text(25), .orange)
        expectEqual(BatteryColors.text(80), .white)
        expectEqual(BatteryColors.text(nil), .gray)
        expectEqual(BatteryColors.ring(15, charging: true), .green)
        expectEqual(BatteryColors.ring(15, charging: false), .red)
        expect(BatteryColors.isLow(19, charging: false))
        expect(!BatteryColors.isLow(19, charging: true))
        expect(!BatteryColors.isLow(20, charging: false))
    },
    test("device symbols: AirPods, AirPods Pro, Max, keyboard, mouse, controller") {
        expectEqual(BluetoothBatteryMonitor.symbol(name: "Prashanth's AirPods Pro", type: "Headphones"), "airpodspro")
        expectEqual(BluetoothBatteryMonitor.symbol(name: "AirPods Max", type: "Headphones"), "airpodsmax")
        expectEqual(BluetoothBatteryMonitor.symbol(name: "AirPods", type: ""), "airpods")
        expectEqual(BluetoothBatteryMonitor.symbol(name: "Magic Keyboard", type: "Keyboard"), "keyboard.fill")
        expectEqual(BluetoothBatteryMonitor.symbol(name: "Magic Mouse", type: "Mouse"), "magicmouse.fill")
        expectEqual(BluetoothBatteryMonitor.symbol(name: "DualSense Wireless Controller", type: "Gamepad"), "gamecontroller.fill")
        expectEqual(BluetoothBatteryMonitor.symbol(name: "Sony WH-1000XM5", type: "Headphones"), "headphones")
    },
    test("connection speeds read Mbps and Gbps") {
        expectNil(ConnectivityMonitor.speedText(0))
        expectEqual(ConnectivityMonitor.speedText(866_000_000), "866 Mbps")
        expectEqual(ConnectivityMonitor.speedText(1_000_000_000), "1 Gbps")
        expectEqual(ConnectivityMonitor.speedText(2_400_000_000), "2.4 Gbps")
    },
    test("order tracking: short words only match whole words") {
        expect(OrderTracker.matches("your ola ride is here", "ola"))
        expect(!OrderTracker.matches("granola bar", "ola"))
        expect(OrderTracker.matches("out for delivery today", "out for delivery"))
    },
])
