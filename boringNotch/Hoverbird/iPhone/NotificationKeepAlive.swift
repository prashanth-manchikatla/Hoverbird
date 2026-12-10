//
//  NotificationKeepAlive.swift
//  Hoverbird
//
//  Keeps the chat apps you choose (Slack by default) running in the background, hidden, so
//  their messages reach Notification Center — and so the island.
//
//  Why: when an app is installed on both your iPhone and this Mac, macOS shows its notifications
//  only from the Mac app, never from the iPhone one (support.apple.com/120684). So while Slack for
//  Mac is closed, no Slack message reaches this Mac at all — not even the ones your iPhone gets.
//
//  How: a few seconds after Hoverbird starts, and 20 s after one of these apps quits, it is opened
//  without being activated or shown. Slack gets `--startup` (its own "opened at login" mode), which
//  keeps it hidden. Another app that brings a window forward anyway within a few seconds is hidden
//  again and the app you were in gets focus back. At most three opens per app in ten minutes (one
//  that keeps quitting is left alone), and never while the Mac is shutting down or logging out.
//  Nothing polls: it reacts to app launch/quit notifications only.
//

import AppKit
import Combine
import Defaults

struct KeepAliveApp: Identifiable, Equatable {
    let bundleID: String
    let name: String
    /// Launch arguments that start the app in the background, if it has them.
    var arguments: [String] = []
    var id: String { bundleID }
}

@MainActor
final class NotificationKeepAlive {
    static let shared = NotificationKeepAlive()

    /// Chat apps whose messages often go to the iPhone while the Mac app is closed.
    static let known: [KeepAliveApp] = [
        KeepAliveApp(bundleID: "com.tinyspeck.slackmacgap", name: "Slack", arguments: ["--startup"]),
        KeepAliveApp(bundleID: "com.microsoft.teams2", name: "Microsoft Teams"),
        KeepAliveApp(bundleID: "net.whatsapp.WhatsApp", name: "WhatsApp"),
        KeepAliveApp(bundleID: "com.hnc.Discord", name: "Discord"),
        KeepAliveApp(bundleID: "ru.keepcoder.Telegram", name: "Telegram"),
        KeepAliveApp(bundleID: "org.whispersystems.signal-desktop", name: "Signal"),
        KeepAliveApp(bundleID: "com.facebook.archon", name: "Messenger"),
    ]

    nonisolated static let startDelay: TimeInterval = 6
    nonisolated static let relaunchDelay: TimeInterval = 20
    nonisolated static let maxOpens = 3
    nonisolated static let openWindow: TimeInterval = 600
    /// An app that comes forward this soon after Hoverbird opened it is put away again.
    nonisolated static let focusGuard: TimeInterval = 12

    private var started = false
    private var poweringOff = false
    private var opens: [String: [Date]] = [:]
    /// Apps without a background mode that Hoverbird just opened, and the app that had focus then.
    private var watching: [String: (date: Date, previous: NSRunningApplication?)] = [:]
    private var pending: [String: Task<Void, Never>] = [:]
    private var observers: [NSObjectProtocol] = []
    private var cancellable: AnyCancellable?

    private init() {}

    /// The known apps that are installed on this Mac.
    static var installed: [KeepAliveApp] {
        known.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
    }

    func start() {
        guard !started else { return }
        started = true
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                            object: nil, queue: .main) { note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { if let id { NotificationKeepAlive.shared.didQuit(id) } }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                            object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { if let app { NotificationKeepAlive.shared.didActivate(app) } }
        })
        observers.append(center.addObserver(forName: NSWorkspace.willPowerOffNotification,
                                            object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { NotificationKeepAlive.shared.poweringOff = true }
        })
        // At startup after a short pause; when you switch an app on in Settings, right away.
        var first = true
        cancellable = Defaults.publisher(.keepAppsOpenForNotifications)
            .map(\.newValue)
            .receive(on: RunLoop.main)
            .sink { [weak self] ids in
                guard let self else { return }
                let delay = first ? Self.startDelay : 0.5
                first = false
                for id in ids { self.schedule(id, after: delay) }
            }
    }

    func isKeptOpen(_ bundleID: String) -> Bool {
        Defaults[.keepAppsOpenForNotifications].contains(bundleID)
    }

    func setKeptOpen(_ bundleID: String, _ on: Bool) {
        var ids = Defaults[.keepAppsOpenForNotifications]
        ids.removeAll { $0 == bundleID }
        if on {
            ids.append(bundleID)
        } else {
            pending[bundleID]?.cancel()
            pending[bundleID] = nil
        }
        Defaults[.keepAppsOpenForNotifications] = ids
    }

    private func didQuit(_ bundleID: String) {
        guard isKeptOpen(bundleID) else { return }
        schedule(bundleID, after: Self.relaunchDelay)
    }

    private func schedule(_ bundleID: String, after delay: TimeInterval) {
        pending[bundleID]?.cancel()
        pending[bundleID] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.pending[bundleID] = nil
            self.openIfNeeded(bundleID)
        }
    }

    private func openIfNeeded(_ bundleID: String) {
        let now = Date()
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        let history = (opens[bundleID] ?? []).filter { now.timeIntervalSince($0) < Self.openWindow }
        guard Self.shouldOpen(keptOpen: isKeptOpen(bundleID), running: running, poweringOff: poweringOff,
                              recentOpens: history, now: now),
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        opens[bundleID] = history + [now]
        let arguments = Self.known.first { $0.bundleID == bundleID }?.arguments ?? []
        // An app with a background mode stays hidden by itself; only the others are watched, so
        // opening one of those yourself a moment later is never undone.
        watching[bundleID] = arguments.isEmpty ? (now, NSWorkspace.shared.frontmostApplication) : nil
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.hides = true
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = false
        configuration.arguments = arguments
        NSWorkspace.shared.openApplication(at: url, configuration: configuration, completionHandler: nil)
    }

    /// Came forward by itself right after Hoverbird opened it: hide it and give focus back.
    private func didActivate(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, let opened = watching.removeValue(forKey: id),
              Date().timeIntervalSince(opened.date) < Self.focusGuard else { return }
        app.hide()
        if let previous = opened.previous, !previous.isTerminated, previous.bundleIdentifier != id {
            previous.activate()
        }
    }

    /// Open it now? (Pure, unit-tested.)
    nonisolated static func shouldOpen(keptOpen: Bool, running: Bool, poweringOff: Bool,
                                       recentOpens: [Date], now: Date) -> Bool {
        guard keptOpen, !running, !poweringOff else { return false }
        return recentOpens.filter { now.timeIntervalSince($0) < openWindow }.count < maxOpens
    }
}
