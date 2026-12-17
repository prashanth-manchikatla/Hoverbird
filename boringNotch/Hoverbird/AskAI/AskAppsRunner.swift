//
//  AskAppsRunner.swift
//  Hoverbird · Ask Hoverbird
//
//  AskRunner for other apps and the camera: open, quit and switch to any app (AskAppFinder), go to the
//  next or previous full-screen app (AskSpaces), split the screen with any app (it opens the app, or
//  brings its window out of full screen, then tiles like Hoverbird's Windows section), a photo or video
//  from the camera (AskCamera), the island's camera mirror, and Report (AskReport).
//

import AVFoundation
import AppKit
import ApplicationServices
import Defaults

extension Notification.Name {
    /// The island's camera mirror on or off (object: NSNumber(bool), nil = the other way). ContentView
    /// turns it on the island under the pointer, the way the Camera button does.
    static let islandCameraMirror = Notification.Name("Hoverbird.cameraMirror")
}

extension AskRunner {
    // MARK: Open, quit, switch to

    /// An app name Hoverbird can't find on this Mac: it can't do that (yet), with Report.
    static func noSuchApp(_ name: String, doing: String) -> AskOutcome {
        var outcome = AskOutcome.problem("No app called “\(AskFormat.appTitle(name))” on this Mac",
                                         "Check the name in your Applications folder. If Hoverbird should know it, report it.")
        outcome.closeAfter = nil
        outcome.cantDo = AskCantDo(understood: "\(doing) the app “\(name)”", reason: "No app with that name in Applications, System Applications or ~/Applications")
        return outcome
    }

    private static func sectionOutcome(_ section: AskSection) -> AskOutcome {
        AskOutcome(style: .done, symbol: section.symbol, title: section.title, opens: section.notchView)
    }

    static func openApp(_ name: String) async -> AskOutcome {
        if AskAppFinder.isHoverbird(name) { return sectionOutcome(.home) }
        guard let app = AskAppFinder.find(name) else {
            if let section = AskParser.section(named: name) { return sectionOutcome(section) }
            return noSuchApp(name, doing: "Open")
        }
        switch await AskAppFinder.open(app) {
        case .success:
            return .done("app.badge.checkmark", "Opening \(app.name)", closeAfter: 0.9)
        case .failure(let error):
            return .problem("Couldn't open \(app.name)", error.localizedDescription)
        }
    }

    static func quitApp(_ name: String, force: Bool, confirmed: Bool) async -> AskOutcome {
        if AskAppFinder.isHoverbird(name) {
            return .info("bird", "Hoverbird stays open", "Say “close” to put the island away. To quit Hoverbird, use Quit in its menu-bar menu.")
        }
        guard let app = AskAppFinder.findRunning(name), let pid = app.pid else {
            if let installed = AskAppFinder.find(name) { return .info("xmark.app", "\(installed.name) isn't open") }
            // "close notes", "quit the timers": the island's own section, so the island closes.
            if AskParser.section(named: name) != nil { return AskOutcome(style: .done, symbol: "xmark", title: "Closed", closeAfter: 0) }
            return noSuchApp(name, doing: force ? "Force quit" : "Quit")
        }
        if app.bundleID == "com.apple.finder" {
            return .info("folder", "Finder always stays open", "macOS keeps Finder running.")
        }
        if force && !confirmed {
            return AskOutcome(style: .confirm, symbol: "xmark.app.fill", title: "Force quit \(app.name)?",
                              detail: "Anything unsaved in \(app.name) is lost. Say “yes” or click Do it.",
                              pending: [.quitApp(name, force: true, confirmed: true)])
        }
        if await AskAppFinder.quit(pid: pid, force: force, wait: 2.5) {
            return .done("xmark.app.fill", force ? "Force quit \(app.name)" : "Quit \(app.name)", closeAfter: 1.2)
        }
        if force { return .problem("\(app.name) didn't quit", "Try Force Quit from the Apple menu (⌥⌘⎋).") }
        // It's asking something (unsaved changes): that question is the app's own.
        var outcome = AskOutcome.info("exclamationmark.bubble", "\(app.name) is asking you something first",
                                      "Answer it in \(app.name). To close it without saving, say “force quit \(AskFormat.appTitle(name))”.")
        outcome.buttons = [AskButton(title: "Force quit", symbol: "xmark.app.fill", action: .run(.quitApp(name, force: true, confirmed: false)))]
        outcome.closeAfter = 8
        return outcome
    }

