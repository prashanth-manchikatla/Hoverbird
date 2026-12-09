//
//  CinemaNowPlaying.swift
//  Hoverbird
//
//  What a streaming page knows about what's playing — title, episode, picture and time —
//  for the island's player. Netflix tells macOS Now Playing only "Netflix", its site icon
//  and no time at all, so the island had nothing to show. Now:
//
//   • Netflix in its web app or a browser tab: the player's own controls (title, episode, and
//     the seek bar's exact position and length) are read through Accessibility whenever they
//     are on screen — when playback starts and whenever the pointer moves, e.g. on its way to
//     the notch. From there the time keeps counting, following play / pause; ±10 s from the
//     island moves it too.
//   • The Theater (Hoverbird's own window): read straight from the page, every second.
//   • The picture: the title's public page on netflix.com names its key art. Only that page's
//     first few KB are read — without cookies, so nothing about you is sent — and the image is
//     downloaded once and kept small.
//   • Moving a title into the Theater: the poster and name the island showed go with it, for as
//     long as the Theater shows that title — Prime Video's website gives no poster of its own
//     (its app does), so the island showed only the service's tile there.
//   • Other services in a browser or web app (Prime Video's website, Disney+…): the title's page
//     names its poster (og:image). The page you're on is read through Accessibility, its first
//     ~96 KB fetched without cookies (nothing about you is sent), and the picture downloaded once.
//     Pages that build everything with scripts (JioHotstar) name nothing there — their poster shows
//     once the title has played in the Theater, which reads the live page.
//   • A website's own logo (its icon, up to 256 px square) is never taken for the show's picture.
//
//  It only fills gaps: whatever the service tells macOS itself is kept.
//

import AppKit
import Combine
import Defaults
import ImageIO
import UniformTypeIdentifiers

/// What the page shows about what's playing.
struct CinemaPageInfo: Equatable {
    /// The app playing it: a browser, a Safari web app, or Hoverbird itself (the Theater).
    var source: String
    /// Netflix's id of the movie or episode (from the address).
    var videoID: String?
    /// Which picture belongs to it (the Netflix id, or "url:…" for other sites).
    var artworkKey: String?
    var title: String?
    /// "E3 · The Case of the Missing Lifeguard"
    var subtitle: String?
    var duration: Double?
}

@MainActor
final class CinemaNowPlaying {
    static let shared = CinemaNowPlaying()

    struct TitlePage {
        var name: String?
        var artwork: Data?
        var date = Date()
    }

    private(set) var page: CinemaPageInfo?
    /// The position clock: where it was, when, and whether it has been moving since.
    private var anchor: (position: Double, date: Date, playing: Bool)?
    /// Key art (and names) by Netflix id or image address.
    private var pictures: [String: TitlePage] = [:]
    private var fetching: Set<String> = []
    private var readerTask: Task<Void, Never>?
    private var readerSource: String?
    private var viewing = false
    private var iconCheck: (count: Int, isIcon: Bool)?
    private var cancellables = Set<AnyCancellable>()

    /// A title that moved into the Theater, with what the island showed for it (kept in `pictures`).
    struct Handoff: Equatable {
        /// The title, from the address the Theater opened (see `titleKey`).
        var key: String
        /// The address the site settled on for it, when it rewrote the one the Theater opened.
        var pageKey: String?
        var platform: String
        var opened: Date
    }
    private(set) var handoff: Handoff?
    /// The page (source + title) a browser / web app's picture was last looked up for.
    private var lookedUp: String?
    private var lookupTask: Task<Void, Never>?
    /// A page's poster as the Theater found it on the live page, by the page's title key — so the
    /// same title in a browser shows it too (JioHotstar's public page names none).
    private var posterForPage: [String: String] = [:]
    /// How long after opening a page of the same service still counts as the handed-over title
    /// (sites redirect after loading or signing in).
    nonisolated static let handoffSettle: TimeInterval = 90

