//
//  IslandHitAreaTests.swift
//  HoverbirdTests
//
//  The open island's click area (IslandHitArea): it covers every tab and button of the top bar and
//  the whole island, and nothing outside the island's outline (so clicks there still reach the menu
//  bar and the apps below).
//

import Foundation
import SwiftUI
@testable import Hoverbird

private let islandWidth = openNotchSize.width
private let islandHeight = openNotchSize.height
/// The user's MacBook Air notch (see IslandHeaderItemTests).
private let airNotch: CGFloat = 209

/// The top bar's buttons as ContentView and TabSelectionView lay them out: inset by the open corner
/// radius + 12 pt, `count` buttons of `width` from each end, across the whole header row (as tall as
/// the notch, 38 pt on a MacBook Air; the buttons are 28 pt of it).
private func topBarButtons(scaling: Bool, count: Int) -> [CGRect] {
    let inset = (scaling ? cornerRadiusInsets.opened.top : cornerRadiusInsets.opened.bottom) + 12
    let side = (islandWidth - 2 * (cornerRadiusInsets.opened.bottom + 12) - airNotch) / 2 - 4
    let width = max(20, min(26, side / CGFloat(count)))
    let left = (0..<count).map { CGRect(x: inset + CGFloat($0) * width, y: 0, width: width, height: 38) }
    let right = (0..<count).map { CGRect(x: islandWidth - inset - CGFloat($0 + 1) * width, y: 0, width: width, height: 38) }
    return left + right
}

private func corners(_ r: CGRect) -> [CGPoint] {
    let i = r.insetBy(dx: 0.5, dy: 0.5)
    return [CGPoint(x: i.minX, y: i.minY), CGPoint(x: i.maxX, y: i.minY), CGPoint(x: i.minX, y: i.maxY),
            CGPoint(x: i.maxX, y: i.maxY), CGPoint(x: i.midX, y: i.midY)]
}

let islandHitAreaTests = TestSuite("IslandHitArea", [
    test("every tab and button of the open top bar takes clicks, Home included") {
        for scaling in [true, false] {
            let area = IslandHitArea.path(height: islandHeight, cornerRadiusScaling: scaling)
            for count in [1, 9, 10] {
                for (i, button) in topBarButtons(scaling: scaling, count: count).enumerated() {
                    for p in corners(button) {
                        expect(area.contains(p), "scaling \(scaling), \(count) buttons, #\(i) \(button): \(p) falls through")
                    }
                }
            }
        }
    },
    test("the whole open island takes clicks") {
        for scaling in [true, false] {
            let area = IslandHitArea.path(height: islandHeight, cornerRadiusScaling: scaling)
            let top = scaling ? cornerRadiusInsets.opened.top : cornerRadiusInsets.closed.top
            let bottom = scaling ? cornerRadiusInsets.opened.bottom : cornerRadiusInsets.closed.bottom
            var misses = 0
            for x in stride(from: top + 1, through: islandWidth - top - 1, by: 7) {
                for y in stride(from: CGFloat(1), through: islandHeight - bottom, by: 7) where !area.contains(CGPoint(x: x, y: y)) {
                    misses += 1
                }
            }
            expectEqual(misses, 0)
            expect(area.contains(CGPoint(x: islandWidth / 2, y: islandHeight - 1)), "bottom centre")
        }
    },
    test("nothing outside the island's outline takes clicks") {
        let area = IslandHitArea.path(height: islandHeight, cornerRadiusScaling: true)
        let top = cornerRadiusInsets.opened.top, bottom = cornerRadiusInsets.opened.bottom
        let outside: [(String, CGPoint)] = [
            ("below the island", CGPoint(x: islandWidth / 2, y: islandHeight + 1)),
            ("left of the body", CGPoint(x: top - 1, y: islandHeight / 2)),
            ("right of the body", CGPoint(x: islandWidth - top + 1, y: islandHeight / 2)),
            ("under the top-left flare", CGPoint(x: 2, y: 10)),
            ("under the top-right flare", CGPoint(x: islandWidth - 2, y: 10)),
            ("bottom-left corner", CGPoint(x: top + 1, y: islandHeight - 1)),
            ("bottom-right corner", CGPoint(x: islandWidth - top - 1, y: islandHeight - 1)),
            ("past the window", CGPoint(x: islandWidth + 1, y: 1)),
        ]
        for (name, p) in outside { expect(!area.contains(p), "\(name) \(p) would take clicks") }
        // The corners are really rounded by the open radius, not cut square.
        expect(area.contains(CGPoint(x: top + bottom, y: islandHeight - 1)), "bottom edge next to the corner")
    },
    test("with corner radius scaling off it follows the island's closed-style corners") {
        let scaled = IslandHitArea.path(height: islandHeight, cornerRadiusScaling: true)
        let plain = IslandHitArea.path(height: islandHeight, cornerRadiusScaling: false)
        let p = CGPoint(x: cornerRadiusInsets.closed.top + 1, y: islandHeight / 2)
        expect(plain.contains(p))
        expect(!scaled.contains(p))
    },
    test("the fill is enough for macOS to count it, and too faint to see") {
        // The window server passes a click through only where alpha is exactly 0; 8-bit backing
        // stores round, so keep at least 2/255 to stay above 0 after rounding.
        expect(IslandHitArea.alpha >= 2.0 / 255, "alpha \(IslandHitArea.alpha) could round to 0")
        expect(IslandHitArea.alpha <= 0.02, "alpha \(IslandHitArea.alpha) could show over bright windows")
    },
])