    static func quitAllApps(confirmed: Bool) -> AskOutcome {
        let quitter = AppQuitter.shared
        quitter.refresh()
        let apps = quitter.apps
        guard !apps.isEmpty else { return .info("checkmark.circle", "No other apps are open") }
        if !confirmed {
            let names = apps.prefix(4).map(\.name).joined(separator: ", ") + (apps.count > 4 ? " and \(apps.count - 4) more" : "")
            return AskOutcome(style: .confirm, symbol: "xmark.app.fill", title: "Quit \(apps.count) app\(apps.count == 1 ? "" : "s")?",
                              detail: "\(names). Apps with unsaved work ask first; Hoverbird and Finder stay. Say “yes” or click Do it.",
                              pending: [.quitAllApps(confirmed: true)])
        }
        quitter.quitAll()
        return .done("xmark.app.fill", "Quitting \(apps.count) app\(apps.count == 1 ? "" : "s")", "Hoverbird stays open", closeAfter: 1.5)
    }

    static func switchApp(_ name: String) async -> AskOutcome {
        if AskAppFinder.isHoverbird(name) { return sectionOutcome(.home) }
        if let app = AskAppFinder.findRunning(name) {
            if await AskAppFinder.bringForward(app) {
                return .done("macwindow.on.rectangle", app.name, closeAfter: 0.8)
            }
            return .problem("Couldn't bring \(app.name) forward", "Click it in the Dock.")
        }
        if let app = AskAppFinder.find(name) {
            // Not running: it opens, like Siri does.
            if case .success = await AskAppFinder.open(app) {
                return .done("app.badge.checkmark", "Opening \(app.name)", "It wasn't open", closeAfter: 1.2)
            }
            return .problem("Couldn't open \(app.name)")
        }
        if let section = AskParser.section(named: name) { return sectionOutcome(section) }
        return noSuchApp(name, doing: "Switch to")
    }

    // MARK: Full-screen apps

    static func fullScreen(_ step: AskFullScreenStep) async -> AskOutcome {
        guard let spaces = AskSpaces.current() else {
            var outcome = AskOutcome.problem("macOS didn't share its Spaces", "Switch with Control-Arrow or a three-finger swipe for now.")
            outcome.cantDo = AskCantDo(understood: AskCommand.fullScreen(step).title, reason: "SkyLight's list of Spaces wasn't available")
            outcome.closeAfter = nil
            return outcome
        }
        guard let target = spaces.fullScreen(step) else {
            return .info("rectangle.on.rectangle", spaces.isOnFullScreen ? "No other app is in full screen" : "No app is in full screen",
                         "Hoverbird goes through full-screen apps in Mission Control's order.")
        }
        let name = AskSpaces.name(of: target)
        if await AskSpaces.go(to: target) {
            return .done(step == .next ? "arrow.right.square.fill" : "arrow.left.square.fill", name,
                         step == .next ? "Next full-screen app" : "Previous full-screen app", closeAfter: 0.9)
        }
        return .problem("Couldn't switch to \(name)", "Its full-screen Space didn't come forward.")
    }

    // MARK: Split the screen

    private enum SplitWindow {
        case found(WindowInfo)
        case missing
        case noWindow(String)
    }

    /// `apps` empty: the front window beside the next full-screen app (Mission Control's order); with no
    /// full-screen app, the two front windows. Named apps: each one's window (the front window for
    /// AskCommand.frontWindow); an app that isn't running opens, a hidden one shows, one with no window is
    /// asked for one, and a full-screen one comes out of full screen. Then they're tiled on this desktop.
    static func split(_ apps: [String], _ split: AskSplit) async -> AskOutcome {
        guard AXIsProcessTrusted() else { return needsAccessibility() }
        var chosen: [WindowInfo] = []
        var note: String?
        if apps.isEmpty {
            guard let front = WindowTiler.shared.frontWindow() else {
                return .problem("No window to split", "Click a window first, then ask again.")
            }
            if let partner = nextFullScreenWindow(besides: front) {
                chosen = [front, partner]
                note = "With the next full-screen app"
            } else {
                chosen = Array(WindowTiler.shared.windows().prefix(2))
                guard chosen.count == 2 else {
                    return .problem("Only one window is open here", "Open a second window, or name an app: “split with Slack”.")
                }
            }
        } else {
            var missing: [String] = []
            var windowless: [String] = []
            for app in apps {
                if app == AskCommand.frontWindow {
                    guard let front = WindowTiler.shared.frontWindow() else {
                        return .problem("No window to split", "Click a window first, then ask again.")
                    }
                    if !chosen.contains(where: { $0.id == front.id }) { chosen.append(front) }
                    continue
                }
                switch await window(for: app, excluding: chosen.map(\.id)) {
                case .found(let window): chosen.append(window)
                case .missing: missing.append(app)
                case .noWindow(let name): windowless.append(name)
                }
            }
            if let first = missing.first {
                var outcome = noSuchApp(first, doing: "Split with")
                if missing.count > 1 { outcome = notOpen(missing) }
                return outcome
            }
            if !windowless.isEmpty {
                return .problem("\(windowless.joined(separator: " and ")) didn't show a window", "Open a window in it, then ask again.")
            }
            guard chosen.count >= 2 else { return .problem("Only one window to split", "Name two apps, or click a window first.") }
        }
        let layout = AskRunner.layout(for: chosen.count, split: split)
        await WindowTiler.shared.arrangeAndWait(layout, windows: chosen)
        return .done("uiwindow.split.2x1", chosen.map(\.appName).joined(separator: " · "), note ?? layout.name, closeAfter: 1.4)
    }

