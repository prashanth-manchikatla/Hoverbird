//
//  PermissionHealth.swift
//  Hoverbird
//
//  Hoverbird notices when macOS has switched off a permission it had — after an update or a reinstall
//  signed with a different key, a reset in System Settings, or macOS itself — instead of features
//  quietly stopping. (The Netflix poster reads the playing title with Accessibility: without it the
//  island just shows the Netflix tile, and nothing said why.)
//
//  It remembers which permissions Hoverbird has had. When one of them is gone, the island says so for a
//  minute (as long as the pointer is on it), with Fix: the setup screen, where Allow All asks for exactly
//  what's missing. Missed, it comes back half an hour later while the permission is still off — until
//  you say Later. Permissions you never gave are never mentioned. It also remembers which key signed the
//  copy that ran last, so it can say why: "this copy is signed differently". Checks are cheap status
//  reads (no dialogs) 20 seconds after launch, every 30 minutes and whenever Hoverbird comes to the
//  front. Settings › Permissions turns the alert off.
//

import AppKit
import ApplicationServices
import AVFoundation
import CoreBluetooth
import CoreGraphics
import CryptoKit
import Defaults
import Security
import SwiftUI

extension Defaults.Keys {
    /// The permissions Hoverbird has had (raw values): one of them missing now means macOS switched it off.
    static let permissionsHad = Key<[String]>("permissionsHad", default: [])
    /// The key that signed the copy that ran last ("cert:<sha256>" or "adhoc:<cdhash>").
    static let lastSigningIdentity = Key<String>("lastSigningIdentity", default: "")
    /// Say so in the island when macOS switches off a permission Hoverbird had.
    static let permissionAlerts = Key<Bool>("permissionAlerts", default: true)
    /// The missing permissions you said Later to: the island doesn't bring them up again, only new ones.
    static let permissionsAlertDeclined = Key<[String]>("permissionsAlertDeclined", default: [])
}

@MainActor
final class PermissionHealth: ObservableObject {
    static let shared = PermissionHealth()

    /// The permissions whose loss switches features off without a word.
    nonisolated static let watched: [HoverbirdPermission] = [
        .accessibility, .screenRecording, .camera, .microphone, .calendars, .reminders, .bluetooth,
    ]
    /// How long the alert stays in the island (the pointer on it keeps it).
    nonisolated static let alertShownFor: TimeInterval = 60
    /// A missed alert comes back this much later while the permission is still off (unless Later).
    nonisolated static let alertAgainAfter: TimeInterval = 30 * 60

    /// Hoverbird had these and macOS has switched them off.
    @Published private(set) var lost: [HoverbirdPermission] = []
    /// This copy is signed with another key than the copy that ran before — the usual reason.
    @Published private(set) var signatureChanged = false
    /// The island is showing the alert right now.
    @Published private(set) var alertVisible = false

    /// When the island last showed the alert (this run).
    private var lastAlert: Date = .distantPast
    private var checking = false
    private var timer: Timer?
    private var hideTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?

