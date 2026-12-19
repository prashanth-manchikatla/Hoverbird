//
//  AskRunner.swift
//  Hoverbird · Ask Hoverbird
//
//  Carries out an AskCommand with Hoverbird's own features (timers, notes, Awake, capture,
//  window tiling, the mic mute, Now Playing, Settings…) and says what happened as an AskOutcome
//  for the island. Questions ("what did I miss?", "how's my Mac?") are answered from what
//  Hoverbird already knows on this Mac. Nothing here talks to the network.
//

import AppKit
import ApplicationServices
import Combine
import Defaults
import KeyboardShortcuts
import SwiftUI

// MARK: - What the island shows afterwards

enum AskTint: Equatable { case normal, important, warning, good, dim }

enum AskAction: Equatable {
    case run(AskCommand)
    case open(AskSection)
    case openNotification(UUID)
    case openSettings(String?)
    case copy(String)
}

struct AskButton: Identifiable, Equatable {
    var id: String { title }
    let title: String
    let symbol: String
    let action: AskAction
}

struct AskLine: Identifiable, Equatable {
    let id = UUID()
    var symbol: String? = nil
    var text: String
    var detail: String? = nil
    var trailing: String? = nil
    var tint: AskTint = .normal
    var action: AskAction? = nil
    /// A small heading above a group of lines.
    var isHeading = false

    static func heading(_ text: String) -> AskLine { AskLine(text: text, isHeading: true) }

    static func == (a: AskLine, b: AskLine) -> Bool {
        a.symbol == b.symbol && a.text == b.text && a.detail == b.detail && a.trailing == b.trailing
            && a.tint == b.tint && a.action == b.action && a.isHeading == b.isHeading
    }
}

/// Where a written answer came from (shown with it).
enum AskReplySource: Equatable, Sendable {
    /// Apple's on-device model.
    case mac
    /// Apple Intelligence's bigger model on Private Cloud Compute (AskCloud).
    case cloud

    var label: String { self == .mac ? "Apple Intelligence · On this Mac" : "Apple Intelligence · Private Cloud Compute" }
    var symbol: String { self == .mac ? "laptopcomputer" : "icloud" }
}

struct AskOutcome: Equatable {
    enum Style: Equatable {
        /// Something happened (timer started, note saved). Closes by itself.
        case done
        /// Nothing to do ("No timers are running").
        case info
        /// An answer to read: stays until you move away or close it.
        case answer
        /// A written answer from Hoverbird's AI (chat, a question): `title` is the question, `reply` the answer.
        case reply
        /// It couldn't be done, with the reason.
        case problem
        /// The on-device model thinks you meant this; Hoverbird asks before doing it.
        case confirm
        /// Not understood: what was heard, and suggestions.
        case unknown
        /// The camera: the mirror with a countdown, the time left, then the photo or video (AskCameraView).
        case camera
    }

    var style: Style
    var symbol: String
    var title: String
    var detail: String? = nil
    var lines: [AskLine] = []
    var buttons: [AskButton] = []
    var suggestions: [AskCommand] = []
    /// For .confirm: what runs on "Do it" (or a spoken "yes"), in order.
    var pending: [AskCommand] = []
    /// For .reply: the answer so far, where it came from, whether more is coming, and a note under it.
    var reply: String? = nil
    var source: AskReplySource? = nil
    var isStreaming = false
    var caveat: String? = nil
    /// The island switches to this section (the Ask view steps aside).
    var opens: NotchViews? = nil
    /// The island closes (or goes back to where it was) after this many seconds; nil = it stays.
    var closeAfter: Double? = nil
    /// The island closes now and stays out of the way (a screenshot or recording starts).
    var getsOutOfTheWay = false
    /// Hoverbird couldn't do it (it doesn't know how yet): logged on this Mac, with Report (AskReport).
    var cantDo: AskCantDo? = nil
    /// The log entry, once AskHoverbird kept it: Report sends this one.
    var report: UUID? = nil
    /// Report shows: it's in the can't-do log and this build can send reports.
    @MainActor var reportable: Bool { report != nil && AskReport.shared.canReport }

    static func done(_ symbol: String, _ title: String, _ detail: String? = nil, closeAfter: Double = 1.5) -> AskOutcome {
        AskOutcome(style: .done, symbol: symbol, title: title, detail: detail, closeAfter: closeAfter)
    }

