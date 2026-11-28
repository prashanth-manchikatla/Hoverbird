//
//  LinkCleanerTests.swift
//  HoverbirdTests
//
//  Clipboard › Clean links: tracking parameters come off, everything else stays.
//

@testable import Hoverbird

let linkCleanerTests = TestSuite("LinkCleaner", [
    test("removes utm_ parameters and keeps the others") {
        expectEqual(LinkCleaner.clean("https://example.com/a?utm_source=x&utm_medium=y&id=5"), "https://example.com/a?id=5")
    },
    test("removes click ids (fbclid, gclid)") {
        expectEqual(LinkCleaner.clean("https://shop.com/p?fbclid=1&gclid=2"), "https://shop.com/p")
    },
    test("parameter names are matched case-insensitively") {
        expectEqual(LinkCleaner.clean("https://example.com/?UTM_Source=x&page=2"), "https://example.com/?page=2")
    },
    test("YouTube: drops si, keeps the video and timestamp") {
        expectEqual(LinkCleaner.clean("https://www.youtube.com/watch?v=abc123&t=42s&si=XYZ"), "https://www.youtube.com/watch?v=abc123&t=42s")
        expectEqual(LinkCleaner.clean("https://youtu.be/abc123?si=XYZ"), "https://youtu.be/abc123")
    },
    test("Spotify: drops si") {
        expectEqual(LinkCleaner.clean("https://open.spotify.com/track/1?si=aa"), "https://open.spotify.com/track/1")
    },
    test("X: drops s and t, but only on X/Twitter") {
        expectEqual(LinkCleaner.clean("https://x.com/user/status/1?s=20&t=abc"), "https://x.com/user/status/1")
        expectNil(LinkCleaner.clean("https://example.com/?s=search-term"), "'s' is a normal parameter elsewhere")
    },
    test("keeps the fragment") {
        expectEqual(LinkCleaner.clean("https://example.com/doc?utm_campaign=z#section-2"), "https://example.com/doc#section-2")
    },
    test("nothing to remove → nil (clipboard left alone)") {
        expectNil(LinkCleaner.clean("https://www.google.com/search?q=swift+t"))
        expectNil(LinkCleaner.clean("https://example.com/no-query"))
    },
    test("not a single web link → nil") {
        expectNil(LinkCleaner.clean("not a link"))
        expectNil(LinkCleaner.clean("two https://a.com?utm_source=x links"))
        expectNil(LinkCleaner.clean("ftp://example.com/?utm_source=x"), "only http(s)")
        expectNil(LinkCleaner.clean(""))
    },
    test("surrounding whitespace is ignored") {
        expectEqual(LinkCleaner.clean("  https://example.com/?utm_source=x&a=1\n"), "https://example.com/?a=1")
    },
])
