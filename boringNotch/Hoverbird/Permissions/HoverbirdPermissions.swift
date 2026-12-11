//
//  HoverbirdPermissions.swift
//  Hoverbird
//
//  Every macOS permission Hoverbird uses, in one place: what it's for, whether it's allowed, and
//  how to ask for it. `PermissionsSetup.allowAll()` asks for all of them one after another from a
//  single click. macOS still shows its own "Allow" for each (Accessibility and Screen Recording
//  are switches in System Settings) — no app can grant itself a permission — but nothing else is
//  needed: the list ticks itself off, and each feature switches itself on once allowed.
//
//  Reading the state never asks: nothing here shows a macOS dialog until "Allow All" or a row's
//  "Allow" is clicked.
//

import AppKit
import ApplicationServices
import AVFoundation
import CoreBluetooth
import CoreLocation
import CoreServices
import Defaults
import EventKit

enum HoverbirdPermission: String, CaseIterable, Identifiable {
    case camera, microphone, calendars, reminders, location, bluetooth, downloads, desktop, automation
    case accessibility, screenRecording

    var id: String { rawValue }

    /// The order "Allow All" asks in: quick macOS dialogs first, the two System Settings switches last.
    static let askingOrder: [HoverbirdPermission] = [
        .camera, .microphone, .calendars, .reminders, .location, .bluetooth, .downloads, .desktop, .automation,
        .accessibility, .screenRecording,
    ]

    var title: String {
        switch self {
        case .camera: "Camera"
        case .microphone: "Microphone"
        case .calendars: "Calendars"
        case .reminders: "Reminders"
        case .location: "Location"
        case .bluetooth: "Bluetooth"
        case .downloads: "Downloads folder"
        case .desktop: "Desktop folder"
        case .automation: "Control other apps"
        case .accessibility: "Accessibility"
        case .screenRecording: "Screen Recording"
        }
    }

    var detail: String {
        switch self {
        case .camera: "Mirror, photos and videos"
        case .microphone: "Sound in recordings and camera videos"
        case .calendars: "Agenda and next-meeting Live Activity"
        case .reminders: "Reminders next to your calendar"
        case .location: "Weather and your Wi-Fi network's name"
        case .bluetooth: "AirPods and device battery islands"
        case .downloads: "Finished-download alerts and Shelf"
        case .desktop: "Where screenshots and recordings are saved"
        case .automation: "Music, Spotify and Cinema in your browser"
        case .accessibility: "Notifications, iPhone Live Activities, the Netflix poster, window snapping, ⌘C ⌘C"
        case .screenRecording: "Screenshots, recordings and live video in the island"
        }
    }

    var symbol: String {
        switch self {
        case .camera: "camera.fill"
        case .microphone: "mic.fill"
        case .calendars: "calendar"
        case .reminders: "checklist"
        case .location: "location.fill"
        case .bluetooth: "dot.radiowaves.left.and.right"
        case .downloads: "arrow.down.circle.fill"
        case .desktop: "menubar.dock.rectangle"
        case .automation: "gearshape.2.fill"
        case .accessibility: "accessibility"
        case .screenRecording: "rectangle.dashed.badge.record"
        }
    }

    /// Allowed with a switch in System Settings rather than an "Allow" dialog.
    var usesSystemSettingsSwitch: Bool { self == .accessibility || self == .screenRecording }

    /// Its page in System Settings › Privacy & Security.
    var settingsURL: URL? {
        let anchor: String = switch self {
        case .camera: "Privacy_Camera"
        case .microphone: "Privacy_Microphone"
        case .calendars: "Privacy_Calendars"
        case .reminders: "Privacy_Reminders"
        case .location: "Privacy_LocationServices"
        case .bluetooth: "Privacy_Bluetooth"
        case .downloads, .desktop: "Privacy_FilesAndFolders"
        case .automation: "Privacy_Automation"
        case .accessibility: "Privacy_Accessibility"
        case .screenRecording: "Privacy_ScreenCapture"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
    }
}

enum PermissionState: Equatable {
    case granted
    case denied
    case notAsked
    /// Being asked right now (a macOS dialog, or waiting for the switch in System Settings).
    case asking
    /// Nothing to ask now; the text says why (e.g. macOS asks the first time it's used).
    case later(String)

    /// Nothing left to do for it.
    var isSettled: Bool {
        switch self {
        case .granted, .later: true
        default: false
        }
    }

    // Pure mappings from macOS's own statuses (unit-tested).

    /// What a request answered this run, else the status read from macOS.
    static func answered(_ granted: Bool?, else status: PermissionState) -> PermissionState {
        guard let granted else { return status }
        return granted ? .granted : .denied
    }