    static func info(_ symbol: String, _ title: String, _ detail: String? = nil) -> AskOutcome {
        AskOutcome(style: .info, symbol: symbol, title: title, detail: detail, closeAfter: 2.6)
    }

    static func problem(_ title: String, _ detail: String? = nil) -> AskOutcome {
        AskOutcome(style: .problem, symbol: "exclamationmark.triangle.fill", title: title, detail: detail, closeAfter: 4)
    }

    /// A written answer to `question` (it stays while you read it; Copy once it's complete).
    static func reply(question: String, text: String, source: AskReplySource, streaming: Bool, caveat: String? = nil) -> AskOutcome {
        var outcome = AskOutcome(style: .reply, symbol: "sparkles", title: question)
        outcome.reply = text
        outcome.source = source
        outcome.isStreaming = streaming
        outcome.caveat = caveat
        if !streaming { outcome.buttons = [AskButton(title: "Copy", symbol: "doc.on.doc", action: .copy(text))] }
        return outcome
    }

    /// One line for the conversation memory ("Timer · 25:00", the answer's first words).
    var summary: String {
        if let reply, !reply.isEmpty { return AskBrain.clip(reply, 300) }
        var parts = [title]
        if let detail, !detail.isEmpty { parts.append(detail) }
        parts += lines.prefix(4).filter { !$0.isHeading }.map(\.text)
        return AskBrain.clip(parts.joined(separator: ". "), 300)
    }
}

extension AskCommand {
    /// Takes over the screen or the island (a capture, a section, Settings): when several things are
    /// asked at once, these run last.
    var takesOver: Bool {
        switch self {
        case .capture(let capture):
            if case .stopRecording = capture { return false }
            return true
        // Set up Apple's cloud model hands the shortcut to Shortcuts, which comes to the front.
        case .open, .openSettings, .cloudModel(.setUp): return true
        // Another app comes to the front, or the camera takes over the island.
        case .openApp, .switchApp, .fullScreen, .camera, .mirror(true): return true
        default: return false
        }
    }
}

extension AskSection {
    var notchView: NotchViews {
        switch self {
        case .home: return .home
        case .shelf: return .shelf
        case .clipboard: return .clipboard
        case .capture: return .capture
        case .notifications: return .notifications
        case .timers: return .timers
        case .notes: return .notes
        case .ai: return .ai
        case .shortcuts: return .shortcuts
        case .monitor: return .monitor
        case .calendar: return .calendar
        case .connectivity: return .connectivity
        case .windows: return .windows
        }
    }
}

// MARK: - Doing it

