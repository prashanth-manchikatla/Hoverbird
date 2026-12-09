//
//  CinemaSuggestionTests.swift
//  HoverbirdTests
//
//  "Watch in the Theater?": which playback the island offers to move (a streaming film or episode,
//  once it's clearly playing — never a trailer, YouTube, Apple TV+ or a course), how Now Playing
//  updates keep a title's picture, and how the Theater's page keeps the poster handed over to it.
//

import Foundation
@testable import Hoverbird

private let own = "app.hoverbird.mac"

private func prime(_ change: (inout CinemaSuggestion.Playback) -> Void = { _ in }) -> CinemaSuggestion.Playback {
    var p = CinemaSuggestion.Playback(bundleID: "com.amazon.aiv.AIVApp", isPlaying: true, title: "The Truman Show",
                                      duration: 6174, platform: "Prime Video",
                                      contentID: "amzn1.dv.gti.4fef4b7d-9ad9-4cbb-a79e-1ef700edc0f6")
    change(&p)
    return p
}

private func update(_ json: String) throws -> NowPlayingUpdate {
    try JSONDecoder().decode(NowPlayingUpdate.self, from: Data(json.utf8))
}

let cinemaSuggestionTests = TestSuite("CinemaSuggestion", [
    test("a film playing in a streaming app is offered, keyed by the app and the title") {
        expectEqual(CinemaSuggestion.offerKey(for: prime(), own: own), "com.amazon.aiv.AIVApp|the truman show")
        // No name yet: the service's own id for the title.
        expectEqual(CinemaSuggestion.offerKey(for: prime { $0.title = "" }, own: own),
                    "com.amazon.aiv.AIVApp|amzn1.dv.gti.4fef4b7d-9ad9-4cbb-a79e-1ef700edc0f6")
        // No id from the service: the title names it (any case).
        let tab = prime { $0.bundleID = "com.apple.Safari"; $0.platform = "JioHotstar"; $0.contentID = nil; $0.title = "Lokah Chapter 1" }
        expectEqual(CinemaSuggestion.offerKey(for: tab, own: own), "com.apple.Safari|lokah chapter 1")
        // A length the service doesn't give is fine (the offer waits longer for it).
        expectNotNil(CinemaSuggestion.offerKey(for: prime { $0.duration = 0 }, own: own))
    },
    test("a web player's media-session number isn't a title: two films are two offers") {
        // WebKit names every title in a page's player with the same number (found live, 2026-12-09).
        let first = prime { $0.bundleID = "com.apple.Safari"; $0.platform = "ZEE5"; $0.title = "Run Six Film"; $0.contentID = "978328" }
        var second = first
        second.title = "Run Seven Film"
        expectEqual(CinemaSuggestion.offerKey(for: first, own: own), "com.apple.Safari|run six film")
        expectEqual(CinemaSuggestion.offerKey(for: second, own: own), "com.apple.Safari|run seven film")
        // …and with no name, a number alone isn't enough to offer.
        expectNil(CinemaSuggestion.offerKey(for: prime { $0.title = ""; $0.contentID = "978328" }, own: own))
    },
    test("paused, already in the Theater, or no way into it: nothing to offer") {
        expectNil(CinemaSuggestion.offerKey(for: prime { $0.isPlaying = false }, own: own))
        expectNil(CinemaSuggestion.offerKey(for: prime { $0.theaterOpen = true }, own: own))
        expectNil(CinemaSuggestion.offerKey(for: prime { $0.canMove = false }, own: own))
        // The Theater itself plays as Hoverbird.
        expectNil(CinemaSuggestion.offerKey(for: prime { $0.bundleID = own }, own: own))
        expectNil(CinemaSuggestion.offerKey(for: prime { $0.bundleID = "" }, own: own))
    },
    test("trailers, previews and ads (under 4 minutes) are never offered") {
        expectNil(CinemaSuggestion.offerKey(for: prime { $0.duration = 163 }, own: own))
        expectNil(CinemaSuggestion.offerKey(for: prime { $0.duration = 239 }, own: own))
        expectNotNil(CinemaSuggestion.offerKey(for: prime { $0.duration = 240 }, own: own))
    },
    test("only streaming services — not YouTube, Apple TV+, courses or music") {
        expectNil(CinemaSuggestion.offerKey(for: prime { $0.platform = nil }, own: own))
        expectNil(CinemaSuggestion.offerKey(for: prime { $0.platform = "YouTube" }, own: own))
        expectNil(CinemaSuggestion.offerKey(for: prime { $0.platform = "Apple TV" }, own: own))
        expectNil(CinemaSuggestion.offerKey(for: prime { $0.platform = "Coursera"; $0.isEducation = true }, own: own))
    },
    test("only the service's name isn't a title yet (Netflix before its page is read)") {
        let netflix = prime { $0.bundleID = "com.apple.Safari.WebApp.A98DD369"; $0.platform = "Netflix"; $0.contentID = nil; $0.duration = 0 }
        var generic = netflix
        generic.title = "Netflix"
        expectNil(CinemaSuggestion.offerKey(for: generic, own: own))
        generic.title = "  "
        expectNil(CinemaSuggestion.offerKey(for: generic, own: own))
        generic.title = "Stranger Things"
        expectEqual(CinemaSuggestion.offerKey(for: generic, own: own), "com.apple.Safari.WebApp.A98DD369|stranger things")
    },
    test("a Now Playing update that leaves the picture out keeps it; null removes it") {
        let kept = try update(#"{"type":"data","diff":true,"payload":{"elapsedTime":12.5,"playing":true}}"#)
        expectEqual(kept.diff, true)
        expect(!kept.artworkRemoved, "a picture left out of an update is unchanged, not gone")
        expectNil(kept.payload.artworkData)
        let removed = try update(#"{"type":"data","diff":true,"payload":{"artworkData":null,"artworkMimeType":null}}"#)
        expect(removed.artworkRemoved, "null means the picture is gone")
        let sent = try update(#"{"type":"data","diff":false,"payload":{"title":"The Truman Show","artworkData":"/9j/4AAQ"}}"#)
        expect(!sent.artworkRemoved)
        expectEqual(sent.payload.artworkData, "/9j/4AAQ")
        expectEqual(sent.payload.title, "The Truman Show")
        let empty = try update(#"{"type":"data","diff":false,"payload":{}}"#)
        expect(!empty.artworkRemoved)
    },
    test("a title's key: Prime Video's id wherever it is, Netflix's video id, else the page") {
        let gti = "amzn1.dv.gti.4fef4b7d-9ad9-4cbb-a79e-1ef700edc0f6"
        expectEqual(CinemaNowPlaying.titleKey(for: URL(string: "https://www.primevideo.com/detail/\(gti)/?autoplay=1&t=149")!), gti)
        expectEqual(CinemaNowPlaying.titleKey(for: URL(string: "https://www.primevideo.com/region/eu/detail/\(gti)/ref=atv_dp")!), gti)
        expectEqual(CinemaNowPlaying.titleKey(for: URL(string: "https://www.netflix.com/watch/82647423?t=7155")!), "netflix:82647423")
        expectEqual(CinemaNowPlaying.titleKey(for: URL(string: "https://www.hotstar.com/in/movies/lokah/1271499938/watch?t=60")!),
                    "www.hotstar.com/in/movies/lokah/1271499938/watch")
    },
    test("a website's logo is never taken for the show's picture; posters and stills are") {
        // Netflix's favicon, Prime Video's website's home-screen icons.
        expect(CinemaNowPlaying.isSiteIconSize(width: 64, height: 64))
        expect(CinemaNowPlaying.isSiteIconSize(width: 152, height: 152))
        expect(CinemaNowPlaying.isSiteIconSize(width: 196, height: 196))
        expect(CinemaNowPlaying.isSiteIconSize(width: 256, height: 256))
        expect(CinemaNowPlaying.isSiteIconSize(width: 120, height: 90))
        // The Prime Video app's poster, a 16:9 still, a big square.
        expect(!CinemaNowPlaying.isSiteIconSize(width: 450, height: 600))
        expect(!CinemaNowPlaying.isSiteIconSize(width: 336, height: 188))
        expect(!CinemaNowPlaying.isSiteIconSize(width: 200, height: 300))
        expect(!CinemaNowPlaying.isSiteIconSize(width: 480, height: 480))
    },
    test("a title page is read only on the service's own https site") {
        let prime = ["primevideo.com", "amazon.com/gp/video", "amazon.in"]
        expect(CinemaNowPlaying.isServicePage(URL(string: "https://www.primevideo.com/detail/amzn1.dv.gti.1/")!, domains: prime))
        expect(CinemaNowPlaying.isServicePage(URL(string: "https://www.amazon.com/gp/video/detail/B0X")!, domains: prime))
        expect(!CinemaNowPlaying.isServicePage(URL(string: "http://www.primevideo.com/detail/x")!, domains: prime))
        expect(!CinemaNowPlaying.isServicePage(URL(string: "https://evilprimevideo.com/detail/x")!, domains: prime))
        expect(!CinemaNowPlaying.isServicePage(URL(string: "https://www.google.com/search?q=primevideo.com")!, domains: prime))
        expect(!CinemaNowPlaying.isServicePage(URL(string: "file:///tmp/primevideo.com.html")!, domains: prime))
    },
    test("the Theater's page keeps the handed-over poster for that title only") {
        let gti = "amzn1.dv.gti.4fef4b7d-9ad9-4cbb-a79e-1ef700edc0f6"
        let opened = Date()
        let handoff = CinemaNowPlaying.Handoff(key: gti, pageKey: nil, platform: "Prime Video", opened: opened)
        // The title it opened, at any second.
        let same = CinemaNowPlaying.match(handoff, page: URL(string: "https://www.primevideo.com/detail/\(gti)/?autoplay=1&t=300")!, at: opened)
        expectEqual(same, handoff)
        // Soon after opening, the site's own address for it (a redirect) becomes its address too…
        let redirected = URL(string: "https://www.primevideo.com/detail/0QZRYM3XJ8NBYX1JW8J4VFBQ5E/")!
        let adopted = CinemaNowPlaying.match(handoff, page: redirected, at: opened.addingTimeInterval(5))
        expectEqual(adopted?.pageKey, "www.primevideo.com/detail/0QZRYM3XJ8NBYX1JW8J4VFBQ5E")
        // …and then another title is no longer it.
        if let adopted {
            expectNil(CinemaNowPlaying.match(adopted, page: URL(string: "https://www.primevideo.com/detail/amzn1.dv.gti.0000-other/")!,
                                             at: opened.addingTimeInterval(20)))
            expectNotNil(CinemaNowPlaying.match(adopted, page: redirected, at: opened.addingTimeInterval(600)))
        }
        // Long after opening, or another service: not it.
        expectNil(CinemaNowPlaying.match(handoff, page: redirected, at: opened.addingTimeInterval(CinemaNowPlaying.handoffSettle + 1)))
        expectNil(CinemaNowPlaying.match(handoff, page: URL(string: "https://www.netflix.com/browse")!, at: opened))
    },
])
