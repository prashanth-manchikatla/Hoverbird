//
//  AskCommand.swift
//  Hoverbird · Ask Hoverbird
//
//  What you can ask Hoverbird to do, as plain values. AskParser turns your words (spoken with
//  Right Option or typed in the Ask field) into one of these, and AskRunner carries it out.
//
//  The rule: Hoverbird's voice can do anything Hoverbird can do. A new Hoverbird feature gets a
//  command here, words in AskParser, and a line in AskRunner.
//

import Foundation

/// The island's sections you can jump to.
enum AskSection: String, CaseIterable, Sendable {
    case home, shelf, clipboard, capture, notifications, timers, notes, ai, shortcuts, monitor,
         calendar, connectivity, windows

    var title: String {
        switch self {
        case .home: return "Home"
        case .shelf: return "Shelf"
        case .clipboard: return "Clipboard"
        case .capture: return "Capture"
        case .notifications: return "Notifications"
        case .timers: return "Timers"
        case .notes: return "Notes & To-dos"
        case .ai: return "AI Usage"
        case .shortcuts: return "Shortcuts"
        case .monitor: return "Monitor"
        case .calendar: return "Calendar"
        case .connectivity: return "Connections"
        case .windows: return "Windows"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .shelf: return "tray.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .capture: return "camera.viewfinder"
        case .notifications: return "bell.fill"
        case .timers: return "timer"
        case .notes: return "checklist"
        case .ai: return "sparkle"
        case .shortcuts: return "square.stack.3d.up.fill"
        case .monitor: return "gauge.with.dots.needle.67percent"
        case .calendar: return "calendar"
        case .connectivity: return "wifi"
        case .windows: return "uiwindow.split.2x1"
        }
    }
}

enum AskShotArea: String, Sendable { case area, window, fullScreen }
enum AskRecordArea: String, Sendable { case area, fullScreen }

enum AskCapture: Equatable, Sendable {
    case screenshot(AskShotArea, toClipboard: Bool)
    case record(AskRecordArea)
    case stopRecording
    /// Select part of the screen; its text goes to the clipboard.
    case copyText
    case pickColor
}

/// Where the front window goes.
enum AskSnap: String, CaseIterable, Sendable {
    case left, right, top, bottom, fill, center, leftThird, centerThird, rightThird

    var title: String {
        switch self {
        case .left: return "Left half"
        case .right: return "Right half"
        case .top: return "Top half"
        case .bottom: return "Bottom half"
        case .fill: return "Fill the screen"
        case .center: return "Center"
        case .leftThird: return "Left third"
        case .centerThird: return "Center third"
        case .rightThird: return "Right third"
        }
    }
}

/// How named apps share the screen.
enum AskSplit: String, Sendable {
    /// Side by side (2 → halves, 3 → thirds, 4 → quarters…).
    case columns
    /// One above the other.
    case rows
}

enum AskMedia: String, Sendable { case play, pause, toggle, next, previous }

/// A photo or a video from the Mac's camera, with the mirror showing in the island the whole time (AskCamera).
enum AskCameraShot: Equatable, Sendable {
    case photo
    /// A video of this many seconds; nil = until you say "stop" (at most AskCamera.longestVideo).
    case video(seconds: Int?)
}

/// Which full-screen app to go to, in Mission Control's order (AskSpaces).
enum AskFullScreenStep: String, Sendable { case next, previous }

/// Apple's cloud model (Apple Intelligence on Private Cloud Compute) for questions of fact (AskCloud).
enum AskCloudRequest: String, Sendable {
    /// Make and add the "Hoverbird Ask" shortcut if it isn't there, and send questions of fact to it.
    case setUp
    /// Questions of fact stay on this Mac.
    case off
    /// Whether it's set up.
    case status
}

/// Questions Hoverbird answers in the island (silently: the user chose no spoken replies).
enum AskQuestion: Equatable, Sendable {
    /// Keyboard shortcuts that are set and not set, and which features are on.
    case whatsOn
    /// CPU, memory, heat, battery, and the apps behind them.
    case macHealth
    /// What came in, what matters, what not to miss.
    case notificationsBrief
    /// The newest messages (WhatsApp, Messages/SMS, Slack, Teams…); `app` narrows it to one app.
    case lastMessages(app: String?)
    /// The newest email (from notifications: Mail, Gmail, Outlook…).
    case lastEmail
    /// How full each kind of clipboard history is (text, links, images, files) against its limit.
    case clipboardStatus
}

