//
//  IslandSettings.swift
//  Hoverbird
//
//  All preference keys added by Hoverbird on top of boring.notch.
//

import AppKit
import Defaults
import SwiftUI

// MARK: - Appearance

enum IslandGlassStyle: String, CaseIterable, Identifiable, Defaults.Serializable {
    case blackGlass = "Black glass"
    case liquidGlass = "Liquid Glass"
    /// macOS 26's clear Liquid Glass: the most see-through.
    case liquidGlassClear = "Liquid Glass Clear"
    case solid = "Solid black"
    var id: String { rawValue }
}

enum IslandBlurStrength: String, CaseIterable, Identifiable, Defaults.Serializable {
    case off = "Off"
    case soft = "Soft"
    case strong = "Strong"
    var id: String { rawValue }

    var material: NSVisualEffectView.Material {
        switch self {
        case .off, .soft: return .popover
        case .strong: return .hudWindow
        }
    }
}

/// How the top of the open island meets the camera notch, which is always black hardware.
enum IslandNotchBlend: String, CaseIterable, Identifiable, Defaults.Serializable {
    /// Glass all the way up; the notch shows as a dark tab in it.
    case none = "Glass to the top"
    /// Black at the top, fading into the glass, so the notch's edge is soft.
    case fade = "Soft fade"
    /// A black header row as tall as the notch, so the notch disappears into it.
    case band = "Black header"
    var id: String { rawValue }
}

enum IslandMotionStyle: String, CaseIterable, Identifiable, Defaults.Serializable {
    /// The island opens like a bird spreading its wings, then the bird becomes the island; closing folds it back.
    case wings = "Wings"
    case iPhone = "iPhone (bouncy)"
    case smooth = "Smooth"
    case snappy = "Snappy"
    var id: String { rawValue }

    var isWings: Bool { self == .wings }

    var open: Animation {
        switch self {
        case .iPhone: return .spring(response: 0.46, dampingFraction: 0.74, blendDuration: 0)
        case .smooth, .wings: return .spring(response: 0.42, dampingFraction: 0.86, blendDuration: 0)
        case .snappy: return .spring(response: 0.30, dampingFraction: 0.82, blendDuration: 0)
        }
    }

    var close: Animation {
        switch self {
        case .iPhone: return .spring(response: 0.40, dampingFraction: 0.86, blendDuration: 0)
        case .smooth, .wings: return .spring(response: 0.42, dampingFraction: 1.0, blendDuration: 0)
        case .snappy: return .spring(response: 0.28, dampingFraction: 0.95, blendDuration: 0)
        }
    }

    /// Used for hover "lift", proximity growth and compact live-activity changes.
    var interactive: Animation {
        switch self {
        case .iPhone, .wings: return .interactiveSpring(response: 0.36, dampingFraction: 0.72, blendDuration: 0)
        case .smooth: return .interactiveSpring(response: 0.38, dampingFraction: 0.85, blendDuration: 0)
        case .snappy: return .interactiveSpring(response: 0.26, dampingFraction: 0.8, blendDuration: 0)
        }
    }

    /// The whole flight — wings open, then the glass fills out from the bird — on one spring.
    static let wingsOpen: Animation = .spring(duration: 1.0, bounce: 0.06)
    /// Folding back: quicker and without a bounce, so the island never feels slow to get out of the way.
    static let wingsClose: Animation = .spring(duration: 0.6, bounce: 0)
    /// About when the island has filled in, for the few loose feathers that drift off.
    static let wingsSettleDelay: Duration = .milliseconds(650)
}

// MARK: - Capture

enum RecordingQuality: String, CaseIterable, Identifiable, Defaults.Serializable {
    case standard = "30 fps"
    case smooth = "60 fps"
    var id: String { rawValue }
    var fps: Int { self == .smooth ? 60 : 30 }
}

