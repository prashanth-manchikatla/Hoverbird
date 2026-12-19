//
//  AskAppFinder.swift
//  Hoverbird · Ask Hoverbird
//
//  Finds an app by the name you said ("open Safari", "launch Xcode", "quit Spotify", "switch to
//  WhatsApp"), the way Siri does: the apps in /Applications, /System/Applications (and their Utilities
//  folders) and ~/Applications, including the web apps Safari, Chrome and Brave put there ("open
//  YouTube" opens the YouTube web app). The matching itself (AskAppMatch) is plain code with no Mac
//  calls, so the tests run it on a made-up list of apps.
//

import AppKit
import ApplicationServices

/// An app on this Mac (or a running one).
struct AskAppEntry: Equatable, Sendable {
    /// The app's name ("Safari", "YouTube", "Visual Studio Code").
    let name: String
    let path: String
    var bundleID: String? = nil
    /// Where it was found, best first: 0 /Applications, 1 /System/Applications, 2 ~/Applications (web
    /// apps), 3 elsewhere (CoreServices). The same name in two places: the lower one wins.
    var rank = 0
    /// Running: its process.
    var pid: pid_t? = nil
}

/// Matching a spoken name to an app: aliases ("vs code" → Code / Visual Studio Code), the exact name,
/// whole words at the start or end ("teams" → Microsoft Teams, "sublime" → Sublime Text), the start of
/// the name, then a close spelling ("slak" → Slack).
enum AskAppMatch {
    /// Lower case, letters and digits only: "Visual Studio Code.app" → "visualstudiocode".
    static func key(_ name: String) -> String {
        var n = name.lowercased()
        if n.hasSuffix(".app") { n.removeLast(4) }
        return String(n.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    private static func words(_ name: String) -> [String] {
        AskWords.clean(name, lowercase: true).split(separator: " ").map(String.init)
    }

    /// The best app for `said`, or nil.
    static func best(for said: String, in apps: [AskAppEntry]) -> AskAppEntry? {
        let wanted = key(said)
        guard wanted.count >= 2, !apps.isEmpty else { return nil }
        let ordered = apps.sorted { ($0.rank, $0.name.count, $0.name) < ($1.rank, $1.name.count, $1.name) }
        // 1. A known alias, in the alias's own order ("vs code" → Code before Visual Studio Code).
        for name in AskApps.candidates(for: said) {
            if let hit = ordered.first(where: { key($0.name) == key(name) }) { return hit }
        }
        // 2. The exact name (spaces and capitals don't count: "face time" → FaceTime).
        if let hit = ordered.first(where: { key($0.name) == wanted }) { return hit }
        // "apple notes", "apple maps": Apple's apps go by the plain name.
        let spoken = words(said)
        if spoken.count > 1, spoken[0] == "apple", let hit = best(for: spoken.dropFirst().joined(separator: " "), in: apps) { return hit }
        // 3. Whole words at the end or the start ("teams" → Microsoft Teams, "sublime" → Sublime Text).
        let saidWords = words(said)
        if !saidWords.isEmpty {
            func ends(_ app: AskAppEntry) -> Bool {
                let w = words(app.name)
                return w.count > saidWords.count && Array(w.suffix(saidWords.count)) == saidWords
            }
            func starts(_ app: AskAppEntry) -> Bool {
                let w = words(app.name)
                return w.count > saidWords.count && Array(w.prefix(saidWords.count)) == saidWords
            }
            if let hit = ordered.first(where: ends) { return hit }
            if let hit = ordered.first(where: starts) { return hit }
        }
        // 4. The start of the name ("calc" → Calculator).
        if wanted.count >= 3, let hit = ordered.first(where: { key($0.name).hasPrefix(wanted) }) { return hit }
        // 5. A close spelling: one letter off (two for long names).
        if wanted.count >= 4 {
            let allowed = wanted.count >= 8 ? 2 : 1
            let close = ordered.map { ($0, AskFormat.editDistance(key($0.name), wanted)) }.filter { $0.1 <= allowed }
            if let best = close.min(by: { $0.1 < $1.1 }) { return best.0 }
        }
        return nil
    }
}

@MainActor
enum AskAppFinder {
    /// Folders searched, best first (with their rank), and how deep: a folder that isn't an app
    /// (Utilities, "Brave Browser Apps", "Adobe Photoshop 2025") is looked into once.
    private static var folders: [(path: String, rank: Int)] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [("/Applications", 0), ("/System/Applications", 1), (home + "/Applications", 2),
                ("/System/Library/CoreServices/Applications", 3)]
    }

    private static var cache: (date: Date, apps: [AskAppEntry])?

    /// Every app in the folders (cached for a minute: installing one shows up after that).
    static func installed() -> [AskAppEntry] {
        if let cache, Date().timeIntervalSince(cache.date) < 60 { return cache.apps }
        var apps: [AskAppEntry] = []
        let fm = FileManager.default
        func add(_ url: URL, rank: Int) {
            apps.append(AskAppEntry(name: url.deletingPathExtension().lastPathComponent, path: url.path, rank: rank))
        }
        // Not .skipsHiddenFiles: macOS marks /Applications/Safari.app (a link into the system's Cryptex) hidden.
        func list(_ url: URL) -> [URL] {
            ((try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                .filter { !$0.lastPathComponent.hasPrefix(".") }
        }
        for folder in folders {
            for item in list(URL(fileURLWithPath: folder.path, isDirectory: true)) {
                if item.pathExtension == "app" {
                    add(item, rank: folder.rank)
                } else if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    for app in list(item) where app.pathExtension == "app" { add(app, rank: folder.rank) }
                }
            }
        }
        // Finder lives in CoreServices itself.
        add(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), rank: 3)
        cache = (Date(), apps)
        return apps
    }

    /// Apps running now (with a Dock icon), Hoverbird left out.
    static func running() -> [AskAppEntry] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, !app.isTerminated, app.processIdentifier != getpid() else { return nil }
            let name = app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? ""
            guard !name.isEmpty else { return nil }
            return AskAppEntry(name: name, path: app.bundleURL?.path ?? "", bundleID: app.bundleIdentifier, rank: 0, pid: app.processIdentifier)
        }
    }

    /// The installed app for a spoken name.
    static func find(_ said: String) -> AskAppEntry? {
        AskAppMatch.best(for: said, in: installed())
    }

    /// The running app for a spoken name ("quit spotify"): its own name first, then the installed app's
    /// (a web app runs under its own name too).
    static func findRunning(_ said: String) -> AskAppEntry? {
        let open = running()
        if let hit = AskAppMatch.best(for: said, in: open) { return hit }
        if let app = find(said) { return open.first { $0.path == app.path } }
        return nil
    }

    /// Hoverbird itself, by any name ("quit hoverbird").
    static func isHoverbird(_ said: String) -> Bool {
        ["hoverbird", "hover bird", "the island", "island"].contains(said.lowercased())
    }

    // MARK: Doing it

    /// Opens (or, already running, brings forward) the app at `path`. Returns its process, or why not.
    static func open(_ app: AskAppEntry) async -> Result<NSRunningApplication, Error> {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do {
            let running = try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path), configuration: configuration)
            return .success(running)
        } catch {
            return .failure(error)
        }
    }

    /// Brings a running app to the front. Through Launch Services, like the Dock: macOS then switches to
    /// the Space its window is on (its full-screen Space too), and a hidden app shows again.
    static func bringForward(_ app: AskAppEntry) async -> Bool {
        if let pid = app.pid, let running = NSRunningApplication(processIdentifier: pid), running.isHidden { running.unhide() }
        guard !app.path.isEmpty else {
            return app.pid.flatMap { NSRunningApplication(processIdentifier: $0)?.activate() } ?? false
        }
        if case .success = await open(app) { return true }
        return app.pid.flatMap { NSRunningApplication(processIdentifier: $0)?.activate() } ?? false
    }

    /// The app's first window this desktop can tile, waiting up to `timeout` for one to appear (an app
    /// that's just opening, or one coming out of hiding).
    static func waitForWindow(pid: pid_t, timeout: TimeInterval) async -> WindowInfo? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let window = WindowTiler.shared.windows(ofPID: pid).first { return window }
            try? await Task.sleep(for: .milliseconds(150))
        } while Date() < deadline
        return nil
    }

    /// Quits an app the normal way (⌘Q) or at once (`force`). Waits up to `wait` to see it go: an app with
    /// unsaved work asks you first, and that question is the app's own.
    static func quit(pid: pid_t, force: Bool, wait: TimeInterval) async -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return true }
        _ = force ? app.forceTerminate() : app.terminate()
        let deadline = Date().addingTimeInterval(wait)
        while Date() < deadline {
            if app.isTerminated { return true }
            try? await Task.sleep(for: .milliseconds(120))
        }
        return app.isTerminated
    }
}