enum AskCommand: Equatable, Sendable {
    case open(AskSection)
    /// Settings on a page (the sidebar name: "Shortcuts", "Assistant", …); nil = Settings as it was.
    case openSettings(String?)
    case timer(seconds: Int, label: String?)
    case stopwatch
    case cancelTimers
    case pauseTimers
    case note(String)
    case todo(String)
    /// Keep the Mac awake (the coffee cup). on: nil = toggle. minutes: nil = until turned off.
    case awake(on: Bool?, minutes: Int?)
    /// Awake's "On by default": Coffee turns on at every start.
    case awakeByDefault(Bool)
    /// How many items of a kind (nil = every kind) the clipboard keeps. A lower limit deletes the oldest
    /// at once, so AskRunner asks first unless `confirmed`.
    case clipboardLimit(ClipBucket?, Int, confirmed: Bool)
    case capture(AskCapture)
    case snap(AskSnap)
    /// One named app's window to a side ("put Chrome on the left").
    case snapApp(String, AskSnap)
    case restoreWindow
    /// Named apps (as said, in tile order) share the screen.
    case split([String], AskSplit)
    /// Every window on this desktop shares the screen (up to 6).
    case arrangeAll
    case mic(mute: Bool?)
    case pin(Bool?)
    case media(AskMedia)
    case runShortcut(String)
    /// Opens an app by name ("open Safari", "launch Xcode", the YouTube web app…). AskAppFinder finds it.
    case openApp(String)
    /// Quits an app the normal way (it may ask to save); `force` quits it at once, after asking in the island.
    case quitApp(String, force: Bool, confirmed: Bool)
    /// Quits every app but Hoverbird and Finder (asks in the island first).
    case quitAllApps(confirmed: Bool)
    /// Brings an app to the front, on its own full-screen Space if it's there (opens it if it isn't running).
    case switchApp(String)
    /// The next or previous full-screen app, in Mission Control's order.
    case fullScreen(AskFullScreenStep)
    /// A photo (after a short countdown) or a video from the camera, with the mirror in the island.
    case camera(AskCameraShot)
    /// The island's camera mirror on or off (nil = the other way).
    case mirror(Bool?)
    /// Sends the latest request Hoverbird couldn't do to its developer (only when you ask).
    case report
    /// Apple's cloud model: set it up (the "Hoverbird Ask" shortcut), turn it off, or say how it is.
    case cloudModel(AskCloudRequest)
    case ask(AskQuestion)
    case dismiss

