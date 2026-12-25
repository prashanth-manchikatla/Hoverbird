//
//  CinemaTheater.swift
//  Hoverbird
//
//  Full-screen streaming at the MacBook's own shape — 1.54:1 on the 13" Air (2560 × 1664).
//
//  macOS always puts full-screen apps (Safari, Safari web apps, Prime Video) BELOW the
//  notch, in a 16:10 area. Like VLC's non-native full screen, the Theater is Hoverbird's
//  own borderless window over the whole display — the strip beside the notch included —
//  with the menu bar and Dock hidden and the service's website inside. Netflix and Prime
//  Video play there with FairPlay, the same DRM Safari uses. You sign in once; the sign-in
//  stays in Hoverbird's own website data (Settings › Cinema can remove it).
//
//  Fit / Fill / Stretch then work against the full 1.54:1 screen. With Fill or Stretch
//  the notch sits over the top edge of the picture, as in VLC.
//
//  Nothing runs until you open it; closing it tears the web view down.
//
//  Keys: Esc or ⌘W leave · A changes the picture (Fit, Fill, Smart, Stretch — like VLC) ·
//  ⌘[ back · ⌘] forward · ⌘R reload. Everything else goes to the player (space, ← →, M…).
//  A small note under the notch says which picture mode is on and what it trims.
//
//  Once a second the Theater reads the page (title, episode, position, length) for the
//  island's player — macOS Now Playing only hears "Netflix" from Netflix.
//

import AppKit
import Combine
import Defaults
import WebKit

extension Defaults.Keys {
    /// The Netflix profile the Theater uses (picked for you on "Who's watching?").
    static let theaterNetflixProfile = Key<String>("theaterNetflixProfile", default: "")
    /// The Theater's website data was reset once for its own WebCrypto key (TheaterCryptoKey).
    static let theaterOwnCryptoKey = Key<Bool>("theaterOwnCryptoKey", default: false)
    /// Watching an OTT in Safari: move that Safari tab off the movie while the Theater plays it, so
    /// only one copy plays; put the tab back when the Theater closes.
    static let theaterMoveSafariTab = Key<Bool>("theaterMoveSafariTab", default: true)
}

/// Sites keep encryption keys in their page database (Netflix keeps its playback security keys
/// there), and WebKit locks them with a "WebCrypto master key". By default WebKit stores that
/// key in the login Keychain, tied to this exact build of Hoverbird — after every update macOS
/// asked for the login password each time the page touched a key, over and over. The Theater
/// gives WebKit its own key instead: 32 random bytes in Application Support/Hoverbird/Theater,
/// readable only by you, next to the website data it protects. The Keychain is never used.
enum TheaterCryptoKey {
    static let key: Data = {
        let folder = IslandPaths.appSupportPath.appendingPathComponent("Theater", isDirectory: true)
        let url = folder.appendingPathComponent("webcrypto.key")
        if let data = try? Data(contentsOf: url), data.count == 32 { return data }
        var bytes = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            var generator = SystemRandomNumberGenerator()
            bytes = bytes.map { _ in UInt8.random(in: 0...255, using: &generator) }
        }
        let data = Data(bytes)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        // If it can't be saved, this session still works (its pages just start fresh next time).
        FileManager.default.createFile(atPath: url.path, contents: data, attributes: [.posixPermissions: 0o600])
        return data
    }()
}

/// Borderless windows can't become key by default; the Theater needs the keyboard.
final class TheaterWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class CinemaTheater: NSObject, ObservableObject {
    static let shared = CinemaTheater()

    @Published private(set) var isOpen = false
    /// Playing in the small floating window, not the full screen.
    @Published private(set) var isPiP = false
    /// The service on screen (from the address), shown in the island.
    @Published private(set) var platform: OTTPlatform?

    private var window: TheaterWindow?
    private var webView: WKWebView?
    private var container: TheaterContainer?
    private var pipWindow: TheaterPiPWindow?
    private var pipContainer: TheaterPiPContainer?
    private var note: TheaterNote?
    private var pageTimer: Timer?
    /// What the note last described.
    private var notedPicture: String?
    /// From the last page check: a video is on the page, and you're typing in a field.
    private var pageHasVideo = false
    private var pageTyping = false
    /// Moved here from something that was playing: start the feature once it's ready.
    private var resumeOnLoad = false
    private var resumeUntil = Date.distantPast
    /// Moved here at this second, from a page that can't start there by its address (JioHotstar…):
    /// the feature is put there once it's loaded. A few tries, in case the player first jumps to its
    /// own "continue watching" spot.
    private var resumePosition: TimeInterval?
    private var resumeSeeks = 0
    private var resumeSeekedAt = Date.distantPast
    /// The sign-in tip was shown for this page.
    private var notedSignIn: String?
    /// The way out (Exit / Minimize) beside the notch: shown when the Theater opens and whenever you move
    /// the pointer, use the trackpad or press a key; it fades away while you watch.
    private var controlBar: TheaterControlBar?
    /// Movement, trackpad gestures, clicks and keys that bring the Exit / Minimize buttons back.
    private var activityMonitor: Any?
    private var lastEscape = Date.distantPast
    /// What you opened (Netflix's "Who's watching?" can send you Home instead).
    private var intendedURL: URL?
    /// Reloads after the page's renderer crashed (TheaterPolicy caps them).
    private var crashReloads = TheaterPolicy.CrashReloads()
    /// Your last real click in the Theater: a page can call `link.click()`, but it can't fake this.
    private var lastClick = Date.distantPast
    private var clickMonitor: Any?
    /// Pages opened in your browser (TheaterPolicy caps how fast, so a page can't flood it).
    private var outsideOpens = TheaterPolicy.OutsideOpens()
    private var profilePickedAt = Date.distantPast
    /// A sign-in was on screen: once it's done, go on to what you opened (one time).
    private var signInSeen = false
    private var returnedAfterSignIn = false
    /// This open's navigation: a sign-in read that finishes after a newer open is dropped.
    private var currentLoadToken = UUID()
    /// The browser you were watching in — whose sign-in the Theater reuses.
    private var sourceBundleID: String?
    /// What moved in (the app or tab, the title, the second): leaving hands the spot back to it.
    private var handIn: TheaterHandback.HandIn?
    /// Set by openForCurrentSource, taken by open(url:) (any other open has nothing to hand back).
    private var pendingHandIn: TheaterHandback.HandIn?
    /// Where the film was at the last page check (for the hand-back if the page can't answer).
    private var lastSpot: TheaterHandback.Spot?
    /// Starts the next episode when the service lands on it and waits (TheaterContinuity).
    private var nextEpisode = TheaterNextEpisode()
    /// Set by openForCurrentSource before it works out the address, read by open(url:).
    private var pendingSourceBundleID: String?
    /// This Theater session is using your browser's sign-in (no separate login happened).
    @Published private(set) var reusedSafariSignIn = false
    private var keyMonitor: Any?
    /// Esc from anywhere while the Theater is what you see (another app may hold the keyboard).
    private var globalKeyMonitor: Any?
    /// A click on Leave Theater that macOS gave to another app (its menu bar owns the top strip).
    private var globalClickMonitor: Any?
    private var activeObserver: Any?
    private var resignObserver: Any?
    /// When the Space last changed (a swipe, Ctrl ←/→, Mission Control): tells leaving for another
    /// Space apart from macOS merely revealing a full-screen app's menu bar.
    private var spaceObserver: Any?
    private var lastSpaceChange = Date.distantPast
    /// The last time the Theater took the keyboard back after a menu-bar reveal (see holdThroughMenuBarPeek).
    private var peekReclaimedAt = Date.distantPast
    /// Waits for the pointer to come down off the menu bar before taking the keyboard back.
    private var peekPollTimer: Timer?
    private var previousApp: NSRunningApplication?
    /// The Safari tab moved off the movie for a single playback (put back when the Theater closes).
    private var savedSafariTab: SafariControl.MovedTab?
    /// Brings the film back to the full Theater when you switch back to the OTT in its own app.
    private var sourceReturnObserver: Any?
    /// Pulls the mini player off the pinned overlay space the instant the screen locks, and puts it
    /// back only on a CGSession-confirmed unlock — so the film is never shown on the lock screen.
    /// IslandLockScreen is the truth (a spoofed "unlocked" can't move it), which is why there's no
    /// com.apple.screenIsUnlocked observer here any more.
    private var lockCancellable: AnyCancellable?
    /// Fast user switching and display sleep (NSWorkspace) — hide the mini while another session or a
    /// dark display is composited over this one, restore it after.
    private var protectedStateObservers: [NSObjectProtocol] = []
    /// The screensaver starting / stopping (DistributedNotificationCenter) — same hide/restore.
    private var screensaverObservers: [NSObjectProtocol] = []
    /// The screen is locked — never pin a movie onto the SkyLight overlay space while it is.
    private static var screenLocked = false