extension Defaults.Keys {
    // MARK: Island appearance
    static let islandGlassStyle = Key<IslandGlassStyle>("islandGlassStyle", default: .liquidGlassClear)
    /// Black tint over the backdrop while the island is expanded (0 = clear glass, 1 = solid black).
    /// The default is Liquid Clear at 30%: you see what's behind the open island.
    static let islandExpandedOpacity = Key<Double>("islandExpandedOpacity", default: 0.30)
    /// Black tint of the compact pill. 1.0 blends perfectly with the camera housing.
    static let islandCompactOpacity = Key<Double>("islandCompactOpacity", default: 1.0)
    static let islandBlurStrength = Key<IslandBlurStrength>("islandBlurStrength", default: .strong)
    /// How much of the blur shows for Black glass with Blur on (the blur view's alpha; 1 = full blur).
    static let islandFrost = Key<Double>("islandFrost", default: 1.0)
    /// Tint colour of the open glass, "#RRGGBB". The closed pill always stays black for the notch.
    static let islandTint = Key<String>("islandTint", default: IslandTint.black)
    static let islandGlassRim = Key<Bool>("islandGlassRim", default: true)
    /// Brightest white of the glass rim (its bottom edge); the sides get about 45% of it.
    static let islandGlassRimStrength = Key<Double>("islandGlassRimStrength", default: 0.36)
    /// A soft white reflection across the open glass (0 = none).
    static let islandGlassGloss = Key<Double>("islandGlassGloss", default: 0.12)
    /// How the open glass meets the camera notch.
    static let islandNotchBlend = Key<IslandNotchBlend>("islandNotchBlend", default: .fade)
    /// A faint dark halo behind the open island's labels and icons, for bright windows behind the glass (0 = off).
    static let islandTextShadow = Key<Double>("islandTextShadow", default: 0.45)
    /// Darkness of the open island's drop shadow while Shadow is on.
    static let islandShadowOpacity = Key<Double>("islandShadowOpacity", default: 0.45)
    static let islandMotionStyle = Key<IslandMotionStyle>("islandMotionStyle", default: .wings)

    // MARK: Island behaviour
    /// The pill grows a little as the pointer approaches the notch.
    static let islandProximityGrow = Key<Bool>("islandProximityGrow", default: true)
    /// Pushing the pointer against the top edge near the notch opens the island immediately.
    static let islandTopEdgeOpen = Key<Bool>("islandTopEdgeOpen", default: true)
    /// Extra distance (points) around the notch that counts as "near".
    static let islandProximityDistance = Key<Double>("islandProximityDistance", default: 70)
    /// Tabs you turned off in Settings › Top bar (TabModel ids; Home is always shown).
    static let islandHiddenTabs = Key<[String]>("islandHiddenTabs", default: [])
    /// Top-bar buttons turned off in Settings › Top bar (IslandHeaderItem ids). Settings can't be hidden.
    static let islandHiddenHeaderButtons = Key<[String]>("islandHiddenHeaderButtons", default: [])
    /// Hovering opens the section for what you did last: Clipboard after a copy, Home while media
    /// plays, AI Usage while an agent works on your prompt (IslandContextRouter).
    static let islandSmartSections = Key<Bool>("islandSmartSections", default: true)

    // MARK: Awake (keep the Mac awake)
    static let awakeKeepDisplayOn = Key<Bool>("awakeKeepDisplayOn", default: true)
    static let awakeShowPill = Key<Bool>("awakeShowPill", default: true)
    static let awakeShowIndicator = Key<Bool>("awakeShowIndicator", default: true)
    static let awakeShowStopwatch = Key<Bool>("awakeShowStopwatch", default: true)
    static let awakeLidClosedDefault = Key<Bool>("awakeLidClosedDefault", default: false)
    static let awakeLowBatteryCutoff = Key<Int>("awakeLowBatteryCutoff", default: 15)
    /// "On by default": Awake turns on (until you turn it off) every time Hoverbird starts,
    /// including the first start after installing a new version.
    static let awakeOnByDefault = Key<Bool>("awakeOnByDefault", default: false)
    /// Set while Hoverbird has disabled lid-close sleep, so it can be restored after a crash.
    static let awakeLidSleepDisabledByUs = Key<Bool>("awakeLidSleepDisabledByUs", default: false)
    /// "Keep It Off" in the island when Hoverbird started with lid-close sleep still off: Awake carries
    /// on with the lid closed at later starts without asking again. Forgotten once lid-close sleep is back.
    static let awakeLidSleepKeepOff = Key<Bool>("awakeLidSleepKeepOff", default: false)