    /// One line saying what will happen ("Start a 10 min timer").
    var title: String {
        switch self {
        case .open(let section): return "Open \(section.title)"
        case .openSettings(let page): return page.map { "Open \(AskSettingsPages.title(for: $0)) settings" } ?? "Open Settings"
        case .timer(let seconds, let label):
            let length = AskFormat.duration(seconds)
            return label.map { "Timer \(length) · \($0)" } ?? "Start a \(length) timer"
        case .stopwatch: return "Start a stopwatch"
        case .cancelTimers: return "Cancel timers"
        case .pauseTimers: return "Pause or resume the timer"
        case .note(let text): return "Note: \(text)"
        case .todo(let text): return "To-do: \(text)"
        case .awake(let on, let minutes):
            switch on {
            case true?: return minutes.map { "Keep your Mac awake for \(AskFormat.duration($0 * 60))" } ?? "Keep your Mac awake"
            case false?: return "Let your Mac sleep again"
            case nil: return "Turn Awake on or off"
            }
        case .awakeByDefault(let on): return on ? "Turn Awake on at every start" : "Stop turning Awake on at every start"
        case .clipboardLimit(let bucket, let limit, _):
            if let bucket { return "Keep \(bucket.clamped(limit)) \(bucket.title.lowercased()) items in the clipboard" }
            return "Keep \(limit) of each kind in the clipboard"
        case .capture(let capture):
            switch capture {
            case .screenshot(let area, let clip):
                let what: String
                switch area {
                case .area: what = "Screenshot of an area"
                case .window: what = "Screenshot of a window"
                case .fullScreen: what = "Screenshot of the screen"
                }
                return clip ? what + " to the clipboard" : what
            case .record(.area): return "Record an area of the screen"
            case .record(.fullScreen): return "Record the screen"
            case .stopRecording: return "Stop recording"
            case .copyText: return "Copy text from the screen"
            case .pickColor: return "Pick a color from the screen"
            }
        case .snap(let snap): return "Window: \(snap.title.lowercased())"
        case .snapApp(let app, let snap): return "\(AskFormat.appTitle(app)): \(snap.title.lowercased())"
        case .restoreWindow: return "Put the window back"
        case .split(let apps, let split):
            return (split == .rows ? "Stack " : "Side by side: ") + apps.map(AskFormat.appTitle).joined(separator: ", ")
        case .arrangeAll: return "Arrange all windows"
        case .mic(let mute):
            switch mute {
            case true?: return "Mute the microphone"
            case false?: return "Unmute the microphone"
            case nil: return "Mute or unmute the microphone"
            }
        case .pin(let pin):
            switch pin {
            case true?: return "Pin the island open"
            case false?: return "Unpin the island"
            case nil: return "Pin or unpin the island"
            }
        case .media(let media):
            switch media {
            case .play: return "Play"
            case .pause: return "Pause"
            case .toggle: return "Play or pause"
            case .next: return "Next track"
            case .previous: return "Previous track"
            }
        case .runShortcut(let name): return "Run the shortcut \(name)"
        case .openApp(let app): return "Open \(AskFormat.appTitle(app))"
        case .quitApp(let app, let force, _): return (force ? "Force quit " : "Quit ") + AskFormat.appTitle(app)
        case .quitAllApps: return "Quit all apps"
        case .switchApp(let app): return "Switch to \(AskFormat.appTitle(app))"
        case .fullScreen(let step): return step == .next ? "Next full-screen app" : "Previous full-screen app"
        case .camera(let shot):
            switch shot {
            case .photo: return "Take a photo with the camera"
            case .video(let seconds?): return "Record a \(AskFormat.duration(seconds)) camera video"
            case .video(nil): return "Record a camera video"
            }
        case .mirror(let on):
            switch on {
            case true?: return "Turn on the camera mirror"
            case false?: return "Turn off the camera mirror"
            case nil: return "Camera mirror on or off"
            }
        case .report: return "Report what Hoverbird couldn't do"
        case .cloudModel(let request):
            switch request {
            case .setUp: return "Set up Apple's cloud model"
            case .off: return "Answer questions of fact on this Mac only"
            case .status: return "Is Apple's cloud model set up?"
            }
        case .ask(let question):
            switch question {
            case .whatsOn: return "What's on and what's off"
            case .macHealth: return "How your Mac is doing"
            case .notificationsBrief: return "What you missed"
            case .lastMessages(let app): return app.map { "Latest from \(AskFormat.appTitle($0))" } ?? "Latest messages"
            case .lastEmail: return "Latest email"
            case .clipboardStatus: return "How full your clipboard is"
            }
        case .dismiss: return "Close"
        }
    }

    var symbol: String {
        switch self {
        case .open(let section): return section.symbol
        case .openSettings: return "gearshape"
        case .timer: return "timer"
        case .stopwatch: return "stopwatch"
        case .cancelTimers: return "xmark.circle"
        case .pauseTimers: return "playpause"
        case .note: return "note.text"
        case .todo: return "checklist"
        case .awake, .awakeByDefault: return "cup.and.saucer.fill"
        case .clipboardLimit: return "doc.on.clipboard"
        case .capture(let capture):
            switch capture {
            case .screenshot: return "camera.viewfinder"
            case .record: return "record.circle"
            case .stopRecording: return "stop.circle"
            case .copyText: return "text.viewfinder"
            case .pickColor: return "eyedropper"
            }
        case .snap, .snapApp, .split, .arrangeAll, .restoreWindow: return "uiwindow.split.2x1"
        case .mic(let mute): return mute == false ? "mic.fill" : "mic.slash.fill"
        case .pin: return "pin.fill"
        case .media(let media):
            switch media {
            case .play: return "play.fill"
            case .pause: return "pause.fill"
            case .toggle: return "playpause.fill"
            case .next: return "forward.fill"
            case .previous: return "backward.fill"
            }
        case .runShortcut: return "square.stack.3d.up.fill"
        case .openApp: return "app.badge"
        case .quitApp: return "xmark.app"
        case .quitAllApps: return "xmark.app.fill"
        case .switchApp: return "macwindow.on.rectangle"
        case .fullScreen(let step): return step == .next ? "arrow.right.square" : "arrow.left.square"
        case .camera(let shot): return shot == .photo ? "camera.fill" : "video.fill"
        case .mirror: return "web.camera"
        case .report: return "paperplane"
        case .cloudModel(let request):
            switch request {
            case .setUp: return "icloud.and.arrow.down"
            case .off: return "icloud.slash"
            case .status: return "icloud"
            }
        case .ask(let question):
            switch question {
            case .whatsOn: return "switch.2"
            case .macHealth: return "gauge.with.dots.needle.67percent"
            case .notificationsBrief: return "bell.badge"
            case .lastMessages: return "message.fill"
            case .lastEmail: return "envelope.fill"
            case .clipboardStatus: return "doc.on.clipboard"
            }
        case .dismiss: return "xmark"
        }
    }