    func start() {
        let identity = Self.signingIdentity()
        signatureChanged = Self.identityChanged(previous: Defaults[.lastSigningIdentity], current: identity)
        if !identity.isEmpty { Defaults[.lastSigningIdentity] = identity }
        let defaults = UserDefaults.standard
        let seeded = Self.seeded(Defaults[.permissionsHad],
                                 axWasGranted: defaults.bool(forKey: "Hoverbird.axWasGranted"),
                                 screenWasGranted: defaults.bool(forKey: "Hoverbird.screenWasGranted"))
        if seeded != Defaults[.permissionsHad] { Defaults[.permissionsHad] = seeded }

        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { Task { await PermissionHealth.shared.check() } }
        let timer = Timer(timeInterval: 30 * 60, repeats: true) { _ in
            Task { @MainActor in await PermissionHealth.shared.check() }
        }
        timer.tolerance = 120
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in await PermissionHealth.shared.check() }
        }
    }

    /// Reads every watched permission (never asks), remembers the granted ones, and alerts about lost ones.
    func check() async {
        guard !checking, !BoringViewCoordinator.shared.firstLaunch else { return } // first run: the setup page asks
        // Locked, or every display asleep: ScreenCaptureKit sees no screen then — not a lost permission.
        guard !IslandLockScreen.shared.isLocked, !NSScreen.screens.isEmpty else { return }
        checking = true
        defer { checking = false }
        var granted = Self.readGranted()
        var had = Set(Defaults[.permissionsHad])
        // The quick Screen Recording check can say no while it's allowed: ask ScreenCaptureKit before calling it lost.
        if granted[.screenRecording] == false, had.contains(HoverbirdPermission.screenRecording.rawValue) {
            granted[.screenRecording] = await ScreenCapturePermission.probe()
        }
        for (permission, isGranted) in granted where isGranted { had.insert(permission.rawValue) }
        let remembered = had.sorted()
        if remembered != Defaults[.permissionsHad] { Defaults[.permissionsHad] = remembered }

        let now = Self.lost(had: had, granted: granted)
        if now != lost { lost = now }
        if lost.isEmpty {
            dismiss()
            if !Defaults[.permissionsAlertDeclined].isEmpty { Defaults[.permissionsAlertDeclined] = [] }
            return
        }
        let declined = Set(Defaults[.permissionsAlertDeclined])
        if Defaults[.permissionAlerts], !alertVisible, Self.worthAlerting(lost: lost, declined: declined),
           Self.alertDue(now: Date(), lastShown: lastAlert) {
            presentAlert()
        }
    }

    // MARK: The island alert

    private func presentAlert() {
        retryTask?.cancel()
        // Not over a full-screen video: check again a bit later (it may be fine by then).
        if CinemaMode.shared.isActive {
            checkAgain(after: 120)
            return
        }
        lastAlert = Date()
        alertVisible = true
        hideLater(after: Self.alertShownFor)
        // Still off half an hour from now (the alert went unseen, or Fix wasn't finished): it comes back.
        checkAgain(after: Self.alertAgainAfter + 5)
    }

    private func checkAgain(after seconds: TimeInterval) {
        retryTask?.cancel()
        retryTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await PermissionHealth.shared.check()
        }
    }

    /// The pointer on the alert keeps it.
    func hold(_ hovering: Bool) {
        guard alertVisible else { return }
        hideTask?.cancel()
        if !hovering { hideLater(after: 4) }
    }

    /// "Later": not brought up again for these (only if another goes missing); the menu bar and
    /// Settings › Permissions still offer Fix.
    func later() {
        Defaults[.permissionsAlertDeclined] = Array(Set(Defaults[.permissionsAlertDeclined]).union(lost.map(\.rawValue))).sorted()
        dismiss()
    }

    func dismiss() {
        hideTask?.cancel()
        retryTask?.cancel()
        if alertVisible { alertVisible = false }
    }

    /// "Fix": the setup screen, where Allow All asks for what's missing. (Left unfinished, the alert
    /// comes back with the next check that's due.)
    func fix() {
        dismiss()
        PermissionsSetupWindow.show()
    }

    private func hideLater(after seconds: TimeInterval) {
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.alertVisible = false
        }
    }

    // MARK: Reading (never asks)

    static func readGranted() -> [HoverbirdPermission: Bool] {
        [
            .accessibility: AXIsProcessTrusted(),
            .screenRecording: CGPreflightScreenCaptureAccess(),
            .camera: AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
            .microphone: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
            .calendars: EventKitAccess.hasFullAccessToEvents,
            .reminders: EventKitAccess.hasFullAccessToReminders,
            .bluetooth: CBManager.authorization == .allowedAlways,
        ]
    }

    /// "cert:<SHA-256 of the signing certificate>", or "adhoc:<code directory hash>" for an ad-hoc build
    /// (every ad-hoc build is a different app to macOS); empty when it can't be read.
    nonisolated static func signingIdentity() -> String {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dictionary = info as? [String: Any] else { return "" }
        if let certificates = dictionary[kSecCodeInfoCertificates as String] as? [SecCertificate],
           let leaf = certificates.first {
            let der = SecCertificateCopyData(leaf) as Data
            return "cert:" + SHA256.hash(data: der).map { String(format: "%02x", $0) }.joined()
        }
        if let unique = dictionary[kSecCodeInfoUnique as String] as? Data {
            return "adhoc:" + unique.map { String(format: "%02x", $0) }.joined()
        }
        return ""
    }

    // MARK: Decisions (pure, tested)

    nonisolated static func identityChanged(previous: String, current: String) -> Bool {
        guard !previous.isEmpty, !current.isEmpty, previous != current else { return false }
        // A certificate fingerprint of another length is the old SHA-1 form (test builds before 1.0.2),
        // not another key: can't tell, so not "changed".
        if previous.hasPrefix("cert:"), current.hasPrefix("cert:"), previous.count != current.count { return false }
        return true
    }

    /// First time this run, or again half an hour after the last one (it may have gone unseen).
    nonisolated static func alertDue(now: Date, lastShown: Date) -> Bool {
        now.timeIntervalSince(lastShown) >= alertAgainAfter
    }

    /// Alert only about something you haven't said Later to.
    nonisolated static func worthAlerting(lost: [HoverbirdPermission], declined: Set<String>) -> Bool {
        lost.contains { !declined.contains($0.rawValue) }
    }

    /// Had before, not granted now — in the setup screen's order.
    nonisolated static func lost(had: Set<String>, granted: [HoverbirdPermission: Bool]) -> [HoverbirdPermission] {
        watched.filter { had.contains($0.rawValue) && granted[$0] == false }
    }

    /// Hoverbird before this check existed only noted Accessibility and Screen Recording given in the setup screen.
    nonisolated static func seeded(_ had: [String], axWasGranted: Bool, screenWasGranted: Bool) -> [String] {
        var set = Set(had)
        if axWasGranted { set.insert(HoverbirdPermission.accessibility.rawValue) }
        if screenWasGranted { set.insert(HoverbirdPermission.screenRecording.rawValue) }
        return set.sorted()
    }

    /// "Accessibility", "Accessibility and Screen Recording", "Camera, Microphone and Reminders".
    nonisolated static func names(_ permissions: [HoverbirdPermission]) -> String {
        let titles = permissions.map(\.title)
        switch titles.count {
        case 0: return ""
        case 1: return titles[0]
        default: return titles.dropLast().joined(separator: ", ") + " and " + titles.last!
        }
    }

    nonisolated static func headline(lost: [HoverbirdPermission], signatureChanged: Bool) -> String {
        signatureChanged ? "macOS needs Hoverbird's permissions again"
                         : "macOS switched off \(names(lost)) for Hoverbird"
    }

    nonisolated static func explanation(lost: [HoverbirdPermission], signatureChanged: Bool) -> String {
        let uses = lost.first.map { "\($0.title): \($0.detail.prefix(1).lowercased() + $0.detail.dropFirst())" } ?? ""
        let why = signatureChanged
            ? "This copy is signed differently from the one you had, so macOS turned off \(names(lost))."
            : "Features that need \(lost.count == 1 ? "it" : "them") have stopped."
        return "\(why) \(uses). Fix asks for \(lost.count == 1 ? "it" : "them") again."
    }
}