@MainActor
enum AskRunner {
    static func run(_ command: AskCommand) async -> AskOutcome {
        switch command {
        case .open(let section):
            if section == .ai && !Defaults[.aiUsageEnabled] {
                return .problem("AI Usage is off", "Turn it on in Settings › AI Usage.")
            }
            return AskOutcome(style: .done, symbol: section.symbol, title: section.title, opens: section.notchView)

        case .openSettings(let page):
            NotificationCenter.default.post(name: .islandCloseAll, object: nil)
            if let page { SettingsWindowController.shared.showWindow(page: page) } else { SettingsWindowController.shared.showWindow() }
            return AskOutcome(style: .done, symbol: "gearshape", title: page.map { "\(AskSettingsPages.title(for: $0)) settings" } ?? "Settings",
                              closeAfter: 0, getsOutOfTheWay: true)

        case .timer(let seconds, let label):
            IslandTimerManager.shared.startTimer(seconds: TimeInterval(seconds), label: label)
            return .done("timer", "Timer · \(AskFormat.clock(seconds))", label)

        case .stopwatch:
            _ = IslandTimerManager.shared.addStopwatch(start: true)
            return .done("stopwatch", "Stopwatch started")

        case .cancelTimers:
            let timers = IslandTimerManager.shared
            guard timers.isTimerActive else { return .info("timer", "No timers are running") }
            let count = timers.timers.count
            timers.cancelAllTimers()
            return .done("xmark.circle.fill", count == 1 ? "Timer cancelled" : "\(count) timers cancelled")

        case .pauseTimers:
            let timers = IslandTimerManager.shared
            if let timer = timers.primaryTimer {
                let wasPaused = timer.isPaused
                timers.togglePause(timer.id)
                return .done(wasPaused ? "play.fill" : "pause.fill", wasPaused ? "Timer resumed" : "Timer paused")
            }
            if timers.isStopwatchActive {
                let wasRunning = timers.isStopwatchRunning
                timers.togglePrimaryStopwatch()
                return .done(wasRunning ? "pause.fill" : "play.fill", wasRunning ? "Stopwatch paused" : "Stopwatch running")
            }
            return .info("timer", "No timer is running")

        case .note(let words):
            guard let text = resolve(words) else { return nothingSelected(for: "note") }
            let store = NotesStore.shared
            store.note = store.note.isEmpty ? text : store.note + "\n" + text
            return .done("note.text", "Noted", AskFormat.preview(text))

        case .todo(let words):
            guard let text = resolve(words) else { return nothingSelected(for: "to-do") }
            let item = AskFormat.preview(text, limit: 160)
            NotesStore.shared.add(item)
            return .done("checklist", "Added to your to-dos", item)

        case .awake(let on, let minutes):
            let awake = AwakeManager.shared
            let turnOn = on ?? !awake.isActive
            if turnOn {
                awake.start(minutes: minutes)
                return .done("cup.and.saucer.fill", "Coffee on",
                             minutes.map { "Your Mac stays awake for \(AskFormat.duration($0 * 60))" } ?? "Your Mac stays awake until you turn it off")
            }
            guard awake.isActive else { return .info("cup.and.saucer", "Coffee is already off") }
            awake.stop()
            return .done("cup.and.saucer", "Coffee off", "Your Mac can sleep again")

        case .awakeByDefault(let on):
            Defaults[.awakeOnByDefault] = on
            AwakeManager.shared.onByDefaultChanged(on)
            return on ? .done("cup.and.saucer.fill", "Awake is on by default", "Coffee turns on at every start, also after an update", closeAfter: 2.2)
                      : .done("cup.and.saucer", "Awake no longer turns on by itself", "Coffee stays as you leave it", closeAfter: 2.2)

        case .clipboardLimit(let bucket, let limit, let confirmed):
            return clipboardLimit(bucket, limit, confirmed: confirmed)

        case .capture(let capture):
            return captureNow(capture)

        case .snap(let side):
            guard AXIsProcessTrusted() else { return needsAccessibility() }
            guard WindowTiler.shared.frontWindow() != nil else { return .problem("No window to move", "Click a window first, then ask again.") }
            WindowTiler.shared.snapFront(to: side.tile)
            return .done("uiwindow.split.2x1", side.title, closeAfter: 1.0)

        case .snapApp(let app, let side):
            guard AXIsProcessTrusted() else { return needsAccessibility() }
            let windows = WindowTiler.shared.windows()
            guard let window = AskApps.window(for: app, in: windows) else { return notOpen([app]) }
            WindowTiler.shared.snap(window, to: side.tile)
            return .done("uiwindow.split.2x1", "\(window.appName): \(side.title.lowercased())", closeAfter: 1.0)

        case .restoreWindow:
            guard AXIsProcessTrusted() else { return needsAccessibility() }
            WindowTiler.shared.restoreFront()
            return .done("arrow.uturn.backward", "Window put back", closeAfter: 1.0)

        case .split(let apps, let split):
            return await self.split(apps, split)

        case .arrangeAll:
            guard AXIsProcessTrusted() else { return needsAccessibility() }
            let windows = Array(WindowTiler.shared.windows().prefix(TileLayouts.splitCounts.upperBound))
            guard windows.count >= 2 else { return .info("macwindow", "Only one window is open here") }
            let layout = TileLayouts.preferred(for: windows.count)
            WindowTiler.shared.arrange(layout, windows: windows)
            return .done("square.grid.2x2.fill", "\(windows.count) windows arranged", layout.name, closeAfter: 1.2)

        case .mic(let mute):
            let mic = MicCameraMonitor.shared
            let target = mute ?? !mic.isMuted
            mic.setMuted(target)
            return .done(target ? "mic.slash.fill" : "mic.fill", target ? "Microphone muted" : "Microphone on")

        case .pin(let pin):
            let state = IslandPinState.shared
            let target = pin ?? !state.pinned
            if state.pinned != target { state.toggle() }
            return .done(target ? "pin.fill" : "pin.slash", target ? "Island pinned open" : "Island unpinned", closeAfter: target ? 1.2 : 1.0)

        case .media(let media):
            let music = MusicManager.shared
            switch media {
            case .play: music.play()
            case .pause: music.pause()
            case .toggle: music.togglePlay()
            case .next: music.nextTrack()
            case .previous: music.previousTrack()
            }
            return .done(command.symbol, command.title, closeAfter: 1.0)

        case .runShortcut(let name):
            return await runShortcut(named: name)

        case .openApp(let name):
            return await openApp(name)

        case .quitApp(let name, let force, let confirmed):
            return await quitApp(name, force: force, confirmed: confirmed)

        case .quitAllApps(let confirmed):
            return quitAllApps(confirmed: confirmed)

        case .switchApp(let name):
            return await switchApp(name)

        case .fullScreen(let step):
            return await fullScreen(step)

        case .camera(let shot):
            return camera(shot)

        case .mirror(let on):
            return mirror(on)

        case .report:
            return await reportLatest()

        case .cloudModel(let request):
            return await cloudModel(request)

        case .ask(let question):
            switch question {
            case .whatsOn: return AskAnswers.whatsOn()
            case .macHealth: return await AskAnswers.macHealth()
            case .notificationsBrief: return AskAnswers.notificationsBrief()
            case .lastMessages(let app): return AskAnswers.lastMessages(app: app)
            case .lastEmail: return AskAnswers.lastEmail()
            case .clipboardStatus: return AskAnswers.clipboardStatus()
            }

        case .dismiss:
            return AskOutcome(style: .done, symbol: "xmark", title: "Closed", closeAfter: 0)
        }
    }