    /// A note or to-do whose words are "this": the text selected in the front app, else what you
    /// just copied (AskRunner fills it in).
    static let fromContext = "\u{2039}this\u{203A}"

    /// In a split: the window in front ("split with Slack" = the front window and Slack).
    static let frontWindow = "\u{2039}front window\u{203A}"

    /// Kinds where one request can only mean one thing: which section shows, Awake, the pin, the mic, one
    /// capture, where the front window goes… nil = several make sense (timers, notes, to-dos, shortcuts).
    var exclusiveKind: String? {
        switch self {
        case .open, .openSettings: return "show"
        case .awake: return "awake"
        case .awakeByDefault: return "awakeByDefault"
        case .clipboardLimit(let bucket, _, _): return "clipboardLimit \(bucket?.rawValue ?? "all")"
        case .capture(let capture): return capture == .stopRecording ? nil : "capture"
        case .snap, .restoreWindow: return "frontWindow"
        case .snapApp(let app, _): return "snapApp \(app.lowercased())"
        case .split, .arrangeAll: return "arrange"
        case .mic: return "mic"
        case .pin: return "pin"
        case .cloudModel: return "cloudModel"
        case .quitApp(let app, _, _): return "quit \(app.lowercased())"
        case .quitAllApps: return "quitAll"
        case .switchApp, .fullScreen: return "switch"
        case .camera: return "camera"
        case .mirror: return "mirror"
        case .report: return "report"
        case .dismiss: return "dismiss"
        default: return nil
        }
    }

    /// Changes something (a timer, a note, your windows…), as opposed to only showing something.
    /// When the on-device model (not the word rules) picked such a command, Hoverbird asks first.
    var changesSomething: Bool {
        switch self {
        case .open, .openSettings, .ask, .dismiss, .cloudModel(.status): return false
        default: return true
        }
    }
}

/// Settings pages by their sidebar ids (SettingsView's NavigationLink values).
enum AskSettingsPages {
    /// Words people use → page id.
    static let pages: [(words: [String], id: String, title: String)] = [
        (["general"], "General", "General"),
        (["island"], "Island", "Island"),
        (["top bar", "header", "toolbar"], "TopBar", "Top bar"),
        (["appearance", "look", "glass", "theme"], "Appearance", "Appearance"),
        (["media", "music", "now playing"], "Media", "Media"),
        (["cinema", "theater", "theatre"], "Cinema", "Cinema"),
        (["calendar", "meetings"], "Calendar", "Calendar"),
        (["iphone", "phone", "notifications", "notification"], "iPhone", "iPhone & Notifications"),
        (["live activities", "live activity"], "LiveActivities", "Live Activities"),
        (["awake", "coffee", "caffeine"], "Awake", "Awake"),
        (["ai and voice", "ai & voice", "voice", "assistant", "ask hoverbird", "ask"], "Assistant", "AI & Voice"),
        (["ai usage", "ai"], "AI", "AI Usage"),
        (["microphone and camera", "meeting", "microphone", "mic", "camera"], "Meeting", "Microphone & Camera"),
        (["focus"], "Focus", "Focus"),
        (["downloads", "download", "drives", "drive"], "Downloads", "Downloads & Drives"),
        (["clipboard"], "Clipboard", "Clipboard"),
        (["capture", "screenshot", "screenshots", "recording"], "Capture", "Capture"),
        (["huds", "hud", "volume", "brightness"], "HUD", "HUDs"),
        (["battery", "batteries"], "Battery", "Battery"),
        (["shelf"], "Shelf", "Shelf"),
        (["keyboard shortcuts", "keyboard", "shortcuts", "hotkeys", "keys"], "Shortcuts", "Shortcuts"),
        (["permissions", "privacy"], "Permissions", "Permissions"),
        (["extensions", "extension"], "Extensions", "Extensions"),
        (["advanced"], "Advanced", "Advanced"),
        (["about", "updates", "update", "version"], "About", "About"),
    ]

    static func id(for words: String) -> String? {
        let words = words.trimmingCharacters(in: .whitespaces)
        let variants = [words, words + "s", words.hasSuffix("s") ? String(words.dropLast()) : words]
        return pages.first { page in variants.contains { page.words.contains($0) } }?.id
    }