/// The alert in the closed island: what's off, and Fix.
struct IslandPermissionAlertView: View {
    @ObservedObject private var health = PermissionHealth.shared

    var body: some View {
        VStack(alignment: .center, spacing: 6) {
            IslandCompactRow(sideWidth: 60) {
                Image(systemName: "lock.trianglebadge.exclamationmark.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.orange)
            } trailing: {
                Text("Permissions")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(PermissionHealth.headline(lost: health.lost, signatureChanged: health.signatureChanged))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(PermissionHealth.explanation(lost: health.lost, signatureChanged: health.signatureChanged))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 330, alignment: .leading)
            .padding(.horizontal, 4)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button { health.later() } label: {
                    Text("Later")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.white.opacity(0.14)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Won't bring these up again; the menu bar menu and Settings › Permissions have Fix any time")
                .accessibilityIdentifier("permissions.alert.later")
                Button { health.fix() } label: {
                    Label("Fix", systemImage: "lock.open.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.white))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Opens the setup screen: Allow All asks for what's missing")
                .accessibilityIdentifier("permissions.alert.fix")
            }
            .frame(width: 330)
            .padding(.horizontal, 4)
            .padding(.bottom, 12)
        }
        .contentShape(Rectangle())
        .onHover { health.hold($0) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("permissions.alert")
    }
}
