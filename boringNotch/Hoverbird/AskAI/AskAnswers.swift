//
//  AskAnswers.swift
//  Hoverbird · Ask Hoverbird
//
//  Answers shown in the island (silently: the user chose no spoken replies), made from what
//  Hoverbird already knows on this Mac:
//  - "What did I miss?" — the notifications Hoverbird mirrors (Mac + iPhone), sorted by what
//    matters: codes, money, security, meetings and calls first; offers last.
//  - "Latest messages / latest email" — the newest of those notifications from messaging or mail
//    apps (what the notification shows: sender, subject, first lines).
//  - "How's my Mac?" — one fresh System Monitor sample (CPU, memory, heat, battery, top apps).
//  - "What's on?" — Hoverbird's switches and keyboard shortcuts.
//

import AppKit
import Defaults
import KeyboardShortcuts
import SwiftUI

// MARK: - Sorting notifications by what matters

enum AskPriority: Int, Comparable, Sendable {
    case low = 0, normal = 1, high = 2
    static func < (a: AskPriority, b: AskPriority) -> Bool { a.rawValue < b.rawValue }
}

@MainActor
enum AskBrief {
    struct Rating: Equatable, Sendable {
        var priority: AskPriority
        /// One word for why ("Code", "Money", "Meeting"…).
        var reason: String
        var symbol: String
    }

    static let messagingApps = ["whatsapp", "messages", "imessage", "sms", "slack", "telegram", "signal", "teams",
                                "microsoft teams", "discord", "messenger", "instagram", "skype", "google chat", "chat"]
    static let mailApps = ["mail", "gmail", "outlook", "microsoft outlook", "spark", "airmail", "superhuman", "mimestream",
                           "proton mail", "yahoo mail", "hey", "canary mail", "edison mail", "thunderbird", "newton"]

    static func isMessaging(_ app: String) -> Bool { messagingApps.contains(app.lowercased()) }
    static func isMail(_ app: String) -> Bool { mailApps.contains(app.lowercased()) }

    /// How much a notification matters, from its words alone (on-device, instant).
    static func rate(app: String, title: String, body: String) -> Rating {
        let text = (title + " " + body).lowercased()
        func has(_ words: [String]) -> Bool { words.contains { text.contains($0) } }
        if NotificationMirror.oneTimeCode(in: title + " " + body) != nil {
            return Rating(priority: .high, reason: "Code", symbol: "number.square.fill")
        }
        if has(["missed call", "voicemail", "missed facetime", "is calling", "incoming call"]) {
            return Rating(priority: .high, reason: "Call", symbol: "phone.fill")
        }
        if has(["sign-in", "sign in attempt", "new sign in", "new login", "logged in", "new device", "password",
                "security alert", "suspicious", "unusual activity", "verify your", "account locked"]) {
            return Rating(priority: .high, reason: "Security", symbol: "lock.shield.fill")
        }
        if has(["debited", "credited", "payment", "transaction", " upi", "upi ", "₹", "rs.", " inr", "refund", "invoice",
                "bill due", "due date", "emi ", "spent", "withdrawn", "salary", "a/c", "account balance"]) {
            return Rating(priority: .high, reason: "Money", symbol: "indianrupeesign.circle.fill")
        }
        if ["calendar", "zoom", "zoom.us", "microsoft teams", "google meet", "webex"].contains(app.lowercased())
            || has(["meeting", "invitation", "invited you", "starts in", "starting now", "starts at", "join now", "event"]) {
            return Rating(priority: .high, reason: "Meeting", symbol: "calendar")
        }
        if has(["mentioned you", "@you", "replied to you", "replied to your", "assigned to you", "needs your", "urgent",
                "asap", "action required", "please review", "approval"]) {
            return Rating(priority: .high, reason: "For you", symbol: "at")
        }
        if has(["% off", "offer", "sale", "discount", "deal", "cashback", "coupon", "subscribe", "newsletter",
                "limited time", "free trial", "reward", "win ", "trending", "recommended for you", "don't miss out",
                "new arrivals", "flash", "hurry"]) {
            return Rating(priority: .low, reason: "Offer", symbol: "tag")
        }
        if isMessaging(app) { return Rating(priority: .normal, reason: "Message", symbol: "message.fill") }
        if isMail(app) { return Rating(priority: .normal, reason: "Email", symbol: "envelope.fill") }
        if has(["out for delivery", "delivered", "arriving", "shipped", "your order", "has been dispatched"]) {
            return Rating(priority: .normal, reason: "Delivery", symbol: "shippingbox.fill")
        }
        return Rating(priority: .normal, reason: "", symbol: "bell.fill")
    }
}