    // MARK: Several at once

    /// What the island shows after several commands ran ("start a timer and turn on coffee"): one
    /// line each. A section, Settings or a capture that took over is what you see (the rest already
    /// happened); an answer to read shows with the other results above it.
    nonisolated static func combine(_ results: [(command: AskCommand, outcome: AskOutcome)]) -> AskOutcome {
        guard results.count > 1 else { return results.first?.outcome ?? .info("checkmark", "Nothing to do") }
        func line(_ outcome: AskOutcome) -> AskLine {
            AskLine(symbol: outcome.symbol, text: outcome.title, detail: outcome.detail,
                    tint: outcome.style == .problem ? .warning : (outcome.style == .done ? .good : .normal))
        }
        // One of them asks first (it would delete something): that question, with what already happened.
        if let question = results.last(where: { $0.outcome.style == .confirm }) {
            var outcome = question.outcome
            outcome.lines = results.filter { $0.outcome.style != .confirm }.map { line($0.outcome) }
            return outcome
        }
        if let takeover = results.last(where: { $0.outcome.getsOutOfTheWay || $0.outcome.opens != nil || $0.outcome.style == .camera }) {
            return takeover.outcome
        }
        if let index = results.lastIndex(where: { $0.outcome.style == .answer }) {
            var answer = results[index].outcome
            let others = results.indices.filter { $0 != index }.map { line(results[$0].outcome) }
            answer.lines = others + [.heading(answer.title)] + answer.lines
            answer.buttons = (results.flatMap(\.outcome.buttons) + answer.buttons).reduce(into: []) { all, button in
                if !all.contains(button) { all.append(button) }
            }
            return answer
        }
        let problems = results.filter { $0.outcome.style == .problem }.count
        var outcome = AskOutcome(style: problems == 0 ? .done : .problem,
                                 symbol: problems == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                                 title: problems == 0 ? "Done" : "\(results.count - problems) of \(results.count) done",
                                 lines: results.map { line($0.outcome) },
                                 closeAfter: problems == 0 ? 2.6 : 6)
        outcome.buttons = results.flatMap(\.outcome.buttons).reduce(into: []) { all, button in
            if !all.contains(button) { all.append(button) }
        }
        if !outcome.buttons.isEmpty { outcome.closeAfter = nil }
        return outcome
    }

    // MARK: Capture