    private init() {
        let music = MusicManager.shared
        let sources: [AnyPublisher<Void, Never>] = [
            music.$bundleIdentifier.map { _ in () }.eraseToAnyPublisher(),
            music.$isPlaying.map { _ in () }.eraseToAnyPublisher(),
            // A new title in the same tab (the next episode): look its picture up.
            music.$songTitle.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            LiveVideoManager.shared.$ottPlatform.map { _ in () }.eraseToAnyPublisher(),
            CinemaTheater.shared.$isOpen.map { _ in () }.eraseToAnyPublisher(),
            Defaults.publisher(.cinemaModeEnabled).map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(sources)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] in self?.evaluate() }
            .store(in: &cancellables)
    }

    /// Called at launch so the subscriptions exist before the first video.
    func start() {}

    // MARK: Filling in Now Playing

    /// Every Now Playing update passes through here (MusicManager): fills in what the
    /// service left out with what its page shows.
    func enrich(_ raw: PlaybackState) -> PlaybackState {
        var raw = raw
        if let own = Bundle.main.bundleIdentifier {
            raw.bundleIdentifier = Self.nowPlayingApp(raw.bundleIdentifier, theaterOpen: CinemaTheater.shared.isOpen, own: own)
        }
        guard Defaults[.cinemaModeEnabled], let page, page.source == raw.bundleIdentifier else { return raw }
        var state = raw
        let generic = isGeneric(raw.title, source: raw.bundleIdentifier)
        let picture = page.artworkKey.flatMap { pictures[$0] }
        if generic, let title = page.title ?? picture?.name {
            state.title = title
        } else if !generic {
            state.title = OTTDetector.withoutServiceName(raw.title) // "Prime Video: Jumanji" → "Jumanji"
        }
        if generic || raw.artist.isEmpty {
            state.artist = page.subtitle ?? (generic ? "" : raw.artist)
        }
        // The site icon isn't a picture of the show: use the key art, or the platform tile. A poster
        // handed over with the title (from its app) always wins — the website's own is its logo.
        let handedOver = page.artworkKey?.hasPrefix("handoff:") == true
        if let art = picture?.artwork, handedOver || raw.artwork == nil || isSiteIcon(raw.artwork) {
            state.artwork = art
        } else if isSiteIcon(raw.artwork) {
            state.artwork = nil
        }
        if raw.duration <= 0, let duration = page.duration, duration > 0, anchor != nil {
            let now = Date()
            // Keep the clock in step with play / pause from Now Playing.
            if let a = anchor, a.playing != raw.isPlaying {
                anchor = (clockPosition(at: now) ?? a.position, now, raw.isPlaying)
            }
            state.duration = duration
            state.currentTime = clockPosition(at: now) ?? 0
            state.lastUpdated = now
            state.playbackRate = 1
        }
        return state
    }

    /// The app a Now Playing update belongs to. With "Reuse my browser sign-in" on, the Theater runs on an
    /// in-memory website data store (your browser's sign-in is never written to disk), and WebKit treats
    /// such a session like private browsing: Now Playing then names only WebKit's media process — no app,
    /// no title — so the island lost the Theater's title, time and picture modes. While the Theater is
    /// open, a WebKit player that names no app is the Theater: it's Hoverbird's, as Now Playing says
    /// without reuse. (A player that does name its app — a browser, a web app — is never changed.)
    nonisolated static func nowPlayingApp(_ bundleID: String, theaterOpen: Bool, own: String) -> String {
        let appLessWebKit = bundleID == "com.apple.WebKit.GPU" || bundleID == "com.apple.WebKit.WebContent"
        return theaterOpen && appLessWebKit ? own : bundleID
    }

    /// Lyrics are looked up on the web by title: never for movies and shows.
    func suppressesLyrics(for bundleID: String) -> Bool {
        if bundleID == Bundle.main.bundleIdentifier || page?.source == bundleID { return true }
        if LiveVideoManager.shared.ottPlatform != nil, MusicManager.shared.bundleIdentifier == bundleID { return true }
        let name = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName
        return OTTDetector.platform(forApp: bundleID, appName: name) != nil
    }

    /// The island's ±10 s: move the clock right away (the page confirms on its next read).
    func seeked(by delta: Double) {
        guard let a = anchor else { return }
        let now = Date()
        var position = (clockPosition(at: now) ?? a.position) + delta
        if let duration = page?.duration { position = min(position, duration) }
        anchor = (max(0, position), now, a.playing)
        MusicManager.shared.reapplyLastState()
    }

    /// The Netflix title this app is playing, at your second (for moving it into the Theater).
    func netflixWatchURL(for source: String, position: TimeInterval) -> URL? {
        guard let page, page.source == source, page.artworkKey == page.videoID,
              let id = page.videoID, !id.isEmpty, id.allSatisfy(\.isNumber),
              let url = URL(string: "https://www.netflix.com/watch/\(id)") else { return nil }
        return CinemaTheater.startingAt(url, seconds: position)
    }

    /// The island is open on the player: read more often so it's up to date.
    func setViewing(_ on: Bool) {
        viewing = on
        if on, let source = readerSource {
            readerSource = nil
            startReader(source: source) // reads right away
        }
    }

    // MARK: Sources

    private func evaluate() {
        let music = MusicManager.shared
        let id = music.bundleIdentifier ?? ""
        let own = Bundle.main.bundleIdentifier ?? ""
        if let page, page.source != id {
            self.page = nil
            anchor = nil
        }
        let netflixWeb = LiveVideoManager.shared.ottPlatform?.name == "Netflix"
            && !id.isEmpty && id != own
            && (OTTDetector.isBrowser(id) || id.hasPrefix("com.apple.Safari.WebApp"))
        if netflixWeb, music.hasActiveMedia, Defaults[.cinemaModeEnabled], AXIsProcessTrusted() {
            startReader(source: id)
        } else {
            stopReader()
        }
        // Other services in a browser or web app: the title page's poster.
        let platform = LiveVideoManager.shared.ottPlatform
        if let platform, !netflixWeb, !id.isEmpty, id != own, music.hasActiveMedia, Defaults[.cinemaModeEnabled],
           OTTDetector.isBrowser(id) || id.hasPrefix("com.apple.Safari.WebApp"), AXIsProcessTrusted() {
            lookUpPagePicture(source: id, platform: platform.name, title: music.songTitle)
        } else if lookedUp != nil {
            lookupTask?.cancel()
            lookedUp = nil
        }
    }

    // MARK: Other services' pages

    /// Reads which page the browser shows (its address, through Accessibility) and that page's
    /// poster — once per title.
    private func lookUpPagePicture(source: String, platform: String, title: String) {
        let marker = source + "|" + title
        guard lookedUp != marker else { return }
        lookedUp = marker
        lookupTask?.cancel()
        let domains = OTTDetector.domains(forPlatformNamed: platform)
        guard !domains.isEmpty,
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: source).first?.processIdentifier else { return }
        lookupTask = Task { @MainActor [weak self] in
            // A web view builds its Accessibility tree on the first read: ask again for a moment.
            var url: URL?
            for attempt in 0..<4 {
                if attempt > 0 { try? await Task.sleep(for: .milliseconds(700 * attempt)) }
                guard !Task.isCancelled else { return }
                url = await Task.detached(priority: .utility) { CinemaPicture.webAreaURL(pid: pid, preferring: domains) }.value
                if let url, Self.isServicePage(url, domains: domains) { break }
            }
            if IslandTuning.current.cinemaDebug == true {
                IslandDebugLog.write("cinema-debug.txt", "PAGE lookup \(platform): \(url.map { Self.isServicePage($0, domains: domains) ? "service page" : "other page (\($0.host ?? "-"))" } ?? "no address")")
            }
            guard let self, !Task.isCancelled, let url, Self.isServicePage(url, domains: domains),
                  let key = Self.titleKey(for: url), MusicManager.shared.bundleIdentifier == source else { return }
            let pictureKey = self.posterForPage[key] ?? "page:" + key
            if self.page?.source != source || self.page?.videoID != key || self.page?.artworkKey != pictureKey {
                self.page = CinemaPageInfo(source: source, videoID: key, artworkKey: pictureKey)
                self.anchor = nil
            }
            if pictureKey.hasPrefix("page:") { self.fetchPagePicture(url, key: pictureKey) }
            MusicManager.shared.reapplyLastState()
        }
    }

    /// An https page of the service itself (not a sign-in page elsewhere, nor another site).
    nonisolated static func isServicePage(_ url: URL, domains: [String]) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased(), !host.isEmpty else { return false }
        let hosts = domains.compactMap { $0.split(separator: "/").first.map { String($0).lowercased() } }
        return hosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    private func fetchPagePicture(_ url: URL, key: String) {
        if let known = pictures[key], known.artwork != nil || Date().timeIntervalSince(known.date) < 600 { return }
        guard !fetching.contains(key) else { return }
        fetching.insert(key)
        Task { @MainActor [weak self] in
            let result = await NetflixTitlePage.poster(of: url)
            guard let self else { return }
            self.fetching.remove(key)
            if IslandTuning.current.cinemaDebug == true {
                IslandDebugLog.write("cinema-debug.txt", "PAGE poster \(url.host ?? "-"): \(result == nil ? "page not readable" : "name=\(result?.name != nil) picture=\(result?.artwork?.count ?? 0) bytes")")
            }
            self.remember(result ?? TitlePage(), for: key)
        }
    }

    private func startReader(source: String) {
        guard readerSource != source || readerTask == nil else { return }
        stopReader()
        readerSource = source
        readerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: source).first?.processIdentifier else { return }
                let snapshot = await Task.detached(priority: .utility) { NetflixPageReader.read(pid: pid) }.value
                guard !Task.isCancelled, let self else { return }
                if let snapshot { self.absorb(snapshot, source: source) }
                // Quick while you look at the island; while playing, quick until the time is known
                // (Netflix shows its controls for ~3 s), then slow. A read costs a few ms.
                let interval: Double
                if self.viewing { interval = 1.5 }
                else if !MusicManager.shared.isPlaying { interval = 20 }
                else { interval = self.anchor == nil ? 2.5 : 8 }
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private func stopReader() {
        readerTask?.cancel()
        readerTask = nil
        readerSource = nil
    }

    /// Netflix in a browser or its web app (read through Accessibility).
    private func absorb(_ snapshot: NetflixPageReader.Snapshot, source: String) {
        var info = (page?.source == source ? page : nil) ?? CinemaPageInfo(source: source)
        if let id = snapshot.videoID, id != info.videoID {
            info = CinemaPageInfo(source: source, videoID: id, artworkKey: id) // a new title or the next episode
            anchor = nil
            fetchNetflixTitle(id)
        }
        if !snapshot.titleParts.isEmpty {
            info.title = snapshot.titleParts[0]
            info.subtitle = snapshot.titleParts.count > 1 ? snapshot.titleParts.dropFirst().joined(separator: " · ") : nil
        }
        var synced = false
        if let duration = snapshot.duration { info.duration = duration }
        if let position = snapshot.position {
            anchor = (position, snapshot.date, MusicManager.shared.isPlaying)
            synced = true
        }
        let changed = info != page
        page = info
        if changed || synced { MusicManager.shared.reapplyLastState() }
    }

    /// The Theater's page (its JSON from CinemaTheater's page check).
    func theaterPage(_ json: [String: Any]) {
        let own = Bundle.main.bundleIdentifier ?? ""
        var info = (page?.source == own ? page : nil) ?? CinemaPageInfo(source: own)
        let url = (json["u"] as? String).flatMap(URL.init(string:))
        let isNetflix = url?.host?.hasSuffix("netflix.com") == true
        var id = (json["id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if id == nil, isNetflix, let url { id = NetflixPageReader.videoID(in: url) }
        let pageKey = id ?? url.map { ($0.host ?? "") + $0.path }
        if pageKey != info.videoID {
            info = CinemaPageInfo(source: own, videoID: pageKey)
            anchor = nil
            if isNetflix, let id {
                info.artworkKey = id
                fetchNetflixTitle(id)
            }
        }
        if let parts = json["t"] as? [String], let first = parts.first, !first.isEmpty {
            info.title = first
            info.subtitle = parts.count > 1 ? parts.dropFirst().joined(separator: " · ") : nil
        } else if let title = json["mt"] as? String, !title.isEmpty {
            info.title = OTTDetector.withoutServiceName(title)
            info.subtitle = (json["ma"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        } else if !isNetflix, let title = json["dt"] as? String, !title.isEmpty, !OTTDetector.isServiceName(title) {
            info.title = OTTDetector.withoutServiceName(title)
        }
        // The title moved here from an app or a tab: the poster it showed there (Prime Video's
        // website names none — its app does). Netflix finds its own key art.
        let handed = isNetflix ? nil : handoffPicture(for: url)
        if let handed, info.title == nil, let name = pictures[handed]?.name { info.title = name }
        if let handed, pictures[handed]?.artwork != nil {
            info.artworkKey = handed
        } else if !isNetflix, let art = json["art"] as? String, let artURL = URL(string: art), artURL.scheme == "https" {
            info.artworkKey = "url:" + art
            fetchImage(artURL, key: "url:" + art)
            // The same title in a browser later shows this poster too.
            if let url, let key = Self.titleKey(for: url) {
                posterForPage[key] = "url:" + art
                if posterForPage.count > 40, let any = posterForPage.keys.first(where: { $0 != key }) { posterForPage[any] = nil }
            }
        }
        if let duration = json["d"] as? Double, duration.isFinite, duration >= 30 { info.duration = duration }
        if let position = json["p"] as? Double, position.isFinite {
            anchor = (max(0, position), Date(), !((json["paused"] as? Bool) ?? false))
        }
        page = info
        MusicManager.shared.reapplyLastState()
    }

    func theaterClosed() {
        handoff = nil
        if page?.source == Bundle.main.bundleIdentifier {
            page = nil
            anchor = nil
        }
    }

    // MARK: Moving a title into the Theater

    /// The title at `url` is moving into the Theater: keep the picture and name the island shows
    /// for it now, for the Theater's page of that title.
    func handOff(to url: URL, title: String, artwork: Data?) {
        handoff = nil
        guard let key = Self.titleKey(for: url) else { return }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let usableName = name.isEmpty || OTTDetector.isServiceName(name) ? nil : OTTDetector.withoutServiceName(name)
        let picture = artwork.flatMap { isSiteIcon($0) ? nil : $0 }
        guard picture != nil || usableName != nil else { return }
        handoff = Handoff(key: key, pageKey: nil, platform: CinemaTheater.platform(for: url).name, opened: Date())
        remember(TitlePage(name: usableName, artwork: picture), for: "handoff:" + key)
    }

    /// Which title an address shows: Prime Video's title id wherever it appears, Netflix's video id,
    /// else the page itself (host and path — not the time or other query parts).
    nonisolated static func titleKey(for url: URL) -> String? {
        let text = url.absoluteString
        if let range = text.range(of: #"amzn1\.dv\.gti\.[0-9A-Za-z-]+"#, options: .regularExpression) {
            return String(text[range]).lowercased()
        }
        if url.host?.lowercased().hasSuffix("netflix.com") == true, let id = NetflixPageReader.videoID(in: url) {
            return "netflix:" + id
        }
        if url.isFileURL { return url.path }
        guard let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        return host + url.path
    }

    /// The handed-over picture's key when the Theater's page shows the handed-over title.
    private func handoffPicture(for url: URL?) -> String? {
        guard let current = handoff, let url, let matched = Self.match(current, page: url, at: Date()) else { return nil }
        handoff = matched
        return "handoff:" + matched.key
    }

    /// Whether the Theater's page `url` shows the handed-over title (nil: another title). The site
    /// may move the title to an address of its own soon after opening (a redirect after loading or
    /// signing in): the first page of the same service then becomes its address too.
    nonisolated static func match(_ handoff: Handoff, page url: URL, at now: Date) -> Handoff? {
        guard let key = titleKey(for: url) else { return nil }
        if key == handoff.key || key == handoff.pageKey { return handoff }
        guard handoff.pageKey == nil, now.timeIntervalSince(handoff.opened) < handoffSettle,
              CinemaTheater.platform(for: url).name == handoff.platform else { return nil }
        var adopted = handoff
        adopted.pageKey = key
        return adopted
    }

    // MARK: Helpers

    private func clockPosition(at date: Date) -> Double? {
        guard let a = anchor else { return nil }
        var position = a.position + (a.playing ? max(0, date.timeIntervalSince(a.date)) : 0)
        if let duration = page?.duration { position = min(position, duration) }
        return max(0, position)
    }

    /// "Netflix", "Prime Video", the web app's own name: not the name of a show.
    private func isGeneric(_ title: String, source: String) -> Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t.isEmpty || OTTDetector.isServiceName(t) { return true }
        if let name = LiveVideoManager.shared.ottPlatform?.name.lowercased(), t == name { return true }
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: source).first?.localizedName?.lowercased()
        return t == app
    }

    /// A website's own icon rather than a picture of the show: small, or a square logo — Netflix
    /// sends its 64 × 64 favicon, Prime Video's website its 152 and 196 px home-screen icons.
    /// Posters and stills are never that small and square.
    nonisolated static func isSiteIconSize(width: Int, height: Int) -> Bool {
        let longest = max(width, height)
        return longest <= 128 || (width == height && longest <= 256)
    }

    /// A site icon (Netflix sends a 64 × 64 favicon as "artwork").
    private func isSiteIcon(_ data: Data?) -> Bool {
        guard let data else { return false }
        if let check = iconCheck, check.count == data.count { return check.isIcon }
        var icon = false
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            let width = (props[kCGImagePropertyPixelWidth] as? Int) ?? 0
            let height = (props[kCGImagePropertyPixelHeight] as? Int) ?? 0
            icon = Self.isSiteIconSize(width: width, height: height)
        }
        iconCheck = (data.count, icon)
        return icon
    }

    private func fetchNetflixTitle(_ id: String) {
        if let known = pictures[id], known.artwork != nil || Date().timeIntervalSince(known.date) < 600 { return }
        guard !fetching.contains(id) else { return }
        fetching.insert(id)
        Task { @MainActor [weak self] in
            let result = await NetflixTitlePage.load(id: id)
            guard let self else { return }
            self.fetching.remove(id)
            self.remember(result ?? TitlePage(), for: id)
        }
    }

    private func fetchImage(_ url: URL, key: String) {
        if let known = pictures[key], known.artwork != nil || Date().timeIntervalSince(known.date) < 600 { return }
        guard !fetching.contains(key) else { return }
        fetching.insert(key)
        Task { @MainActor [weak self] in
            let data = await CinemaArtwork.download(url)
            guard let self else { return }
            self.fetching.remove(key)
            self.remember(TitlePage(name: nil, artwork: data), for: key)
        }
    }

    private func remember(_ picture: TitlePage, for key: String) {
        pictures[key] = picture
        if pictures.count > 40, let oldest = pictures.min(by: { $0.value.date < $1.value.date })?.key {
            pictures[oldest] = nil
        }
        if page?.artworkKey == key { MusicManager.shared.reapplyLastState() }
    }
}

