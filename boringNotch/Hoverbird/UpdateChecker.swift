//
//  UpdateChecker.swift
//  Hoverbird
//
//  Once a day Hoverbird asks GitHub whether a newer release exists. When there is one, the island
//  offers it ("Hoverbird 1.2.0 is available" — again three days after Later, until you update or skip
//  that version), the menu bar menu and Settings › About show it, and "What's New" opens Settings ›
//  About — the release notes (every release since yours) with Update Now right under them
//  (UpdateDetailsView), which installs it and restarts (UpdateInstaller: a copy from a release
//  downloads the next one ready-made; a copy you built yourself builds it from source). Nothing is
//  downloaded or installed until you click Update Now.
//
//  Which builds are compared: a release build (HBReleaseVersion, set by the release workflow) by
//  version; a build made from source by its commit (HBSourceCommit) — GitHub says whether the newest
//  release contains commits it doesn't. The requests go to api.github.com, carry no cookies and
//  nothing about you but the version in the User-Agent, and can be turned off in Settings › About.
//

import AppKit
import Defaults
import SwiftUI

extension Defaults.Keys {
    static let checkForUpdates = Key<Bool>("checkForUpdates", default: true)
    static let lastUpdateCheck = Key<Date>("lastUpdateCheck", default: .distantPast)
    /// The newest version already offered in the island (each one is offered once).
    static let announcedUpdate = Key<String>("announcedUpdate", default: "")
    /// "Skip This Version": the island doesn't offer it again (Settings › About still shows it).
    static let skippedUpdate = Key<String>("skippedUpdate", default: "")
    /// Written just before an update restarts Hoverbird; the new copy says "Updated" once.
    static let pendingUpdateVersion = Key<String>("pendingUpdateVersion", default: "")
    /// The island offers `announcedUpdate` again from this moment (Later: three days; no answer: a day).
    static let updateRemindAfter = Key<Date>("updateRemindAfter", default: .distantPast)
}

/// A release version: 1.2.3, or 1.2.3-beta.2 (semantic versioning order).
struct ReleaseVersion: Comparable, CustomStringConvertible {
    let core: [Int]           // major, minor, patch
    let prerelease: [String]  // ["beta", "2"]; empty for a final release

    init?(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        if let plus = text.firstIndex(of: "+") { text = String(text[..<plus]) }   // build metadata
        let parts = text.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let numbers = parts[0].split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard numbers.count == 3, numbers.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        core = numbers.map { $0! }
        if parts.count == 2 {
            let identifiers = parts[1].split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard !identifiers.isEmpty, identifiers.allSatisfy({ !$0.isEmpty }) else { return nil }
            prerelease = identifiers
        } else {
            prerelease = []
        }
    }

    var isPrerelease: Bool { !prerelease.isEmpty }
    var description: String { core.map(String.init).joined(separator: ".") + (prerelease.isEmpty ? "" : "-" + prerelease.joined(separator: ".")) }

    static func == (lhs: ReleaseVersion, rhs: ReleaseVersion) -> Bool {
        lhs.core == rhs.core && lhs.prerelease == rhs.prerelease
    }

    static func < (lhs: ReleaseVersion, rhs: ReleaseVersion) -> Bool {
        if lhs.core != rhs.core { return lhs.core.lexicographicallyPrecedes(rhs.core) }
        // A pre-release comes before its final release.
        switch (lhs.prerelease.isEmpty, rhs.prerelease.isEmpty) {
        case (true, true), (true, false): return false
        case (false, true): return true
        case (false, false): break
        }
        for (a, b) in zip(lhs.prerelease, rhs.prerelease) where a != b {
            switch (Int(a), Int(b)) {
            case let (x?, y?): return x < y
            case (.some, nil): return true      // numbers sort before words
            case (nil, .some): return false
            case (nil, nil): return a < b
            }
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }
}

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()
    nonisolated static let repository = "prashanth-manchikatla/Hoverbird"
    /// GitHub's API for the repository (releases, and comparing a source build with a release).
    nonisolated static var apiBase: String { "https://api.github.com/repos/\(repository)" }
    /// Where a release's files are: github.com/<repository>/releases/download/<tag>/<name>.
    nonisolated static var assetBase: String { "https://github.com/\(repository)/releases/download/" }

