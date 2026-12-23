//
//  TheaterContinuity.swift
//  Hoverbird
//
//  Watching carries on across the Theater, the way it does across your own devices:
//
//  • The next episode starts by itself. The Theater starts the film for you (you never clicked in
//    its page), so Netflix treats the page as one that may not play on its own: at the end of an
//    episode it counts down, lands on the next one — and waits on a Play button. When an episode
//    that was playing to its end gives way to the next one and that one sits paused, the Theater
//    starts it. Never under Netflix's "Are you still watching?", never for another show, and never
//    once you've paused it yourself.
//
//  • Leaving hands the spot back. The app or tab you moved from is still on the title and second
//    you left it at. Pressing Play there (or the island doing it) played that old episode again —
//    and the service then took it as where you are, so episodes watched in the Theater fell out of
//    "Continue Watching". When you leave, the Theater first pauses so the service saves where you
//    stopped, then moves your app or tab to the same episode and second: a web app or a Safari tab
//    gets the address (Netflix's `?t=` second), an app that plays the same title is moved there
//    through Now Playing, and an app on an older title isn't started again.
//
//  The rules are pure (TheaterContinuityTests); CinemaTheater does the reading and the moving.
//

import Foundation

enum TheaterHandback {
    /// What moved into the Theater: the app or tab, the title (CinemaNowPlaying.titleKey) and the
    /// second it was at.
    struct HandIn: Equatable {
        var bundleID: String
        var titleKey: String?
        var position: TimeInterval
        /// The streaming service ("Netflix") when the address names one: a spot on another service is
        /// never handed to this app.
        var service: String?
    }

    /// Where the Theater's film is, from its page.
    struct Spot: Equatable {
        /// The page's address (the web view's own, not one the page reports).
        var page: URL?
        /// Netflix's id of the episode or film playing (its player's).
        var netflixID: String?
        var position: TimeInterval
        var duration: TimeInterval
        var playing: Bool
        var at: Date

        /// The second it's at by `date` (it moves on while playing).
        func position(at date: Date) -> TimeInterval {
            var p = position + (playing ? max(0, date.timeIntervalSince(at)) : 0)
            if duration > 0 { p = min(p, duration) }
            return max(0, p)
        }

        /// The streaming service the page belongs to.
        var service: String? {
            if let id = netflixID, TheaterHandback.isNetflixID(id) { return "Netflix" }
            guard let page, let host = page.host, !host.isEmpty else { return nil }
            return OTTDetector.platform(inText: page.absoluteString)?.name ?? host
        }

        /// Which title it is, in CinemaNowPlaying.titleKey's terms.
        var titleKey: String? {
            if let id = netflixID, TheaterHandback.isNetflixID(id) { return "netflix:" + id }
            return page.flatMap(CinemaNowPlaying.titleKey(for:))
        }
    }

    /// Where the title came from.
    enum Source: Equatable { case safariTab, webApp, app, otherBrowser }

    /// What to tell that app or tab when the Theater closes.
    enum Plan: Equatable {
        /// Still on the same title and second (or nothing known): leave it as it is.
        case nothing
        /// A Safari web app: load this address in it (it reuses its window — verified on the
        /// YouTube web app, macOS 26.6).
        case open(URL)
        /// Safari: put the moved tab on this address instead of the one it had.
        case restoreTab(URL)
        /// An app playing the same title: move it to this second through Now Playing.
        case seek(TimeInterval)
        /// An app still on an older title: don't start it again (it would replay that one).
        case leave
    }

    /// Further than this from where it came in = you watched on in the Theater.
    nonisolated static let movedOn: TimeInterval = 20
    /// Shorter than this is a trailer or an ad, not something to hand back.
    nonisolated static let featureLength: TimeInterval = 240

    nonisolated static func source(for bundleID: String) -> Source {
        if bundleID == "com.apple.Safari" { return .safariTab }
        if bundleID.hasPrefix("com.apple.Safari.WebApp") { return .webApp }
        if OTTDetector.isBrowser(bundleID) { return .otherBrowser }
        return .app
    }