// MARK: - Answers

@MainActor
enum AskAnswers {
    // MARK: What did I miss?

    static func notificationsBrief() -> AskOutcome {
        let mirror = NotificationMirror.shared
        guard Defaults[.mirrorNotifications] else {
            var off = AskOutcome.problem("Notifications in the island are off", "Turn them on in Settings › iPhone & Notifications.")
            off.buttons = [AskButton(title: "Settings", symbol: "gearshape", action: .openSettings("iPhone"))]
            return off
        }
        let notes = mirror.recent.sorted { $0.date > $1.date }
        guard !notes.isEmpty else {
            return AskOutcome(style: .answer, symbol: "bell", title: "Nothing new", detail: "No notifications since you last cleared them.",
                              buttons: [openNotificationsButton], closeAfter: 4)
        }
        let rated = notes.map { ($0, AskBrief.rate(app: $0.appName, title: $0.title, body: $0.body)) }
        let unread = notes.filter { !$0.isRead }.count

        var lines: [AskLine] = []
        let important = rated.filter { $0.1.priority == .high }
        if !important.isEmpty {
            lines.append(.heading("Don't miss"))
            lines += important.prefix(5).map { line(for: $0.0, rating: $0.1, tint: .important) }
        }
        let shown = Set(important.prefix(5).map(\.0.id))
        let messages = rated.filter { AskBrief.isMessaging($0.0.appName) && !shown.contains($0.0.id) }
        if !messages.isEmpty {
            lines.append(.heading("Messages"))
            lines += messages.prefix(3).map { line(for: $0.0, rating: $0.1) }
        }
        let shownNow = shown.union(messages.prefix(3).map(\.0.id))
        let rest = rated.filter { !shownNow.contains($0.0.id) }
        let others = rest.filter { $0.1.priority != .low }
        if !others.isEmpty {
            lines.append(.heading("Also"))
            lines.append(AskLine(symbol: "square.stack", text: countsByApp(others.map(\.0)), tint: .dim))
        }
        let offers = rest.filter { $0.1.priority == .low }
        if !offers.isEmpty {
            lines.append(AskLine(symbol: "tag", text: "\(offers.count) offer\(offers.count == 1 ? "" : "s") you can skip",
                                 detail: countsByApp(offers.map(\.0)), tint: .dim))
        }

        let title: String
        if important.isEmpty {
            title = "Nothing urgent"
        } else {
            title = important.count == 1 ? "1 thing not to miss" : "\(important.count) things not to miss"
        }
        let detail = "\(notes.count) notification\(notes.count == 1 ? "" : "s")" + (unread > 0 ? " · \(unread) unread" : "")
        return AskOutcome(style: .answer, symbol: important.isEmpty ? "bell" : "bell.badge.fill", title: title,
                          detail: detail, lines: lines, buttons: [openNotificationsButton])
    }

    // MARK: Latest messages / email

    static func lastMessages(app: String?) -> AskOutcome {
        guard Defaults[.mirrorNotifications] else { return notificationsOff() }
        let wanted = app?.lowercased()
        let notes = NotificationMirror.shared.recent.sorted { $0.date > $1.date }.filter { note in
            let name = note.appName.lowercased()
            guard AskBrief.isMessaging(name) else { return false }
            guard let wanted else { return true }
            if wanted == "messages" { return name == "messages" || name == "imessage" || name == "sms" }
            if wanted == "teams" { return name.contains("teams") }
            return name.contains(wanted)
        }
        let from = app.map(AskFormat.appTitle)
        guard !notes.isEmpty else {
            return .info("message", from.map { "No new messages from \($0)" } ?? "No new messages",
                         "Hoverbird sees messages that arrive as notifications.")
        }
        let lines = notes.prefix(6).map { line(for: $0, rating: AskBrief.rate(app: $0.appName, title: $0.title, body: $0.body)) }
        return AskOutcome(style: .answer, symbol: "message.fill",
                          title: from.map { "Latest from \($0)" } ?? "Latest messages",
                          detail: "\(notes.count) message\(notes.count == 1 ? "" : "s")",
                          lines: Array(lines), buttons: [openNotificationsButton])
    }