    private static func captureNow(_ capture: AskCapture) -> AskOutcome {
        let manager = CaptureManager.shared
        switch capture {
        case .screenshot(let area, let toClipboard):
            switch area {
            case .area: manager.screenshot(.area)
            case .window: manager.screenshot(.window)
            case .fullScreen: manager.screenshot(.fullScreen)
            }
            if toClipboard && !Defaults[.captureCopyToClipboard] { copyNextCaptureToClipboard() }
            return AskOutcome(style: .done, symbol: "camera.viewfinder", title: AskCommand.capture(capture).title, closeAfter: 0, getsOutOfTheWay: true)
        case .record(let area):
            guard !manager.isRecording else { return .info("record.circle", "Already recording", "Say \"stop recording\" to finish.") }
            manager.startRecording(area == .area ? .area : .fullScreen)
            return AskOutcome(style: .done, symbol: "record.circle", title: AskCommand.capture(capture).title, closeAfter: 0, getsOutOfTheWay: true)
        case .stopRecording:
            guard manager.isRecording || manager.countdown != nil else { return .info("record.circle", "Not recording") }
            manager.stopRecording()
            return .done("stop.circle.fill", "Recording stopped", "Saved to your captures")
        case .copyText:
            ScreenTools.copyText()
            return AskOutcome(style: .done, symbol: "text.viewfinder", title: "Select the text to copy", closeAfter: 0, getsOutOfTheWay: true)
        case .pickColor:
            ScreenTools.pickColor()
            return AskOutcome(style: .done, symbol: "eyedropper", title: "Pick a color", closeAfter: 0, getsOutOfTheWay: true)
        }
    }

    private static var clipboardWatch: AnyCancellable?

