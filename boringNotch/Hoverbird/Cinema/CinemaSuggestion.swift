//
//  CinemaSuggestion.swift
//  Hoverbird
//
//  "Watch in the Theater?" — when a film, an episode or a documentary starts playing on a
//  streaming service (its app, a web app or a browser tab), the island offers once to move it into
//  Hoverbird's full-screen Theater. One click does it: the same title opens there at the same
//  second and carries on, and the app or tab you were watching in pauses so only one plays.
//
//  It keeps asking while you watch outside the Theater, until you say no: left unanswered, it comes
//  back a few minutes later; it comes back when you carry on after a pause, and when you leave the
//  Theater and go on watching in the app. "Not now" is the no — that service in that app isn't asked
//  again for an hour. Quiet otherwise: only after a few seconds of steady playback, never for
//  trailers, previews or ads (under 4 minutes), never for YouTube, Apple TV+ or course videos.
//  Event-driven — it re-checks when what's playing changes, plus one wake-up when a reminder is due.
//

import Combine
import Defaults
import Foundation

extension Defaults.Keys {
    /// Offer the Theater when a show or film starts playing on a streaming service.
    static let cinemaSuggestTheater = Key<Bool>("cinemaSuggestTheater", default: true)
}

/// The offer on the island.
struct TheaterSuggestion: Identifiable, Equatable {
    let id = UUID()
    /// What was offered: the app and the title (a title is offered once).
    let key: String
    let bundleID: String
    let title: String
    let platform: String
}

/// When the offer may come again (pure: CinemaSuggestionTests).
struct TheaterOfferMemory: Equatable {
    /// Left unanswered, a title is offered again after this long.
    nonisolated static let reminder: TimeInterval = 5 * 60
    /// Carrying on after a pause brings it back sooner — but not within this long of the last one.
    nonisolated static let afterPause: TimeInterval = 60
    /// "Not now": that service in that app isn't asked again for this long.
    nonisolated static let snooze: TimeInterval = 60 * 60

    /// When each title was last offered.
    private(set) var shownAt: [String: Date] = [:]
    /// A title isn't offered again before this.
    private(set) var quietUntil: [String: Date] = [:]
    /// "Not now", by app and service.
    private(set) var snoozedUntil: [String: Date] = [:]
    /// Nothing is offered before this (just after the Theater closed).
    private(set) var notBefore = Date.distantPast

    /// The earliest time `key` may be offered (now or earlier: it may).
    func eligibleAt(_ key: String, service: String) -> Date {
        max(quietUntil[key] ?? .distantPast, snoozedUntil[service] ?? .distantPast, notBefore)
    }

    func allows(_ key: String, service: String, at now: Date) -> Bool {
        eligibleAt(key, service: service) <= now
    }

    mutating func shown(_ key: String, at now: Date) {
        shownAt[key] = now
        quietUntil[key] = now.addingTimeInterval(Self.reminder)
        prune(at: now)
    }

    /// Playing again after a pause: the reminder may come early (a minute after the last offer),
    /// and coming back after leaving the Theater is offered at once.
    mutating func playedAgain(_ key: String, at now: Date) {
        notBefore = min(notBefore, now)
        guard let quiet = quietUntil[key], let shown = shownAt[key] else { return }
        quietUntil[key] = min(quiet, max(now, shown.addingTimeInterval(Self.afterPause)))
    }

    /// The Theater closed. Coming back to the film after a pause offers it again at once; if the
    /// film just carries on in the app (the mini player's Close), the offer waits a reminder's time.
    mutating func theaterClosed(at now: Date) {
        quietUntil.removeAll()
        notBefore = now.addingTimeInterval(Self.reminder)
    }

    /// "Not now".
    mutating func rejected(service: String, at now: Date) {
        snoozedUntil[service] = now.addingTimeInterval(Self.snooze)
    }

    /// Old entries go (a long evening of episodes shouldn't grow it for ever).
    private mutating func prune(at now: Date) {
        let day: TimeInterval = 24 * 60 * 60
        shownAt = shownAt.filter { now.timeIntervalSince($0.value) < day }
        quietUntil = quietUntil.filter { $0.value > now }
        snoozedUntil = snoozedUntil.filter { $0.value > now }
    }
}

@MainActor
final class CinemaSuggestion: ObservableObject {
    static let shared = CinemaSuggestion()

    @Published private(set) var current: TheaterSuggestion?

    /// What's playing, as far as the offer is concerned.
    struct Playback: Equatable {
        var bundleID: String
        var isPlaying: Bool
        var title: String
        /// Seconds; 0 when the service doesn't say.
        var duration: TimeInterval
        /// The streaming service (nil: not one).
        var platform: String?
        var isEducation = false
        /// The service's own id for the title (Prime Video's), when it gives one.
        var contentID: String?
        var theaterOpen = false
        /// The Theater has a way in for it (not Apple TV+, and Netflix's title is known).
        var canMove = true
    }

