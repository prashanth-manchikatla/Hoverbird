//
//  TheaterContinuityTests.swift
//  HoverbirdTests
//
//  Watching carries on across the Theater: the offer keeps coming back until you say "Not now",
//  the next episode starts by itself when the service lands on it paused, and leaving the Theater
//  hands the episode and second back to the app or tab the film came from.
//

import Foundation
@testable import Hoverbird

private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
private let webApp = "com.apple.Safari.WebApp.A98DD369-823C-48CA-A6B3-FFBEFFA6922A"
private let primeApp = "com.amazon.aiv.AIVApp"
private let gti = "amzn1.dv.gti.4fef4b7d-9ad9-4cbb-a79e-1ef700edc0f6"

private func reading(_ key: String, at seconds: Double, position: Double? = nil, duration: Double? = 2548,
                     paused: Bool? = false, ready: Bool = true, show: String? = nil,
                     asking: Bool = false) -> TheaterNextEpisode.Reading {
    TheaterNextEpisode.Reading(key: key, position: position, duration: duration, paused: paused, ready: ready,
                               show: show, asking: asking, at: t0.addingTimeInterval(seconds))
}

/// Episode `a` played to its credits, then the service landed on `b` (paused).
private func landedOnNext(_ episodes: inout TheaterNextEpisode, show: String? = nil, nextShow: String? = nil) -> TheaterNextEpisode.Action {
    _ = episodes.step(reading("81", at: 0, position: 2400, show: show))
    _ = episodes.step(reading("81", at: 1, position: 2460, show: show))
    return episodes.step(reading("82", at: 2, position: 0, paused: true, show: nextShow))
}

private func spot(_ id: String? = nil, page: String? = nil, at position: Double, duration: Double = 2548,
                  playing: Bool = false) -> TheaterHandback.Spot {
    TheaterHandback.Spot(page: page.flatMap(URL.init(string:)), netflixID: id, position: position,
                         duration: duration, playing: playing, at: t0)
}