    // MARK: Clipboard
    static let clipboardEnabled = Key<Bool>("clipboardEnabled", default: true)
    /// Old single limit for all kinds; replaced by the per-kind limits in ClipboardLimits.swift.
    static let clipboardHistoryLimit = Key<Int>("clipboardHistoryLimit", default: 60)
    static let clipboardIgnoreConcealed = Key<Bool>("clipboardIgnoreConcealed", default: true)
    static let clipboardDoubleCopyOpens = Key<Bool>("clipboardDoubleCopyOpens", default: true)
    static let clipboardShowCopyPill = Key<Bool>("clipboardShowCopyPill", default: false)
    static let clipboardPasteOnSelect = Key<Bool>("clipboardPasteOnSelect", default: false)
    static let clipboardIgnoredApps = Key<[String]>("clipboardIgnoredApps", default: [
        "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
        "com.apple.keychainaccess", "com.apple.Passwords",
    ])

    // MARK: Capture
    static let captureSaveFolder = Key<String>("captureSaveFolder", default: "~/Desktop")
    static let captureCopyToClipboard = Key<Bool>("captureCopyToClipboard", default: true)
    static let captureAddToShelf = Key<Bool>("captureAddToShelf", default: true)
    static let capturePlaySound = Key<Bool>("capturePlaySound", default: true)
    static let recordSystemAudio = Key<Bool>("recordSystemAudio", default: false)
    static let recordMicrophone = Key<Bool>("recordMicrophone", default: false)
    static let recordShowClicks = Key<Bool>("recordShowClicks", default: true)
    static let recordQuality = Key<RecordingQuality>("recordQuality", default: .smooth)
    static let recordCountdown = Key<Bool>("recordCountdown", default: true)

    // MARK: Notifications & iPhone
    static let mirrorNotifications = Key<Bool>("mirrorNotifications", default: true)
    static let notificationBannerSeconds = Key<Double>("notificationBannerSeconds", default: 5)
    static let notificationsOnlyFromIPhone = Key<Bool>("notificationsOnlyFromIPhone", default: false)
    static let mutedNotificationApps = Key<[String]>("mutedNotificationApps", default: [])
    /// Clearing a notification in the island also clears it in Notification Center.
    static let clearNotificationsInCenter = Key<Bool>("clearNotificationsInCenter", default: true)
    static let orderTrackingEnabled = Key<Bool>("orderTrackingEnabled", default: true)
    static let orderTrackingExtraKeywords = Key<[String]>("orderTrackingExtraKeywords", default: [])
    static let iPhoneLiveActivitiesEnabled = Key<Bool>("iPhoneLiveActivitiesEnabled", default: true)
    /// A one-time banner when an order or ride is this many minutes away.
    static let orderArrivalAlertEnabled = Key<Bool>("orderArrivalAlertEnabled", default: true)
    static let orderArrivalAlertMinutes = Key<Int>("orderArrivalAlertMinutes", default: 5)
    static let orderArrivalAlertSound = Key<Bool>("orderArrivalAlertSound", default: true)
    /// A banner for each step an order's Live Activity shows (preparing, picked up, out for delivery…).
    /// The app's own notifications show either way.
    static let orderStepAlerts = Key<Bool>("orderStepAlerts", default: true)
    /// Chat apps kept running (hidden) so their messages reach the island: when an app is on both
    /// iPhone and Mac, macOS shows its notifications only from the Mac app. Bundle IDs.
    static let keepAppsOpenForNotifications = Key<[String]>("keepAppsOpenForNotifications",
                                                            default: ["com.tinyspeck.slackmacgap"])

    // MARK: Timer & stopwatch
    static let timerPlaySound = Key<Bool>("timerPlaySound", default: true)
    static let timerLastMinutes = Key<Int>("timerLastMinutes", default: 5)

