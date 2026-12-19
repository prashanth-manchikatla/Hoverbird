//
//  HoverbirdBootstrap.swift
//  Hoverbird
//
//  Starts Hoverbird's services at launch. Every service is event-driven or
//  uses a single low-frequency timer, so idle CPU stays near zero.
//

import AppKit
import Defaults
import KeyboardShortcuts
import ServiceManagement

@MainActor
enum HoverbirdBootstrap {
    private static var started = false

    static func start() {
        guard !started else { return }
        started = true

        // Instantiate the services (each wires itself to its settings).
        _ = ProximityMonitor.shared
        _ = IslandInteractionLock.shared
        _ = ClipboardManager.shared
        _ = NotificationMirror.shared
        NotificationKeepAlive.shared.start() // Slack etc. kept open (hidden) so their messages arrive
        _ = IPhoneLiveActivityMirror.shared
        _ = OrderTracker.shared
        UpcomingEventMonitor.shared.evaluate()
        _ = IslandActivityHub.shared
        // AirPods / accessory batteries: event-driven (system power-source notifications).
        BluetoothBatteryMonitor.shared.start()
        // Header connectivity icon: event-driven network path + Wi-Fi change events.
        ConnectivityMonitor.shared.start()
        WindowTiler.shared.start()     // remembers the app you were in, for snapping
        _ = AppQuitter.shared
        // Live CPU readout in the closed island, if it was left on.
        if Defaults[.monitorInIsland] { SystemMonitor.shared.startIfNeeded() }
        // AI Usage: reads the AI tools' local logs (FSEvents-driven; idle when you're not using AI).
        AIUsageStore.shared.start()
        // Hover opens the section for what you did last (copy, media, AI, …). Listens, never polls.
        IslandContextRouter.shared.start()
        // Meeting kit: mic mute + "camera / mic in use" (CoreAudio / CoreMediaIO listeners, no polling).
        MicCameraMonitor.shared.start()
        _ = FocusManager.shared // eye-break reminders, if on
        BatteryAlerts.shared.start()
        CinemaMode.shared.start()     // full-screen video: quiet island, held banners, picture mode
        CinemaNowPlaying.shared.start() // streaming pages' title, episode, picture and time
        CinemaSuggestion.shared.start() // "Watch in the Theater?" when a show or film starts
        DownloadsWatcher.shared.start()
        DrivesMonitor.shared.start()

        IslandMemory.trimSoon(after: 25) // after startup work settles
        // On the very first launch, wait so the Bluetooth permission prompt
        // doesn't pop up on top of the onboarding window.
        if BoringViewCoordinator.shared.firstLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { DeviceMonitor.shared.start() }
        } else {
            DeviceMonitor.shared.start()
        }

        // Features that need Accessibility switch on by themselves once it's granted.
        if !AXIsProcessTrusted() {
            XPCHelperClient.shared.startMonitoringAccessibilityAuthorization(every: 3)
        }
        restoreLostPermissions()

        registerShortcuts()
        // Ask Hoverbird: the Ask box and Right Option to talk (Settings › AI & Voice).
        AskHoverbird.shared.start()
        enableLaunchAtLoginOnce()
        // Started while the Mac is locked (a login item can be): nothing personal over the lock screen.
        IslandLockScreen.shared.setLocked(IslandLockScreen.screenIsLockedNow())
        // "Hide Hoverbird from screenshots & screen sharing" covers every Hoverbird window.
        IslandScreenSharing.start()
        // Once a day: is there a newer release? (Settings › About › Updates; never installs anything.)
        UpdateChecker.shared.start()
        // A permission Hoverbird had and macOS has switched off: say so, with Fix (never asks by itself).
        PermissionHealth.shared.start()
        // No commands from other apps: any app can post a distributed notification, so Hoverbird
        // listens to none that make it do something (permission prompts and diagnostics are in
        // Settings).