// MARK: - Netflix's player, read through Accessibility

enum NetflixPageReader {
    struct Snapshot: Sendable {
        var videoID: String?
        /// ["Stranger Things", "E3", "The Case of the Missing Lifeguard"] / ["A Movie"]
        var titleParts: [String] = []
        var position: Double?
        var duration: Double?
        var date = Date()
    }

    /// "https://www.netflix.com/watch/80077209?trackId=…" → "80077209"
    nonisolated static func videoID(in url: URL) -> String? {
        let parts = url.path.split(separator: "/").map(String.init)
        guard let index = parts.firstIndex(of: "watch"), index + 1 < parts.count else { return nil }
        let id = parts[index + 1]
        return !id.isEmpty && id.allSatisfy(\.isNumber) ? id : nil
    }

    /// Off the main thread. Netflix's seek bar and title are only in the page while its
    /// controls show; otherwise this returns just the title id.
    nonisolated static func read(pid: pid_t) -> Snapshot? {
        // Never our own process: WebKit's views may only be read on the main thread.
        guard AXIsProcessTrusted(), pid != getpid() else { return nil }
        let app = AX.app(pid: pid)
        var windows: [AXUIElement] = []
        for name in [kAXFocusedWindowAttribute as String, kAXMainWindowAttribute as String] {
            if let value = AX.attribute(app, name), CFGetTypeID(value) == AXUIElementGetTypeID() {
                windows.append(value as! AXUIElement)
            }
        }
        for window in AX.elements(app, kAXWindowsAttribute as String) where !windows.contains(where: { CFEqual($0, window) }) {
            windows.append(window)
        }
        let deadline = Date().addingTimeInterval(0.8)
        for window in windows.prefix(8) {
            guard let (area, url) = playerArea(in: window, deadline: deadline) else { continue }
            return readPlayer(area, url: url, deadline: deadline)
        }
        return nil
    }