    static func from(av status: AVAuthorizationStatus) -> PermissionState {
        switch status {
        case .authorized: .granted
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    static func from(ek status: EKAuthorizationStatus) -> PermissionState {
        switch status {
        case .fullAccess: .granted
        case .notDetermined: .notAsked
        default: .denied // denied, restricted, or write-only (Hoverbird needs to read)
        }
    }

    static func from(location status: CLAuthorizationStatus, servicesEnabled: Bool) -> PermissionState {
        guard servicesEnabled else { return .later("Location Services is off on this Mac") }
        switch status {
        case .authorizedAlways: return .granted
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }

    static func from(bluetooth status: CBManagerAuthorization) -> PermissionState {
        switch status {
        case .allowedAlways: .granted
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    /// Automation is per app: every running one allowed → granted; one refused → denied; one not
    /// asked yet → notAsked; none running → macOS asks the first time Hoverbird controls one.
    static func from(automation results: [OSStatus]) -> PermissionState {
        let running = results.filter { $0 != AutomationTarget.notRunning }
        if running.isEmpty { return .later("macOS asks the first time Hoverbird controls one") }
        if running.contains(AutomationTarget.refused) { return .denied }
        if running.contains(AutomationTarget.notAsked) { return .notAsked }
        return running.allSatisfy { $0 == noErr } ? .granted : .notAsked
    }
}

/// The apps Hoverbird sends Apple Events to (music controllers, and Cinema's Fill / Stretch).
enum AutomationTarget {
    static let bundleIDs = [
        "com.apple.Music", "com.spotify.client", "com.apple.Safari",
        "com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi",
    ]
    static let refused: OSStatus = -1743     // errAEEventNotPermitted
    static let notAsked: OSStatus = -1744    // errAEEventWouldRequireUserConsent
    static let notRunning: OSStatus = -600   // procNotFound

    /// With `ask`, waits while macOS's dialog is up — call it off the main thread.
    nonisolated static func check(_ bundleID: String, ask: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        return withExtendedLifetime(target) {
            guard let desc = target.aeDesc else { return notRunning }
            return AEDeterminePermissionToAutomateTarget(desc, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask)
        }
    }

    @MainActor static var runningTargets: [String] {
        bundleIDs.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
    }
}

/// A protected folder (Downloads, Desktop). macOS can't be asked whether it's allowed without
/// asking you, so the answer is remembered from the last time Hoverbird read it here.
enum ProtectedFolder {
    static func url(for permission: HoverbirdPermission) -> URL? {
        switch permission {
        case .downloads: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        case .desktop: FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        default: nil
        }
    }

    static func key(_ permission: HoverbirdPermission) -> String { "Hoverbird.folderAccess.\(permission.rawValue)" }

    static func remembered(_ permission: HoverbirdPermission) -> PermissionState {
        switch UserDefaults.standard.string(forKey: key(permission)) {
        case "granted": .granted
        case "denied": .denied
        default: .notAsked
        }
    }

    /// Reads the folder: macOS asks the first time, and the read waits for your answer — so off the main thread.
    nonisolated static func probe(_ url: URL) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: url.path)) != nil
    }

    /// Only matters while screenshots and recordings are saved on the Desktop (the default).
    static var capturesGoToDesktop: Bool {
        let folder = (Defaults[.captureSaveFolder] as NSString).expandingTildeInPath
        guard let desktop = url(for: .desktop)?.path else { return false }
        return folder == desktop || folder.hasPrefix(desktop + "/")
    }
}

// MARK: - The setup model

@MainActor
final class PermissionsSetup: NSObject, ObservableObject {
    static let shared = PermissionsSetup()

    @Published private(set) var states: [HoverbirdPermission: PermissionState] = [:]
    /// What is being asked right now.
    @Published private(set) var current: HoverbirdPermission?
    @Published private(set) var isRunning = false
    /// "Allow All" has gone through the whole list (this session).
    @Published private(set) var didRunAll = false

    private var skipRequested = false
    /// What macOS answered this run's requests (Camera, Microphone). The class-level statuses can lag
    /// behind a grant; Calendar and Reminders go through EventKitAccess for the same reason.
    private var answers: [HoverbirdPermission: Bool] = [:]
    private var locationManager: CLLocationManager?
    private var locationWaiter: CheckedContinuation<Void, Never>?
    private var bluetoothManager: CBCentralManager?
    private var bluetoothWaiter: CheckedContinuation<Void, Never>?
    /// Each dialog wait gets a number, so a late timeout can't end a newer wait.
    private var waitNumber = 0
    private weak var homeWindow: NSWindow?

    /// The rows worth showing (the Desktop only while captures are saved there).
    var shown: [HoverbirdPermission] {
        HoverbirdPermission.askingOrder.filter { $0 != .desktop || ProtectedFolder.capturesGoToDesktop }
    }

    func state(_ permission: HoverbirdPermission) -> PermissionState {
        if current == permission { return .asking }
        return states[permission] ?? .notAsked
    }

    var grantedCount: Int { shown.filter { state($0) == .granted }.count }
    var allSettled: Bool { shown.allSatisfy { state($0).isSettled } }
    var missing: [HoverbirdPermission] { shown.filter { !state($0).isSettled } }

    // MARK: Reading (never asks)

    func refresh() async {
        var next = states
        next[.camera] = PermissionState.answered(answers[.camera], else: .from(av: AVCaptureDevice.authorizationStatus(for: .video)))
        next[.microphone] = PermissionState.answered(answers[.microphone], else: .from(av: AVCaptureDevice.authorizationStatus(for: .audio)))
        next[.calendars] = .from(ek: EventKitAccess.status(for: .event))
        next[.reminders] = .from(ek: EventKitAccess.status(for: .reminder))
        let servicesOn = await Task.detached { CLLocationManager.locationServicesEnabled() }.value
        let manager = locationManager ?? CLLocationManager()
        locationManager = manager
        next[.location] = .from(location: manager.authorizationStatus, servicesEnabled: servicesOn)
        next[.bluetooth] = .from(bluetooth: CBManager.authorization)
        next[.downloads] = ProtectedFolder.remembered(.downloads)
        next[.desktop] = ProtectedFolder.remembered(.desktop)
        let targets = AutomationTarget.runningTargets
        let results = await Task.detached { targets.map { AutomationTarget.check($0, ask: false) } }.value
        next[.automation] = .from(automation: results)
        next[.accessibility] = AXIsProcessTrusted() ? .granted : .notAsked
        next[.screenRecording] = await screenRecordingGranted() ? .granted : .notAsked
        if next != states { states = next }
    }

    /// On a fresh install a ScreenCaptureKit probe would make macOS show its alert by itself, so until
    /// Hoverbird has asked (or had it), only the quiet check is used.
    private func screenRecordingGranted() async -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        let defaults = UserDefaults.standard
        let mayProbe = !BoringViewCoordinator.shared.firstLaunch || defaults.bool(forKey: "Hoverbird.screenAsked")
            || defaults.bool(forKey: "Hoverbird.screenWasGranted")
        return mayProbe ? await ScreenCapturePermission.probe() : false
    }

    // MARK: Asking

    /// Asks for everything not yet allowed, one after another.
    func allowAll() async {
        guard !isRunning else { return }
        isRunning = true
        homeWindow = NSApp.keyWindow
        defer {
            current = nil
            isRunning = false
            didRunAll = true
            homeWindow = nil
        }
        await refresh()
        for permission in shown where states[permission] != .granted {
            // A "Don't Allow" from before can't be asked again — macOS only lets you change it in System
            // Settings (the row's button opens it). The two switches are always worth showing.
            if states[permission] == .denied && !permission.usesSystemSettingsSwitch { continue }
            if case .later = states[permission] { continue }
            await ask(permission)
        }
        await refresh()
    }

    /// Asks for one (a row's "Allow").
    func request(_ permission: HoverbirdPermission) async {
        guard !isRunning else { return }
        isRunning = true
        homeWindow = NSApp.keyWindow
        defer {
            current = nil
            isRunning = false
            homeWindow = nil
        }
        await refresh()
        if states[permission] == .denied && !permission.usesSystemSettingsSwitch {
            openSettings(permission)
            return
        }
        await ask(permission)
        await refresh()
    }

    /// Stop waiting for the System Settings switch and go on.
    func skipCurrent() { skipRequested = true }

    func openSettings(_ permission: HoverbirdPermission) {
        if let url = permission.settingsURL { NSWorkspace.shared.open(url) }
    }

    private func ask(_ permission: HoverbirdPermission) async {
        current = permission
        skipRequested = false
        switch permission {
        case .camera:
            answers[.camera] = await AVCaptureDevice.requestAccess(for: .video)
        case .microphone:
            answers[.microphone] = await AVCaptureDevice.requestAccess(for: .audio)
        case .calendars:
            if let granted = try? await EKEventStore().requestFullAccessToEvents() {
                EventKitAccess.record(.event, granted: granted)
            }
            await CalendarManager.shared.checkCalendarAuthorization() // the agenda loads right away
            UpcomingEventMonitor.shared.evaluate()
        case .reminders:
            if let granted = try? await EKEventStore().requestFullAccessToReminders() {
                EventKitAccess.record(.reminder, granted: granted)
            }
            await CalendarManager.shared.checkReminderAuthorization() // the reminders show right away
        case .location:
            await askLocation()
        case .bluetooth:
            await askBluetooth()
        case .downloads, .desktop:
            if let url = ProtectedFolder.url(for: permission) {
                let allowed = await Task.detached { ProtectedFolder.probe(url) }.value
                UserDefaults.standard.set(allowed ? "granted" : "denied", forKey: ProtectedFolder.key(permission))
            }
        case .automation:
            for target in AutomationTarget.runningTargets {
                let status = await Task.detached { AutomationTarget.check(target, ask: false) }.value
                if status == AutomationTarget.notAsked {
                    _ = await Task.detached { AutomationTarget.check(target, ask: true) }.value
                }
            }
        case .accessibility:
            await askAccessibility()
        case .screenRecording:
            await askScreenRecording()
        }
        current = nil
        await refresh()
    }

    private func askLocation() async {
        guard await Task.detached(operation: { CLLocationManager.locationServicesEnabled() }).value else { return }
        let manager = locationManager ?? CLLocationManager()
        locationManager = manager
        manager.delegate = self
        guard manager.authorizationStatus == .notDetermined else { return }
        await withCheckedContinuation { continuation in
            locationWaiter = continuation
            manager.requestWhenInUseAuthorization()
            timeout(seconds: 180) { [weak self] in self?.resumeLocation() }
        }
    }

    private func resumeLocation() {
        locationWaiter?.resume()
        locationWaiter = nil
    }

    private func askBluetooth() async {
        guard CBManager.authorization == .notDetermined else { return }
        await withCheckedContinuation { continuation in
            bluetoothWaiter = continuation
            bluetoothManager = CBCentralManager(delegate: self, queue: .main) // shows macOS's dialog
            timeout(seconds: 180) { [weak self] in self?.resumeBluetooth() }
        }
    }

    private func resumeBluetooth() {
        bluetoothWaiter?.resume()
        bluetoothWaiter = nil
        bluetoothManager = nil
    }

    private func timeout(seconds: Double, _ body: @escaping @MainActor () -> Void) {
        waitNumber += 1
        let number = waitNumber
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, self.waitNumber == number else { return }
            body()
        }
    }