let theaterContinuityTests = TestSuite("TheaterContinuity", [
    // MARK: The offer comes back until you say no

    test("an unanswered offer comes back after the reminder time, not before") {
        var memory = TheaterOfferMemory()
        let key = "\(webApp)|stranger things", service = "\(webApp)|Netflix"
        expect(memory.allows(key, service: service, at: t0), "never offered: offer it")
        memory.shown(key, at: t0)
        expect(!memory.allows(key, service: service, at: t0.addingTimeInterval(60)))
        expect(!memory.allows(key, service: service, at: t0.addingTimeInterval(TheaterOfferMemory.reminder - 1)))
        expect(memory.allows(key, service: service, at: t0.addingTimeInterval(TheaterOfferMemory.reminder)))
        expectEqual(memory.eligibleAt(key, service: service), t0.addingTimeInterval(TheaterOfferMemory.reminder))
        // Another title (the next episode) isn't held back by this one.
        expect(memory.allows("\(webApp)|another show", service: service, at: t0.addingTimeInterval(1)))
    },
    test("carrying on after a pause brings the offer back sooner — a minute after the last one at most") {
        var memory = TheaterOfferMemory()
        let key = "\(primeApp)|the truman show", service = "\(primeApp)|Prime Video"
        memory.shown(key, at: t0)
        memory.playedAgain(key, at: t0.addingTimeInterval(20))
        expect(!memory.allows(key, service: service, at: t0.addingTimeInterval(59)), "not right after the last offer")
        expect(memory.allows(key, service: service, at: t0.addingTimeInterval(60)))
        var later = TheaterOfferMemory()
        later.shown(key, at: t0)
        later.playedAgain(key, at: t0.addingTimeInterval(180))
        expect(later.allows(key, service: service, at: t0.addingTimeInterval(180)), "a pause well after the offer: at once")
    },
    test("\"Not now\" stops it for that service in that app for an hour; nothing else does") {
        var memory = TheaterOfferMemory()
        let key = "\(webApp)|stranger things", service = "\(webApp)|Netflix"
        memory.shown(key, at: t0)
        memory.rejected(service: service, at: t0.addingTimeInterval(5))
        let afterReminder = t0.addingTimeInterval(TheaterOfferMemory.reminder + 1)
        expect(!memory.allows(key, service: service, at: afterReminder), "rejected: the reminder doesn't come")
        expect(!memory.allows("\(webApp)|next episode", service: service, at: afterReminder), "nor for the next episode")
        memory.playedAgain(key, at: afterReminder)
        expect(!memory.allows(key, service: service, at: afterReminder), "a pause doesn't undo a no")
        expect(memory.allows(key, service: "com.apple.Safari|JioHotstar", at: afterReminder), "another service still asks")
        expect(memory.allows(key, service: service, at: t0.addingTimeInterval(5 + TheaterOfferMemory.snooze)), "an hour later it asks again")
    },
    test("after leaving the Theater, coming back to the film after a pause is offered at once") {
        var memory = TheaterOfferMemory()
        let key = "\(webApp)|stranger things", service = "\(webApp)|Netflix"
        memory.shown(key, at: t0)                                   // offered, accepted → the Theater
        let left = t0.addingTimeInterval(1800)
        memory.theaterClosed(at: left)
        // The film just carries on in the app (the mini player's Close): asked again a reminder later.
        expect(!memory.allows(key, service: service, at: left.addingTimeInterval(30)))
        expect(memory.allows(key, service: service, at: left.addingTimeInterval(TheaterOfferMemory.reminder)))
        // Exit leaves it paused; you press Play there two minutes later: offered (after the settle).
        let back = left.addingTimeInterval(120)
        memory.playedAgain(key, at: back)
        expect(memory.allows(key, service: service, at: back))
    },

    // MARK: The next episode starts by itself

    test("an episode played to its end, the next one lands paused: it's started") {
        var episodes = TheaterNextEpisode()
        expectEqual(landedOnNext(&episodes), .play)
        expect(episodes.isArmed, "watches until it plays")
        // Once it plays, nothing more (and a later pause is yours).
        expectEqual(episodes.step(reading("82", at: 4, position: 1)), .none)
        expect(!episodes.isArmed)
        expectEqual(episodes.step(reading("82", at: 40, position: 30, paused: true)), .none)
    },
    test("it waits until the episode is loaded, then tries a few times, a moment apart") {
        var episodes = TheaterNextEpisode()
        _ = episodes.step(reading("81", at: 0, position: 2460))
        expectEqual(episodes.step(reading("82", at: 1, paused: true, ready: false)), .none, "not loaded yet")
        expectEqual(episodes.step(reading("82", at: 2, paused: true)), .play)
        expectEqual(episodes.step(reading("82", at: 3, paused: true)), .none, "a moment between tries")
        expectEqual(episodes.step(reading("82", at: 4.6, paused: true)), .play)
        expectEqual(episodes.step(reading("82", at: 7.2, paused: true)), .play)
        expectEqual(episodes.step(reading("82", at: 10, paused: true)), .none, "three tries at most")
        expect(!episodes.isArmed)
    },
    test("never under \"Are you still watching?\", nor after its time") {
        var asked = TheaterNextEpisode()
        _ = asked.step(reading("81", at: 0, position: 2460))
        expectEqual(asked.step(reading("82", at: 1, paused: true, asking: true)), .none)
        expect(!asked.isArmed)
        expectEqual(asked.step(reading("82", at: 4, paused: true)), .none, "the question was asked: it's yours")
        var late = TheaterNextEpisode()
        _ = late.step(reading("81", at: 0, position: 2460))
        expectEqual(late.step(reading("82", at: 1, paused: true, ready: false)), .none)
        expectEqual(late.step(reading("82", at: 1 + TheaterNextEpisode.window + 1, paused: true)), .none)
    },
    test("not when you moved to another title yourself, nor after you'd stopped it") {
        // Mid-episode (you picked another episode or show): Netflix plays a pick by itself anyway.
        var picked = TheaterNextEpisode()
        _ = picked.step(reading("81", at: 0, position: 600))
        expectEqual(picked.step(reading("90", at: 1, paused: true)), .none)
        // You paused in the credits and came back much later to a paused next episode.
        var stopped = TheaterNextEpisode()
        _ = stopped.step(reading("81", at: 0, position: 2460))
        _ = stopped.step(reading("81", at: 5, position: 2465, paused: true))
        expectEqual(stopped.step(reading("82", at: 5 + TheaterNextEpisode.recentlyPlaying + 30, paused: true)), .none)
        // Your click or key in the Theater after landing.
        var acted = TheaterNextEpisode()
        _ = acted.step(reading("81", at: 0, position: 2460))
        _ = acted.step(reading("82", at: 1, paused: true, ready: false))
        acted.userActed()
        expectEqual(acted.step(reading("82", at: 3, paused: true)), .none)
    },
    test("the next episode of the same show only — not a different show the service rolls on to") {
        var same = TheaterNextEpisode()
        expectEqual(landedOnNext(&same, show: "Dark", nextShow: "Dark"), .play)
        var other = TheaterNextEpisode()
        expectEqual(landedOnNext(&other, show: "Dark", nextShow: "1899"), .none)
        var unknown = TheaterNextEpisode()
        expectEqual(landedOnNext(&unknown, show: "Dark", nextShow: nil), .play, "the name shows only with the controls")
    },
    test("near the end means the credits: the last 15 % or the last 6 minutes, whichever is shorter") {
        expect(TheaterNextEpisode.nearEnd(position: 2200, duration: 2548))     // 6 min left of 42
        expect(!TheaterNextEpisode.nearEnd(position: 2100, duration: 2548))
        expect(TheaterNextEpisode.nearEnd(position: 1130, duration: 1320))     // 15 % of a 22-minute one
        expect(!TheaterNextEpisode.nearEnd(position: 1100, duration: 1320))
        expect(!TheaterNextEpisode.nearEnd(position: 200, duration: 230), "a trailer has no next episode")
    },

    // MARK: Leaving hands the spot back

    test("Netflix's web app goes to the episode and second the Theater reached") {
        let handIn = TheaterHandback.HandIn(bundleID: webApp, titleKey: "netflix:81", position: 1500, service: "Netflix")
        // Two episodes on, part way into the third.
        expectEqual(TheaterHandback.plan(handIn: handIn, spot: spot("83", page: "https://www.netflix.com/watch/83", at: 754), at: t0),
                    .open(URL(string: "https://www.netflix.com/watch/83?t=754")!))
        // Same episode, watched on: the second it reached.
        expectEqual(TheaterHandback.plan(handIn: handIn, spot: spot("81", at: 2100), at: t0),
                    .open(URL(string: "https://www.netflix.com/watch/81?t=2100")!))
        // Same episode, same spot (a quick look in the Theater): left as it is.
        expectEqual(TheaterHandback.plan(handIn: handIn, spot: spot("81", at: 1510), at: t0), .nothing)
    },
    test("a film still playing when you leave is handed back at the second it had reached by then") {
        let playing = spot("81", at: 100, playing: true)
        expectClose(playing.position(at: t0.addingTimeInterval(1.5)), 101.5)
        expectClose(spot("81", at: 2547, duration: 2548, playing: true).position(at: t0.addingTimeInterval(30)), 2548)
        expectClose(spot("81", at: 100).position(at: t0.addingTimeInterval(30)), 100, "paused: it stays")
    },
    test("a Safari tab is put on the Theater's episode; an app on the same title is moved there") {
        let tab = TheaterHandback.HandIn(bundleID: "com.apple.Safari",
                                         titleKey: "www.hotstar.com/in/shows/the-night-manager/1271338463/watch",
                                         position: 300, service: "JioHotstar")
        let next = "https://www.hotstar.com/in/shows/the-night-manager/s1e2/1271338470/watch"
        expectEqual(TheaterHandback.plan(handIn: tab, spot: spot(page: next, at: 40), at: t0), .restoreTab(URL(string: next)!))
        let netflixTab = TheaterHandback.HandIn(bundleID: "com.apple.Safari", titleKey: "netflix:81", position: 10, service: "Netflix")
        expectEqual(TheaterHandback.plan(handIn: netflixTab, spot: spot("82", at: 60), at: t0),
                    .restoreTab(URL(string: "https://www.netflix.com/watch/82?t=60")!))
        // The Prime Video app: same title → moved there through Now Playing; another → not replayed.
        let app = TheaterHandback.HandIn(bundleID: primeApp, titleKey: gti, position: 120, service: "Prime Video")
        let page = "https://www.primevideo.com/detail/\(gti)/?autoplay=1&t=120"
        expectEqual(TheaterHandback.plan(handIn: app, spot: spot(page: page, at: 3000, duration: 6174), at: t0), .seek(3000))
        expectEqual(TheaterHandback.plan(handIn: app, spot: spot(page: "https://www.primevideo.com/detail/amzn1.dv.gti.0000-other/",
                                                                 at: 50, duration: 3000), at: t0), .leave)
    },
    test("a page whose address carries the second gets the new one (Prime Video's t=)") {
        let page = "https://www.primevideo.com/detail/\(gti)/?autoplay=1&t=120"
        expectEqual(TheaterHandback.address(for: spot(page: page, at: 3000.7, duration: 6174), at: t0),
                    URL(string: "https://www.primevideo.com/detail/\(gti)/?autoplay=1&t=3000")!)
        // A sign-in box left in the address isn't handed back.
        expectEqual(TheaterHandback.address(for: spot(page: "https://www.hotstar.com/in/movies/lokah/1271499938/watch#mp-login", at: 5), at: t0),
                    URL(string: "https://www.hotstar.com/in/movies/lokah/1271499938/watch")!)
        expectNil(TheaterHandback.address(for: spot(page: "http://www.hotstar.com/in/movies/x/1/watch", at: 5), at: t0), "https only")
    },
    test("nothing is handed back for a home page, a trailer, another service or another browser") {
        let handIn = TheaterHandback.HandIn(bundleID: webApp, titleKey: "netflix:81", position: 100, service: "Netflix")
        expectEqual(TheaterHandback.plan(handIn: handIn, spot: nil, at: t0), .nothing)
        expectEqual(TheaterHandback.plan(handIn: handIn, spot: spot(page: "https://www.netflix.com/browse", at: 0, duration: 0), at: t0), .nothing)
        expectEqual(TheaterHandback.plan(handIn: handIn, spot: spot("90", at: 60, duration: 95), at: t0), .nothing, "a trailer")
        expectEqual(TheaterHandback.plan(handIn: handIn, spot: spot(page: "https://www.hotstar.com/in/movies/lokah/1271499938/watch", at: 900, duration: 9000), at: t0),
                    .nothing, "never another service's page in Netflix's app")
        let chrome = TheaterHandback.HandIn(bundleID: "com.google.Chrome", titleKey: "netflix:81", position: 100, service: "Netflix")
        expectEqual(TheaterHandback.plan(handIn: chrome, spot: spot("82", at: 60), at: t0), .nothing)
    },
    test("only a real Netflix id makes a Netflix address") {
        expectEqual(TheaterHandback.netflixURL(id: "81726714", position: 65.9), URL(string: "https://www.netflix.com/watch/81726714?t=65")!)
        expectEqual(TheaterHandback.netflixURL(id: "81726714", position: 2), URL(string: "https://www.netflix.com/watch/81726714")!,
                    "the first seconds: from the start")
        expectNil(TheaterHandback.netflixURL(id: "81726714/../../x", position: 60))
        expectNil(TheaterHandback.netflixURL(id: "", position: 60))
        expectNil(TheaterHandback.netflixURL(id: "1234567890123", position: 60))
        expectNil(TheaterHandback.netflixURL(id: "٣٤٥", position: 60), "ASCII digits only")
    },
    test("the page's own Play button is pressed only when it says exactly that") {
        expect(CinemaControls.isPlayLabel("Play"))
        expect(CinemaControls.isPlayLabel(" resume "))
        expect(!CinemaControls.isPlayLabel("Play Trailer"))
        expect(!CinemaControls.isPlayLabel("Play Something"))
        expect(!CinemaControls.isPlayLabel("Pause"))
    },
])
