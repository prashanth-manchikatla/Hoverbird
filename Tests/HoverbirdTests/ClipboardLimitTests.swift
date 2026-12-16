//
//  ClipboardLimitTests.swift
//  HoverbirdTests
//
//  Settings › Clipboard › History limits: one ring per kind, and the warning line at the bottom
//  of the Clipboard section.
//

import Defaults
import Foundation
@testable import Hoverbird

private func clip(_ kind: ClipItem.Kind, _ n: Int, pinned: Bool = false) -> ClipItem {
    ClipItem(id: UUID(), kind: kind, text: "\(kind.rawValue) \(n)", imageFile: nil, fingerprint: "\(kind.rawValue)\(n)",
             sourceBundleID: nil, date: Date(timeIntervalSince1970: TimeInterval(n)), pinned: pinned)
}

/// Newest first, like ClipboardManager.items.
private func history(_ kind: ClipItem.Kind, count: Int) -> [ClipItem] {
    (1...count).reversed().map { clip(kind, $0) }
}

let clipboardLimitTests = TestSuite("Clipboard limits", [
    test("kinds: colours count as text") {
        expectEqual(ClipBucket(.text), .text)
        expectEqual(ClipBucket(.color), .text)
        expectEqual(ClipBucket(.link), .links)
        expectEqual(ClipBucket(.image), .images)
        expectEqual(ClipBucket(.file), .files)
    },
    test("defaults: text 50, links 30, images 20, files 20; values kept in range") {
        expectEqual(Defaults.Keys.clipboardLimitText.defaultValue, 50)
        expectEqual(Defaults.Keys.clipboardLimitLinks.defaultValue, 30)
        expectEqual(Defaults.Keys.clipboardLimitImages.defaultValue, 20)
        expectEqual(Defaults.Keys.clipboardLimitFiles.defaultValue, 20)
        expectEqual(ClipBucket.text.clamped(0), 5)
        expectEqual(ClipBucket.text.clamped(9_999), 500)
        expectEqual(ClipBucket.images.clamped(9_999), 200)
    },
    test("ring: past the limit the OLDEST of that kind goes, other kinds untouched") {
        // 31 links (newest first) with a limit of 30, plus 10 texts.
        let links = history(.link, count: 31)
        let texts = history(.text, count: 10)
        let items = [links[0]] + texts + Array(links.dropFirst())
        let drop = ClipLimits.overflow(items, limit: { $0 == .links ? 30 : 50 })
        expectEqual(drop.map(\.text), ["link 1"], "only the oldest link")
    },
    test("pinned items are kept and don't count") {
        var items = history(.text, count: 5)
        items.append(clip(.text, 0, pinned: true))
        let drop = ClipLimits.overflow(items, limit: { _ in 5 })
        expect(drop.isEmpty)
        let statuses = ClipLimits.statuses(items, limit: { _ in 5 })
        expectEqual(statuses.first { $0.bucket == .text }?.count, 5)
    },
    test("lowering a limit drops everything past it, oldest first") {
        let drop = ClipLimits.overflow(history(.image, count: 25), limit: { _ in 20 })
        expectEqual(drop.map(\.text), (1...5).reversed().map { "image \($0)" })
    },
    test("levels: under 70% ok, from 70% nearly full, at the limit full") {
        expectEqual(ClipLimits.level(count: 20, limit: 30), .ok)
        expectEqual(ClipLimits.level(count: 21, limit: 30), .nearlyFull)
        expectEqual(ClipLimits.level(count: 29, limit: 30), .nearlyFull)
        expectEqual(ClipLimits.level(count: 30, limit: 30), .full)
    },
    test("warning: full kind → orange line saying the oldest gets replaced and where to raise it") {
        let statuses = ClipLimits.statuses(history(.text, count: 30), limit: { _ in 30 })
        let w = ClipLimits.warning(statuses, showing: Set(ClipBucket.allCases))
        expectEqual(w?.level, .full)
        expectEqual(w?.text, "Text is full: 30 of 30 saved. Each new text copy replaces the oldest — raise the limit in Settings › Clipboard.")
        let links = ClipLimits.statuses(history(.link, count: 30), limit: { _ in 30 })
        expect(ClipLimits.warning(links, showing: [.links])?.text.hasPrefix("Links are full: 30 of 30 saved.") == true)
    },
    test("warning: nearly full → yellow line") {
        let statuses = ClipLimits.statuses(history(.link, count: 24), limit: { _ in 30 })
        let w = ClipLimits.warning(statuses, showing: [.links])
        expectEqual(w?.level, .nearlyFull)
        expectEqual(w?.text, "Links: 24 of 30 saved. At 30, each new link replaces the oldest.")
    },
    test("warning: nothing under 70%, and only for the kinds the filter shows") {
        let items = history(.text, count: 30) + history(.image, count: 3)
        let statuses = ClipLimits.statuses(items, limit: { _ in 30 })
        expectNil(ClipLimits.warning(statuses, showing: [.images]))
        expectNil(ClipLimits.warning(statuses, showing: []), "Pinned filter: no limits")
        expectNotNil(ClipLimits.warning(statuses, showing: [.text]))
    },
    test("warning: full kinds win over nearly-full ones; several full are named together") {
        let items = history(.text, count: 50) + history(.link, count: 30) + history(.image, count: 15)
        let statuses = ClipLimits.statuses(items, limit: { $0 == .text ? 50 : ($0 == .links ? 30 : 20) })
        let w = ClipLimits.warning(statuses, showing: Set(ClipBucket.allCases))
        expectEqual(w?.level, .full)
        expectEqual(w?.text, "Text and Links are full (50/50 · 30/30). Each new copy replaces the oldest of its kind — raise the limits in Settings › Clipboard.")
    },
    test("upgrade: a kind already over its new limit gets a limit that fits (nothing deleted)") {
        let items = history(.text, count: 62) + history(.link, count: 10)
        let raised = ClipLimits.migratedLimits(items, current: { $0 == .text ? 50 : 30 })
        expectEqual(raised, [.text: 65])
        expect(ClipLimits.overflow(items, limit: { raised[$0] ?? ($0 == .text ? 50 : 30) }).isEmpty)
    },
])