    /// The web page showing netflix.com/watch/… in this window.
    nonisolated private static func playerArea(in window: AXUIElement, deadline: Date) -> (AXUIElement, URL)? {
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var index = 0
        while index < queue.count, index < 120, Date() < deadline {
            let (element, depth) = queue[index]
            index += 1
            if AX.role(element) == "AXWebArea" {
                var url: URL?
                if let value = AX.attribute(element, "AXURL") {
                    url = (value as? URL) ?? (value as? String).flatMap(URL.init(string:))
                }
                if let url, url.host?.hasSuffix("netflix.com") == true, videoID(in: url) != nil { return (element, url) }
                continue
            }
            if depth < 8 { queue += AX.children(element).map { ($0, depth + 1) } }
        }
        return nil
    }

    nonisolated private static func readPlayer(_ area: AXUIElement, url: URL, deadline: Date) -> Snapshot {
        var snapshot = Snapshot(videoID: videoID(in: url))
        var texts: [(String, [AXUIElement])] = []
        var sliders: [(value: Double, max: Double, desc: String?, path: [AXUIElement])] = []
        var visited = 0
        func walk(_ element: AXUIElement, _ path: [AXUIElement]) {
            guard visited < 600, Date() < deadline else { return }
            visited += 1
            switch AX.role(element) ?? "" {
            case "AXStaticText":
                if let value = AX.string(element, kAXValueAttribute as String) { texts.append((value, path)) }
                return
            case "AXSlider":
                if let value = number(AX.attribute(element, kAXValueAttribute as String)),
                   let max = number(AX.attribute(element, kAXMaxValueAttribute as String)), max > 0 {
                    sliders.append((value, max, AX.string(element, "AXValueDescription"), path))
                }
                return
            case "AXButton", "AXImage", "AXLink", "AXTextField":
                return
            case "AXGroup":
                // Subtitles aren't titles.
                if let classes = AX.attribute(element, "AXDOMClassList") as? [String],
                   classes.contains(where: { $0.hasPrefix("player-timedtext") }) { return }
            default:
                break
            }
            let next = path + [element]
            for child in AX.children(element) { walk(child, next) }
        }
        walk(area, [])
        snapshot.date = Date()

        // The seek bar: the slider with the longest range (the volume slider is short).
        guard let seek = sliders.max(by: { $0.max < $1.max }) else { return snapshot }
        let (position, duration) = seconds(value: seek.value, max: seek.max, desc: seek.desc)
        if duration >= 30, duration <= 36_000 {
            snapshot.duration = duration
            snapshot.position = min(max(0, position), duration)
        }
        // The title sits in the same control bar as the seek bar (the bar holds the seek row).
        if seek.path.count >= 2 {
            let bar = seek.path[seek.path.count - 2]
            for (text, path) in texts where path.contains(where: { CFEqual($0, bar) }) {
                let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty, !isTime(t), !snapshot.titleParts.contains(t), snapshot.titleParts.count < 4 else { continue }
                snapshot.titleParts.append(t)
            }
        }
        return snapshot
    }

