//
//  OtherAppMenuCloserTests.swift
//  HoverbirdTests
//
//  Opening the island closes another app's open menu-bar menu (OtherAppMenuCloser). The window-list
//  check decides whether Accessibility is asked at all, so it must see a real open menu of that app —
//  and nothing else.
//

import CoreGraphics
import Foundation
@testable import Hoverbird

private func window(pid: Int32, layer: Int, x: Double = 540, width: Double = 220, height: Double = 300, alpha: Double = 1) -> [String: Any] {
    [
        kCGWindowOwnerPID as String: NSNumber(value: pid),
        kCGWindowLayer as String: NSNumber(value: layer),
        kCGWindowAlpha as String: NSNumber(value: alpha),
        kCGWindowBounds as String: ["X": NSNumber(value: x), "Y": NSNumber(value: 39),
                                    "Width": NSNumber(value: width), "Height": NSNumber(value: height)] as [String: Any],
    ]
}

/// The island window on the user's MacBook Air (global coordinates, top-left origin).
private let airIsland = CGRect(x: 515, y: 0, width: 680, height: 210)

let otherAppMenuCloserTests = TestSuite("OtherAppMenuCloser", [
    test("menus open at the pop-up menu level") {
        expectEqual(OtherAppMenuCloser.menuLevel, 101)
    },
    test("an open menu of the frontmost app is seen") {
        let windows = [window(pid: 19451, layer: 0), window(pid: 19451, layer: 26), window(pid: 19451, layer: 101)]
        expect(OtherAppMenuCloser.showsMenu(pid: 19451, in: windows))
    },
    test("other apps' menus, other window levels and the menu bar don't count") {
        let windows = [
            window(pid: 500, layer: 101),            // another app's menu
            window(pid: 19451, layer: 0),            // its document window
            window(pid: 19451, layer: 26),           // its (transparent) menu-bar window
            window(pid: 19451, layer: 24),           // the menu bar
            window(pid: 19451, layer: 25),           // a status item
        ]
        expect(!OtherAppMenuCloser.showsMenu(pid: 19451, in: windows))
    },
    test("a menu opening over the island is found, with its app") {
        // VS Code's Help menu drops from under the Home tab, over the island's left part.
        let windows = [window(pid: 19451, layer: 101, x: 540), window(pid: 19451, layer: 26, x: 0, width: 1710, height: 39)]
        expectEqual(OtherAppMenuCloser.menuOwners(over: airIsland, in: windows, excluding: 999), [19451])
    },
    test("menus away from the island, Hoverbird's own menus and other levels are left alone") {
        let windows = [
            window(pid: 19451, layer: 101, x: 60, width: 220),     // VS Code's File menu, left of the island
            window(pid: 999, layer: 101, x: 600),                  // Hoverbird's own menu over the island
            window(pid: 500, layer: 25, x: 600),                   // a status item
            window(pid: 501, layer: 0, x: 600),                    // a window under the island
            window(pid: 502, layer: 101, x: 700, alpha: 0),        // a menu window that's invisible
        ]
        expect(OtherAppMenuCloser.menuOwners(over: airIsland, in: windows, excluding: 999).isEmpty)
    },
    test("window-list bounds are read as global top-left rectangles") {
        expectEqual(OtherAppMenuCloser.bounds(window(pid: 1, layer: 101, x: 540, width: 220, height: 300)),
                    CGRect(x: 540, y: 39, width: 220, height: 300))
        expectNil(OtherAppMenuCloser.bounds([:]))
    },
    test("invisible or empty menu windows don't count") {
        expect(!OtherAppMenuCloser.showsMenu(pid: 7, in: [window(pid: 7, layer: 101, alpha: 0)]))
        expect(!OtherAppMenuCloser.showsMenu(pid: 7, in: [window(pid: 7, layer: 101, width: 0, height: 0)]))
        expect(!OtherAppMenuCloser.showsMenu(pid: 7, in: [[kCGWindowLayer as String: NSNumber(value: 101)]]))
        expect(!OtherAppMenuCloser.showsMenu(pid: 7, in: []))
    },
])