    /// After Later, the island offers the same version again this much later.
    nonisolated static let remindAfterLater: TimeInterval = 3 * 24 * 3600 - 2 * 3600
    /// An offer nobody answered (it timed out) comes back at the next daily check.
    nonisolated static let remindAfterUnanswered: TimeInterval = 22 * 3600

    struct Release: Equatable {
        /// "1.2.0" or "1.2.0-beta.2".
        let version: String
        /// The git tag it was built from ("v1.2.0"), checked by `isSafeTag`.
        let tag: String
        let page: URL
        /// The release notes (Markdown), as written on GitHub.
        var notes: String = ""
        /// The ready-made app the release workflow attached (Hoverbird-<version>.zip), its checksum
        /// file and its size in bytes — what Update Now downloads for a copy installed from a release.
        var zip: URL? = nil
        var checksum: URL? = nil
        var zipSize: Int = 0
    }

    /// How a build made from source relates to a release (GitHub's compare of the two commits).
    enum SourceStatus: Equatable {
        /// The release has commits this build doesn't: an update.
        case behind
        /// Exactly the release's code: people who install Hoverbird get what you have.
        case upToDate
        /// Everything in the release plus changes of its own (newer commits, or uncommitted ones):
        /// people who install Hoverbird don't have those yet.
        case unreleased
        /// Changes of its own, and the release has commits it doesn't: updating replaces the changes.
        case custom
        /// Made from commits GitHub doesn't have (not pushed): nobody else has them.
        case notOnGitHub
    }

    /// A newer release than this one, once a check found it.
    @Published private(set) var available: Release?
    /// `available` is a release, but this build has changes that aren't in it.
    @Published private(set) var availableReplacesChanges = false
    /// The release the island is offering right now (for a few seconds; the pointer on it keeps it).
    @Published private(set) var offer: Release?
    @Published private(set) var checking = false
    @Published private(set) var lastResult: String?

    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var retryTask: Task<Void, Never>?
    /// Checks that failed in a row (no network after waking, GitHub down…), and when the last one did.
    private var failures = 0
    private var lastFailure: Date = .distantPast
    private var offerHideTask: Task<Void, Never>?
    private var offerRetryTask: Task<Void, Never>?

    /// How long the island offer stays (the pointer on it keeps it).
    nonisolated static let offerShownFor: TimeInterval = 30