    static func lastEmail() -> AskOutcome {
        guard Defaults[.mirrorNotifications] else { return notificationsOff() }
        let notes = NotificationMirror.shared.recent.sorted { $0.date > $1.date }.filter { AskBrief.isMail($0.appName) }
        guard let newest = notes.first else {
            return .info("envelope", "No new email", "Hoverbird sees email that arrives as a notification (Mail, Gmail, Outlook…).")
        }
        var lines: [AskLine] = [
            AskLine(symbol: "envelope.open.fill", text: newest.title.isEmpty ? newest.appName : newest.title,
                    detail: newest.body.isEmpty ? nil : AskFormat.preview(newest.body, limit: 240),
                    trailing: AskFormat.ago(newest.date), tint: .important, action: .openNotification(newest.id)),
        ]
        if notes.count > 1 {
            lines.append(.heading("Before that"))
            lines += notes.dropFirst().prefix(3).map { line(for: $0, rating: AskBrief.rate(app: $0.appName, title: $0.title, body: $0.body)) }
        }
        lines.append(AskLine(symbol: "info.circle", text: "From the notification: sender, subject and first lines.", tint: .dim))
        return AskOutcome(style: .answer, symbol: "envelope.fill", title: "Latest email · \(newest.appName)",
                          detail: AskFormat.ago(newest.date), lines: lines, buttons: [openNotificationsButton])
    }

    private static func notificationsOff() -> AskOutcome {
        var off = AskOutcome.problem("Notifications in the island are off", "Turn them on in Settings › iPhone & Notifications.")
        off.buttons = [AskButton(title: "Settings", symbol: "gearshape", action: .openSettings("iPhone"))]
        return off
    }

    private static let openNotificationsButton = AskButton(title: "Notifications", symbol: "bell.fill", action: .open(.notifications))

    private static func line(for note: MirroredNotification, rating: AskBrief.Rating, tint: AskTint = .normal) -> AskLine {
        let who = note.title.isEmpty ? note.appName : "\(note.appName) · \(note.title)"
        let reason = rating.reason.isEmpty || rating.reason == "Message" || rating.reason == "Email" ? nil : rating.reason
        return AskLine(symbol: rating.symbol, text: who,
                       detail: note.body.isEmpty ? reason : AskFormat.preview(note.body, limit: 140),
                       trailing: note.timeLabel ?? AskFormat.ago(note.date), tint: tint, action: .openNotification(note.id))
    }

    private static func countsByApp(_ notes: [MirroredNotification]) -> String {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for note in notes {
            if counts[note.appName] == nil { order.append(note.appName) }
            counts[note.appName, default: 0] += 1
        }
        return order.prefix(6).map { "\($0) \(counts[$0] ?? 0)" }.joined(separator: " · ")
    }

    // MARK: How's my Mac?