    /// Steady playback before offering (a quick peek, a skipped intro).
    static let settle: TimeInterval = 6
    /// The service doesn't say how long it is — could be a preview: wait longer.
    static let settleUnknownLength: TimeInterval = 20
    /// How long the offer stays; the pointer on it keeps it.
    static let shownFor: TimeInterval = 15
    /// After "Not now", that service in that app isn't asked again for this long.
    static let snooze: TimeInterval = TheaterOfferMemory.snooze
    /// Anything shorter is a trailer, a preview or an ad (the Theater's own rule).
    static let minimumLength: TimeInterval = 240

    private var memory = TheaterOfferMemory()
    private var pendingKey: String?
    private var settleTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    /// One wake-up for when a reminder is due (nothing else changes while a film just plays on).
    private var wakeTask: Task<Void, Never>?
    private var wakeAt: Date?
    /// What the last check saw playing, and since when (to notice "playing again after a pause").
    private var lastSeen: (key: String?, playing: Bool, since: Date) = (nil, false, .distantPast)
    /// A real pause, not a moment of buffering.
    static let realPause: TimeInterval = 10
    private var cancellables = Set<AnyCancellable>()

    private init() {
        let music = MusicManager.shared
        let sources: [AnyPublisher<Void, Never>] = [
            music.$isPlaying.map { _ in () }.eraseToAnyPublisher(),
            music.$bundleIdentifier.map { _ in () }.eraseToAnyPublisher(),
            music.$songTitle.map { _ in () }.eraseToAnyPublisher(),
            music.$songDuration.map { _ in () }.eraseToAnyPublisher(),
            LiveVideoManager.shared.$ottPlatform.map { _ in () }.eraseToAnyPublisher(),
            CinemaTheater.shared.$isOpen.map { _ in () }.eraseToAnyPublisher(),
            Defaults.publisher(.cinemaSuggestTheater).map { _ in () }.eraseToAnyPublisher(),
            Defaults.publisher(.cinemaModeEnabled).map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(sources)
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] in self?.evaluate() }
            .store(in: &cancellables)
        // Left the Theater: what you go on watching in the app is offered again.
        CinemaTheater.shared.$isOpen
            .removeDuplicates()
            .dropFirst()
            .filter { !$0 }
            .sink { [weak self] _ in self?.memory.theaterClosed(at: Date()) }
            .store(in: &cancellables)
    }

    /// Called at launch so the subscriptions exist before the first video.
    func start() {}

    // MARK: The rule

    /// What to offer for this playback (the app and the title), or nil.
    nonisolated static func offerKey(for p: Playback, own: String) -> String? {
        guard p.isPlaying, !p.theaterOpen, p.canMove, !p.bundleID.isEmpty, p.bundleID != own,
              let platform = p.platform, !p.isEducation,
              platform != "Apple TV", platform != "YouTube" else { return nil }
        // Trailers, previews and ads are short.
        if p.duration > 0, p.duration < minimumLength { return nil }
        let title = p.title.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only the service's own name ("Netflix") isn't a title yet — its page hasn't been read.
        let named = title.isEmpty || OTTDetector.isServiceName(title) ? nil : title.lowercased()
        // A service's own id for the title (Prime Video's "amzn1.dv.gti.…") when there's no name.
        // Web players' ids are WebKit's media-session numbers, the same for every title: never those.
        let serviceID = p.contentID.flatMap { id in id.isEmpty || id.allSatisfy(\.isNumber) ? nil : id }
        guard let what = named ?? serviceID else { return nil }
        return p.bundleID + "|" + what
    }

    private var enabled: Bool { Defaults[.cinemaModeEnabled] && Defaults[.cinemaSuggestTheater] }
    private var own: String { Bundle.main.bundleIdentifier ?? "app.hoverbird.mac" }

    private func playback() -> Playback {
        let music = MusicManager.shared
        let id = music.bundleIdentifier ?? ""
        let platform = LiveVideoManager.shared.ottPlatform
        var canMove: Bool
        switch CinemaPicture.shared.support {
        case .none, .theater: canMove = false
        case .script, .webApp, .app: canMove = true
        }
        // Netflix moves by its title's id (read from its page) — a preview on the home page has none.
        if canMove, platform?.name == "Netflix" {
            canMove = CinemaNowPlaying.shared.netflixWatchURL(for: id, position: 0) != nil
        }
        return Playback(bundleID: id, isPlaying: music.isPlaying, title: music.songTitle,
                        duration: music.songDuration, platform: platform?.name,
                        isEducation: platform?.isEducation ?? false, contentID: music.contentID,
                        theaterOpen: CinemaTheater.shared.isOpen, canMove: canMove)
    }

    /// Why an offer did or didn't come (Cinema debug log only; no titles).
    private func trace(_ text: String, _ p: Playback) {
        guard IslandTuning.current.cinemaDebug == true else { return }
        IslandDebugLog.write("cinema-debug.txt",
            "OFFER \(text) | playing=\(p.isPlaying) theater=\(p.theaterOpen) canMove=\(p.canMove) " +
            "platform=\(p.platform ?? "-") edu=\(p.isEducation) length=\(Int(p.duration)) " +
            "named=\(!p.title.isEmpty && !OTTDetector.isServiceName(p.title)) id=\(p.contentID != nil) " +
            "enabled=\(enabled) pending=\(pendingKey != nil) offered=\(memory.shownAt.count)")
    }

    private func evaluate() {
        let now = playback()
        let date = Date()
        noticePlayingAgain(now, at: date)
        if let current {
            // The offer goes once its title has gone or moved into the Theater (a pause keeps it).
            var still = now
            still.isPlaying = true
            if !enabled || Self.offerKey(for: still, own: own) != current.key { dismiss() }
            return
        }
        var key = enabled ? Self.offerKey(for: now, own: own) : nil
        if let k = key {
            let service = Self.snoozeKey(now.bundleID, now.platform ?? "")
            if !memory.allows(k, service: service, at: date) {
                // Not yet: look again when it may come (a reminder, or after "Not now"'s hour).
                wake(at: memory.eligibleAt(k, service: service))
                key = nil
            }
        }
        guard key != pendingKey else { return }
        settleTask?.cancel()
        pendingKey = key
        trace(key == nil ? "none" : "settling", now)
        guard let key else { return }
        let wait = now.duration > 0 ? Self.settle : Self.settleUnknownLength
        settleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.pendingKey = nil
            let latest = self.playback()
            guard self.enabled, self.current == nil,
                  self.memory.allows(key, service: Self.snoozeKey(latest.bundleID, latest.platform ?? ""), at: Date()),
                  Self.offerKey(for: latest, own: self.own) == key else {
                self.trace("dropped after settling", latest)
                return
            }
            self.trace("shown", latest)
            self.show(TheaterSuggestion(key: key, bundleID: latest.bundleID, title: latest.title,
                                        platform: latest.platform ?? ""))
        }
    }

    // MARK: Showing it

    /// Carrying on after a pause (or after the film was moved back from the Theater): the reminder
    /// may come early.
    private func noticePlayingAgain(_ p: Playback, at date: Date) {
        let key = Self.offerKey(for: { var q = p; q.isPlaying = true; return q }(), own: own)
        // A paused player that reads as nothing for a moment (its details reloading) hasn't
        // changed: the pause goes on counting.
        if key == nil, !p.isPlaying { return }
        if p.isPlaying, let key, lastSeen.key == key, !lastSeen.playing,
           date.timeIntervalSince(lastSeen.since) >= Self.realPause {
            memory.playedAgain(key, at: date)
            trace("playing again after \(Int(date.timeIntervalSince(lastSeen.since))) s", p)
        }
        if key != lastSeen.key || p.isPlaying != lastSeen.playing {
            if key != nil || lastSeen.key != nil {
                trace("seen \(p.isPlaying ? "playing" : "paused") same=\(key == lastSeen.key) " +
                      "after \(Int(min(date.timeIntervalSince(lastSeen.since), 99_999))) s", p)
            }
            lastSeen = (key, p.isPlaying, date)
        }
    }

    /// One wake-up at `date` to look again (the latest one asked for wins; none while paused).
    private func wake(at date: Date) {
        guard date > Date(), date != wakeAt else { return }
        wakeTask?.cancel()
        wakeAt = date
        wakeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(max(1, date.timeIntervalSinceNow + 0.5)))
            guard !Task.isCancelled, let self else { return }
            self.wakeAt = nil
            if MusicManager.shared.isPlaying { self.evaluate() }
        }
    }

    private func show(_ suggestion: TheaterSuggestion) {
        memory.shown(suggestion.key, at: Date())
        current = suggestion
        IslandActivityHub.shared.recompute()
        hideLater(after: Self.shownFor)
    }

    /// The pointer is on the offer: keep it; when it leaves, it goes a little later.
    func hold(_ hovering: Bool) {
        guard current != nil else { return }
        hideTask?.cancel()
        if !hovering { hideLater(after: 3) }
    }

    /// "Watch in Theater": the same title, at the same second, in the Theater.
    func accept() {
        guard current != nil else { return }
        dismiss()
        CinemaTheater.shared.openForCurrentSource()
    }

    /// "Not now": this service in this app isn't asked again for a while (JioHotstar in Safari —
    /// not every site in Safari).
    func notNow() {
        if let current { memory.rejected(service: Self.snoozeKey(current.bundleID, current.platform), at: Date()) }
        dismiss()
    }

    nonisolated static func snoozeKey(_ bundleID: String, _ platform: String) -> String { bundleID + "|" + platform }

    func dismiss() {
        hideTask?.cancel()
        guard current != nil else { return }
        current = nil
        IslandActivityHub.shared.recompute()
    }

    private func hideLater(after seconds: TimeInterval) {
        hideTask?.cancel()
        let id = current?.id
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, let shown = self.current, shown.id == id else { return }
            self.dismiss()
            // Unanswered: it comes back after the reminder time while the film plays on.
            self.wake(at: self.memory.eligibleAt(shown.key, service: Self.snoozeKey(shown.bundleID, shown.platform)))
        }
    }
}