    nonisolated private static func number(_ value: CFTypeRef?) -> Double? {
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }

    /// Netflix's seek bar counts milliseconds ("4667676", described as "4667 of 8712").
    nonisolated static func seconds(value: Double, max: Double, desc: String?) -> (Double, Double) {
        if let desc {
            let numbers = desc.split(whereSeparator: { !$0.isNumber }).compactMap { Double($0) }
            if numbers.count >= 2 {
                if abs(numbers[1] - max / 1000) <= 2 { return (value / 1000, max / 1000) }
                if abs(numbers[1] - max) <= 2 { return (value, max) }
            }
        }
        return max > 36_000 ? (value / 1000, max / 1000) : (value, max)
    }

    /// "1:07:25", "42:10", "-3:05"
    nonisolated static func isTime(_ text: String) -> Bool {
        let body = text.hasPrefix("-") ? String(text.dropFirst()) : text
        guard body.contains(":"), body.count <= 9 else { return false }
        return body.allSatisfy { $0.isNumber || $0 == ":" }
    }
}

// MARK: - Key art

enum NetflixTitlePage {
    /// No cookies, no cache on disk: the request carries nothing about you.
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()

    /// The title's public page (an episode's id leads to its show) → name + key art.
    static func load(id: String) async -> CinemaNowPlaying.TitlePage? {
        guard !id.isEmpty, id.allSatisfy(\.isNumber), let url = URL(string: "https://www.netflix.com/title/\(id)") else { return nil }
        var request = URLRequest(url: url)
        request.setValue(CinemaTheater.safariUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            // og:title and og:image are in the first few KB of a 1 MB page.
            var head = Data()
            head.reserveCapacity(32_768)
            for try await byte in bytes {
                head.append(byte)
                if head.count >= 65_536 { break }
                if head.count % 2048 == 0, let text = String(data: head, encoding: .utf8), hasCompleteHead(text) {
                    break
                }
            }
            guard let text = String(data: head, encoding: .utf8) ?? String(data: head, encoding: .isoLatin1) else { return nil }
            let name = meta("og:title", in: text).map(cleanTitle)
            var artwork: Data?
            if let image = meta("og:image", in: text).flatMap(URL.init(string:)), isNetflixImage(image) {
                artwork = await CinemaArtwork.download(image)
            }
            return CinemaNowPlaying.TitlePage(name: name, artwork: artwork)
        } catch {
            return nil
        }
    }