    static func macHealth() async -> AskOutcome {
        let monitor = SystemMonitor.shared
        let asked = Date()
        // A fresh reading: the monitor reads at once and again 0.35 s later (CPU use needs two readings a
        // moment apart). Its own viewer, so an open Monitor window or tab keeps sampling after this.
        monitor.attach(.ask)
        defer { monitor.detach(.ask) }
        for _ in 0..<40 {
            if let snapshot = monitor.snapshot, snapshot.date.timeIntervalSince(asked) >= 0.3 { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard let s = monitor.snapshot, s.date.timeIntervalSince(asked) >= 0 else {
            return .problem("Couldn't read your Mac's stats", "Try the Monitor tab.")
        }
        var lines: [AskLine] = []
        var worries: [String] = []

        // CPU and who's using it.
        let cpu = Int((s.cpuUsage * 100).rounded()) // cpuUsage is 0…1; a process's cpu is % of one core
        let apps = s.processes.filter { !$0.isSystem && $0.id != getpid() }.sorted { $0.cpu > $1.cpu }
        let busy = apps.prefix(3).filter { $0.cpu >= 5 }.map { "\($0.name) \(Int($0.cpu.rounded()))%" }
        if cpu >= 70 { worries.append("busy") }
        lines.append(AskLine(symbol: "cpu", text: "CPU \(cpu)%", detail: busy.isEmpty ? "Nothing is working hard" : busy.joined(separator: " · "),
                             tint: cpu >= 70 ? .warning : .normal))

        // Memory.
        let gb = { (bytes: UInt64) in String(format: "%.1f GB", Double(bytes) / 1_073_741_824) }
        let pressure = s.memory.pressure >= 4 ? "critical" : s.memory.pressure >= 2 ? "high" : "normal"
        if s.memory.pressure >= 2 { worries.append("short on memory") }
        let hungry = apps.sorted { $0.memory > $1.memory }.prefix(2).map { "\($0.name) \(gb($0.memory))" }
        lines.append(AskLine(symbol: "memorychip", text: "Memory \(gb(s.memory.used)) of \(gb(s.memory.total)) · pressure \(pressure)",
                             detail: (s.memory.swapUsed > 0 ? "Swap \(gb(s.memory.swapUsed)) · " : "") + hungry.joined(separator: " · "),
                             tint: s.memory.pressure >= 2 ? .warning : .normal))

        // Heat.
        let thermal: String
        switch s.thermalState {
        case .nominal: thermal = "cool"
        case .fair: thermal = "warm"
        case .serious: thermal = "hot"; worries.append("hot")
        case .critical: thermal = "very hot"; worries.append("very hot")
        @unknown default: thermal = "normal"
        }
        let hottest = s.temperatures.hottest.map { " · \(Int($0.rounded()))°C" } ?? ""
        lines.append(AskLine(symbol: "thermometer.medium", text: "Your Mac is \(thermal)\(hottest)",
                             tint: s.thermalState == .serious || s.thermalState == .critical ? .warning : .normal))

        // Battery.
        if let percent = s.power.batteryPercent {
            var state = s.power.charging ? "charging" : (s.power.onAC ? "plugged in" : "on battery")
            if let watts = s.power.system, !s.power.onAC { state += String(format: " · using %.0f W", watts) }
            if !s.power.onAC, let watts = s.power.system, watts >= 15 { worries.append("draining the battery") }
            lines.append(AskLine(symbol: percent <= 20 ? "battery.25percent" : "battery.75percent", text: "Battery \(percent)%",
                                 detail: state, tint: percent <= 20 && !s.power.onAC ? .warning : .normal))
        }

        let title = worries.isEmpty ? "Your Mac is doing fine" : "Your Mac is " + worries.prefix(2).joined(separator: " and ")
        return AskOutcome(style: .answer, symbol: worries.isEmpty ? "checkmark.seal.fill" : "exclamationmark.triangle.fill",
                          title: title, detail: "Just now", lines: lines,
                          buttons: [AskButton(title: "Monitor", symbol: "gauge.with.dots.needle.67percent", action: .open(.monitor))])
    }

    // MARK: What's on?

    /// Hoverbird's keyboard shortcuts that have a handler (registered in HoverbirdBootstrap, the app delegate
    /// and Smart Actions), named as in Settings. Leftover names with no handler are left out on purpose.
    static let shortcutNames: [(KeyboardShortcuts.Name, String)] = [
        (.toggleNotchOpen, "Open or close the island"),
        (.toggleSneakPeek, "Sneak peek"),
        (.openLiveTab, "Open Notifications"),
        (.openClipboard, "Open Clipboard"),
        (.pastePlainText, "Paste as plain text"),
        (.toggleAwake, "Coffee on / off"),
        (.toggleMicMute, "Mute / unmute the mic"),
        (.screenshotSelection, "Screenshot of an area"),
        (.screenshotFullScreen, "Screenshot of the screen"),
        (.recordSelection, "Record an area"),
        (.toggleScreenRecording, "Start / stop recording the screen"),
        (.copyTextFromScreen, "Copy text from the screen"),
        (.pickColorFromScreen, "Pick a colour from the screen"),
        (.smartActionsScreen, "Ask about a screen area"),
        (.smartActionsTalk, "Hold to talk about what you copied"),
        (.snapLeft, "Window to the left half"),
        (.snapRight, "Window to the right half"),
        (.snapTop, "Window to the top half"),
        (.snapBottom, "Window to the bottom half"),
        (.snapFill, "Window fills the screen"),
        (.snapRestore, "Window back to where it was"),
        (.snapLeftThird, "Window to the left third"),
        (.snapCenterThird, "Window to the middle third"),
        (.snapRightThird, "Window to the right third"),
    ]

    /// Each kind of clipboard history against its limit (text, links, images, files).
    static func clipboardStatus() -> AskOutcome {
        guard Defaults[.clipboardEnabled] else {
            return AskOutcome(style: .info, symbol: "doc.on.clipboard", title: "Clipboard history is off",
                              detail: "Turn it on in Settings › Clipboard.", closeAfter: 4)
        }
        let statuses = ClipboardManager.shared.limitStatuses
        let total = statuses.reduce(0) { $0 + $1.count }
        let lines = statuses.map { status in
            AskLine(symbol: status.bucket.symbol, text: status.bucket.title,
                    detail: status.level == .full ? "Full: each \(status.bucket.newItem) replaces the oldest"
                        : (status.level == .nearlyFull ? "Nearly full" : nil),
                    trailing: "\(status.count) of \(status.limit)",
                    tint: status.level == .full ? .warning : (status.level == .nearlyFull ? .important : .normal))
        }
        return AskOutcome(style: .answer, symbol: "doc.on.clipboard", title: "Clipboard",
                          detail: "\(total) item\(total == 1 ? "" : "s") kept", lines: lines,
                          buttons: [AskButton(title: "Open", symbol: "doc.on.clipboard", action: .open(.clipboard)),
                                    AskButton(title: "Limits", symbol: "gearshape", action: .openSettings("Clipboard"))])
    }

    static func whatsOn() -> AskOutcome {
        var lines: [AskLine] = [.heading("Switches")]
        func flag(_ on: Bool, _ symbol: String, _ name: String, _ detail: String? = nil) {
            lines.append(AskLine(symbol: symbol, text: name, detail: detail, trailing: on ? "On" : "Off", tint: on ? .good : .dim))
        }
        let awake = AwakeManager.shared
        flag(awake.isActive, "cup.and.saucer.fill", "Coffee (keep awake)", awake.isActive ? awake.remainingText : nil)
        flag(Defaults[.askVoiceKeyEnabled] && Defaults[.voiceEnabled], "mic.circle", "Voice key (hold Right Option)")
        flag(MicCameraMonitor.shared.isMuted, "mic.slash", "Microphone muted")
        flag(IslandPinState.shared.pinned, "pin", "Island pinned open")
        flag(Defaults[.mirrorNotifications], "bell", "Notifications in the island")
        flag(Defaults[.aiUsageEnabled], "sparkle", "AI Usage")
        flag(Defaults[.assistantEnabled], "brain", "AI in Hoverbird (on-device)")
        flag(CaptureManager.shared.isRecording, "record.circle", "Screen recording")
        let timers = IslandTimerManager.shared
        flag(timers.isTimerActive || timers.isStopwatchActive, "timer", "Timers",
             timers.isTimerActive ? "\(timers.timers.count) running" : nil)

        var set: [AskLine] = []
        var notSet: [String] = []
        for (name, title) in shortcutNames {
            if let shortcut = KeyboardShortcuts.getShortcut(for: name) {
                set.append(AskLine(symbol: "keyboard", text: title, trailing: shortcut.description, tint: .good))
            } else {
                notSet.append(title)
            }
        }
        lines.append(.heading("Keyboard shortcuts · \(set.count) set"))
        lines += set
        if !notSet.isEmpty {
            lines.append(AskLine(symbol: "keyboard.badge.ellipsis", text: "Not set: " + notSet.joined(separator: ", "), tint: .dim))
        }
        return AskOutcome(style: .answer, symbol: "switch.2", title: "What's on",
                          detail: "\(set.count) shortcuts set · \(notSet.count) not set", lines: lines,
                          buttons: [AskButton(title: "Shortcuts settings", symbol: "keyboard", action: .openSettings("Shortcuts"))])
    }
}