    /// This build's release version (HBReleaseVersion, written by the release workflow). Nil for a
    /// build you made yourself ("dev").
    nonisolated static var currentVersion: ReleaseVersion? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "HBReleaseVersion") as? String,
              raw != "dev", !raw.hasPrefix("__") else { return nil }
        return ReleaseVersion(raw)
    }

    /// The commit a build made from source was made from (HBSourceCommit, written by build.sh).
    nonisolated static var sourceCommit: String? { validCommit(Bundle.main.object(forInfoDictionaryKey: "HBSourceCommit") as? String) }

    nonisolated static func validCommit(_ raw: String?) -> String? {
        guard let raw, raw.count == 40, raw.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else { return nil }
        return raw
    }

    /// "1.0.0-beta.2", "your build of abc1234", or "your own build".
    /// The build was made with uncommitted changes (HBSourceDirty, written by build.sh).
    nonisolated static var sourceDirty: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "HBSourceDirty") as? String) == "1"
    }

    /// Settings › About's "Release name": "Hoverbird 1.2.0", or "Hoverbird 1.2.0 (your build)" for a build
    /// made from source (build.sh gives it the number of the newest release it contains).
    nonisolated static var releaseName: String {
        releaseName(release: currentVersion,
                    shortVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
    }

    nonisolated static func releaseName(release: ReleaseVersion?, shortVersion: String?) -> String {
        if let release { return "Hoverbird \(release.description)" }
        guard let shortVersion, !shortVersion.isEmpty else { return "Hoverbird (your build)" }
        return "Hoverbird \(shortVersion) (your build)"
    }

    nonisolated static var currentDescription: String {
        if let version = currentVersion { return version.description }
        if let commit = sourceCommit { return "your build of \(commit.prefix(7))" + (sourceDirty ? " with uncommitted changes" : "") }
        return "your own build"
    }

    /// Tags the updater may hand to git: v1.2.3 or v1.2.3-beta.2 — never anything git could read as
    /// an option or a path.
    nonisolated static func isSafeTag(_ tag: String) -> Bool {
        tag.range(of: #"^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$"#, options: .regularExpression) != nil
            && !tag.contains("..")
    }

    /// The release in one entry of GitHub's list, if it's a usable one (not a draft, a version tag,
    /// its page on github.com).
    nonisolated static func release(from entry: [String: Any]) -> (ReleaseVersion, Release)? {
        guard (entry["draft"] as? Bool) != true,
              let tag = entry["tag_name"] as? String, isSafeTag(tag), let version = ReleaseVersion(tag),
              let pageText = entry["html_url"] as? String, let page = URL(string: pageText),
              page.scheme == "https", page.host == "github.com" else { return nil }
        let notes = String((entry["body"] as? String ?? "").prefix(20_000))
        var release = Release(version: version.description, tag: tag, page: page, notes: notes)
        let assets = entry["assets"] as? [[String: Any]] ?? []
        func asset(_ name: String) -> (URL, Int)? {
            guard let item = assets.first(where: { $0["name"] as? String == name }),
                  let text = item["browser_download_url"] as? String, let url = URL(string: text),
                  isAsset(url, tag: tag, name: name) else { return nil }
            return (url, item["size"] as? Int ?? 0)
        }
        if let (zip, size) = asset("Hoverbird-\(version.description).zip"),
           let (checksum, _) = asset("Hoverbird-\(version.description).zip.sha256") {
            release.zip = zip
            release.checksum = checksum
            release.zipSize = size
        }
        return (version, release)
    }

    /// A release file's link must be exactly this repository's download link for that tag and name.
    nonisolated static func isAsset(_ url: URL, tag: String, name: String) -> Bool {
        url.absoluteString == assetBase + tag + "/" + name
    }

    /// Whether the island should offer `version` now: not a skipped one, and either new to you or due
    /// again (`remindAfter`, set when it was offered and when you clicked Later).
    nonisolated static func shouldOffer(_ version: String, announced: String, skipped: String,
                                        remindAfter: Date, now: Date) -> Bool {
        guard version != skipped else { return false }
        return version != announced || now >= remindAfter
    }

    /// The newest release worth offering to `current`: finals only, unless `current` is itself a
    /// pre-release (then newer pre-releases too). Drafts never count.
    nonisolated static func newest(in releases: [[String: Any]], newerThan current: ReleaseVersion) -> Release? {
        var best: (ReleaseVersion, Release)?
        for entry in releases {
            guard let (version, release) = release(from: entry) else { continue }
            if version.isPrerelease && !current.isPrerelease { continue }
            guard version > current else { continue }
            if best == nil || version > best!.0 { best = (version, release) }
        }
        return best?.1
    }

    /// Pure (tested): the notes of every release newer than `current` (pre-releases only for a
    /// pre-release), newest first, each under its version — so someone on 1.0.3 offered 1.1.1 also
    /// reads what 1.1.0 added. One release: its notes as they are.
    nonisolated static func notesSince(in releases: [[String: Any]], newerThan current: ReleaseVersion, limit: Int = 6) -> String {
        var newer: [(ReleaseVersion, Release)] = []
        for entry in releases {
            guard let (version, release) = release(from: entry) else { continue }
            if version.isPrerelease && !current.isPrerelease { continue }
            guard version > current else { continue }
            newer.append((version, release))
        }
        newer.sort { $0.0 > $1.0 }
        guard newer.count > 1 else { return newer.first?.1.notes ?? "" }
        return newer.prefix(limit)
            .map { "## Hoverbird \($0.1.version)\n\n\($0.1.notes.trimmingCharacters(in: .whitespacesAndNewlines))" }
            .joined(separator: "\n\n")
    }

    /// The newest release of all (pre-releases too: someone building from source follows main,
    /// which is ahead of every release). For a build made from source.
    nonisolated static func newest(in releases: [[String: Any]]) -> Release? {
        var best: (ReleaseVersion, Release)?
        for entry in releases {
            guard let (version, release) = release(from: entry) else { continue }
            if best == nil || version > best!.0 { best = (version, release) }
        }
        return best?.1
    }

    /// GitHub's compare of this build's commit (base) with a release tag (head) — "ahead": the release
    /// has commits the build doesn't; "behind": the build has commits the release doesn't — plus
    /// whether the build had uncommitted changes. A commit GitHub doesn't know answers 404.
    nonisolated static func sourceStatus(compareStatus: String?, notFound: Bool = false, dirty: Bool = false) -> SourceStatus {
        if notFound { return .notOnGitHub }
        switch compareStatus {
        case "ahead": return dirty ? .custom : .behind
        case "identical": return dirty ? .unreleased : .upToDate
        case "behind": return .unreleased
        default: return .custom
        }
    }

    /// What Settings › About says about a build made from source, next to the newest release.
    nonisolated static func parityText(_ status: SourceStatus, release: String) -> String {
        switch status {
        case .behind: return "Hoverbird \(release) is available"
        case .upToDate: return "You have the latest version — the same as Hoverbird \(release), which everyone gets"
        case .unreleased: return "Your build has changes that aren't released yet: people who install Hoverbird \(release) don't have them"
        case .custom: return "Hoverbird \(release) is out — your build has changes that aren't in it"
        case .notOnGitHub: return "Your build is made from commits that aren't on GitHub: nobody else has them yet"
        }
    }

    func start() {
        timer?.invalidate()
        announceFinishedUpdate()
        // A first look shortly after launch, then hourly; GitHub is asked only once a check is due (a day
        // after the last one that worked) — so a Mac that sleeps through the timer still hears soon.
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { MainActor.assumeIsolated { UpdateChecker.shared.checkIfDue() } }
        let timer = Timer(timeInterval: 3600, repeats: true) { _ in
            MainActor.assumeIsolated { UpdateChecker.shared.checkIfDue() }
        }
        timer.tolerance = 300
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Just after waking there's often no network yet: look a minute later.
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { MainActor.assumeIsolated { UpdateChecker.shared.checkIfDue() } }
        }
    }

    private func checkIfDue() {
        guard Defaults[.checkForUpdates],
              Self.isDue(now: Date(), lastSuccess: Defaults[.lastUpdateCheck], lastFailure: lastFailure, failures: failures) else { return }
        Task { await check(announce: true) }
    }

    /// Due a day after the last check that worked (23 h, so a daily rhythm doesn't drift). After a failed
    /// one — automatic or Check Now — as soon as its retry delay has passed, until one works.
    nonisolated static func isDue(now: Date, lastSuccess: Date, lastFailure: Date, failures: Int) -> Bool {
        if failures > 0 { return now.timeIntervalSince(lastFailure) >= retryDelay(failures: failures) }
        return now.timeIntervalSince(lastSuccess) > 23 * 3600
    }

    /// After a failed check: 10 minutes, then 20, 40, 80 — at most two hours.
    nonisolated static func retryDelay(failures: Int) -> TimeInterval {
        guard failures > 0 else { return 0 }
        return min(10 * 60 * pow(2, Double(min(failures, 8) - 1)), 2 * 3600)
    }

    /// A check that didn't get an answer: say so, and try again after the retry delay (not a day later).
    private func failed(_ reason: String) {
        lastResult = reason + (Defaults[.checkForUpdates] ? " — trying again soon" : "")
        failures += 1
        lastFailure = Date()
        retryTask?.cancel()
        let delay = Self.retryDelay(failures: failures)
        retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay + 5))
            guard !Task.isCancelled else { return }
            self?.checkIfDue()
        }
    }

    private func noteSuccess() {
        failures = 0
        lastFailure = .distantPast
        retryTask?.cancel()
    }

    /// Just restarted into an update: say so once.
    private func announceFinishedUpdate() {
        let pending = Defaults[.pendingUpdateVersion]
        guard !pending.isEmpty else { return }
        Defaults[.pendingUpdateVersion] = ""
        UpdateInstaller.removeStagedApp()
        guard Self.currentVersion?.description == pending else { return }
        Defaults[.lastUpdateCheck] = .distantPast   // look again later today: there may be another
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            IslandActivityHub.shared.showPill(.info(symbol: "checkmark.seal.fill",
                                                    text: "Updated to Hoverbird \(pending)", tint: .green), duration: 4)
        }
    }

    /// Asks GitHub for the releases. `announce`: offer a newly found release in the island once.
    func check(announce: Bool) async {
        guard !checking else { return }
        let current = Self.currentVersion
        let commit = Self.sourceCommit
        guard current != nil || commit != nil else {
            lastResult = "A build Hoverbird can't compare with releases (made outside a git checkout)"
            return
        }
        checking = true
        defer { checking = false }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        do {
            guard let releases = try await Self.getJSON("\(Self.apiBase)/releases?per_page=20", session: session) as? [[String: Any]] else {
                failed("Couldn't check for updates (GitHub answered unexpectedly)")
                return
            }
            var found: Release?
            var replacesChanges = false
            var sourceNote: String?
            if let current {
                found = Self.newest(in: releases, newerThan: current)
                // Skipping versions? What's New lists every one of them, not only the newest.
                found?.notes = Self.notesSince(in: releases, newerThan: current)
            } else if let commit, let newest = Self.newest(in: releases) {
                let (code, comparison) = try await Self.getJSONWithStatus("\(Self.apiBase)/compare/\(commit)...\(newest.tag)?per_page=1",
                                                                          session: session)
                guard code == 200 || code == 404 else {
                    failed("Couldn't compare your build with Hoverbird \(newest.version) (GitHub answered \(code))")
                    return
                }
                let status = Self.sourceStatus(compareStatus: (comparison as? [String: Any])?["status"] as? String,
                                               notFound: code == 404, dirty: Self.sourceDirty)
                switch status {
                case .behind: found = newest
                case .custom: found = newest; replacesChanges = true
                case .upToDate, .unreleased, .notOnGitHub: found = nil
                }
                sourceNote = found == nil ? Self.parityText(status, release: newest.version) : nil
            }
            Defaults[.lastUpdateCheck] = Date()
            noteSuccess()
            available = found
            availableReplacesChanges = replacesChanges
            if let found {
                lastResult = replacesChanges
                    ? Self.parityText(.custom, release: found.version)
                    : Self.parityText(.behind, release: found.version)
                // Builds with changes of their own aren't nagged; Settings › About still offers it.
                if announce, !replacesChanges,
                   Self.shouldOffer(found.version, announced: Defaults[.announcedUpdate], skipped: Defaults[.skippedUpdate],
                                    remindAfter: Defaults[.updateRemindAfter], now: Date()) {
                    presentOffer(found)
                }
            } else {
                lastResult = sourceNote ?? "You have the latest version"
            }
        } catch {
            failed("Couldn't check for updates (\(error.localizedDescription))")
        }
    }

    private static func getJSON(_ url: String, session: URLSession) async throws -> Any? {
        let (code, json) = try await getJSONWithStatus(url, session: session)
        return code == 200 ? json : nil
    }

    /// The HTTP status and, for a 200, the JSON.
    private static func getJSONWithStatus(_ url: String, session: URLSession) async throws -> (Int, Any?) {
        guard let url = URL(string: url) else { return (0, nil) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Hoverbird/\(currentVersion?.description ?? "dev")", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (code, code == 200 ? try JSONSerialization.jsonObject(with: data) : nil)
    }

    // MARK: The island offer

    /// Offers `release` in the island — not over a full-screen video or the lock screen: then a bit later.
    private func presentOffer(_ release: Release, attempt: Int = 0) {
        offerRetryTask?.cancel()
        guard UpdateInstaller.shared.phase == .idle, available == release else { return }
        if CinemaMode.shared.isActive || IslandLockScreen.shared.isLocked {
            guard attempt < 60 else { return }
            offerRetryTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(120))
                guard !Task.isCancelled else { return }
                self?.presentOffer(release, attempt: attempt + 1)
            }
            return
        }
        Defaults[.announcedUpdate] = release.version
        // Unanswered (it timed out while you were away): offered again at the next daily check.
        Defaults[.updateRemindAfter] = Date().addingTimeInterval(Self.remindAfterUnanswered)
        offer = release
        hideOfferLater(after: Self.offerShownFor)
    }

    /// "Later" (in the island or the update window): offered again in three days.
    func later() {
        if let version = (offer ?? available)?.version {
            Defaults[.announcedUpdate] = version
            Defaults[.updateRemindAfter] = Date().addingTimeInterval(Self.remindAfterLater)
        }
        dismissOffer()
    }

    /// The pointer on the offer keeps it.
    func holdOffer(_ hovering: Bool) {
        guard offer != nil else { return }
        offerHideTask?.cancel()
        if !hovering { hideOfferLater(after: 3) }
    }

    func dismissOffer() {
        offerHideTask?.cancel()
        offer = nil
    }

    /// "What's New" in the island (or the menu bar): Settings › About, where the notes and Update Now are.
    func openOffer() {
        dismissOffer()
        Self.showInSettings()
    }

    static func showInSettings() {
        SettingsWindowController.shared.showWindow(page: "About")
    }

    /// "Skip This Version" in the update window.
    func skip(_ release: Release) {
        Defaults[.skippedUpdate] = release.version
        dismissOffer()
    }

    private func hideOfferLater(after seconds: TimeInterval) {
        offerHideTask?.cancel()
        offerHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.offer = nil
        }
    }
}

