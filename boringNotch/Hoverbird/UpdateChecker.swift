//
//  UpdateChecker.swift
//  Hoverbird
//
//  Hoverbird doesn't update itself. So that you hear about fixes (security ones included), it
//  asks GitHub once a day whether a newer release exists and, if there is one, says so once in
//  the island and in Settings › About, with a link to the release page — where you download it
//  and can verify it (README › Verify a download). Nothing is downloaded or installed for you.
//  The request goes to api.github.com, carries no cookies and nothing about you but the version
//  in its User-Agent, and can be turned off in Settings › About.
//

import AppKit
import Defaults
import SwiftUI

extension Defaults.Keys {
    static let checkForUpdates = Key<Bool>("checkForUpdates", default: true)
    static let lastUpdateCheck = Key<Date>("lastUpdateCheck", default: .distantPast)
    /// The newest version already announced in the island (each one is announced once).
    static let announcedUpdate = Key<String>("announcedUpdate", default: "")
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
    static let repository = "prashanth-manchikatla/Hoverbird"

    struct Release: Equatable {
        let version: String
        let page: URL
    }

    /// A newer release than this one, once a check found it.
    @Published private(set) var available: Release?
    @Published private(set) var checking = false
    @Published private(set) var lastResult: String?

    private var timer: Timer?

    /// This build's release version (HBReleaseVersion, written by the release workflow). Nil for a
    /// build you made yourself ("dev"): those aren't compared with releases.
    nonisolated static var currentVersion: ReleaseVersion? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "HBReleaseVersion") as? String,
              raw != "dev", !raw.hasPrefix("__") else { return nil }
        return ReleaseVersion(raw)
    }

    /// The newest release worth offering to `current`: finals only, unless `current` is itself a
    /// pre-release (then newer pre-releases too). Drafts never count.
    nonisolated static func newest(in releases: [[String: Any]], newerThan current: ReleaseVersion) -> Release? {
        var best: (ReleaseVersion, Release)?
        for entry in releases {
            guard (entry["draft"] as? Bool) != true,
                  let tag = entry["tag_name"] as? String, let version = ReleaseVersion(tag),
                  let pageText = entry["html_url"] as? String, let page = URL(string: pageText),
                  page.scheme == "https", page.host == "github.com" else { continue }
            if version.isPrerelease && !current.isPrerelease { continue }
            guard version > current else { continue }
            if best == nil || version > best!.0 { best = (version, Release(version: version.description, page: page)) }
        }
        return best?.1
    }

    func start() {
        timer?.invalidate()
        // A first look shortly after launch, then every few hours (each one checks at most once a day).
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { [weak self] in self?.checkIfDue() }
        let timer = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
        timer.tolerance = 600
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func checkIfDue() {
        guard Defaults[.checkForUpdates], Date().timeIntervalSince(Defaults[.lastUpdateCheck]) > 23 * 3600 else { return }
        Task { await check(announce: true) }
    }

    /// Asks GitHub for the releases. `announce`: show a newly found release in the island once.
    func check(announce: Bool) async {
        guard !checking else { return }
        guard let current = Self.currentVersion else {
            lastResult = "A build you made yourself — it isn't compared with releases"
            return
        }
        checking = true
        defer { checking = false }
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repository)/releases?per_page=20")!,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Hoverbird/\(current)", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let releases = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                lastResult = "Couldn't check for updates (GitHub answered unexpectedly)"
                return
            }
            Defaults[.lastUpdateCheck] = Date()
            available = Self.newest(in: releases, newerThan: current)
            if let available {
                lastResult = "Hoverbird \(available.version) is available"
                if announce, Defaults[.announcedUpdate] != available.version {
                    Defaults[.announcedUpdate] = available.version
                    IslandActivityHub.shared.showPill(.info(symbol: "arrow.down.circle",
                                                            text: "Hoverbird \(available.version) is available — Settings › About",
                                                            tint: .white), duration: 5)
                }
            } else {
                lastResult = "You have the latest version"
            }
        } catch {
            lastResult = "Couldn't check for updates (\(error.localizedDescription))"
        }
    }
}

/// Settings › About › Updates.
struct UpdatesSettingsSection: View {
    @ObservedObject private var updates = UpdateChecker.shared
    @Default(.checkForUpdates) private var checkForUpdates
    @Default(.lastUpdateCheck) private var lastUpdateCheck

    var body: some View {
        Section {
            HStack {
                Text("This version")
                Spacer()
                Text(UpdateChecker.currentVersion?.description ?? "your own build")
                    .foregroundStyle(.secondary)
            }
            if let release = updates.available {
                HStack {
                    Text("Hoverbird \(release.version) is available")
                    Spacer()
                    Button("View release") { NSWorkspace.shared.open(release.page) }
                }
            }
            HStack {
                Text(updates.lastResult ?? (lastUpdateCheck == .distantPast
                     ? "Not checked yet"
                     : "Last checked \(lastUpdateCheck.formatted(date: .abbreviated, time: .shortened))"))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(updates.checking ? "Checking…" : "Check now") { Task { await updates.check(announce: false) } }
                    .disabled(updates.checking)
            }
            Defaults.Toggle("Check for updates once a day", key: .checkForUpdates)
        } header: {
            Text("Updates")
        } footer: {
            Text("Hoverbird asks GitHub (api.github.com) whether a newer release exists — nothing about you is sent — and never downloads or installs anything itself. Download a new version from its release page and check it with the commands in its release notes.")
        }
    }
}