        // If a previous session left lid-close sleep disabled, Awake carries on with the lid closed and
        // the island asks Restore Sleep / Keep It Off (nothing waits for the answer). Then Settings ›
        // Awake › "On by default" (it only starts Awake if that didn't already).
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            AwakeManager.shared.recoverLidSleepIfNeeded()
            AwakeManager.shared.startAtLaunchIfWanted()
        }
    }

    /// macOS ties privacy permissions to the exact build of an ad-hoc-signed app,
    /// so after an update they can silently drop. If a permission that used to be
    /// granted is gone, ask for it again right away instead of failing quietly.
    private static func restoreLostPermissions() {
        let defaults = UserDefaults.standard
        let axKey = "Hoverbird.axWasGranted", srKey = "Hoverbird.screenWasGranted"
        if AXIsProcessTrusted() {
            defaults.set(true, forKey: axKey)
        } else if defaults.bool(forKey: axKey) && !BoringViewCoordinator.shared.firstLaunch {
            XPCHelperClient.shared.requestAccessibilityAuthorization()
        }
        if CGPreflightScreenCaptureAccess() {
            defaults.set(true, forKey: srKey)
        } else if defaults.bool(forKey: srKey) && !BoringViewCoordinator.shared.firstLaunch {
            _ = CGRequestScreenCaptureAccess()
        }
        NotificationCenter.default.addObserver(forName: .accessibilityAuthorizationChanged, object: nil, queue: .main) { note in
            if (note.userInfo?["granted"] as? Bool) == true { UserDefaults.standard.set(true, forKey: axKey) }
        }
    }

    /// First run from /Applications: start Hoverbird automatically at login.
    /// (Toggle it any time in Settings › General › Launch at login.)
    private static func enableLaunchAtLoginOnce() {
        let key = "Hoverbird.loginItemConfigured"
        guard !UserDefaults.standard.bool(forKey: key),
              Bundle.main.bundlePath.hasPrefix("/Applications/") else { return }
        UserDefaults.standard.set(true, forKey: key)
        try? SMAppService.mainApp.register()
    }

    private static func registerShortcuts() {
        let snaps: [(KeyboardShortcuts.Name, Tile)] = [
            (.snapLeft, TileLayouts.halves.tiles[0]), (.snapRight, TileLayouts.halves.tiles[1]),
            (.snapTop, TileLayouts.rows.tiles[0]), (.snapBottom, TileLayouts.rows.tiles[1]),
            (.snapFill, TileLayouts.fill.tiles[0]), (.snapLeftThird, TileLayouts.thirds.tiles[0]),
            (.snapCenterThird, TileLayouts.thirds.tiles[1]), (.snapRightThird, TileLayouts.thirds.tiles[2]),
        ]
        for (name, tile) in snaps {
            KeyboardShortcuts.onKeyDown(for: name) { WindowTiler.shared.snapFront(to: tile) }
        }
        KeyboardShortcuts.onKeyDown(for: .snapRestore) { WindowTiler.shared.restoreFront() }
        KeyboardShortcuts.onKeyDown(for: .openClipboard) {
            NotificationCenter.default.post(name: .islandOpenTab, object: NotchViews.clipboard)
        }
        KeyboardShortcuts.onKeyDown(for: .openLiveTab) {
            NotificationCenter.default.post(name: .islandOpenTab, object: NotchViews.notifications)
        }
        KeyboardShortcuts.onKeyDown(for: .toggleAwake) {
            AwakeManager.shared.toggle()
        }
        KeyboardShortcuts.onKeyDown(for: .screenshotSelection) {
            CaptureManager.shared.screenshot(.area)
        }
        KeyboardShortcuts.onKeyDown(for: .screenshotFullScreen) {
            CaptureManager.shared.screenshot(.fullScreen)
        }
        KeyboardShortcuts.onKeyDown(for: .toggleScreenRecording) {
            CaptureManager.shared.toggleRecording(.fullScreen)
        }
        KeyboardShortcuts.onKeyDown(for: .toggleMicMute) { MicCameraMonitor.shared.toggleMute() }
        KeyboardShortcuts.onKeyDown(for: .pastePlainText) { PlainTextPaste.paste() }
        KeyboardShortcuts.onKeyDown(for: .copyTextFromScreen) { ScreenTools.copyText() }
        SmartActions.registerShortcuts()
        KeyboardShortcuts.onKeyDown(for: .pickColorFromScreen) { ScreenTools.pickColor() }
        KeyboardShortcuts.onKeyDown(for: .recordSelection) {
            if CaptureManager.shared.isRecording {
                CaptureManager.shared.stopRecording()
            } else {
                CaptureManager.shared.startRecording(.area)
            }
        }
    }
}
