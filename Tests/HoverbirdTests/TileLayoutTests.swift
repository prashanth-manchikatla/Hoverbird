//
//  TileLayoutTests.swift
//  HoverbirdTests
//
//  Windows › Snap and Arrange layouts: every zone stays on screen, zones never overlap,
//  and an Arrange layout for N windows has exactly N zones that fill the screen.
//

import CoreGraphics
@testable import Hoverbird

private let tolerance: CGFloat = 1e-9

private func area(_ t: Tile) -> CGFloat { t.w * t.h }

private func overlap(_ a: Tile, _ b: Tile) -> CGFloat {
    let w = min(a.x + a.w, b.x + b.w) - max(a.x, b.x)
    let h = min(a.y + a.h, b.y + b.h) - max(a.y, b.y)
    return max(0, w) * max(0, h)
}

/// Every problem with a layout, or [] when it's sound.
private func problems(_ layout: TileLayout, mustFill: Bool) -> [String] {
    var out: [String] = []
    if layout.tiles.isEmpty { out.append("no zones") }
    if layout.names.count != layout.tiles.count { out.append("\(layout.names.count) names for \(layout.tiles.count) zones") }
    for (i, t) in layout.tiles.enumerated() {
        if t.w <= 0 || t.h <= 0 { out.append("zone \(i) is empty") }
        if t.x < -tolerance || t.y < -tolerance || t.x + t.w > 1 + tolerance || t.y + t.h > 1 + tolerance {
            out.append("zone \(i) leaves the screen")
        }
        for j in (i + 1)..<layout.tiles.count where overlap(t, layout.tiles[j]) > tolerance {
            out.append("zones \(i) and \(j) overlap")
        }
    }
    if mustFill {
        let total = layout.tiles.reduce(0) { $0 + area($1) }
        if abs(total - 1) > 1e-6 { out.append("zones cover \(total) of the screen") }
    }
    return out
}

let tileLayoutTests = TestSuite("TileLayouts", [
    test("Arrange: N windows → N zones that fill the screen without overlapping") {
        for count in TileLayouts.splitCounts {
            let layouts = TileLayouts.arrange(for: count)
            expect(!layouts.isEmpty, "no layouts for \(count) windows")
            for layout in layouts {
                expectEqual(layout.tiles.count, count, "\(layout.id) for \(count) windows")
                expectEqual(problems(layout, mustFill: true), [], layout.id)
            }
        }
    },
    test("Snap layouts stay on screen and don't overlap") {
        for layout in TileLayouts.snap {
            expectEqual(problems(layout, mustFill: false), [], layout.id)
        }
    },
    test("split counts outside 2…6 are clamped") {
        expectEqual(TileLayouts.splitCounts, 2...6)
        expectEqual(TileLayouts.arrange(for: 1).map(\.id), TileLayouts.arrange(for: 2).map(\.id))
        expectEqual(TileLayouts.arrange(for: 9).map(\.id), TileLayouts.arrange(for: 6).map(\.id))
        expectEqual(TileLayouts.preferred(for: 4).id, TileLayouts.arrange(for: 4)[0].id)
    },
    test("layout ids are unique") {
        let all = TileLayouts.snap + TileLayouts.splitCounts.flatMap { TileLayouts.arrange(for: $0) }
        var seen: [String: Set<[Tile]>] = [:]
        for layout in all { seen[layout.id, default: []].insert(layout.tiles) }
        let clashes = seen.filter { $0.value.count > 1 }.map(\.key).sorted()
        expectEqual(clashes, [], "the same id is used for different zones")
    },
])