    /// The window of the next full-screen app (not the front window's own Space).
    private static func nextFullScreenWindow(besides front: WindowInfo) -> WindowInfo? {
        // The Space showing now (the front window's own, if it's in full screen) is never "the next one".
        guard let spaces = AskSpaces.current(), let target = spaces.fullScreen(.next) else { return nil }
        for tile in target.apps where !(tile.pid == front.pid && tile.window == front.windowNumber) {
            if let window = WindowTiler.shared.window(number: tile.window, pid: tile.pid) { return window }
            if let window = WindowTiler.shared.windows(ofPID: tile.pid).first(where: { $0.isFullScreen && $0.id != front.id }) { return window }
        }
        return nil
    }

    /// A named app's window for a split: on this desktop, or found, opened or brought out for it.
    private static func window(for app: String, excluding: [String]) async -> SplitWindow {
        if let window = AskApps.window(for: app, in: WindowTiler.shared.windows(), excluding: excluding) { return .found(window) }
        if let running = AskAppFinder.findRunning(app), let pid = running.pid {
            if let hidden = NSRunningApplication(processIdentifier: pid), hidden.isHidden { hidden.unhide() }
            if let window = await AskAppFinder.waitForWindow(pid: pid, timeout: 1.0), !excluding.contains(window.id) { return .found(window) }
            // Running with no window: asking it to open (like clicking its Dock icon) makes one.
            _ = await AskAppFinder.open(running)
            if let window = await AskAppFinder.waitForWindow(pid: pid, timeout: 4), !excluding.contains(window.id) { return .found(window) }
            return .noWindow(running.name)
        }
        if let installed = AskAppFinder.find(app) {
            guard case .success(let launched) = await AskAppFinder.open(installed) else { return .noWindow(installed.name) }
            if let window = await AskAppFinder.waitForWindow(pid: launched.processIdentifier, timeout: 8) { return .found(window) }
            return .noWindow(installed.name)
        }
        return .missing
    }

    // MARK: The camera

    static func camera(_ shot: AskCameraShot) -> AskOutcome {
        if let problem = AskCamera.problem() { return problem }
        AskCamera.shared.begin(shot)
        return AskOutcome(style: .camera, symbol: AskCommand.camera(shot).symbol, title: AskCommand.camera(shot).title)
    }

    static func mirror(_ on: Bool?) -> AskOutcome {
        if on != false {
            if let problem = AskCamera.problem() { return problem }
            guard Defaults[.showMirror] else {
                var outcome = AskOutcome.problem("The camera mirror is turned off", "Turn on “Enable camera mirror” in Settings › Appearance.")
                outcome.buttons = [AskButton(title: "Appearance", symbol: "gearshape", action: .openSettings("Appearance"))]
                outcome.closeAfter = nil
                return outcome
            }
        }
        NotificationCenter.default.post(name: .islandCameraMirror, object: on.map { NSNumber(value: $0) })
        if on == false { return .done("web.camera", "Camera mirror off", closeAfter: 1.0) }
        return AskOutcome(style: .done, symbol: "web.camera", title: "Camera mirror", opens: .home)
    }

    // MARK: Report

    static func reportLatest() async -> AskOutcome {
        let report = AskReport.shared
        guard report.canReport else {
            return .info("paperplane", "This copy of Hoverbird can't send reports", "Requests it couldn't do stay in a log on this Mac.")
        }
        guard let entry = report.latestUnreported() else {
            return .info("paperplane", "Nothing to report", "When Hoverbird can't do something, Report shows with it for 10 minutes.")
        }
        if await report.send(entry.id) {
            return .done("paperplane.fill", "Sent — thanks", "“\(AskFormat.preview(entry.request, limit: 60))” and Hoverbird's version", closeAfter: 2.6)
        }
        return .problem("Couldn't send the report", "Check the internet, then say “report that” again.")
    }
}