    /// The `t=` second in an address (for the debug log).
    nonisolated static func time(in url: URL) -> TimeInterval? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "t" }?.value.flatMap(TimeInterval.init)
    }

    nonisolated static func isNetflixID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 12 && id.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// Netflix's own address for an episode at a second (its `?t=` is honoured, verified).
    nonisolated static func netflixURL(id: String, position: TimeInterval) -> URL? {
        guard isNetflixID(id), let url = URL(string: "https://www.netflix.com/watch/\(id)") else { return nil }
        return CinemaTheater.startingAt(url, seconds: position)
    }

    /// The address that shows the Theater's spot: Netflix's episode at its second; another
    /// service's page as the Theater has it, its `t=` (Prime Video's) moved to the second.
    nonisolated static func address(for spot: Spot, at now: Date) -> URL? {
        let position = spot.position(at: now)
        if let id = spot.netflixID, let url = netflixURL(id: id, position: position) { return url }
        guard let page = spot.page, page.scheme == "https", page.host?.isEmpty == false else { return nil }
        let clean = CinemaTheater.withoutSignInMark(page)
        guard var components = URLComponents(url: clean, resolvingAgainstBaseURL: false),
              let items = components.queryItems, items.contains(where: { $0.name == "t" }) else { return clean }
        components.queryItems = items.map { $0.name == "t" ? URLQueryItem(name: "t", value: String(Int(position))) : $0 }
        return components.url ?? clean
    }

    /// The rule: what the source should be told, given where it came in and where the Theater is.
    nonisolated static func plan(handIn: HandIn, spot: Spot?, at now: Date) -> Plan {
        // Only a film or an episode on the page counts (not a home page, a trailer or an ad).
        guard let spot, spot.duration >= featureLength else { return .nothing }
        // The same service the film came from (the Theater keeps other sites out; this is a second lock).
        if let service = handIn.service, let spotService = spot.service, service != spotService { return .nothing }
        let position = spot.position(at: now)
        let spotKey = spot.titleKey
        let sameTitle = spotKey != nil && spotKey == handIn.titleKey
        let moved = !sameTitle || abs(position - handIn.position) >= movedOn
        guard moved else { return .nothing }
        switch source(for: handIn.bundleID) {
        case .webApp:
            return address(for: spot, at: now).map(Plan.open) ?? .nothing
        case .safariTab:
            return address(for: spot, at: now).map(Plan.restoreTab) ?? .nothing
        case .app:
            return sameTitle ? .seek(position) : .leave
        case .otherBrowser:
            // A new tab would leave the old one on the old episode: nothing to do from here.
            return .nothing
        }
    }
}

/// Starts the next episode when the service lands on it and waits (see the top of this file).
struct TheaterNextEpisode {
    /// One page check (CinemaTheater reads the page once a second).
    struct Reading: Equatable {
        /// Which episode or film (Netflix's id, else the page and its title).
        var key: String
        var position: Double?
        var duration: Double?
        var paused: Bool?
        /// The film is loaded enough to play.
        var ready: Bool
        /// The show's name, when the page shows it (Netflix's controls).
        var show: String?
        /// The service asks something first ("Are you still watching?").
        var asking: Bool
        var at: Date
    }

    enum Action: Equatable { case none, play }

    /// How long after the change it may start the new episode.
    nonisolated static let window: TimeInterval = 30
    /// Tries, and the time between them.
    nonisolated static let tries = 3
    nonisolated static let retry: TimeInterval = 2.5
    /// The episode before was playing this recently (credits play; a long pause means you stopped).
    nonisolated static let recentlyPlaying: TimeInterval = 90

    private(set) var last: Reading?
    private var lastPlayingAt: Date?
    private var armed: (key: String, until: Date, tries: Int, lastTry: Date)?

    var isArmed: Bool { armed != nil }

    /// Near its end: the last 15 % or the last 6 minutes, whichever is shorter (the credits and
    /// Netflix's countdown are in there).
    nonisolated static func nearEnd(position: Double, duration: Double) -> Bool {
        guard duration >= TheaterHandback.featureLength else { return false }
        return position >= max(duration * 0.85, duration - 360)
    }

    mutating func step(_ r: Reading) -> Action {
        if let previous = last, previous.key != r.key {
            let wasPlaying = lastPlayingAt.map { r.at.timeIntervalSince($0) <= Self.recentlyPlaying } ?? false
            let ended = previous.position.flatMap { p in previous.duration.map { Self.nearEnd(position: p, duration: $0) } } ?? false
            let sameShow: Bool = {
                guard let a = previous.show?.lowercased(), let b = r.show?.lowercased(), !a.isEmpty, !b.isEmpty else { return true }
                return a == b
            }()
            armed = wasPlaying && ended && sameShow ? (r.key, r.at.addingTimeInterval(Self.window), 0, .distantPast) : nil
            lastPlayingAt = nil
        }
        // Keep what's known of the episode (Netflix shows the show's name only with its controls).
        var reading = r
        if let previous = last, previous.key == r.key {
            reading.show = r.show ?? previous.show
            reading.duration = r.duration ?? previous.duration
            reading.position = r.position ?? previous.position
        }
        last = reading
        if r.paused == false {
            lastPlayingAt = r.at
            if armed?.key == r.key { armed = nil } // it started by itself
            return .none
        }
        guard var a = armed, a.key == r.key else { return .none }
        if r.at >= a.until || r.asking || a.tries >= Self.tries {
            armed = nil
            return .none
        }
        guard r.ready, r.paused == true, r.at.timeIntervalSince(a.lastTry) >= Self.retry else { return .none }
        a.tries += 1
        a.lastTry = r.at
        armed = a
        return .play
    }

    /// You paused or moved yourself: never start anything for you after that.
    mutating func userActed() { armed = nil }

    mutating func reset() { self = TheaterNextEpisode() }
}