    static func title(for id: String) -> String {
        pages.first { $0.id == id }?.title ?? id
    }
}

enum AskFormat {
    /// 600 → "10 min", 5400 → "1 h 30 min", 45 → "45 s".
    static func duration(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        var parts: [String] = []
        if h > 0 { parts.append("\(h) h") }
        if m > 0 { parts.append("\(m) min") }
        if s > 0 || parts.isEmpty { parts.append("\(s) s") }
        return parts.joined(separator: " ")
    }

    /// "vs code" → "VS Code", "chrome" → "Chrome".
    static func appTitle(_ said: String) -> String {
        if said == AskCommand.frontWindow { return "This window" }
        if let known = AskApps.displayName(for: said) { return known }
        return said.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// First letter upper-cased, ends without a trailing full stop.
    static func sentence(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = t.last, ".,;".contains(last) { t.removeLast() }
        guard let first = t.first else { return t }
        return first.uppercased() + t.dropFirst()
    }
}

/// App names as people say them → the names apps really have.
enum AskApps {
    static let aliases: [(said: [String], names: [String], title: String)] = [
        (["vs code", "code", "visual studio"], ["Code", "Visual Studio Code"], "VS Code"),
        (["chrome", "google chrome"], ["Google Chrome"], "Chrome"),
        (["safari"], ["Safari"], "Safari"),
        (["youtube"], ["YouTube"], "YouTube"),
        (["slack"], ["Slack"], "Slack"),
        (["whatsapp", "whats app"], ["WhatsApp"], "WhatsApp"),
        (["terminal"], ["Terminal"], "Terminal"),
        (["iterm"], ["iTerm2", "iTerm"], "iTerm"),
        (["finder", "files"], ["Finder"], "Finder"),
        (["mail", "apple mail", "email"], ["Mail"], "Mail"),
        (["messages", "imessage"], ["Messages"], "Messages"),
        (["notes", "apple notes"], ["Notes"], "Notes"),
        (["xcode"], ["Xcode"], "Xcode"),
        (["spotify"], ["Spotify"], "Spotify"),
        (["music", "apple music"], ["Music"], "Music"),
        (["teams", "microsoft teams"], ["Microsoft Teams", "Microsoft Teams (work or school)"], "Teams"),
        (["zoom"], ["zoom.us", "Zoom"], "Zoom"),
        (["outlook"], ["Microsoft Outlook"], "Outlook"),
        (["word"], ["Microsoft Word"], "Word"),
        (["excel"], ["Microsoft Excel"], "Excel"),
        (["powerpoint"], ["Microsoft PowerPoint"], "PowerPoint"),
        (["figma"], ["Figma"], "Figma"),
        (["notion"], ["Notion"], "Notion"),
        (["claude"], ["Claude"], "Claude"),
        (["chatgpt", "chat gpt"], ["ChatGPT"], "ChatGPT"),
        (["arc"], ["Arc"], "Arc"),
        (["brave"], ["Brave Browser"], "Brave"),
        (["firefox"], ["Firefox"], "Firefox"),
        (["edge", "microsoft edge"], ["Microsoft Edge"], "Edge"),
        (["calendar"], ["Calendar"], "Calendar"),
        (["preview"], ["Preview"], "Preview"),
        (["system settings", "settings", "system preferences", "preferences"], ["System Settings", "System Preferences"], "System Settings"),
        (["quicktime", "quicktime player", "quick time"], ["QuickTime Player"], "QuickTime Player"),
        (["sublime", "sublime text"], ["Sublime Text"], "Sublime Text"),
        (["app store", "appstore"], ["App Store"], "App Store"),
        (["facetime"], ["FaceTime"], "FaceTime"),
        (["textedit"], ["TextEdit"], "TextEdit"),
        (["tv", "apple tv"], ["TV"], "Apple TV"),
        (["iphone mirroring", "iphone mirror"], ["iPhone Mirroring"], "iPhone Mirroring"),
        (["telegram"], ["Telegram"], "Telegram"),
        (["discord"], ["Discord"], "Discord"),
    ]

    static func displayName(for said: String) -> String? {
        let said = said.lowercased()
        return aliases.first { $0.said.contains(said) }?.title
    }

    /// Real app names a spoken name may stand for, best first.
    static func candidates(for said: String) -> [String] {
        let said = said.lowercased()
        return aliases.first { $0.said.contains(said) }?.names ?? []
    }
}
