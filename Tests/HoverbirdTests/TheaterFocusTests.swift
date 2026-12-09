//
//  TheaterFocusTests.swift
//  HoverbirdTests
//
//  When the full-screen Theater drops into the mini player: you leaving it (another Space, another
//  app), as opposed to macOS only revealing the menu bar of the full-screen app underneath it because
//  the pointer touched the top of the screen — and the same reveal never pulls the mini player back.
//

import AppKit
import Foundation
@testable import Hoverbird

let theaterFocusTests = TestSuite("TheaterFocus", [
    test("the menu-bar strip is the notch's height (or a menu bar's) at the top of the pointer's screen") {
        let air = CGRect(x: 0, y: 0, width: 1710, height: 1112)
        // A notch Mac: 38 pt safe area at the top (AppKit coordinates, y grows upwards).
        expect(CinemaTheater.isInMenuBarStrip(CGPoint(x: 400, y: 1112), screenFrame: air, safeAreaTop: 38))
        expect(CinemaTheater.isInMenuBarStrip(CGPoint(x: 400, y: 1111), screenFrame: air, safeAreaTop: 38))
        expect(CinemaTheater.isInMenuBarStrip(CGPoint(x: 855, y: 1080), screenFrame: air, safeAreaTop: 38))
        expect(!CinemaTheater.isInMenuBarStrip(CGPoint(x: 400, y: 1060), screenFrame: air, safeAreaTop: 38))
        expect(!CinemaTheater.isInMenuBarStrip(CGPoint(x: 855, y: 556), screenFrame: air, safeAreaTop: 38))
        // No notch: a menu bar's height.
        expect(CinemaTheater.isInMenuBarStrip(CGPoint(x: 10, y: 1100), screenFrame: air, safeAreaTop: 0))
        expect(!CinemaTheater.isInMenuBarStrip(CGPoint(x: 10, y: 1070), screenFrame: air, safeAreaTop: 0))
        // A second display to the right: its own top, not the first one's.
        let external = CGRect(x: 1710, y: 0, width: 1920, height: 1080)
        expect(CinemaTheater.isInMenuBarStrip(CGPoint(x: 2000, y: 1079), screenFrame: external, safeAreaTop: 0))
        expect(!CinemaTheater.isInMenuBarStrip(CGPoint(x: 1000, y: 1079), screenFrame: external, safeAreaTop: 0))
    },
    test("a menu-bar reveal over the full-screen app under the Theater is not leaving it") {
        expect(CinemaTheater.isMenuBarPeek(theaterOnActiveSpace: true, pointerAtTop: true, frontAppFillsScreen: true))
    },
    test("another Space, the pointer elsewhere, or an app that isn't the full-screen one underneath is leaving") {
        // A three-finger swipe / Ctrl ←→ / Mission Control: the Theater's Space is no longer the one you're on.
        expect(!CinemaTheater.isMenuBarPeek(theaterOnActiveSpace: false, pointerAtTop: true, frontAppFillsScreen: true))
        // ⌘Tab and the like: the pointer is wherever it was.
        expect(!CinemaTheater.isMenuBarPeek(theaterOnActiveSpace: true, pointerAtTop: false, frontAppFillsScreen: true))
        // An app whose window doesn't fill the screen came forward.
        expect(!CinemaTheater.isMenuBarPeek(theaterOnActiveSpace: true, pointerAtTop: true, frontAppFillsScreen: false))
    },
    test("the film's own app coming forward brings the mini player back, except for its own menu-bar reveal") {
        // The usual return (⌘Tab, a click, a swipe with the pointer anywhere): at once.
        expect(CinemaTheater.isSourceReturn(pointerAtTop: false, appAlreadyOnScreen: true, secondsSinceSpaceChange: 1e9))
        // From another Space with the pointer resting at the top (⌘Tab, the Dock): the app's window isn't
        // on screen yet — macOS switches the Space a moment after the app comes forward.
        expect(CinemaTheater.isSourceReturn(pointerAtTop: true, appAlreadyOnScreen: false, secondsSinceSpaceChange: 1e9))
        // Swiping back with the pointer at the top: the Space changed just before or just after.
        expect(CinemaTheater.isSourceReturn(pointerAtTop: true, appAlreadyOnScreen: true, secondsSinceSpaceChange: 0.2))
        expect(CinemaTheater.isSourceReturn(pointerAtTop: true, appAlreadyOnScreen: true, secondsSinceSpaceChange: -0.25))
        // Pointer at the top of the Space the app already fills, no Space change: only its menu bar showed.
        expect(!CinemaTheater.isSourceReturn(pointerAtTop: true, appAlreadyOnScreen: true, secondsSinceSpaceChange: 30))
        expect(!CinemaTheater.isSourceReturn(pointerAtTop: true, appAlreadyOnScreen: true,
                                             secondsSinceSpaceChange: Date().timeIntervalSince(.distantPast)))
    },
    test("the Exit / Minimize buttons can only be clicked while you can see them") {
        // The rule: showing, and for a moment already (not the very click that brought them back).
        expect(!TheaterControlBar.acceptsClicks(shown: false, shownFor: 10))
        expect(!TheaterControlBar.acceptsClicks(shown: true, shownFor: 0.05))
        expect(TheaterControlBar.acceptsClicks(shown: true, shownFor: 0.3))
        // The real bar starts faded out: a click on Exit's spot goes to the page instead.
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 80))
        let bar = TheaterControlBar()
        host.addSubview(bar)
        bar.frame = NSRect(x: 16, y: 20, width: bar.barWidth, height: 30)
        bar.needsLayout = true
        bar.layoutSubtreeIfNeeded()
        let onExit = NSPoint(x: bar.frame.minX + bar.exitButton.frame.midX, y: bar.frame.midY)
        expect(!bar.isShown)
        expect(bar.isHidden)
        expect(bar.hitTest(onExit) == nil)
        // Movement (or a key) brings them back; the same instant still isn't a click on them.
        bar.wake()
        expect(bar.isShown)
        expect(!bar.isHidden)
        expect(bar.hitTest(onExit) == nil)
        try await Task.sleep(for: .milliseconds(300))
        expect(bar.hitTest(onExit) === bar.exitButton)
        // Faded away again: nothing to click.
        bar.hideNow(animated: false)
        expect(!bar.isShown)
        expect(bar.isHidden)
        expect(bar.hitTest(onExit) == nil)
    },
])