    /// Any service's title page (the address the browser shows): its name and poster from og:title
    /// and og:image, which sit near the top. Without cookies; at most the first ~96 KB are read.
    static func poster(of url: URL) async -> CinemaNowPlaying.TitlePage? {
        guard url.scheme == "https" else { return nil }
        var request = URLRequest(url: url)
        request.setValue(CinemaTheater.safariUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            var head = Data()
            head.reserveCapacity(65_536)
            for try await byte in bytes {
                head.append(byte)
                if head.count >= 98_304 { break }
                if head.count % 4096 == 0, let text = String(data: head, encoding: .utf8), text.contains("og:image"),
                   meta("og:image", in: text) != nil {
                    break
                }
            }
            guard let text = String(data: head, encoding: .utf8) ?? String(data: head, encoding: .isoLatin1) else { return nil }
            let name = meta("og:title", in: text).map(cleanTitle).map { OTTDetector.withoutServiceName($0) }
            var artwork: Data?
            if let image = meta("og:image", in: text).flatMap(URL.init(string:)), image.scheme == "https" {
                artwork = await CinemaArtwork.download(image)
            }
            return CinemaNowPlaying.TitlePage(name: name, artwork: artwork)
        } catch {
            return nil
        }
    }

    private static func isNetflixImage(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host else { return false }
        return ["nflxso.net", "nflximg.net", "nflxext.com", "netflix.com"].contains { host.hasSuffix($0) }
    }

