//
//  ClipboardLimits.swift
//  Hoverbird · Clipboard
//
//  Per-kind history limits (Settings › Clipboard › History limits). Each kind is a ring: once
//  Text holds its limit, the next text copy replaces the oldest text item. Pinned items are always
//  kept and don't count. The Clipboard section ends with a small warning line: yellow when a kind
//  is nearly full, orange when it is full.
//

import Defaults
import SwiftUI

extension Defaults.Keys {
    static let clipboardLimitText = Key<Int>("clipboardLimitText", default: 50)
    static let clipboardLimitLinks = Key<Int>("clipboardLimitLinks", default: 30)
    static let clipboardLimitImages = Key<Int>("clipboardLimitImages", default: 20)
    static let clipboardLimitFiles = Key<Int>("clipboardLimitFiles", default: 20)
    /// Set once the per-kind limits replaced the single "History size" (see ClipLimits.migrated).
    static let clipboardLimitsMigrated = Key<Bool>("clipboardLimitsMigrated", default: false)
}

/// The kinds that each have their own limit. Colours count as text (the Text filter shows them).
enum ClipBucket: String, CaseIterable, Identifiable {
    case text, links, images, files

    var id: String { rawValue }

    init(_ kind: ClipItem.Kind) {
        switch kind {
        case .text, .color: self = .text
        case .link: self = .links
        case .image: self = .images
        case .file: self = .files
        }
    }

    var title: String {
        switch self {
        case .text: return "Text"
        case .links: return "Links"
        case .images: return "Images"
        case .files: return "Files"
        }
    }

    var symbol: String {
        switch self {
        case .text: return "text.alignleft"
        case .links: return "link"
        case .images: return "photo"
        case .files: return "doc"
        }
    }

    /// "Text is full", "Links are full"
    var isOrAre: String { self == .text ? "is" : "are" }

    /// "a new text copy", "a new link"…
    var newItem: String {
        switch self {
        case .text: return "new text copy"
        case .links: return "new link"
        case .images: return "new image"
        case .files: return "new file copy"
        }
    }

    var key: Defaults.Key<Int> {
        switch self {
        case .text: return .clipboardLimitText
        case .links: return .clipboardLimitLinks
        case .images: return .clipboardLimitImages
        case .files: return .clipboardLimitFiles
        }
    }

    /// Images live on disk, so they get a lower ceiling.
    var range: ClosedRange<Int> {
        switch self {
        case .text, .links: return 5...500
        case .images, .files: return 5...200
        }
    }

    func clamped(_ value: Int) -> Int { min(max(value, range.lowerBound), range.upperBound) }

    /// The limit in Settings, kept inside `range`.
    var limit: Int { clamped(Defaults[key]) }
}

struct ClipLimitStatus: Equatable {
    enum Level: Int, Comparable {
        case ok, nearlyFull, full
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    let bucket: ClipBucket
    /// Unpinned items of this kind.
    let count: Int
    let limit: Int

    var fraction: Double { limit > 0 ? Double(count) / Double(limit) : 1 }
    var level: Level { ClipLimits.level(count: count, limit: limit) }
}

enum ClipLimits {
    /// From this share of the limit on, the warning line shows (yellow).
    static let nearlyFull = 0.7

    static func level(count: Int, limit: Int) -> ClipLimitStatus.Level {
        if count >= limit { return .full }
        return Double(count) >= Double(limit) * nearlyFull ? .nearlyFull : .ok
    }

    /// The items past their kind's limit, `items` being newest first: the oldest unpinned ones.
    /// Removing them keeps every kind at most at its limit (the ring).
    static func overflow(_ items: [ClipItem], limit: (ClipBucket) -> Int) -> [ClipItem] {
        var seen: [ClipBucket: Int] = [:]
        var drop: [ClipItem] = []
        for item in items where !item.pinned {
            let bucket = ClipBucket(item.kind)
            let n = seen[bucket, default: 0] + 1
            seen[bucket] = n
            if n > limit(bucket) { drop.append(item) }
        }
        return drop
    }