    /// "Capture to the clipboard" while the Capture setting "Copy to clipboard" is off: copy just this
    /// one (the next capture within a minute), like the setting would.
    private static func copyNextCaptureToClipboard() {
        let before = CaptureManager.shared.lastCapture
        let started = Date()
        clipboardWatch = CaptureManager.shared.$lastCapture
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { url in
                MainActor.assumeIsolated {
                    AskRunner.clipboardWatch = nil
                    guard let url, url != before, Date().timeIntervalSince(started) < 60,
                          let data = try? Data(contentsOf: url) else { return }
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    let item = NSPasteboardItem()
                    item.setData(data, forType: url.pathExtension.lowercased() == "jpg" ? NSPasteboard.PasteboardType("public.jpeg") : .png)
                    item.setString(url.absoluteString, forType: .fileURL)
                    pb.writeObjects([item])
                    IslandActivityHub.shared.showPill(.info(symbol: "doc.on.clipboard.fill", text: "Screenshot copied", tint: .blue), duration: 2)
                }
            }
        // Never keep watching past a minute (Esc cancels a selection without a new capture).
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
            MainActor.assumeIsolated { AskRunner.clipboardWatch = nil }
        }
    }

    // MARK: Clipboard limits

    /// Sets a kind's limit (or every kind's). A lower limit deletes that kind's oldest items at once
    /// (ClipboardManager), so Hoverbird asks first when anything would go.
    private static func clipboardLimit(_ bucket: ClipBucket?, _ limit: Int, confirmed: Bool) -> AskOutcome {
        let buckets = bucket.map { [$0] } ?? ClipBucket.allCases
        let counts = Dictionary(ClipboardManager.shared.limitStatuses.map { ($0.bucket, $0.count) }, uniquingKeysWith: { a, _ in a })
        let losing = buckets.reduce(0) { sum, b in sum + max(0, counts[b, default: 0] - b.clamped(limit)) }
        let title = AskCommand.clipboardLimit(bucket, limit, confirmed: false).title
        if losing > 0 && !confirmed {
            return AskOutcome(style: .confirm, symbol: "doc.on.clipboard", title: title + "?",
                              detail: "The \(losing) oldest go now (pinned items stay). Say “yes” or click Do it.",
                              pending: [.clipboardLimit(bucket, limit, confirmed: true)])
        }
        for b in buckets { Defaults[b.key] = b.clamped(limit) }
        let set = buckets.map { "\($0.title) \($0.clamped(limit))" }.joined(separator: " · ")
        var outcome = AskOutcome.done("doc.on.clipboard", "Clipboard limit set", set, closeAfter: 2.2)
        outcome.detail = set + clampNote(buckets, limit)
        return outcome
    }

    /// Why a limit isn't the number asked for: each kind keeps at least 5 and at most 500 (200 for images
    /// and files).
    nonisolated static func clampNote(_ buckets: [ClipBucket], _ limit: Int) -> String {
        if buckets.count == 1, let only = buckets.first, only.clamped(limit) != limit {
            return only.clamped(limit) < limit ? " (the most it can keep)" : " (the fewest it keeps)"
        }
        if buckets.contains(where: { $0.clamped(limit) < limit }) { return " (the most each can keep)" }
        if buckets.contains(where: { $0.clamped(limit) > limit }) { return " (the fewest each keeps)" }
        return ""
    }

    // MARK: Windows

    static func layout(for count: Int, split: AskSplit) -> TileLayout {
        switch (count, split) {
        case (1, _): return TileLayouts.fill
        case (2, .rows): return TileLayouts.rows
        case (2, .columns): return TileLayouts.halves
        case (3, .columns): return TileLayouts.thirds
        case (4, .columns): return TileLayouts.columns4
        default: return TileLayouts.preferred(for: count)
        }
    }

    static func notOpen(_ apps: [String]) -> AskOutcome {
        let names = apps.map(AskFormat.appTitle)
        let list = names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names.last!
        return .problem("\(list) \(names.count == 1 ? "isn't" : "aren't") open on this desktop", "Open \(names.count == 1 ? "it" : "them"), then ask again.")
    }

    static func needsAccessibility() -> AskOutcome {
        var outcome = AskOutcome.problem("Hoverbird needs Accessibility to move windows", "Allow it in System Settings › Privacy & Security › Accessibility.")
        outcome.buttons = [AskButton(title: "Permissions", symbol: "lock.shield", action: .openSettings("Permissions"))]
        outcome.closeAfter = nil
        return outcome
    }

    // MARK: Apple Shortcuts

    private static func runShortcut(named name: String) async -> AskOutcome {
        let manager = ShortcutsManager.shared
        manager.refreshIfNeeded()
        // The list loads in the background the first time; give it a moment.
        for _ in 0..<20 where !manager.loaded {
            try? await Task.sleep(for: .milliseconds(100))
        }
        let wanted = name.lowercased()
        let items = manager.shortcuts
        let match = items.first { $0.name.lowercased() == wanted }
            ?? items.first { $0.name.lowercased().hasPrefix(wanted) }
            ?? items.first { $0.name.lowercased().contains(wanted) }
        guard let match else {
            return .problem("No shortcut called \"\(name)\"", items.isEmpty ? "Your shortcuts haven't loaded yet." : "Open Shortcuts to see yours.")
        }
        manager.run(match)
        return .done("square.stack.3d.up.fill", "Running \(match.name)")
    }

    // MARK: Apple's cloud model

    /// "Set up Apple's cloud model": the same as Set Up… in Settings › AI & Voice. Hoverbird makes and signs
    /// the "Hoverbird Ask" shortcut and hands it to Shortcuts; macOS then asks you once to Add Shortcut
    /// (no app can add a shortcut without that), and a pill says when it's ready.
    private static func cloudModel(_ request: AskCloudRequest) async -> AskOutcome {
        let cloud = AskCloud.shared
        let aiNote = Defaults[.assistantEnabled] ? "" : " Turn on “Use AI in Hoverbird” in Settings › AI & Voice too, so questions reach it."
        switch request {
        case .off:
            Defaults[.askCloudEnabled] = false
            return .done("icloud.slash", "Questions stay on this Mac",
                         "Apple's cloud model is off. Say “set up Apple's cloud model” to use it again.", closeAfter: 3)
        case .status:
            await cloud.refresh(force: true)
            switch cloud.setup {
            case .ready:
                return Defaults[.askCloudEnabled]
                    ? .info("checkmark.icloud", "Apple's cloud model is set up", "Questions of fact go to it." + aiNote)
                    : .info("icloud.slash", "Apple's cloud model is set up, but off", "Say “set up Apple's cloud model” to use it.")
            case .adding:
                return .info("icloud.and.arrow.down", "Waiting for Add Shortcut", "Click Add Shortcut in Shortcuts.")
            case .failed(let why):
                return .problem("Couldn't check Apple's cloud model", why)
            default:
                return .info("icloud.slash", "Apple's cloud model isn't set up", "Say “set up Apple's cloud model” and click Add Shortcut once.")
            }
        case .setUp:
            let wasOff = !Defaults[.askCloudEnabled]
            Defaults[.askCloudEnabled] = true
            await cloud.refresh(force: true)
            if cloud.setup == .ready {
                return .done("checkmark.icloud", "Apple's cloud model is ready",
                             (wasOff ? "Questions of fact go to it again." : "It's already set up: questions of fact go to it.") + aiNote,
                             closeAfter: 3)
            }
            await cloud.setUp()
            switch cloud.setup {
            case .adding:
                return AskOutcome(style: .info, symbol: "icloud.and.arrow.down", title: "Click Add Shortcut in Shortcuts",
                                  detail: "Hoverbird made its “\(AskCloud.shortcutName)” shortcut. macOS asks once before any app adds a shortcut; Hoverbird notices by itself." + aiNote,
                                  closeAfter: 9)
            case .ready:
                let note = aiNote.trimmingCharacters(in: .whitespaces)
                return .done("checkmark.icloud", "Apple's cloud model is ready", note.isEmpty ? nil : note, closeAfter: 3)
            case .failed(let why):
                return .problem("Couldn't make the shortcut", why)
            default:
                return .problem("Couldn't set up Apple's cloud model", "Try again, or use Set Up… in Settings › AI & Voice.")
            }
        }
    }

    // MARK: "this" (the selection, else what you just copied)

    /// The words to save: as said, or for "this", the text selected in the front app, else the text
    /// copied in the last two minutes. nil when there's nothing.
    static func resolve(_ words: String) -> String? {
        guard words == AskCommand.fromContext else { return words }
        if let selected = selectedText() { return selected }
        if let item = ClipboardManager.shared.items.first, item.kind == .text || item.kind == .link,
           let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
           Date().timeIntervalSince(item.date) < 120 {
            return text
        }
        return nil
    }

    private static func nothingSelected(for what: String) -> AskOutcome {
        .problem("Nothing selected or copied", "Select or copy the text first, then ask to save it as a \(what).")
    }

    /// The text selected in the front app (Accessibility), if any.
    static func selectedText() -> String? {
        guard AXIsProcessTrusted(),
              let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.25)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        var selected: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focused as! AXUIElement, kAXSelectedTextAttribute as CFString, &selected) == .success,
              let text = (selected as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

extension AskSnap {
    var tile: Tile {
        switch self {
        case .left: return TileLayouts.halves.tiles[0]
        case .right: return TileLayouts.halves.tiles[1]
        case .top: return TileLayouts.rows.tiles[0]
        case .bottom: return TileLayouts.rows.tiles[1]
        case .fill: return TileLayouts.fill.tiles[0]
        case .center: return TileLayouts.center.tiles[0]
        case .leftThird: return TileLayouts.thirds.tiles[0]
        case .centerThird: return TileLayouts.thirds.tiles[1]
        case .rightThird: return TileLayouts.thirds.tiles[2]
        }
    }
}

extension AskApps {
    /// The front-most window of the app the user named ("vs code" → Code, "chrome" → Google Chrome,
    /// "youtube" → the YouTube web app or a window titled YouTube).
    @MainActor
    static func window(for said: String, in windows: [WindowInfo], excluding: [String] = []) -> WindowInfo? {
        let open = windows.filter { !excluding.contains($0.id) }
        let wanted = said.lowercased()
        let names = candidates(for: wanted).map { $0.lowercased() }
        if let hit = open.first(where: { names.contains($0.appName.lowercased()) }) { return hit }
        if let hit = open.first(where: { $0.appName.lowercased() == wanted }) { return hit }
        if let hit = open.first(where: { $0.appName.lowercased().hasPrefix(wanted) }) { return hit }
        if wanted.count >= 3, let hit = open.first(where: { $0.appName.lowercased().contains(wanted) }) { return hit }
        // A web app or a browser window by its title ("youtube").
        if wanted.count >= 4, let hit = open.first(where: { $0.title.lowercased().contains(wanted) }) { return hit }
        // Close spelling ("slak" → Slack).
        if wanted.count >= 5 {
            return open.first { AskFormat.editDistance($0.appName.lowercased(), wanted) <= 1 }
        }
        return nil
    }
}

extension AskFormat {
    /// 600 → "10:00", 5400 → "1:30:00".
    static func clock(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// One line, at most `limit` characters.
    static func preview(_ text: String, limit: Int = 120) -> String {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return flat.count > limit ? String(flat.prefix(limit - 1)) + "…" : flat
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            previous = current
        }
        return previous[b.count]
    }

    /// "now", "4 min ago", "2 h ago", "yesterday", "Mon".
    static func ago(_ date: Date, now: Date = Date()) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        if seconds < 6 * 3600 { return "\(Int(seconds / 3600)) h ago" }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if calendar.isDateInYesterday(date) { return "yesterday" }
        return date.formatted(.dateTime.weekday(.abbreviated))
    }
}