/// Settings › About › Updates.
struct UpdatesSettingsSection: View {
    @ObservedObject private var updates = UpdateChecker.shared
    @ObservedObject private var installer = UpdateInstaller.shared
    @Default(.checkForUpdates) private var checkForUpdates
    @Default(.lastUpdateCheck) private var lastUpdateCheck
    @State private var filesSize: Int64?

    var body: some View {
        Section {
            HStack {
                Text("This version")
                Spacer()
                Text(UpdateChecker.currentDescription)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            HStack {
                Text(updates.lastResult ?? (lastUpdateCheck == .distantPast
                     ? "Not checked yet"
                     : "Last checked \(lastUpdateCheck.formatted(date: .abbreviated, time: .shortened))"))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(updates.checking ? "Checking…" : "Check for New Releases") { Task { await updates.check(announce: false) } }
                    .disabled(updates.checking || installer.isWorking)
                    .accessibilityIdentifier("updates.check")
            }
            // What's new, and Update Now right under it (the release being installed while one runs).
            if let release = installer.isWorking ? (installer.release ?? updates.available) : updates.available {
                UpdateDetailsView(release: release)
            }
            Defaults.Toggle("Check for updates once a day", key: .checkForUpdates)
            if let filesSize, filesSize > 0, !installer.isWorking {
                HStack {
                    Text("Downloaded source and build files")
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: filesSize, countStyle: .file))
                        .foregroundStyle(.secondary)
                    Button("Remove") {
                        UpdateInstaller.removeWorkFiles()
                        self.filesSize = 0
                    }
                    .help("Frees the space. The next update downloads the source again and takes a few minutes longer.")
                }
            }
        } header: {
            Text("Updates")
        } footer: {
            Text(UpdateInstaller.method == .download
                 ? "Once a day Hoverbird asks GitHub (api.github.com) whether a newer release exists — nothing about you is sent. Update Now downloads it from github.com, checks that it's signed with Hoverbird's release key and restarts into it; your settings and permissions stay. Nothing is downloaded or installed until you click Update Now."
                 : "Once a day Hoverbird asks GitHub (api.github.com) whether a newer release exists — nothing about you is sent. You built this copy yourself, so Update Now downloads that release's source from github.com, checks that it's signed by Hoverbird's developer, builds it on this Mac with Apple's Command Line Tools and restarts into it. Nothing is downloaded or installed until you click Update Now.")
        }
        .task(id: installer.isWorking) {
            guard !installer.isWorking else { return }
            filesSize = await UpdateInstaller.workFilesSize()
        }
    }
}