    /// Enough of the page is in to stop reading: both tags can be read whole. Their names alone aren't
    /// enough — a tag cut off at a 2 KB boundary has no picture address yet, and the island then showed
    /// the Netflix tile instead of the title's poster (whenever og:image happened to straddle one).
    static func hasCompleteHead(_ html: String) -> Bool {
        html.contains("og:image") && html.contains("og:title")
            && meta("og:image", in: html) != nil && meta("og:title", in: html) != nil
    }

    /// <meta … property="og:image" content="…">
    private static func meta(_ property: String, in html: String) -> String? {
        for pattern in ["property=\"\(property)\"[^>]*?content=\"([^\"]+)\"", "content=\"([^\"]+)\"[^>]*?property=\"\(property)\""] {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               let range = Range(match.range(at: 1), in: html) {
                return decodeEntities(String(html[range]))
            }
        }
        return nil
    }

    /// "Watch Stranger Things | Netflix Official Site" → "Stranger Things"
    static func cleanTitle(_ raw: String) -> String {
        var name = raw
        if let bar = name.range(of: " | ") { name = String(name[..<bar.lowerBound]) }
        if name.hasPrefix("Watch ") { name.removeFirst(6) }
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ text: String) -> String {
        var out = text
        for (entity, char) in [("&amp;", "&"), ("&quot;", "\""), ("&#x27;", "'"), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">")] {
            out = out.replacingOccurrences(of: entity, with: char)
        }
        return out
    }
}

enum CinemaArtwork {
    /// Downloads a picture and keeps it small (480 px on the long side, JPEG).
    static func download(_ url: URL) async -> Data? {
        guard url.scheme == "https",
              let (data, response) = try? await NetflixTitlePage.session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 8_000_000 else { return nil }
        return await Task.detached(priority: .utility) { shrink(data) }.value
    }

    nonisolated static func shrink(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 480,
                  kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? out as Data : nil
    }
}
