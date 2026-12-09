//
//  CinemaSuggestion.swift
//  Hoverbird
//
//  "Watch in the Theater?" — when a film, an episode or a documentary starts playing on a
//  streaming service (its app, a web app or a browser tab), the island offers once to move it into
//  Hoverbird's full-screen Theater. One click does it: the same title opens there at the same
//  second and carries on, and the app or tab you were watching in pauses so only one plays.
//
//  Quiet by design: only after a few seconds of steady playback, never for trailers, previews or
//  ads (under 4 minutes), never for YouTube, Apple TV+ or course videos, once per title, and
//  "Not now" leaves that service alone for an hour. Event-driven — it re-checks only when what's
//  playing changes, never on a timer.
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
    static let snooze: TimeInterval = 60 * 60
    /// Anything shorter is a trailer, a preview or an ad (the Theater's own rule).
    static let minimumLength: TimeInterval = 240

    private var offered: Set<String> = []
    private var snoozedUntil: [String: Date] = [:]
    private var pendingKey: String?
    private var settleTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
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
            "enabled=\(enabled) pending=\(pendingKey != nil) offered=\(offered.count)")
    }

    private func evaluate() {
        let now = playback()
        if let current {
            // The offer goes once its title has gone or moved into the Theater (a pause keeps it).
            var still = now
            still.isPlaying = true
            if !enabled || Self.offerKey(for: still, own: own) != current.key { dismiss() }
            return
        }
        var key = enabled ? Self.offerKey(for: now, own: own) : nil
        if let k = key, offered.contains(k) || (snoozedUntil[Self.snoozeKey(now.bundleID, now.platform ?? "")] ?? .distantPast) > Date() {
            key = nil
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
            guard self.enabled, self.current == nil, !self.offered.contains(key),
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

    private func show(_ suggestion: TheaterSuggestion) {
        offered.insert(suggestion.key)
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
        if let current { snoozedUntil[Self.snoozeKey(current.bundleID, current.platform)] = Date().addingTimeInterval(Self.snooze) }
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
            guard !Task.isCancelled, let self, self.current?.id == id else { return }
            self.dismiss()
        }
    }
}