    private func askAccessibility() async {
        guard !AXIsProcessTrusted() else { return }
        // Puts Hoverbird in the Accessibility list and shows macOS's "Open System Settings" alert.
        XPCHelperClient.shared.requestAccessibilityAuthorization()
        let start = Date()
        while !AXIsProcessTrusted(), !skipRequested, Date().timeIntervalSince(start) < 600 {
            try? await Task.sleep(for: .milliseconds(500))
        }
        if AXIsProcessTrusted() {
            // Tells the Accessibility features (notifications, Live Activities, HUD…) to start.
            _ = await XPCHelperClient.shared.isAccessibilityAuthorized()
            UserDefaults.standard.set(true, forKey: "Hoverbird.axWasGranted")
            comeBack()
        }
    }

    private func askScreenRecording() async {
        if await ScreenCapturePermission.probe() { return }
        let askedBefore = UserDefaults.standard.bool(forKey: "Hoverbird.screenAsked")
        UserDefaults.standard.set(true, forKey: "Hoverbird.screenAsked")
        // The first time, macOS shows its alert with "Open System Settings"; after that it stays quiet,
        // so the page is opened directly.
        _ = CGRequestScreenCaptureAccess()
        if askedBefore { openSettings(.screenRecording) }
        let start = Date()
        var granted = false
        while !skipRequested, Date().timeIntervalSince(start) < 600 {
            try? await Task.sleep(for: .seconds(1))
            if await ScreenCapturePermission.probe() { granted = true; break }
        }
        if granted {
            UserDefaults.standard.set(true, forKey: "Hoverbird.screenWasGranted")
            comeBack()
        }
    }

    /// After a switch in System Settings: back to the window that asked.
    private func comeBack() {
        NSApp.activate(ignoringOtherApps: true)
        homeWindow?.makeKeyAndOrderFront(nil)
    }
}

extension PermissionsSetup: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager.authorizationStatus != .notDetermined else { return }
        Task { @MainActor in self.resumeLocation() }
    }
}

extension PermissionsSetup: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard CBManager.authorization != .notDetermined else { return }
        Task { @MainActor in self.resumeBluetooth() }
    }
}