    // MARK: Devices
    static let showBluetoothIsland = Key<Bool>("showBluetoothIsland", default: true)
    static let showAudioOutputIsland = Key<Bool>("showAudioOutputIsland", default: true)

    // MARK: Calendar
    static let calendarUpcomingActivity = Key<Bool>("calendarUpcomingActivity", default: true)
    static let calendarUpcomingLeadMinutes = Key<Int>("calendarUpcomingLeadMinutes", default: 10)
    /// The island pops out a card (with Join) when a meeting is about to start and when it starts.
    static let calendarMeetingAlerts = Key<Bool>("calendarMeetingAlerts", default: true)
}

// MARK: - Shared helpers

enum IslandPaths {
    /// Application Support/Hoverbird, readable only by you (see IslandFiles).
    static let appSupportPath: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Hoverbird", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return dir
    }()

    static var appSupport: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Hoverbird", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return dir
    }

    static var captureFolder: URL {
        let raw = (Defaults[.captureSaveFolder] as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: raw, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

extension Notification.Name {
    /// Posted to ask every notch to open on a specific tab (object: NotchViews).
    static let islandOpenTab = Notification.Name("Hoverbird.openTab")
}

extension NSScreen {
    /// Which of `frames` holds `point`, edges included. `CGRect.contains` leaves out the top edge
    /// (maxY), and that is exactly where a pointer rests when you reach for the island: there it
    /// matched no screen, and a section asked to open (⌃⌥S Smart Actions, ⌘⇧V) was dropped.
    nonisolated static func index(holding point: CGPoint, in frames: [CGRect]) -> Int? {
        frames.firstIndex { $0.minX <= point.x && point.x <= $0.maxX && $0.minY <= point.y && point.y <= $0.maxY }
    }

    /// The screen under the pointer (its top edge included), else the main screen.
    static var underPointer: NSScreen? {
        let screens = NSScreen.screens
        return index(holding: NSEvent.mouseLocation, in: screens.map(\.frame)).map { screens[$0] } ?? NSScreen.main
    }
}

// MARK: - Top bar buttons

/// The buttons right of the notch, in order. Settings is always there and always last; the others
/// can be turned off in Settings › Top bar, and the rest close up with no gaps.
enum IslandHeaderItem: String, CaseIterable, Identifiable {
    case windows, pin, lock, awake, calendar, camera, connectivity, settings

    var id: String { rawValue }

    var label: String {
        switch self {
        case .windows: return "Windows"
        case .pin: return "Pin"
        case .lock: return "Lock"
        case .awake: return "Awake"
        case .calendar: return "Calendar"
        case .camera: return "Camera mirror"
        case .connectivity: return "Connections"
        case .settings: return "Settings"
        }
    }

    var icon: String {
        switch self {
        case .windows: return "uiwindow.split.2x1"
        case .pin: return "pin"
        case .lock: return "lock"
        case .awake: return "cup.and.saucer"
        case .calendar: return "calendar"
        case .camera: return "web.camera"
        case .connectivity: return "wifi"
        case .settings: return "gearshape"
        }
    }

    /// Settings is the way in to all of this, so it can't be turned off.
    var canHide: Bool { self != .settings }

    /// Each button's width when `count` of them share `side` points with `spacing` between them:
    /// the usual 26 pt when they fit, narrower (down to 20) when they don't.
    static func buttonWidth(count: Int, side: CGFloat, spacing: CGFloat) -> CGFloat {
        guard count > 0 else { return 26 }
        let fit = ((side - spacing * CGFloat(count - 1)) / CGFloat(count)).rounded(.down)
        return max(20, min(26, fit))
    }

    /// The buttons to show, in order. Camera also needs the mirror turned on.
    static func visible(hidden: [String], mirrorOn: Bool) -> [IslandHeaderItem] {
        let hidden = Set(hidden)
        return allCases.filter { item in
            if item == .camera && !mirrorOn { return false }
            return !item.canHide || !hidden.contains(item.id)
        }
    }
}