    /// Above the menu bar: at normal level macOS covers the strip beside the notch with black
    /// (as in normal full screen). The island (mainMenu + 3) stays above the Theater.
    private static let theaterLevel = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)

    private override init() {}

    // MARK: Open / close

    /// Moves what's playing (Safari tab, Netflix web app, Prime Video app…) into the Theater.
    func openForCurrentSource() {
        cineLog("openForCurrentSource called")
        let music = MusicManager.shared
        let id = music.bundleIdentifier ?? ""
        // Apple TV+ is excluded — Hoverbird's full screen works for every OTT except Apple TV+.
        if id.lowercased() == "com.apple.tv" || LiveVideoManager.shared.ottPlatform?.name == "Apple TV" { return }
        // The browser you're watching in, so the Theater reuses that browser's sign-in.
        pendingSourceBundleID = id.isEmpty ? nil : id
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.processIdentifier
        // Apps have no address to hand over; Prime Video's app names the title it plays, and its
        // website resumes that title at a given second (the same link its own "Resume" uses).
        // Where you are, so the Theater carries on from the same second (0 = unknown).
        let position = music.songDuration > 0 ? music.estimatedPlaybackPosition() : 0
        let wasPlaying = music.isPlaying
        // What the island shows for it now — the Theater's page keeps that picture and name.
        let shownTitle = music.songTitle
        let shownArtwork = music.currentArtworkData
        let fallback = Self.appTitleURL(bundleID: id, contentID: music.contentID, position: position)
            ?? OTTDetector.homeURL(forPlatformNamed: LiveVideoManager.shared.ottPlatform?.name)
        // Netflix: the title Hoverbird already follows (its id + your second) — no need to read the
        // web app's address, which a full-screen web app on another Space doesn't always give.
        let known = CinemaNowPlaying.shared.netflixWatchURL(for: id, position: position)
        // The service's own tab (a JioHotstar tab even when another Safari window is in front).
        let domains = OTTDetector.domains(forPlatformNamed: LiveVideoManager.shared.ottPlatform?.name)
        // Pause the OTT in its own app/tab so it never plays in parallel with the Theater — only one
        // of them runs at a time. (Resumed when you close the mini player.)
        if !id.isEmpty { music.pause() }
        Task.detached(priority: .userInitiated) {
            // Browsers and web apps show the page's address through Accessibility. A web view that
            // nothing has read through Accessibility yet may build that tree only on the first read:
            // ask once more before falling back to the service's home page.
            var address = pid.flatMap { CinemaPicture.webAreaURL(pid: $0, preferring: domains) }
            if address == nil, known == nil, let pid {
                try? await Task.sleep(for: .milliseconds(400))
                address = CinemaPicture.webAreaURL(pid: pid, preferring: domains)
            }
            let page = address.map(Self.withoutSignInMark)
            let url = known ?? page.map { Self.startingAt($0, seconds: position) } ?? fallback
            await MainActor.run {
                guard let url else {
                    CinemaPicture.shared.theaterFailed("Couldn't find the page to open in the Theater")
                    return
                }
                CinemaNowPlaying.shared.handOff(to: url, title: shownTitle, artwork: shownArtwork)
                let theater = CinemaTheater.shared
                // Leaving hands the spot back to this app or tab (TheaterHandback).
                theater.pendingHandIn = id.isEmpty ? nil
                    : TheaterHandback.HandIn(bundleID: id, titleKey: CinemaNowPlaying.titleKey(for: url), position: position,
                                             service: OTTDetector.platform(inText: url.absoluteString)?.name)
                theater.resumeOnLoad = wasPlaying
                theater.resumeUntil = Date().addingTimeInterval(60)
                // Pages that can't be told the second in their address (JioHotstar…) are moved there.
                theater.resumePosition = position >= 5 && !Self.startsAtTime(url) ? position : nil
                theater.resumeSeeks = 0
                theater.open(url: url)
            }
        }
    }

    /// The address says where to start (Netflix's and Prime Video's `t=`).
    nonisolated static func startsAtTime(_ url: URL) -> Bool {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains { $0.name == "t" } == true
    }

    /// A sign-in box left open in the address (JioHotstar's `#mp-login`) isn't part of the page.
    nonisolated static func withoutSignInMark(_ url: URL) -> URL {
        guard let fragment = url.fragment, fragment.lowercased().contains("login"),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.fragment = nil
        return components.url ?? url
    }

    func open(url: URL) {
        cineLog("open(url host:\(url.host ?? "?")) called")
        // Apple TV+ keeps its own full screen — never move it into the Theater.
        if Self.platform(for: url).name == "Apple TV" { return }
        // Pages saved before the Theater had its own WebCrypto key (see TheaterCryptoKey) hold
        // keys locked with the old Keychain one: clear them once — sign-ins (cookies) stay.
        if !Defaults[.theaterOwnCryptoKey] {
            Task { @MainActor in
                await WKWebsiteDataStore.default().removeData(ofTypes: [WKWebsiteDataTypeIndexedDBDatabases],
                                                              modifiedSince: .distantPast)
                Defaults[.theaterOwnCryptoKey] = true
                self.open(url: url)
            }
            return
        }
        // The Theater is for the whole screen: Fit at 100 % (the same picture, with bars, as normal
        // full screen) starts as Smart, your whole-screen default. A or the island switch back.
        if Defaults[.cinemaPictureMode] == .fit, Defaults[.cinemaZoom] <= 1.001 {
            Defaults[.cinemaPictureMode] = .smart
        }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != Bundle.main.bundleIdentifier { previousApp = front }
        platform = Self.platform(for: url)
        intendedURL = url
        notedPicture = nil
        notedSignIn = nil
        signInSeen = false
        returnedAfterSignIn = false
        currentLoadToken = UUID()
        sourceBundleID = pendingSourceBundleID
        pendingSourceBundleID = nil
        // Only a film moved here from an app or tab has somewhere to go back to.
        handIn = pendingHandIn
        pendingHandIn = nil
        lastSpot = nil
        nextEpisode.reset()
        TheaterSignIns.shared.start()
        moveSafariTabOffIfNeeded(for: url)
        if let webView {
            // Opened again while the film floats in the mini player: the one web view lives in that
            // window, so bring it back to the full screen first — showing the Theater without it left
            // an empty black screen over everything, with the mini still on top.
            if isPiP { expandFromPiP() }
            load(url, in: webView)
            show()
            return
        }

        let screen = Self.targetScreen()
        let config = WKWebViewConfiguration()
        // Sign-ins copied from your browser stay in memory (a non-persistent store): they're never
        // written to Hoverbird's website data, which other apps could read. Without reuse, the Theater
        // keeps its own sign-ins like a browser does (Settings › Cinema › Sign out of all).
        config.websiteDataStore = Defaults[.theaterReuseSafariSignIn] ? .nonPersistent() : .default()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsAirPlayForMediaPlayback = true
        let web = WKWebView(frame: NSRect(origin: .zero, size: screen.frame.size), configuration: config)
        web.customUserAgent = Self.safariUserAgent
        web.navigationDelegate = self
        web.uiDelegate = self
        web.underPageBackgroundColor = .black
        web.allowsBackForwardNavigationGestures = true
        web.autoresizingMask = [.width, .height]
        Self.disableOcclusionDetection(web)
        installPictureScript(in: web)

        // The whole display, the strip beside the notch included (borderless windows aren't
        // pushed below the menu bar).
        let window = TheaterWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.setFrame(screen.frame, display: false)
        window.backgroundColor = .black
        window.isOpaque = true
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.title = "Hoverbird Theater"
        // The page, with the picture-mode note on top of it.
        let container = TheaterContainer(frame: NSRect(origin: .zero, size: screen.frame.size))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        web.frame = container.bounds
        container.addSubview(web)
        let note = TheaterNote()
        container.addSubview(note)
        let bar = TheaterControlBar()
        bar.onExit = { CinemaTheater.shared.close() }
        bar.onMinimize = { CinemaTheater.shared.minimizeToPiP() }
        container.addSubview(bar)
        container.onMouseMove = { CinemaTheater.shared.controlBar?.wake() }
        window.contentView = container
        controlBar = bar
        self.window = window
        self.container = container
        webView = web
        self.note = note
        isOpen = true
        load(url, in: web)
        installMonitors()
        // Title, time and picture for the island (cheap: one small script a second).
        pageTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { CinemaTheater.shared.checkPage() }
        }
        show()
    }

    /// Leaves the Theater. `carryOn` (the mini player's Close): the film carries on playing in the
    /// app you moved it from. Otherwise (Exit, Esc, ⌘W) that app stays paused, as it always has.
    /// Either way that app is first moved to the episode and second the Theater stopped at
    /// (TheaterHandback), so pressing Play there carries on from the Theater, not from before it.
    func close(carryOn: Bool = false) {
        cineLog("close called (carryOn: \(carryOn))")
        guard isOpen else { return }
        let handIn = self.handIn
        let lastSpot = self.lastSpot
        let pageURL = webView?.url
        let savedTab = savedSafariTab
        self.handIn = nil
        self.lastSpot = nil
        nextEpisode.reset()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let globalKeyMonitor { NSEvent.removeMonitor(globalKeyMonitor) }
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        if let activityMonitor { NSEvent.removeMonitor(activityMonitor) }
        globalKeyMonitor = nil
        globalClickMonitor = nil
        clickMonitor = nil
        activityMonitor = nil
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        if let sourceReturnObserver { NSWorkspace.shared.notificationCenter.removeObserver(sourceReturnObserver) }
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        peekPollTimer?.invalidate()
        peekPollTimer = nil
        lockCancellable?.cancel()
        let ws = NSWorkspace.shared.notificationCenter
        protectedStateObservers.forEach { ws.removeObserver($0) }
        let dnc = DistributedNotificationCenter.default()
        screensaverObservers.forEach { dnc.removeObserver($0) }
        keyMonitor = nil
        activeObserver = nil
        resignObserver = nil
        sourceReturnObserver = nil
        spaceObserver = nil
        lockCancellable = nil
        protectedStateObservers.removeAll()
        screensaverObservers.removeAll()
        pageTimer?.invalidate()
        pageTimer = nil
        note = nil
        notedPicture = nil
        pageHasVideo = false
        pageTyping = false
        resumeOnLoad = false
        resumePosition = nil
        notedSignIn = nil
        reusedSafariSignIn = false
        currentLoadToken = UUID()
        controlBar = nil
        TheaterSignIns.shared.stop()
        NSApp.presentationOptions = []
        // The page: pause it through the service's own player first, so the service saves where you
        // stopped (tearing the player down at once could lose the last minutes, and with them an
        // episode counted as watched), and read that spot for the hand-back. Then navigate to a
        // blank page — a streaming page holds ~0.5 GB and keeps running its timers — and release
        // the web view once the blank load has taken, so the memory and the CPU go away.
        let dying = webView
        dying?.navigationDelegate = nil
        dying?.uiDelegate = nil
        window?.orderOut(nil)
        window?.contentView = nil
        window?.close()
        window = nil
        container = nil
        pinMini(false)
        pipWindow?.orderOut(nil)
        pipWindow?.contentView = nil
        pipWindow?.close()
        pipWindow = nil
        pipContainer = nil
        isPiP = false
        webView = nil
        isOpen = false
        platform = nil
        savedSafariTab = nil
        CinemaPicture.shared.theaterClosed()
        CinemaNowPlaying.shared.theaterClosed()
        previousApp?.activate()
        previousApp = nil
        Task { @MainActor in
            let final = await Self.pauseAndRead(dying, page: pageURL)
            let spot = final ?? lastSpot
            if let handIn {
                let plan = TheaterHandback.plan(handIn: handIn, spot: spot, at: Date())
                let playing = carryOn
                CinemaTheater.shared.cineLog("hand back: plan=\(Self.describe(plan)) read=\(final != nil) playing=\(playing)")
                CinemaTheater.shared.handBack(plan, to: handIn, playing: playing, savedTab: savedTab)
            } else if let savedTab {
                DispatchQueue.global(qos: .userInitiated).async { SafariControl.restore(savedTab) }
            }
            // Give the service a moment to save the spot (its player reports the pause at once).
            try? await Task.sleep(for: .seconds(1.2))
            dying?.stopLoading()
            dying?.loadHTMLString("", baseURL: nil)
            // Keep the web view alive just long enough for the blank navigation to replace the page,
            // then let it go — its web content process exits instead of lingering.
            try? await Task.sleep(for: .milliseconds(400))
            dying?.removeFromSuperview()
            _ = dying  // released here
            IslandMemory.trimSoon()
        }
    }

    // MARK: Handing the film back

    /// Pauses the page's film (Netflix's player when it's there, else every video) and says where it
    /// was: its episode, second, length and whether it was playing. nil if the page doesn't answer.
    private static func pauseAndRead(_ web: WKWebView?, page: URL?) async -> TheaterHandback.Spot? {
        guard let web else { return nil }
        let text: String = await withCheckedContinuation { continuation in
            let once = ResumeOnce(continuation)
            web.evaluateJavaScript(pauseAndReadScript) { value, _ in once.resume((value as? String) ?? "") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { once.resume("") }
        }
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let position = json["p"] as? Double, position.isFinite else { return nil }
        var id = (json["id"] as? String).flatMap { TheaterHandback.isNetflixID($0) ? $0 : nil }
        if id == nil, let page, page.host?.hasSuffix("netflix.com") == true { id = NetflixPageReader.videoID(in: page) }
        let duration = (json["d"] as? Double).flatMap { $0.isFinite ? $0 : nil } ?? 0
        return TheaterHandback.Spot(page: page, netflixID: id, position: position, duration: duration,
                                    playing: (json["playing"] as? Bool) ?? false, at: Date())
    }

    /// The longest-running video is the film (not a trailer or an ad); with the window gone, its
    /// size may read as 0, so the longest one wins then.
    private static let pauseAndReadScript = """
    (function(){var o={};try{var api=window.netflix&&netflix.appContext&&netflix.appContext.state&&netflix.appContext.state.playerApp&&netflix.appContext.state.playerApp.getAPI();\
    var vp=api&&api.videoPlayer;if(vp){var ids=vp.getAllPlayerSessionIds();if(ids&&ids.length){var p=vp.getVideoPlayerBySessionId(ids[ids.length-1]);\
    if(p){var ct=p.getCurrentTime(),du=p.getDuration();if(isFinite(ct))o.p=ct/1000;if(isFinite(du)&&du>0)o.d=du/1000;o.playing=!p.isPaused();\
    var m=p.getMovieId&&p.getMovieId();if(m)o.id=String(m);try{p.pause();}catch(e){}}}}}catch(e){}\
    var mv=null,mq=-1;document.querySelectorAll('video').forEach(function(x){if(!(x.videoWidth>0)||(isFinite(x.duration)&&x.duration<240))return;\
    var r=x.getBoundingClientRect(),q=r.width*r.height*1e6+(isFinite(x.duration)?x.duration:0);if(q>mq){mq=q;mv=x;}});\
    if(mv){if(o.p==null&&isFinite(mv.currentTime))o.p=mv.currentTime;if(o.d==null&&isFinite(mv.duration))o.d=mv.duration;if(o.playing==null)o.playing=!mv.paused;}\
    document.querySelectorAll('video,audio').forEach(function(x){try{x.pause();}catch(e){}});return JSON.stringify(o);})()
    """

    nonisolated static func describe(_ plan: TheaterHandback.Plan) -> String {
        switch plan {
        case .nothing: return "nothing"
        case .open(let url): return "open \(url.host ?? "-") t=\(TheaterHandback.time(in: url).map { String(Int($0)) } ?? "-")"
        case .restoreTab(let url): return "tab \(url.host ?? "-") t=\(TheaterHandback.time(in: url).map { String(Int($0)) } ?? "-")"
        case .seek(let t): return "seek \(Int(t))"
        case .leave: return "leave"
        }
    }

    /// Tells the app or tab the film came from where the Theater stopped, then leaves it playing or
    /// paused as asked.
    private func handBack(_ plan: TheaterHandback.Plan, to handIn: TheaterHandback.HandIn, playing: Bool,
                          savedTab: SafariControl.MovedTab?) {
        let source = handIn.bundleID
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: source).first
        switch plan {
        case .restoreTab(let url):
            guard let savedTab else { return }
            DispatchQueue.global(qos: .userInitiated).async { SafariControl.restore(savedTab, to: url) }
            followSource(source, playing: playing, reloaded: true)
        case .open(let url):
            // Never relaunch an app you quit meanwhile. The web app loads the address in its own
            // window (it doesn't open a second one), in the background.
            if let savedTab { DispatchQueue.global(qos: .userInitiated).async { SafariControl.restore(savedTab) } }
            guard let appURL = app?.bundleURL else { return }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: configuration) { _, _ in }
            followSource(source, playing: playing, reloaded: true)
        case .seek(let position):
            if let savedTab { DispatchQueue.global(qos: .userInitiated).async { SafariControl.restore(savedTab) } }
            guard app != nil else { return }
            followSource(source, playing: playing, reloaded: false, seekTo: position)
        case .nothing:
            if let savedTab { DispatchQueue.global(qos: .userInitiated).async { SafariControl.restore(savedTab) } }
            guard app != nil, playing else { return }
            followSource(source, playing: true, reloaded: false)
        case .leave:
            // That app is on an older title: starting it would replay that one.
            if let savedTab { DispatchQueue.global(qos: .userInitiated).async { SafariControl.restore(savedTab) } }
        }
    }

    /// Once the source is what Now Playing follows again: move it to `seekTo`, then play it or keep it
    /// paused. A page that was just reloaded may start by itself (paused again if it shouldn't play)
    /// or wait on its Play button (pressed if it should). Commands go only to that app — never to
    /// whatever else Now Playing might follow.
    private func followSource(_ source: String, playing want: Bool, reloaded: Bool, seekTo: TimeInterval? = nil) {
        Task { @MainActor in
            let start = Date()
            // The Theater's own player leaves Now Playing ~2 s after closing; a reloaded page needs longer.
            let limit: TimeInterval = reloaded ? 12 : 8
            var seeked = seekTo == nil
            var plays = 0
            var pressed = false
            var paused = false
            // Hoverbird's own record of Now Playing can lag behind, and a command sent while nothing is
            // in macOS Now Playing makes macOS open Music: each command goes once a fresh read shows the source.
            let there: () async -> Bool = { await MusicManager.shared.nowPlayingAppNow() == source }
            try? await Task.sleep(for: .seconds(reloaded ? 2.5 : 0.3))
            while Date().timeIntervalSince(start) < limit {
                let music = MusicManager.shared
                let ours = music.bundleIdentifier == source
                if ours, !seeked, let seekTo, await there() {
                    music.seekDirectly(to: seekTo)
                    seeked = true
                    try? await Task.sleep(for: .seconds(1.5))
                    // A WebKit player ignores it (Safari web apps get a link instead): say so in the log.
                    let landed = abs(MusicManager.shared.estimatedPlaybackPosition() - seekTo) < 4
                    CinemaTheater.shared.cineLog("hand back seek \(Int(seekTo)) landed=\(landed)")
                    continue
                }
                if want {
                    if ours, music.isPlaying { break }
                    if ours, plays < 2, await there() {
                        music.play()
                        plays += 1
                    } else if reloaded, !pressed, Date().timeIntervalSince(start) >= 5,
                              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: source).first?.processIdentifier {
                        pressed = await Task.detached(priority: .userInitiated) { CinemaControls.pressPlayButton(pid: pid) }.value
                    }
                } else {
                    if ours, music.isPlaying, !paused, await there() {
                        music.pause()
                        paused = true
                    }
                    if !reloaded && seeked { break }
                }
                try? await Task.sleep(for: .seconds(1.2))
            }
            CinemaTheater.shared.cineLog("hand back done: source playing=\(MusicManager.shared.bundleIdentifier == source && MusicManager.shared.isPlaying) plays=\(plays) pressed=\(pressed) paused=\(paused)")
        }
    }

    // MARK: Picture-in-picture

    /// Diagnostic trace of the mini-player lifecycle (gated by cinemaDebug), to find why the mini
    /// player vanishes on app/window switches.
    func cineLog(_ msg: String) {
        guard IslandTuning.current.cinemaDebug == true else { return }
        let p = pipWindow
        IslandDebugLog.write("cinema-debug.txt",
            "PIP \(msg) | isPiP=\(isPiP) isOpen=\(isOpen) appActive=\(NSApp.isActive) " +
            "pipVisible=\(p?.isVisible ?? false) pipOcc=\(p?.occlusionState.contains(.visible) ?? false) " +
            "pipSpace=\(p?.isOnActiveSpace ?? false) pipLevel=\(p?.level.rawValue ?? -999)")
    }

    /// One playback: if you're watching this in Safari, move that Safari tab off the movie so it
    /// isn't playing in parallel with the Theater (put back by restoreSafariTab() on close). Only
    /// the real Safari browser (a Safari web app has no tab to move).
    private func moveSafariTabOffIfNeeded(for url: URL) {
        guard Defaults[.theaterMoveSafariTab], savedSafariTab == nil,
              sourceBundleID == "com.apple.Safari", let host = url.host, !host.isEmpty else { return }
        let platform = Self.platform(for: url)
        var domains = [host]
        domains += OTTDetector.domains(forPlatformNamed: platform.name).map { String($0.split(separator: "/").first ?? "") }
        let park = OTTDetector.homeURL(forPlatformNamed: platform.name)?.absoluteString ?? "https://\(host)"
        let token = currentLoadToken
        DispatchQueue.global(qos: .userInitiated).async {
            let moved = SafariControl.moveTabOff(domains: domains, parkURL: park)
            Task { @MainActor in
                let theater = CinemaTheater.shared
                // A newer open replaced this one while we talked to Safari: undo, don't keep it.
                guard theater.isOpen, theater.currentLoadToken == token, theater.savedSafariTab == nil else {
                    if let moved { DispatchQueue.global(qos: .utility).async { SafariControl.restore(moved) } }
                    return
                }
                theater.savedSafariTab = moved
                theater.cineLog("safari tab moved off = \(moved != nil)")
            }
        }
    }

    /// Pins the mini player to the SCREEN across every Space — like the notch and macOS's native
    /// Picture-in-Picture — by delegating it to CinemaMiniSpace's own SkyLight overlay space, so a
    /// three-finger Space swipe no longer slides it. (The old `.canJoinAllSpaces` put it ON every
    /// Space, which is exactly why it rode along the swipe: it was drawn on each Space.) That overlay
    /// space sits at absolute level 50 — above the user's Spaces and full-screen apps, but BELOW the
    /// lock screen (300) and the macOS password dialog (200), so those always cover it. On top of
    /// that we refuse to pin at all while the screen is locked, and the lock sink below pulls it off
    /// the instant the screen locks — a film must never appear on the lock screen.
    private func pinMini(_ pin: Bool) {
        guard let pip = pipWindow else { return }
        if pin {
            // Belt and braces over the level-50 space: never delegate a film onto the overlay space
            // while the screen is locked. IslandLockScreen is the CGSession truth; a spoofed unlock
            // can't get past screenIsLockedNow().
            guard !Self.screenLocked, !IslandLockScreen.screenIsLockedNow() else { return }
            CinemaMiniSpace.pin(pip)
        } else {
            CinemaMiniSpace.unpin(pip)
        }
    }

    /// After you move or resize the mini (drag, tuck, peek, resize): moving a window makes macOS put it
    /// on the current Space — it would then slide away with that Space on the next three-finger swipe
    /// — so pin it back to the screen. Same guards as ever (never while locked: see pinMini).
    func repinMini() {
        guard isPiP, pipWindow?.isVisible == true else { return }
        pinMini(true)
    }

    /// Hide the mini and take it off the overlay space whenever the display enters a state where its
    /// content shouldn't be composited for this user: the lock screen, a sleeping display, the
    /// screensaver, or another user's session (fast user switching). Each has a matching restore.
    private func hideMiniForProtectedState() {
        guard isPiP else { return }
        pinMini(false)
        pipWindow?.orderOut(nil)
    }

    /// Bring the mini back after a protected state ends — but never while the screen is still locked.
    /// CGSession is the truth, so a spoofed "unlocked" / "screensaver stopped" can't force it on.
    private func restoreMiniAfterProtectedState() {
        guard isPiP, !IslandLockScreen.screenIsLockedNow(), let pip = pipWindow else { return }
        pip.orderFrontRegardless()
        pinMini(true)
    }

    /// Leaves the full screen into a small floating window that keeps playing (an OTT film). The
    /// same web view moves across, so playback never stops.
    func minimizeToPiP(activating: Bool = true) {
        cineLog("minimizeToPiP(activating:\(activating)) called")
        guard isOpen, !isPiP, let webView, let screen = window?.screen ?? NSScreen.main else { return }
        // The mini player keeps the Theater's shape, so the mirror has no black bars — it's exactly
        // the full screen, shrunk.
        let fullSize = webView.bounds.size
        let aspect = fullSize.height > 1 ? fullSize.width / fullSize.height : 16.0 / 9.0
        let width: CGFloat = 400
        let size = NSSize(width: width, height: (width / aspect).rounded())
        let visible = screen.visibleFrame
        // Bottom-right by default, like the iPhone.
        let frame = NSRect(x: visible.maxX - size.width - 24, y: visible.minY + 24, width: size.width, height: size.height)
        let pip: TheaterPiPWindow
        let host: TheaterPiPContainer
        if let existing = pipWindow, let existingHost = pipContainer {
            pip = existing; host = existingHost
            // Back again: keep the size you last resized it to, but start untucked in the usual
            // bottom-right corner (a tuck from last time would otherwise leave stale state behind).
            let kept = existing.frame.size
            let keptSize = NSSize(width: min(kept.width, visible.width - 48), height: min(kept.height, visible.height - 48))
            host.resetPlacement()
            pip.setFrame(NSRect(x: visible.maxX - keptSize.width - 24, y: visible.minY + 24,
                                width: keptSize.width, height: keptSize.height), display: false)
        } else {
            // TheaterPiPWindow is a BoringNotchSkyLightWindow: its init applies the island's floating
            // utility-panel recipe (clear background, level mainMenu+3, hide-from-recording support),
            // but it drops the inherited .canJoinAllSpaces — that drew the window on every Space, so a
            // three-finger swipe slid it along. Instead CinemaMiniSpace (pinMini below) delegates it to
            // its own SkyLight overlay space, fixed to the SCREEN across Spaces like macOS's native
            // PiP. We just add the mini player's shadow and keep it from hiding when Hoverbird isn't
            // the active app.
            pip = TheaterPiPWindow(contentRect: frame,
                                   styleMask: [.borderless, .nonactivatingPanel, .utilityWindow, .hudWindow],
                                   backing: .buffered, defer: false)
            pip.hasShadow = true
            pip.becomesKeyOnlyIfNeeded = true
            pip.hidesOnDeactivate = false
            host = TheaterPiPContainer(frame: NSRect(origin: .zero, size: size))
            host.onExpand = { CinemaTheater.shared.expandFromPiP() }
            host.onClose = { CinemaTheater.shared.closeFromPiP() }
            host.onPlayPause = { CinemaTheater.shared.togglePlayPause() }
            host.onSeek = { CinemaTheater.shared.seekPage(by: $0) }
            host.onMute = { CinemaTheater.shared.toggleMute() }
            host.onMoved = { CinemaTheater.shared.repinMini() }
            pip.contentView = host
            pipWindow = pip
            pipContainer = host
        }
        // Move the one live web view into the floating window at its FULL size, scaled to fit — so
        // the mini player mirrors the full screen exactly instead of re-rendering the site small.
        webView.removeFromSuperview()
        host.embed(webView, fullSize: fullSize)
        isPiP = true
        // Show the mini player first, then drop the full screen — the web view is never in a hidden
        // window, so the film never blinks or pauses on the way across. When the mini player appears
        // because you switched to another app, float it WITHOUT pulling focus back to Hoverbird, so
        // the app you switched to keeps the keyboard.
        if activating {
            pip.makeKeyAndOrderFront(nil)
            pip.makeFirstResponder(webView)
        } else {
            pip.orderFrontRegardless()
        }
        window?.orderOut(nil)
        NSApp.presentationOptions = []
        // Pin it to the screen across all Spaces (SkyLight overlay), like the notch and macOS's
        // native PiP — so a three-finger Space swipe no longer slides it.
        pinMini(true)
    }

    /// Back to the full 1.54:1 screen — the same web view, never reloaded.
    func expandFromPiP() {
        cineLog("expandFromPiP called")
        guard isOpen, isPiP, let webView, let container else { return }
        webView.removeFromSuperview()
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
        // Behind the note and the controls.
        container.addSubview(webView, positioned: .below, relativeTo: container.subviews.first)
        isPiP = false
        // Unpin from the Spaces overlay, cover the screen again, then hide the mini player.
        pinMini(false)
        show()
        pipWindow?.orderOut(nil)
        reapplyPicture(mode: Defaults[.cinemaPictureMode], after: 0.35)
    }

    /// Closes the floating window but lets the film carry on where you were watching it — in the app
    /// you moved it from, at the episode and second the mini player had reached.
    func closeFromPiP() {
        let source = previousApp
        close(carryOn: true)
        source?.activate()
    }

    /// Play ⇄ pause the film from the mini player (Netflix's own API when it's there, else the video).
    func togglePlayPause() {
        webView?.evaluateJavaScript(Self.togglePlayScript, completionHandler: nil)
    }

    /// 10 s back or forward from the mini player.
    func seekPage(by seconds: Double) {
        webView?.evaluateJavaScript(Self.seekScript(to: seconds, relative: true), completionHandler: nil)
    }

    /// Mute ⇄ unmute the film from the mini player. Netflix routes audio through its own player, so
    /// toggle its volume (remembering the old level) AND the <video>.muted flag. Other OTTs use the
    /// <video> element — but many also keep their OWN mute state behind their own Mute/Unmute button
    /// (JioHotstar does), so we press that button too; see toggleMuteScript.
    func toggleMute() {
        webView?.evaluateJavaScript(Self.toggleMuteScript, completionHandler: nil)
    }

    // Netflix: unchanged — its player's volume decides and is toggled (remembered), plus the flag.
    // Everyone else: one desired state from the feature video (muted, or a volume of 0 — some players
    // mute that way), then (1) press the site's own "Mute"/"Unmute" button when it has one, so the
    // player's own state agrees with ours — JioHotstar keeps its own mute state, and when only the
    // <video> was flipped its control kept saying "Unmute" — and (2) set the video itself either way
    // (sites without such a button, or whose button only moves the volume). Muting quiets every
    // video; unmuting brings back only the feature (a muted background preview stays muted), lifting
    // a volume of 0 back up.
    private static let toggleMuteScript = """
    (function(){try{var api=window.netflix&&netflix.appContext&&netflix.appContext.state&&netflix.appContext.state.playerApp&&netflix.appContext.state.playerApp.getAPI();\
    var vp=api&&api.videoPlayer;if(vp){var ids=vp.getAllPlayerSessionIds();if(ids&&ids.length){var p=vp.getVideoPlayerBySessionId(ids[ids.length-1]);\
    if(p&&p.getVolume){var v=p.getVolume();var mute=v>0;if(mute){window.__hbVol=v;p.setVolume(0);}else{p.setVolume(window.__hbVol||1);}\
    document.querySelectorAll('video').forEach(function(x){x.muted=mute;});return mute?'muted':'on';}}}}catch(e){}\
    var vids=[].slice.call(document.querySelectorAll('video'));var mv=null,mq=0;\
    vids.forEach(function(x){var r=x.getBoundingClientRect(),q=r.width*r.height;if(x.videoWidth>0&&!(isFinite(x.duration)&&x.duration<240)&&q>mq){mq=q;mv=x;}});\
    if(!mv){vids.forEach(function(x){var r=x.getBoundingClientRect(),q=r.width*r.height;if(q>mq){mq=q;mv=x;}});}\
    if(!mv)return 'none';var mute=!(mv.muted||mv.volume===0),want=mute?'mute':'unmute',site=null;\
    [].slice.call(document.querySelectorAll('button[aria-label],[role=button][aria-label]')).some(function(b){\
    if((b.getAttribute('aria-label')||'').trim().toLowerCase()===want){site=b;return true;}return false;});\
    if(site){try{site.click();}catch(e){}}\
    if(mute){vids.forEach(function(x){x.muted=true;});}else{mv.muted=false;if(mv.volume===0)mv.volume=1;}\
    return (mute?'muted':'on')+(site?'+site':'');})()
    """

    private static let togglePlayScript = """
    (function(){try{var vp=netflix.appContext.state.playerApp.getAPI().videoPlayer,ids=vp.getAllPlayerSessionIds();\
    if(ids&&ids.length){var p=vp.getVideoPlayerBySessionId(ids[ids.length-1]);if(p.isPaused())p.play();else p.pause();return 'nf';}}catch(e){}\
    var mv=null,ma=0;document.querySelectorAll('video').forEach(function(x){var r=x.getBoundingClientRect(),q=r.width*r.height;\
    if(x.videoWidth>0&&!(isFinite(x.duration)&&x.duration<240)&&q>ma){ma=q;mv=x;}});\
    if(mv){if(mv.paused){var pr=mv.play();if(pr&&pr.catch)pr.catch(function(){});}else mv.pause();return mv.paused?'paused':'playing';}return 'none';})()
    """

    private func reapplyPicture(mode: CinemaPictureMode, after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            MainActor.assumeIsolated {
                guard CinemaTheater.shared.isOpen else { return }
                let js = CinemaPicture.pageScript(mode: mode, zoom: Defaults[.cinemaZoom])
                CinemaTheater.shared.webView?.evaluateJavaScript(js, completionHandler: nil)
            }
        }
    }

    // MARK: Used by the island

    /// Gives the page the keyboard (the island's own panel may have taken it).
    func focusPage() {
        guard let webView else { return }
        if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
        let host = isPiP ? pipWindow : window
        host?.makeKeyAndOrderFront(nil)
        host?.makeFirstResponder(webView)
    }

    /// Runs JavaScript in the page; the result as text ("" if none).
    func evaluate(_ js: String) async -> String {
        guard let webView else { return "" }
        return await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(js) { value, error in
                if let error { continuation.resume(returning: "error: \(error.localizedDescription)") }
                else { continuation.resume(returning: (value as? String) ?? (value.map { "\($0)" } ?? "")) }
            }
        }
    }

    /// A picture mode was applied in the page: say so under the notch when it's new.
    func pictureApplied(_ result: String) {
        CinemaPicture.shared.theaterApplied(result)
        guard let picture = CinemaPicture.describe(result), let note, let screen = window?.screen ?? NSScreen.main else { return }
        // Keyed on what the page actually applied (a page check can still report the last mode).
        let key = picture.title + "|" + picture.detail
        guard key != notedPicture else { return }
        notedPicture = key
        note.show(title: picture.title, detail: picture.detail + " · A changes it", belowTop: screen.safeAreaInsets.top + 14)
    }

    /// Once a second: what's playing (for the island) and what the picture script did.
    private func checkPage() {
        guard isOpen, let webView else { return }
        webView.evaluateJavaScript(Self.pageInfoScript) { value, _ in
            MainActor.assumeIsolated {
                let theater = CinemaTheater.shared
                guard theater.isOpen, let text = value as? String, let data = text.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
                theater.pageHasVideo = (json["hasVideo"] as? Bool) ?? false
                theater.pageTyping = (json["typing"] as? Bool) ?? false
                theater.resumeIfNeeded(json)
                theater.tipIfSigningIn(json)
                theater.returnAfterSignIn(json)
                theater.handleProfileGate(json)
                if let picture = json["pic"] as? String, !picture.isEmpty, !["novideo", "notfull", "nosize"].contains(picture) {
                    theater.pictureApplied(picture)
                }
                // Keep the mini player's play/pause and progress line in step with the page.
                if theater.isPiP, let host = theater.pipContainer {
                    let paused = (json["paused"] as? Bool) ?? false
                    let muted = (json["muted"] as? Bool) ?? false
                    let position = (json["p"] as? Double) ?? 0
                    let duration = (json["d"] as? Double) ?? 0
                    host.update(playing: !paused, muted: muted, position: position, duration: duration)
                }
                theater.recordSpot(json)
                theater.startNextEpisodeIfNeeded(json)
                CinemaNowPlaying.shared.theaterPage(json)
            }
        }
    }

    /// Where the film is now (for the hand-back when you leave).
    private func recordSpot(_ json: [String: Any]) {
        guard let position = json["p"] as? Double, position.isFinite else { return }
        let page = webView?.url
        var id = (json["id"] as? String).flatMap { TheaterHandback.isNetflixID($0) ? $0 : nil }
        if id == nil, let page, page.host?.hasSuffix("netflix.com") == true { id = NetflixPageReader.videoID(in: page) }
        let duration = (json["d"] as? Double).flatMap { $0.isFinite ? $0 : nil } ?? 0
        lastSpot = TheaterHandback.Spot(page: page, netflixID: id, position: position, duration: duration,
                                        playing: !((json["paused"] as? Bool) ?? true), at: Date())
    }

    /// An episode played to its end and the service landed on the next one, paused: start it.
    private func startNextEpisodeIfNeeded(_ json: [String: Any]) {
        let page = webView?.url
        var id = (json["id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if id == nil, let page, page.host?.hasSuffix("netflix.com") == true { id = NetflixPageReader.videoID(in: page) }
        guard let key = id ?? page.flatMap(CinemaNowPlaying.titleKey(for:)) else { return }
        let show = (json["t"] as? [String]).flatMap { $0.count > 1 ? $0.first : nil }
        let reading = TheaterNextEpisode.Reading(
            key: key, position: (json["p"] as? Double).flatMap { $0.isFinite ? $0 : nil },
            duration: (json["d"] as? Double).flatMap { $0.isFinite ? $0 : nil },
            paused: json["paused"] as? Bool, ready: ((json["mvr"] as? Int) ?? 0) >= 3 || json["id"] != nil && (json["d"] as? Double ?? 0) > 0,
            show: show, asking: (json["ask"] as? Bool) ?? false, at: Date())
        let armedBefore = nextEpisode.isArmed
        let action = nextEpisode.step(reading)
        if nextEpisode.isArmed != armedBefore { cineLog("next episode: \(nextEpisode.isArmed ? "landed on the next one — watching" : "done")") }
        guard action == .play, let webView else { return }
        cineLog("next episode: it waits paused → start it")
        webView.evaluateJavaScript(Self.playScript, completionHandler: nil)
    }

    /// After a move: put the feature at the second you were at (pages that can't be told in their
    /// address), then start it as soon as it's ready if it was playing (pages opened by an app
    /// don't start by themselves — Netflix and JioHotstar show a play button).
    private func resumeIfNeeded(_ json: [String: Any]) {
        guard resumeOnLoad || resumePosition != nil else { return }
        // Signing in to a service for the first time: carry on once you're in.
        if (json["login"] as? Bool) == true { resumeUntil = max(resumeUntil, Date().addingTimeInterval(90)) }
        guard Date() < resumeUntil else {
            resumeOnLoad = false
            resumePosition = nil
            return
        }
        guard let ready = json["mvr"] as? Int else { return }
        if let target = resumePosition {
            // The feature (not a trailer or an ad) has loaded enough to know its length.
            guard ready >= 1, let duration = json["mvd"] as? Double, duration >= 240 else { return }
            let now = (json["mvt"] as? Double) ?? 0
            // There (allowing for what played since the last jump), or tried enough: done.
            let drift = resumeSeeks == 0 ? 8 : 8 + max(0, Date().timeIntervalSince(resumeSeekedAt))
            if abs(now - target) <= drift || resumeSeeks >= 3 || target >= duration - 10 {
                resumePosition = nil
            } else {
                guard Date().timeIntervalSince(resumeSeekedAt) >= 2 else { return }
                resumeSeeks += 1
                resumeSeekedAt = Date()
                webView?.evaluateJavaScript(Self.seekScript(to: target), completionHandler: nil)
                return // started on a later check, once the new spot has loaded
            }
        }
        guard resumeOnLoad, ready >= 3 else { return }
        resumeOnLoad = false
        guard (json["mvp"] as? Bool) == true else { return } // already playing
        webView?.evaluateJavaScript(Self.playScript, completionHandler: nil)
    }

    /// Moves the feature (the longest-running video on the page, not a trailer or an ad) to `seconds`
    /// — an absolute position, or (relative) a step from where it is now.
    private static func seekScript(to seconds: TimeInterval, relative: Bool = false) -> String {
        """
        (function(t,rel){var mv=null,ma=0;document.querySelectorAll('video').forEach(function(x){var r=x.getBoundingClientRect(),q=r.width*r.height;\
        if(x.videoWidth>0&&isFinite(x.duration)&&x.duration>=240&&q>ma){ma=q;mv=x;}});\
        if(!mv)return 'none';var d=mv.duration||0,target=rel?mv.currentTime+t:t;\
        mv.currentTime=Math.max(0,Math.min(target,d-2));return 'moved';})(\(Int(seconds)),\(relative))
        """
    }

    /// Netflix's "Who's watching?" (every new session): pick your profile for you — the one you
    /// use in the Theater, else the account's own (first, never a kids profile) — and go on to what
    /// you were opening.
    private func handleProfileGate(_ json: [String: Any]) {
        if let profile = json["nfp"] as? String, !profile.isEmpty, Defaults[.theaterNetflixProfile] != profile {
            Defaults[.theaterNetflixProfile] = profile
        }
        guard (json["gate"] as? Bool) == true, Date().timeIntervalSince(profilePickedAt) > 3, let webView else { return }
        profilePickedAt = Date()
        let wanted = Defaults[.theaterNetflixProfile].filter { $0.isLetter || $0.isNumber }
        webView.evaluateJavaScript(Self.pickProfileScript.replacingOccurrences(of: "__WANTED__", with: wanted)) { _, _ in
            MainActor.assumeIsolated {
                // Netflix shows Home after the profile; carry on to the title you were opening.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    MainActor.assumeIsolated {
                        let theater = CinemaTheater.shared
                        guard theater.isOpen, let intended = theater.intendedURL, intended.path.contains("/watch/"),
                              let web = theater.webView, web.url?.path.contains("/watch/") != true else { return }
                        web.load(URLRequest(url: intended))
                    }
                }
            }
        }
    }

    private static let pickProfileScript = #"""
    (function(want){var tiles=[].slice.call(document.querySelectorAll('button[data-uia^="profile-selector+tile-"]'));if(!tiles.length)return 'none';
    var id=function(b){return (b.getAttribute('data-uia')||'').replace('profile-selector+tile-','');};
    var pick=want?tiles.filter(function(b){return id(b)===want;})[0]:null;
    if(!pick)pick=tiles.filter(function(b){return !/\b(kids|children|child)\b/i.test(b.innerText||'');})[0]||tiles[0];
    pick.click();return 'picked '+id(pick);})('__WANTED__')
    """#

    /// Signed in on the way to a title (the first time a service opens here): if the site then
    /// shows another page — its home — carry on to the title you were moving here, once.
    /// Netflix's own way (profile, then Home) is handled by handleProfileGate.
    private func returnAfterSignIn(_ json: [String: Any]) {
        if (json["login"] as? Bool) == true {
            signInSeen = true
            return
        }
        guard signInSeen, !returnedAfterSignIn, let intended = intendedURL, intended.path.contains("/watch") || intended.path.contains("/detail/"),
              intended.host?.hasSuffix("netflix.com") != true,
              let current = (json["u"] as? String).flatMap(URL.init(string:)), let webView else { return }
        // Still choosing a profile: wait for it.
        if (json["gate"] as? Bool) == true || current.path.lowercased().contains("profile") { return }
        signInSeen = false
        guard current.path != intended.path else { return }
        returnedAfterSignIn = true
        webView.load(URLRequest(url: intended))
    }

    /// On a sign-in page: one note with the page's address (the Theater has no address bar). The
    /// address comes from the web view, never from the page's own script, which could lie about it.
    private func tipIfSigningIn(_ json: [String: Any]) {
        guard (json["login"] as? Bool) == true, let url = webView?.url,
              notedSignIn != url.path, let note, let screen = window?.screen ?? NSScreen.main else { return }
        notedSignIn = url.path
        if Self.platform(for: url).name == "JioHotstar" {
            // JioHotstar signs in with a code: your phone's app (already signed in) approves it.
            note.show(title: "Sign in once — scan the QR code with your iPhone's Camera",
                      detail: "Your JioHotstar app approves it, no OTP needed · \(url.host ?? "this page")",
                      belowTop: screen.safeAreaInsets.top + 14, seconds: 9)
            return
        }
        let text = TheaterPolicy.signInNote(for: url)
        note.show(title: text.title, detail: text.detail, belowTop: screen.safeAreaInsets.top + 14, seconds: 8)
    }

    /// TheaterPolicy's answer for a navigation. A link you really clicked (not one a script clicked)
    /// to another site opens in your browser — a few at most, however often a page asks.
    private func policy(for action: WKNavigationAction, mainFrame: Bool) -> WKNavigationActionPolicy {
        let url = action.request.url
        let clicked = action.navigationType == .linkActivated && Date().timeIntervalSince(lastClick) < 1
        switch TheaterPolicy.decide(url, mainFrame: mainFrame, clicked: clicked, opened: intendedURL) {
        case .allow:
            return .allow
        case .openOutside:
            if let url, outsideOpens.mayOpen() {
                NSWorkspace.shared.open(url)
                if let note, let screen = window?.screen ?? NSScreen.main {
                    note.show(title: "Opened in your browser", detail: url.host ?? url.absoluteString,
                              belowTop: screen.safeAreaInsets.top + 14, seconds: 3)
                }
            }
            return .cancel
        case .block:
            if mainFrame, let host = url?.host, let note, let screen = window?.screen ?? NSScreen.main {
                note.show(title: "Stayed in the Theater", detail: "\(host) isn't part of this service",
                          belowTop: screen.safeAreaInsets.top + 14, seconds: 3)
            }
            return .cancel
        }
    }

    /// Netflix's player API when it's there (keeps its controls in step), else the feature's video.
    private static let playScript = """
    (function(){try{var vp=netflix.appContext.state.playerApp.getAPI().videoPlayer,ids=vp.getAllPlayerSessionIds();\
    if(ids&&ids.length){vp.getVideoPlayerBySessionId(ids[ids.length-1]).play();return 'netflix';}}catch(e){}\
    var mv=null,ma=0;document.querySelectorAll('video').forEach(function(x){var r=x.getBoundingClientRect(),q=r.width*r.height;\
    if(x.videoWidth>0&&!(isFinite(x.duration)&&x.duration<240)&&q>ma){ma=q;mv=x;}});\
    if(mv){var p=mv.play();if(p&&p.catch)p.catch(function(){});return 'video';}return 'none';})()
    """

    /// Netflix pages start where you are with ?t=<seconds> (verified); other pages as they are.
    nonisolated static func startingAt(_ url: URL, seconds: TimeInterval) -> URL {
        guard seconds >= 5, url.host?.hasSuffix("netflix.com") == true, url.path.contains("/watch/"),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var items = (components.queryItems ?? []).filter { $0.name != "t" }
        items.append(URLQueryItem(name: "t", value: String(Int(seconds))))
        components.queryItems = items
        return components.url ?? url
    }

    /// Reads the page: Netflix's player (position, length, paused, title id), the title in its
    /// controls (remembered while they're hidden), or what other sites tell Now Playing.
    private static let pageInfoScript = """
    (function(){var o={u:location.href},c=window.__hbInfo||(window.__hbInfo={});\
    try{var api=window.netflix&&netflix.appContext&&netflix.appContext.state&&netflix.appContext.state.playerApp&&netflix.appContext.state.playerApp.getAPI();\
    var vp=api&&api.videoPlayer;if(vp){var ids=vp.getAllPlayerSessionIds();if(ids&&ids.length){var p=vp.getVideoPlayerBySessionId(ids[ids.length-1]);\
    if(p){var ct=p.getCurrentTime(),du=p.getDuration();if(isFinite(ct))o.p=ct/1000;if(isFinite(du)&&du>0)o.d=du/1000;o.paused=!!p.isPaused();\
    var m=p.getMovieId&&p.getMovieId();if(m)o.id=String(m);}}}}catch(e){}\
    var sl=null,mx=0;document.querySelectorAll('[role="slider"]').forEach(function(e){var x=+e.getAttribute('aria-valuemax');if(x>mx){mx=x;sl=e;}});\
    if(sl&&o.d==null&&mx>0){var now=+sl.getAttribute('aria-valuenow'),ms=mx>36000;o.d=ms?mx/1000:mx;o.p=ms?now/1000:now;}\
    var parts=[],t=document.querySelector('[data-uia="video-title"]');\
    if(t){t.querySelectorAll('h4,span').forEach(function(e){var x=(e.textContent||'').trim();if(x&&parts.indexOf(x)<0)parts.push(x);});if(!parts.length){var x=(t.textContent||'').trim();if(x)parts.push(x);}}\
    if(!parts.length&&sl){var bar=sl.parentElement&&sl.parentElement.parentElement;if(bar){var all=bar.querySelectorAll('*');for(var i=0;i<all.length&&parts.length<4;i++){var e=all[i];\
    if(e.children.length||e.closest('button'))continue;var x=(e.textContent||'').trim();if(x&&!/^-?[0-9]+(:[0-9]{2}){1,2}$/.test(x)&&parts.indexOf(x)<0)parts.push(x);}}}\
    var key=o.id||location.pathname;if(parts.length){c.parts=parts;c.key=key;}if(c.parts&&c.key===key)o.t=c.parts;\
    var v=null,a=0;document.querySelectorAll('video').forEach(function(x){var r=x.getBoundingClientRect(),q=r.width*r.height;if(q>a){a=q;v=x;}});\
    if(v){o.hasVideo=true;if(o.p==null&&isFinite(v.currentTime))o.p=v.currentTime;if(o.d==null&&isFinite(v.duration)&&v.duration>0)o.d=v.duration;if(o.paused==null)o.paused=v.paused;}\
    var md=navigator.mediaSession&&navigator.mediaSession.metadata;if(md){o.mt=md.title;o.ma=md.artist;var aw=md.artwork;if(aw&&aw.length)o.art=aw[aw.length-1].src;}\
    if(!o.art){var og=document.querySelector('meta[property="og:image"]');if(og)o.art=og.content;}o.dt=document.title;\
    var ae=document.activeElement;o.typing=!!(ae&&(/^(INPUT|TEXTAREA|SELECT)$/.test(ae.tagName)||ae.isContentEditable));\
    var mv=null,mq=0;document.querySelectorAll('video').forEach(function(x){var r=x.getBoundingClientRect(),q=r.width*r.height;\
    if(x.videoWidth>0&&!(isFinite(x.duration)&&x.duration<240)&&q>mq){mq=q;mv=x;}});\
    if(mv){o.mvr=mv.readyState;o.mvp=mv.paused;o.mvt=mv.currentTime;if(isFinite(mv.duration))o.mvd=mv.duration;o.muted=(!!mv.muted)||mv.volume===0;}\
    else if(v){o.muted=(!!v.muted)||v.volume===0;}\
    o.login=!!document.querySelector('input[type=password],input[type=tel],input[autocomplete="one-time-code"]')||/login/i.test(location.hash)||\
    [].slice.call(document.querySelectorAll('[role=dialog]')).some(function(d){return /\\b(log ?in|sign ?in|sign up)\\b/i.test((d.innerText||'').slice(0,200));});\
    o.gate=!!document.querySelector('[data-uia="profile-gate-screen"]');\
    o.ask=!!document.querySelector('[data-uia*="interrupt"],[class*="interrupter"]')||[].slice.call(document.querySelectorAll('[role=dialog],[role=alertdialog]')).some(function(d){return /still watching/i.test((d.innerText||'').slice(0,300));});\
    try{var ui=netflix.reactContext.models.userInfo.data;if(ui&&ui.userGuid&&!o.gate)o.nfp=ui.userGuid;}catch(e){}\
    var hb=window.__hoverbirdCinema;if(hb&&hb.result)o.pic=hb.result;return JSON.stringify(o);})()
    """

    /// The picture mode for future page loads (the running page is updated by CinemaPicture).
    func pictureModeChanged() {
        guard let webView else { return }
        webView.configuration.userContentController.removeAllUserScripts()
        installPictureScript(in: webView)
    }

    /// Presses the player's "Skip Intro" / "Skip Recap" / "Next Episode" button.
    func skip() async -> String? {
        let js = """
        (function(){var re=/^(skip( intro| recap| credits| ad)?|next episode|watch next)/i,bad=/(back|forward|second|rewind)/i;\
        var l=document.querySelectorAll('button,[role=button],a');for(var i=0;i<l.length;i++){var b=l[i];\
        var t=((b.getAttribute('aria-label')||'')+' '+(b.innerText||'')).trim();var r=b.getBoundingClientRect();\
        if(r.width>0&&r.height>0&&re.test(t)&&!bad.test(t)){b.click();return t.slice(0,40);}}return '';})()
        """
        let label = await evaluate(js)
        return label.isEmpty || label.hasPrefix("error") ? nil : label
    }

    // MARK: Internals

    private func load(_ url: URL, in web: WKWebView) {
        if url.isFileURL {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            return
        }
        // Reuse the sign-in from the browser you were watching in, so the service sees one browser
        // and one device — no extra login.
        guard Defaults[.theaterReuseSafariSignIn] else {
            web.load(URLRequest(url: url))
            return
        }
        let source = sourceBundleID
        let loadToken = UUID()
        currentLoadToken = loadToken
        // Start from a clean set of page scripts (the picture script only) so a previous open's
        // local-storage seed doesn't linger.
        web.configuration.userContentController.removeAllUserScripts()
        installPictureScript(in: web)
        DispatchQueue.global(qos: .userInitiated).async {
            let session = BrowserSignIn.gather(forURL: url, sourceBundleID: source)
            Task { @MainActor in
                // A newer open() may have replaced this load while we read the files.
                guard self.isOpen, self.currentLoadToken == loadToken, self.webView === web else { return }
                if IslandTuning.current.cinemaDebug == true {
                    // Counts only — never cookie values or tokens.
                    let origins = session.storage.map { "\($0.key)=\($0.value.count)k" }.sorted().joined(separator: ",")
                    IslandDebugLog.write("cinema-debug.txt", "reuse \(url.host ?? "?") src=\(source ?? "nil") cookies=\(session.cookies.count) storage=[\(origins)] blocked=\(session.blocked) unsupported=\(session.unsupportedBrowser)")
                }
                if !session.isEmpty {
                    await Self.install(session, into: web, token: loadToken.uuidString)
                    self.reusedSafariSignIn = true
                } else if session.blocked {
                    self.noteFullDiskAccess(for: url)
                } else if session.unsupportedBrowser {
                    self.noteUnsupportedBrowser(for: url)
                }
                guard self.isOpen, self.currentLoadToken == loadToken, self.webView === web else { return }
                web.load(URLRequest(url: url))
            }
        }
    }

    /// The cookie domains the Theater may copy from your browser for this page: the service's own
    /// sites only, never a public suffix like co.uk or gov.in (see TheaterPolicy.cookieDomains).
    nonisolated static func signInDomains(for url: URL) -> [String] {
        TheaterPolicy.cookieDomains(for: url)
    }

    /// Copies the browser's sign-in into the Theater's web view: cookies into the cookie store,
    /// and local storage as a document-start script that seeds it once (keyed on this open's
    /// token) before the page's own scripts run, so a site that keeps its token there (JioHotstar)
    /// is signed in.
    private static func install(_ session: BrowserSignIn.Session, into web: WKWebView, token: String) async {
        let store = web.configuration.websiteDataStore.httpCookieStore
        for cookie in session.cookies {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                store.setCookie(cookie) { continuation.resume() }
            }
        }
        guard !session.storage.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: session.storage),
              let json = String(data: data, encoding: .utf8) else { return }
        let source = """
        (function(){try{var all=\(json),o=location.origin,d=all[o];\
        if(d&&localStorage.getItem('__hbSeed')!=='\(token)'){for(var k in d){try{localStorage.setItem(k,d[k]);}catch(e){}}\
        localStorage.setItem('__hbSeed','\(token)');}}catch(e){}})();
        """
        let controller = web.configuration.userContentController
        // The main frame only, in Hoverbird's own script world: the page's frames and scripts never see
        // the copied values except through the site's own local storage.
        controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true,
                                              in: .defaultClient))
    }

    /// Full Disk Access would let the Theater reuse your Safari sign-in: one note, once per page.
    private func noteFullDiskAccess(for url: URL) {
        guard let note, let screen = window?.screen ?? NSScreen.main, notedSignIn != "fda:" + url.path else { return }
        notedSignIn = "fda:" + url.path
        note.show(title: "Sign in once — or reuse your Safari sign-in",
                  detail: "Allow Hoverbird Full Disk Access (Settings › Cinema) and it signs in with your Safari session — no extra device",
                  belowTop: screen.safeAreaInsets.top + 14, seconds: 9)
    }

    /// Watching in Chrome or Brave, whose sign-in the Theater can't reuse yet: one note.
    private func noteUnsupportedBrowser(for url: URL) {
        guard let note, let screen = window?.screen ?? NSScreen.main, notedSignIn != "browser:" + url.path else { return }
        notedSignIn = "browser:" + url.path
        note.show(title: "Sign in once",
                  detail: "Reusing a Chrome or Brave sign-in is coming; for now the Theater signs in on its own and stays signed in",
                  belowTop: screen.safeAreaInsets.top + 14, seconds: 8)
    }

    private func installPictureScript(in web: WKWebView) {
        let source = CinemaPicture.pageScript(mode: Defaults[.cinemaPictureMode], zoom: Defaults[.cinemaZoom])
        web.configuration.userContentController.addUserScript(
            WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    }

    /// Keeps the page playing — not reloading — when the mini player crosses Spaces or goes behind a
    /// full-screen app during a three-finger swipe. WebKit otherwise suspends a web view it believes
    /// is off-screen, which restarts the film. Private WebKit setter, reached by selector so it just
    /// does nothing if it ever goes away.
    private static func disableOcclusionDetection(_ web: WKWebView) {
        let sel = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        guard web.responds(to: sel), let m = class_getInstanceMethod(WKWebView.self, sel),
              let argType = method_copyArgumentType(m, 2) else { return }
        // Only call it while the one argument is still a BOOL ("B" on modern macOS, "c" on older —
        // both a one-byte bool the cast handles). If a future macOS changes the signature, do
        // nothing rather than risk a bad cast.
        let isBool = ["B", "c"].contains(String(cString: argType))
        free(argType)
        guard isBool, let method = web.method(for: sel) else { return }
        typealias Fn = @convention(c) (WKWebView, Selector, Bool) -> Void
        unsafeBitCast(method, to: Fn.self)(web, sel, false)
    }

    private func show() {
        guard let window else { return }
        NSApp.activate()
        NSApp.activate(ignoringOtherApps: true)
        window.level = Self.theaterLevel
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(webView)
        NSApp.presentationOptions = [.hideDock, .hideMenuBar]
        placeControlBar()
    }

    /// Puts the Exit / Minimize bar in the strip beside the notch (it stays there, dimmed).
    func placeControlBar() {
        guard isOpen, let controlBar, let container, let screen = window?.screen ?? NSScreen.main else { return }
        controlBar.place(on: screen, in: container)
        // Shown for a few seconds as the full screen appears, so you see where the way out is.
        controlBar.wake()
    }

    private func installMonitors() {
        // The Exit / Minimize buttons come back whenever you do something in the full Theater: move
        // the pointer, click, scroll or gesture on the trackpad, press any key (modifiers included).
        // They fade away again after a few seconds of just watching (TheaterControlBar).
        activityMonitor = NSEvent.addLocalMonitorForEvents(matching: [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .scrollWheel, .magnify, .rotate, .swipe, .smartMagnify,
            .keyDown, .flagsChanged,
        ]) { event in
            MainActor.assumeIsolated {
                let theater = CinemaTheater.shared
                if theater.isOpen, !theater.isPiP { theater.controlBar?.wake() }
            }
            return event
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let code = event.keyCode
            let command = event.modifierFlags.contains(.command)
            let plain = event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
            let character = event.charactersIgnoringModifiers?.lowercased()
            let windowNumber = event.windowNumber
            let handled: Bool = MainActor.assumeIsolated {
                // Any key shows the way out, even one the Theater handles itself (whichever monitor
                // sees the key first).
                if let self, self.isOpen, !self.isPiP { self.controlBar?.wake() }
                guard let self, let window = self.window, self.routesKeys(windowNumber: windowNumber, theater: window) else { return false }
                // A: the next picture mode, like VLC (only while a video is on and you aren't typing).
                if plain, character == "a", self.pageHasVideo, !self.pageTyping {
                    CinemaPicture.shared.setMode(Defaults[.cinemaPictureMode].next)
                    return true
                }
                return self.handleKey(code, command: command)
            }
            return handled ? nil : event
        }
        // Esc from anywhere: macOS can hand the keyboard to another app while the Theater still
        // covers the screen — then your Esc went to an app you couldn't see and you were stuck. Any
        // key there also shows the Exit / Minimize buttons. (Nothing about the key is kept.)
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            let isEscape = event.keyCode == 53
            MainActor.assumeIsolated {
                let theater = CinemaTheater.shared
                guard theater.isOpen, !theater.isPiP, theater.isInFront() else { return }
                theater.controlBar?.wake()
                // Full screen with the keyboard stolen by another app: Esc drops to the small
                // window (desktop visible — never stuck). The small window handles its own Esc.
                if isEscape { theater.minimizeToPiP() }
            }
        }
        // Your real clicks in the Theater (TheaterPolicy: only they may send a link to your browser).
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp, .otherMouseUp]) { event in
            let windowNumber = event.windowNumber
            MainActor.assumeIsolated {
                let theater = CinemaTheater.shared
                if theater.isOpen, windowNumber == theater.window?.windowNumber || windowNumber == theater.pipWindow?.windowNumber {
                    theater.lastClick = Date()
                    // You're at the controls: the next episode is yours to start.
                    theater.nextEpisode.userActed()
                }
            }
            return event
        }
        // While another app has the keyboard, macOS hands clicks in the top strip to that app's
        // menu bar (even under the Theater): catch a click on the Exit / Minimize bar there too —
        // only while the buttons show (a click where they faded away doesn't close anything).
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { _ in
            let location = NSEvent.mouseLocation
            MainActor.assumeIsolated {
                let theater = CinemaTheater.shared
                guard theater.isOpen, !theater.isPiP, let window = theater.window, let bar = theater.controlBar,
                      bar.acceptsClicks, theater.isInFront() else { return }
                func screenRect(_ view: NSView) -> NSRect { window.convertToScreen(view.convert(view.bounds, to: nil)) }
                if screenRect(bar.exitButton).contains(location) { theater.close() }
                else if screenRect(bar.minimizeButton).contains(location) { theater.minimizeToPiP() }
            }
        }
        // Back in Hoverbird (⌘Tab, Mission Control) while in the full Theater: over the whole screen
        // again. While the mini player is floating, leave the menu bar and Dock alone.
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let theater = CinemaTheater.shared
                theater.cineLog("didBecomeActive")
                guard theater.isOpen, !theater.isPiP else { return }
                theater.window?.level = Self.theaterLevel
                NSApp.presentationOptions = [.hideDock, .hideMenuBar]
            }
        }
        // You switched to another app (Hoverbird is no longer active): drop the full screen into the
        // floating mini player, so the film keeps playing over whatever you do next — like leaving a
        // video in the Apple TV app. Hovering the island or using the notch keeps Hoverbird active.
        // One thing that is NOT you leaving: over an app that is itself full screen (Netflix, Prime
        // Video…), touching the top of the screen makes macOS reveal THAT app's menu bar — under the
        // Theater — and make it the active app. leaveCheck tells the two apart (see isMenuBarPeek).
        // A short delay ignores a momentary flick away, and we only minimise while still in the full
        // Theater and still in the background. Tap the mini player to come back to full screen.
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let theater = CinemaTheater.shared
                theater.cineLog("didResignActive")
                // Where the pointer is the moment macOS takes the focus away — a menu-bar reveal
                // happens with the pointer at the top edge.
                theater.scheduleLeaveCheck(pointerWasAtTop: Self.pointerInMenuBarStrip())
            }
        }
        // Switch back to the OTT in its own app while the mini player floats → bring the film back
        // to the full Theater. This only EXPANDS (never minimises or closes), so even if the OTT app
        // comes forward for a moment it can't cause the open/close churn the old version did.
        // While the full Theater holds through a menu-bar reveal (Hoverbird isn't active), another
        // app coming forward is checked the same way as Hoverbird resigning.
        sourceReturnObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { note in
            MainActor.assumeIsolated {
                let theater = CinemaTheater.shared
                guard theater.isOpen,
                      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let atTop = Self.pointerInMenuBarStrip()
                if theater.isPiP {
                    guard let bundle = app.bundleIdentifier, bundle == theater.sourceBundleID else { return }
                    theater.sourceCameForward(app, pointerWasAtTop: atTop)
                } else if app.processIdentifier != getpid(), !NSApp.isActive {
                    theater.scheduleLeaveCheck(pointerWasAtTop: atTop)
                }
            }
        }
        // Space changes: remembered for sourceCameForward, and — while the full Theater holds through a
        // menu-bar reveal, when Hoverbird has no focus to lose — a swipe away still drops to the mini.
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let theater = CinemaTheater.shared
                theater.lastSpaceChange = Date()
                theater.cineLog("activeSpaceDidChange")
                if theater.isOpen, !theater.isPiP, !NSApp.isActive { theater.scheduleLeaveCheck(pointerWasAtTop: false) }
            }
        }
        // A film must never show on the lock screen. IslandLockScreen is the CGSession-confirmed lock
        // truth — it believes "locked" at once but only "unlocked" when the login session itself says
        // so, so a spoofed com.apple.screenIsUnlocked can't move it (that's why the old screenIsUnlocked
        // observer is gone). On lock → hide the mini and take it off the overlay space; on confirmed
        // unlock → put it back. @Published fires in willSet, so we trust the delivered value, not a
        // re-read of isLocked.
        lockCancellable = IslandLockScreen.shared.$isLocked
            .removeDuplicates()
            .sink { locked in
                MainActor.assumeIsolated {
                    Self.screenLocked = locked
                    let theater = CinemaTheater.shared
                    if locked { theater.hideMiniForProtectedState() }
                    else { theater.restoreMiniAfterProtectedState() }
                }
            }
        // Beyond the lock screen, hide the mini during the other states where another screen is
        // composited over this user's: fast user switching and display sleep (NSWorkspace), and the
        // screensaver (DistributedNotificationCenter). restoreMiniAfterProtectedState re-checks the
        // CGSession lock truth before it shows anything.
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            protectedStateObservers.append(ws.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { CinemaTheater.shared.hideMiniForProtectedState() }
            })
        }
        for name in [NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            protectedStateObservers.append(ws.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { CinemaTheater.shared.restoreMiniAfterProtectedState() }
            })
        }
        let dnc = DistributedNotificationCenter.default()
        screensaverObservers.append(dnc.addObserver(forName: NSNotification.Name("com.apple.screensaver.didstart"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { CinemaTheater.shared.hideMiniForProtectedState() }
        })
        screensaverObservers.append(dnc.addObserver(forName: NSNotification.Name("com.apple.screensaver.didstop"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { CinemaTheater.shared.restoreMiniAfterProtectedState() }
        })
    }

    /// Theater keys; everything else goes on to the player.
    private func handleKey(_ code: UInt16, command: Bool) -> Bool {
        nextEpisode.userActed()
        switch (code, command) {
        case (53, false):
            // In the small window, Esc closes it (the film carries on where you were watching).
            if isPiP { closeFromPiP(); return true }
            // From full screen, Esc drops to the small floating window — you can see your desktop and
            // never get stuck. A second Esc within 2 s closes the Theater outright. Only while you
            // type in a sign-in field does the first Esc just leave the field.
            let now = Date()
            if now.timeIntervalSince(lastEscape) < 2 { close(); return true }
            lastEscape = now
            Task { @MainActor in
                let typing = await evaluateQuickly(Self.leaveTextFieldScript, timeout: 0.6)
                if typing != "typing" { self.minimizeToPiP() }
            }
        case (13, true): close()              // ⌘W — close outright
        case (33, true): webView?.goBack()    // ⌘[
        case (30, true): webView?.goForward() // ⌘]
        case (15, true): webView?.reload()    // ⌘R
        default: return false
        }
        return true
    }

    /// The Theater is what you see: no other app's window covers much of it. `ignoringLevel` asks
    /// whether one would, if the Theater were an ordinary window (windows "below" it count too).
    func isInFront(ignoringLevel: Bool = false) -> Bool {
        guard let window, window.isVisible else { return false }
        let ownPID = getpid()
        let screenRect = window.frame
        let main = NSScreen.screens.first?.frame.height ?? screenRect.height
        // CoreGraphics' top-left coordinates for the Theater.
        let theaterRect = CGRect(x: screenRect.minX, y: main - screenRect.maxY, width: screenRect.width, height: screenRect.height)
        let option: CGWindowListOption = ignoringLevel ? [.optionOnScreenOnly] : [.optionOnScreenAboveWindow]
        let relative = ignoringLevel ? kCGNullWindowID : CGWindowID(window.windowNumber)
        let list = CGWindowListCopyWindowInfo(option, relative) as? [[String: Any]] ?? []
        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? Int32) != ownPID,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let rect = CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            let overlap = rect.intersection(theaterRect)
            if !overlap.isNull, overlap.width * overlap.height > theaterRect.width * theaterRect.height * 0.15 {
                if ignoringLevel {
                    // Only windows of the app that is now active matter (others stay behind).
                    if let pid = info[kCGWindowOwnerPID as String] as? Int32, pid == NSWorkspace.shared.frontmostApplication?.processIdentifier { return false }
                } else {
                    return false
                }
            }
        }
        return true
    }

    // MARK: Leaving the full Theater — or only a menu-bar reveal

    private var leaveCheckPending = false
    private var leaveCheckPointerAtTop = false

    /// Runs leaveCheck a moment after Hoverbird stops being the active app (or, while it already
    /// isn't, another app comes forward or the Space changes) — a flick away and back doesn't count.
    /// Several triggers for the same moment make one check.
    private func scheduleLeaveCheck(pointerWasAtTop: Bool) {
        leaveCheckPointerAtTop = leaveCheckPointerAtTop || pointerWasAtTop
        guard !leaveCheckPending else { return }
        leaveCheckPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            MainActor.assumeIsolated {
                let theater = CinemaTheater.shared
                let atTop = theater.leaveCheckPointerAtTop
                theater.leaveCheckPending = false
                theater.leaveCheckPointerAtTop = false
                theater.leaveCheck(pointerWasAtTop: atTop)
            }
        }
    }

    /// Still in the full Theater with another app active: you left (→ the mini player), unless macOS
    /// only revealed the menu bar of the full-screen app underneath (→ the Theater stays and takes the
    /// keyboard back).
    private func leaveCheck(pointerWasAtTop: Bool) {
        cineLog("resign→minimize check")
        guard isOpen, !isPiP, !NSApp.isActive else { return }
        if isMenuBarPeek(pointerWasAtTop: pointerWasAtTop) {
            holdThroughMenuBarPeek()
        } else {
            minimizeToPiP(activating: false)
        }
    }

    /// Over an app that is itself full screen (the Netflix web app, Prime Video, VS Code…), the Theater
    /// shares that app's Space. When the pointer touches the top of the screen — to reach the island
    /// or the Exit / Minimize bar — that app reveals its menu bar (hidden under the Theater) and macOS
    /// makes it the active app. You haven't left: the Theater is still on the Space you're on, the
    /// pointer is at the top, and the app now active is the one whose full-screen window lies under
    /// the Theater. Another Space, another app, or the pointer anywhere else is you leaving.
    private func isMenuBarPeek(pointerWasAtTop: Bool) -> Bool {
        guard let window else { return false }
        let onSpace = window.isVisible && window.isOnActiveSpace
        let atTop = pointerWasAtTop || Self.pointerInMenuBarStrip()
        let fills = frontAppFillsTheaterScreen()
        let peek = Self.isMenuBarPeek(theaterOnActiveSpace: onSpace, pointerAtTop: atTop, frontAppFillsScreen: fills)
        cineLog("leave check: onSpace=\(onSpace) pointerAtTop=\(atTop) frontFills=\(fills) " +
                "front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?") → \(peek ? "menu-bar reveal, stay" : "left → mini")")
        return peek
    }

    /// The decision on its own (TheaterFocusTests).
    nonisolated static func isMenuBarPeek(theaterOnActiveSpace: Bool, pointerAtTop: Bool, frontAppFillsScreen: Bool) -> Bool {
        theaterOnActiveSpace && pointerAtTop && frontAppFillsScreen
    }

    /// The pointer is in the strip at the top of the screen it's on.
    static func pointerInMenuBarStrip() -> Bool {
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: {
            point.x >= $0.frame.minX && point.x <= $0.frame.maxX && point.y >= $0.frame.minY && point.y <= $0.frame.maxY + 1
        }) else { return false }
        return isInMenuBarStrip(point, screenFrame: screen.frame, safeAreaTop: screen.safeAreaInsets.top)
    }

    /// The menu bar's strip: the notch's height (or a menu bar's, on a screen without a notch), plus a
    /// little slack for a pointer still coming to rest. AppKit coordinates (y grows upwards).
    nonisolated static func isInMenuBarStrip(_ point: CGPoint, screenFrame: CGRect, safeAreaTop: CGFloat) -> Bool {
        let strip = max(safeAreaTop, 24) + 8
        return point.x >= screenFrame.minX && point.x <= screenFrame.maxX
            && point.y >= screenFrame.maxY - strip && point.y <= screenFrame.maxY + 1
    }

    /// The app now active has a window filling the Theater's screen beneath it — its full-screen window.
    private func frontAppFillsTheaterScreen() -> Bool {
        appFillsTheaterScreen(NSWorkspace.shared.frontmostApplication)
    }

    /// The app has a window filling the Theater's screen on the Space you're on (on screen now, under
    /// the Theater or the mini player) — a full-screen app's own window.
    private func appFillsTheaterScreen(_ app: NSRunningApplication?) -> Bool {
        guard let app, app.processIdentifier != getpid(),
              let screenRect = window?.frame ?? NSScreen.main?.frame else { return false }
        let main = NSScreen.screens.first?.frame.height ?? screenRect.height
        // CoreGraphics' top-left coordinates for the Theater.
        let theaterRect = CGRect(x: screenRect.minX, y: main - screenRect.maxY, width: screenRect.width, height: screenRect.height)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for info in list where (info[kCGWindowOwnerPID as String] as? Int32) == app.processIdentifier
                               && (info[kCGWindowLayer as String] as? Int) == 0 {
            guard let bounds = info[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let rect = CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            let overlap = rect.intersection(theaterRect)
            if !overlap.isNull, overlap.width * overlap.height >= theaterRect.width * theaterRect.height * 0.8 { return true }
        }
        return false
    }

    /// Keep the Theater exactly as it is and give it the keyboard back — otherwise your keys would go
    /// to the paused app hidden underneath (Space would start it playing alongside the Theater). At
    /// once the first time; if macOS does it again straight away (the pointer is still up there), once
    /// the pointer comes down off the menu bar, so the two apps can't pass the focus back and forth.
    private func holdThroughMenuBarPeek() {
        if Date().timeIntervalSince(peekReclaimedAt) > 2 {
            reclaimFocusAfterPeek()
        } else {
            waitForPointerToLeaveMenuBar()
        }
    }

    private func reclaimFocusAfterPeek() {
        guard isOpen, !isPiP, let window, let webView, window.isOnActiveSpace else { return }
        peekReclaimedAt = Date()
        cineLog("menu-bar reveal → the Theater takes the keyboard back")
        NSApp.activate()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(webView)
    }

    private func waitForPointerToLeaveMenuBar() {
        guard peekPollTimer == nil else { return }
        cineLog("menu-bar reveal again → keyboard back once the pointer comes down")
        let started = Date()
        peekPollTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { timer in
            MainActor.assumeIsolated {
                let theater = CinemaTheater.shared
                // Over: you're back in Hoverbird, the full Theater is gone, or it's been a long while
                // (a click on the Theater still brings the keyboard back).
                let over = !theater.isOpen || theater.isPiP || NSApp.isActive || Date().timeIntervalSince(started) > 120
                guard over || !Self.pointerInMenuBarStrip() else { return }
                timer.invalidate()
                theater.peekPollTimer = nil
                if !over { theater.reclaimFocusAfterPeek() }
            }
        }
    }

    /// The film's own app came forward while the mini player floats: you went back to it, so the film
    /// goes back to full screen — at once, as always, unless the pointer is at the top of the Space
    /// that app already fills: then it may only have revealed its menu bar, and nothing changes. (Coming
    /// from another Space — ⌘Tab, the Dock — its window isn't on screen yet: macOS switches the Space a
    /// moment after the app comes forward, so that still expands at once.) A swipe back with the
    /// pointer up there changes the Space too, and its notice can come just after: look again shortly.
    private func sourceCameForward(_ app: NSRunningApplication, pointerWasAtTop: Bool) {
        let alreadyOnScreen = pointerWasAtTop && appFillsTheaterScreen(app)
        if Self.isSourceReturn(pointerAtTop: pointerWasAtTop, appAlreadyOnScreen: alreadyOnScreen,
                               secondsSinceSpaceChange: Date().timeIntervalSince(lastSpaceChange)) {
            cineLog("source app returned → expand")
            expandFromPiP()
            return
        }
        let cameAt = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            MainActor.assumeIsolated {
                let theater = CinemaTheater.shared
                guard theater.isOpen, theater.isPiP,
                      NSWorkspace.shared.frontmostApplication?.bundleIdentifier == theater.sourceBundleID else { return }
                if Self.isSourceReturn(pointerAtTop: true, appAlreadyOnScreen: true,
                                       secondsSinceSpaceChange: cameAt.timeIntervalSince(theater.lastSpaceChange)) {
                    theater.cineLog("source app returned (Space changed) → expand")
                    theater.expandFromPiP()
                } else {
                    theater.cineLog("source app's menu bar revealed (pointer at the top) → stay mini")
                }
            }
        }
    }

    /// The decision on its own (TheaterFocusTests): you came back to the film's app — unless the pointer
    /// is at the top of the Space that app already fills and the Space didn't change within a second of
    /// it coming forward (either order): then only its menu bar showed.
    nonisolated static func isSourceReturn(pointerAtTop: Bool, appAlreadyOnScreen: Bool, secondsSinceSpaceChange: TimeInterval) -> Bool {
        !pointerAtTop || !appAlreadyOnScreen || abs(secondsSinceSpaceChange) <= 1
    }

    /// Keys meant for the Theater: its own window, the island above it (you just used the island),
    /// or no window at all — never another Hoverbird window you're typing in.
    private func routesKeys(windowNumber: Int, theater: NSWindow) -> Bool {
        if windowNumber == theater.windowNumber || windowNumber == 0 { return true }
        if let pip = pipWindow, windowNumber == pip.windowNumber { return true }
        guard let other = NSApp.windows.first(where: { $0.windowNumber == windowNumber }) else { return false }
        return other.level.rawValue > Self.theaterLevel.rawValue && !(other.firstResponder is NSTextView)
    }

    /// A text field in the page has the focus → leave the field, say "typing". Sliders, buttons and
    /// checkboxes (players keep the focus on those) don't count.
    private static let leaveTextFieldScript = """
    (function(){var a=document.activeElement;if(!a)return '';var t=(a.type||'').toLowerCase();\
    var text=a.isContentEditable||a.tagName==='TEXTAREA'||(a.tagName==='INPUT'&&['','text','email','password','search','tel','url','number'].indexOf(t)>=0);\
    if(text){a.blur();return 'typing';}return '';})()
    """

    /// The page's answer — or "" if it doesn't answer within `timeout` (a busy page never traps you).
    private func evaluateQuickly(_ js: String, timeout: Double) async -> String {
        guard let webView else { return "" }
        return await withCheckedContinuation { continuation in
            let once = ResumeOnce(continuation)
            webView.evaluateJavaScript(js) { value, _ in once.resume((value as? String) ?? "") }
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { once.resume("") }
        }
    }

    /// The built-in display (the one with the notch), else the one under the pointer.
    private static func targetScreen() -> NSScreen {
        if let notched = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) { return notched }
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// "amzn1.dv.gti.…" from the Prime Video app → primevideo.com/detail/…?autoplay=1&t=2145
    static func appTitleURL(bundleID: String, contentID: String?, position: TimeInterval) -> URL? {
        guard bundleID.lowercased().contains("com.amazon.aiv") || bundleID.lowercased().contains("primevideo"),
              let gti = contentID, gti.hasPrefix("amzn1.dv.gti."),
              gti.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
        var components = URLComponents(string: "https://www.primevideo.com/detail/\(gti)/")
        components?.queryItems = [URLQueryItem(name: "autoplay", value: "1"),
                                  URLQueryItem(name: "t", value: String(Int(max(0, position))))]
        return components?.url
    }

    nonisolated static func platform(for url: URL) -> OTTPlatform {
        if let platform = OTTDetector.platform(inText: url.absoluteString) { return platform }
        return OTTPlatform(name: url.host ?? "Theater", tint: .white)
    }

    /// Streaming sites only serve browsers they know: present as this Mac's Safari.
    nonisolated static let safariUserAgent: String = {
        let version = (Bundle(path: "/Applications/Safari.app")?.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "26.0"
        return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(version) Safari/605.1.15"
    }()

    /// Signs out of every site opened in the Theater.
    static func removeWebsiteData() async {
        let store = WKWebsiteDataStore.default()
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }
}

extension CinemaTheater: WKNavigationDelegate, WKUIDelegate {
    /// WebKit asks for the key that protects what pages keep in their databases (see
    /// TheaterCryptoKey). Answering here keeps WebKit away from the Keychain.
    @objc(_webCryptoMasterKeyForWebView:completionHandler:)
    nonisolated func webCryptoMasterKey(_ webView: WKWebView, completionHandler: @escaping (Data?) -> Void) {
        completionHandler(TheaterCryptoKey.key)
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            if let url = webView.url, url.scheme?.hasPrefix("http") == true { platform = Self.platform(for: url) }
        }
    }

    /// The page's renderer crashed: reload it, but not forever (TheaterPolicy.CrashReloads).
    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        MainActor.assumeIsolated {
            if crashReloads.shouldReload() {
                _ = webView.reload()
            } else if let note, let screen = window?.screen ?? NSScreen.main {
                note.show(title: "This page keeps crashing", detail: "Leave the Theater and open it again later",
                          belowTop: screen.safeAreaInsets.top + 14, seconds: 8)
            }
        }
    }

    /// Only the service's own pages (and its sign-in pages) replace the Theater's page; see TheaterPolicy.
    nonisolated func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                             decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        MainActor.assumeIsolated {
            decisionHandler(policy(for: navigationAction, mainFrame: navigationAction.targetFrame?.isMainFrame ?? true))
        }
    }

    /// Pages in the Theater never get the camera or the microphone: Hoverbird's permission isn't theirs.
    nonisolated func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                             initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                             decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        MainActor.assumeIsolated { decisionHandler(.deny) }
    }

    /// …nor your location (Hoverbird has it for the weather). WebKit asks these private delegate
    /// methods when they exist — the newer one first — so the answer is always no.
    @objc(_webView:requestGeolocationPermissionForOrigin:initiatedByFrame:decisionHandler:)
    nonisolated func denyGeolocation(_ webView: WKWebView, origin: WKSecurityOrigin, frame: WKFrameInfo,
                                     decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }

    @objc(_webView:requestGeolocationPermissionForFrame:decisionHandler:)
    nonisolated func denyGeolocationOlderWebKit(_ webView: WKWebView, frame: WKFrameInfo,
                                                decisionHandler: @escaping (Bool) -> Void) {
        decisionHandler(false)
    }

    /// Links that open a new window (sign-in pages…) stay in the Theater, under the same rules.
    nonisolated func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                             for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        MainActor.assumeIsolated {
            if navigationAction.targetFrame == nil, policy(for: navigationAction, mainFrame: true) == .allow {
                webView.load(navigationAction.request)
            }
        }
        return nil
    }
}

/// The note under the notch: "Smart — 3% trimmed per side, 8% taller · A changes it".
final class TheaterNote: NSVisualEffectView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private var hideWork: DispatchWorkItem?

    init() {
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        appearance = NSAppearance(named: .vibrantDark)
        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        alphaValue = 0
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .white
        detailLabel.font = .systemFont(ofSize: 12, weight: .medium)
        detailLabel.textColor = NSColor.white.withAlphaComponent(0.72)
        let stack = NSStackView(views: [titleLabel, detailLabel])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Shows for `seconds`, centred, `belowTop` points under the top of the screen.
    func show(title: String, detail: String, belowTop: CGFloat, seconds: Double = 2.5) {
        guard let container = superview else { return }
        titleLabel.stringValue = title
        detailLabel.stringValue = detail
        let width = max(titleLabel.intrinsicContentSize.width, detailLabel.intrinsicContentSize.width) + 44
        let height: CGFloat = 56
        frame = NSRect(x: ((container.bounds.width - width) / 2).rounded(),
                       y: (container.bounds.height - belowTop - height).rounded(), width: width.rounded(), height: height)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            animator().alphaValue = 1
        }
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.4
                self?.animator().alphaValue = 0
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}

/// Keeps the Theater signed in. Many services sign you in with cookies that only last until the
/// browser quits unless "Keep me signed in" is ticked — Amazon does (Prime Video in India signs
/// in through amazon.in). WebKit dropped them whenever Hoverbird quit or updated, so the Theater
/// asked you to sign in again and Prime Video showed "Join Prime". While the Theater is open, the
/// streaming services' sign-in cookies are kept for 30 days (renewed as you use them); Settings ›
/// Cinema › Sign out of all removes them.
@MainActor
final class TheaterSignIns: NSObject, WKHTTPCookieStoreObserver {
    static let shared = TheaterSignIns()
    private var observing = false
    private var pending: Task<Void, Never>?

    /// Only with Settings › Cinema › "Keep sign-ins for 30 days" on (theaterKeepSignIns).
    func start() {
        guard Defaults[.theaterKeepSignIns], !observing else { return }
        observing = true
        WKWebsiteDataStore.default().httpCookieStore.add(self)
        keepSoon()
    }

    /// The Theater closed: one last pass.
    func stop() {
        guard observing else { return }
        observing = false
        WKWebsiteDataStore.default().httpCookieStore.remove(self)
        keepSoon(after: 0)
    }

    func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        keepSoon()
    }

    private func keepSoon(after delay: Double = 1.5) {
        pending?.cancel()
        pending = Task { @MainActor in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            await Self.keep(in: WKWebsiteDataStore.default().httpCookieStore)
        }
    }

    /// Session cookies of streaming services (and Amazon's sign-in) → kept for 30 days, only while
    /// Settings › Cinema › "Keep sign-ins for 30 days" is on (checked on every pass, so turning it
    /// off takes effect at once).
    static func keep(in store: WKHTTPCookieStore) async {
        guard Defaults[.theaterKeepSignIns] else { return }
        let until = Date().addingTimeInterval(30 * 24 * 3600)
        for cookie in await store.allCookies() where cookie.expiresDate == nil && isServiceDomain(cookie.domain) {
            guard var properties = cookie.properties else { continue }
            properties[.expires] = until
            properties[.discard] = nil
            properties[.maximumAge] = nil
            if let kept = HTTPCookie(properties: properties) { await store.setCookie(kept) }
        }
    }

    static func isServiceDomain(_ raw: String) -> Bool {
        let host = (raw.hasPrefix(".") ? String(raw.dropFirst()) : raw).lowercased()
        // Amazon's own sign-in (amazon.in, amazon.com, amazon.co.uk…) is Prime Video's: the real
        // stores only (not any amazon.<two or three letters>, such as amazon.xyz).
        return TheaterPolicy.host(host, isIn: TheaterPolicy.amazonStores + OTTDetector.serviceDomains)
    }
}

/// Resumes a continuation once (whichever of the page's answer and the timeout comes first).
private final class ResumeOnce: @unchecked Sendable {
    private var continuation: CheckedContinuation<String, Never>?
    init(_ continuation: CheckedContinuation<String, Never>) { self.continuation = continuation }
    func resume(_ value: String) {
        // Both callers run on the main thread.
        continuation?.resume(returning: value)
        continuation = nil
    }
}

/// The Theater's content view: tells the Theater when the pointer moves (to show the way out).
final class TheaterContainer: NSView {
    var onMouseMove: (() -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        onMouseMove?()
        super.mouseMoved(with: event)
    }
}

/// The two choices in the top-left corner while the full Theater plays (in the strip beside the notch,
/// clear of the island): Exit the Theater, or Minimize it to the mini player. Like a video player's
/// controls they show whenever you do something — move the pointer, scroll or swipe on the trackpad,
/// press a key — and fade away after a few seconds of just watching; they stay while the pointer is on
/// them. So the way out is one movement away, and Esc leaves whether they show or not.
final class TheaterControlBar: NSView {
    var onExit: (() -> Void)?
    var onMinimize: (() -> Void)?
    let exitButton = TheaterBarButton(symbol: "xmark", title: "Exit")
    let minimizeButton = TheaterBarButton(symbol: "pip.enter", title: "Minimize")
    private let gap: CGFloat = 8
    /// Seconds without any movement or key before the buttons fade away.
    static let hideDelay: TimeInterval = 3
    /// The buttons are showing (or fading in).
    private(set) var isShown = false
    private var shownAt = Date.distantPast
    private var hideWork: DispatchWorkItem?

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 220, height: 30))
        addSubview(exitButton)
        addSubview(minimizeButton)
        alphaValue = 0
        isHidden = true
        exitButton.onClick = { [weak self] in self?.onExit?() }
        minimizeButton.onClick = { [weak self] in self?.onMinimize?() }
    }

    /// You did something: show the buttons and start the countdown to fading them away again.
    func wake() {
        if !isShown {
            isShown = true
            shownAt = Date()
            isHidden = false
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                animator().alphaValue = 1
            }
        }
        scheduleHide(after: Self.hideDelay)
    }

    /// Fade the buttons away now.
    func hideNow(animated: Bool = true) {
        hideWork?.cancel()
        hideWork = nil
        guard isShown else { return }
        isShown = false
        guard animated else {
            alphaValue = 0
            isHidden = true
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.4
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // Shown again while it faded: leave it showing.
                if let self, !self.isShown { self.isHidden = true }
            }
        })
    }

    /// A click only counts on buttons you can see: never on the faded-out bar, and not in the first
    /// moment after it came back — a click can't be aimed at a button that wasn't there.
    var acceptsClicks: Bool { Self.acceptsClicks(shown: isShown, shownFor: Date().timeIntervalSince(shownAt)) }

    /// The rule on its own (TheaterFocusTests).
    nonisolated static func acceptsClicks(shown: Bool, shownFor: TimeInterval) -> Bool {
        shown && shownFor >= 0.25
    }

    private func scheduleHide(after delay: TimeInterval) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.hideUnlessPointedAt() }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Never fade away from under the pointer — you're about to click.
    private func hideUnlessPointedAt() {
        guard isShown else { return }
        if pointerIsOnBar {
            scheduleHide(after: 1)
        } else {
            hideNow()
        }
    }

    private var pointerIsOnBar: Bool {
        guard let window, !isHidden else { return false }
        let onScreen = window.convertToScreen(convert(bounds, to: nil)).insetBy(dx: -6, dy: -6)
        return onScreen.contains(NSEvent.mouseLocation)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        let ew = exitButton.fittingSize.width, mw = minimizeButton.fittingSize.width
        exitButton.frame = NSRect(x: 0, y: 0, width: ew, height: bounds.height)
        minimizeButton.frame = NSRect(x: ew + gap, y: 0, width: mw, height: bounds.height)
    }

    /// The bar's natural width (both buttons + the gap).
    var barWidth: CGFloat { exitButton.fittingSize.width + gap + minimizeButton.fittingSize.width }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { wake() }
    override func mouseExited(with event: NSEvent) { scheduleHide(after: Self.hideDelay) }

    /// Only the two buttons are clickable, and only while you can see them; the gap between them (and
    /// the faded-out bar) lets clicks through to the page.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard acceptsClicks else { return nil }
        let local = convert(point, from: superview)
        for button in [exitButton, minimizeButton] where button.frame.contains(local) { return button }
        return nil
    }

    /// Top-left, centred in the strip beside the notch (14 pt from the top without a notch).
    func place(on screen: NSScreen, in container: NSView) {
        frame = NSRect(x: 16, y: 0, width: barWidth, height: 30)
        let strip = screen.safeAreaInsets.top
        let y = strip > 0 ? container.bounds.height - strip / 2 - frame.height / 2 : container.bounds.height - 14 - frame.height
        frame.origin.y = y.rounded()
        needsLayout = true
    }
}

/// A glass pill button in the Theater control bar.
final class TheaterBarButton: NSVisualEffectView {
    var onClick: (() -> Void)?

    init(symbol: String, title: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 100, height: 30))
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        appearance = NSAppearance(named: .vibrantDark)
        wantsLayer = true
        layer?.cornerRadius = 15
        layer?.masksToBounds = true
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 11, weight: .bold)
        icon.contentTintColor = .white
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 12.5, weight: .semibold)
        label.textColor = .white
        let stack = NSStackView(views: [icon, label])
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            widthAnchor.constraint(equalTo: stack.widthAnchor),
            heightAnchor.constraint(equalToConstant: 30),
        ])
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func accessibilityPerformPress() -> Bool { onClick?(); return true }
}