    static func statuses(_ items: [ClipItem], limit: (ClipBucket) -> Int) -> [ClipLimitStatus] {
        var counts: [ClipBucket: Int] = [:]
        for item in items where !item.pinned { counts[ClipBucket(item.kind), default: 0] += 1 }
        return ClipBucket.allCases.map { ClipLimitStatus(bucket: $0, count: counts[$0, default: 0], limit: limit($0)) }
    }

    /// The one-line note for the bottom of the Clipboard section, for the kinds the filter shows
    /// (nil = nothing nearly full there). Full kinds win over nearly-full ones.
    static func warning(_ statuses: [ClipLimitStatus], showing: Set<ClipBucket>) -> (text: String, level: ClipLimitStatus.Level)? {
        let shown = statuses.filter { showing.contains($0.bucket) }
        let full = shown.filter { $0.level == .full }
        if full.count == 1, let s = full.first {
            return ("\(s.bucket.title) \(s.bucket.isOrAre) full: \(s.count) of \(s.limit) saved. Each \(s.bucket.newItem) replaces the oldest — raise the limit in Settings › Clipboard.", .full)
        }
        if full.count > 1 {
            return ("\(names(full)) are full (\(numbers(full))). Each new copy replaces the oldest of its kind — raise the limits in Settings › Clipboard.", .full)
        }
        let near = shown.filter { $0.level == .nearlyFull }.sorted { $0.fraction > $1.fraction }
        if near.count == 1, let s = near.first {
            return ("\(s.bucket.title): \(s.count) of \(s.limit) saved. At \(s.limit), each \(s.bucket.newItem) replaces the oldest.", .nearlyFull)
        }
        if near.count > 1 {
            return ("\(names(near)) are nearly full (\(numbers(near))). At the limit, each new copy replaces the oldest of its kind.", .nearlyFull)
        }
        return nil
    }

    /// "Text", "Text and Links", "Text, Links and Images"
    private static func names(_ list: [ClipLimitStatus]) -> String {
        let titles = list.map(\.bucket.title)
        guard titles.count > 1 else { return titles.first ?? "" }
        return titles.dropLast().joined(separator: ", ") + " and " + titles.last!
    }

    private static func numbers(_ list: [ClipLimitStatus]) -> String {
        list.map { "\($0.count)/\($0.limit)" }.joined(separator: " · ")
    }

    /// First start with per-kind limits: a kind that already holds more than its new limit gets
    /// its limit raised to fit (rounded up to 5), so updating never deletes history by itself.
    /// Returns the limits to store (only the ones that change).
    static func migratedLimits(_ items: [ClipItem], current: (ClipBucket) -> Int) -> [ClipBucket: Int] {
        var raised: [ClipBucket: Int] = [:]
        for status in statuses(items, limit: current) where status.count > status.limit {
            let rounded = (status.count + 4) / 5 * 5
            raised[status.bucket] = status.bucket.clamped(rounded)
        }
        return raised
    }
}

/// The small note at the very bottom of the Clipboard section. Click it for Settings › Clipboard.
struct ClipLimitWarningLine: View {
    let text: String
    let level: ClipLimitStatus.Level

    var body: some View {
        Button {
            SettingsWindowController.shared.showWindow(page: "Clipboard")
        } label: {
            HStack(spacing: 3) {
                Image(systemName: level == .full ? "exclamationmark.triangle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: 7.5, weight: .bold))
                Text(text)
                    .font(.system(size: 9, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(level == .full ? Color.orange : Color.yellow)
            .opacity(0.92)
            .frame(maxWidth: .infinity, alignment: .center)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(text + " Click to open Settings › Clipboard.")
        .accessibilityIdentifier("clipboard.limit-warning")
    }
}
