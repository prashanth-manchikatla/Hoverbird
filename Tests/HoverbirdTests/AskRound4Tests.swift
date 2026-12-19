//
//  AskRound4Tests.swift
//  HoverbirdTests
//
//  Ask Hoverbird, round 4: opening, quitting and switching to apps, split screen with any app,
//  full-screen Spaces, the camera, and the can't-do log with Report. Phrases (and mishearings) first,
//  then where they overlap with older requests, then the pieces behind them (app matching, Spaces,
//  video lengths, the report). No test opens an app, switches a Space, uses the camera or sends a
//  report: those are checked live.
//

import Foundation
@testable import Hoverbird

private func parse(_ text: String) -> AskCommand? { AskParser.parse(text) }

/// The app named by an open / quit / switch command, lower case.
private func appIn(_ command: AskCommand?) -> String? {
    switch command {
    case .openApp(let name)?, .switchApp(let name)?, .quitApp(let name, _, _)?: return name.lowercased()
    default: return nil
    }
}

private func isOpen(_ text: String, _ app: String) -> Bool {
    if case .openApp(let name)? = parse(text) { return name.lowercased() == app }
    return false
}

private func isQuit(_ text: String, _ app: String, force: Bool = false) -> Bool {
    if case .quitApp(let name, let f, false)? = parse(text) { return name.lowercased() == app && f == force }
    return false
}

private func isSwitch(_ text: String, _ app: String) -> Bool {
    if case .switchApp(let name)? = parse(text) { return name.lowercased() == app }
    return false
}

private func isCamera(_ command: AskCommand?) -> Bool {
    if case .camera? = command { return true }
    return false
}

private func isScreenCapture(_ command: AskCommand?) -> Bool {
    if case .capture? = command { return true }
    return false
}

/// Pretend apps (as AskAppFinder would list them).
private let fakeApps: [AskAppEntry] = [
    AskAppEntry(name: "Safari", path: "/Applications/Safari.app", rank: 0),
    AskAppEntry(name: "Xcode", path: "/Applications/Xcode.app", rank: 0),
    AskAppEntry(name: "WhatsApp", path: "/Applications/WhatsApp.app", rank: 0),
    AskAppEntry(name: "Slack", path: "/Applications/Slack.app", rank: 0),
    AskAppEntry(name: "Spotify", path: "/Applications/Spotify.app", rank: 0),
    AskAppEntry(name: "Microsoft Teams", path: "/Applications/Microsoft Teams.app", rank: 0),
    AskAppEntry(name: "Sublime Text", path: "/Applications/Sublime Text.app", rank: 0),
    AskAppEntry(name: "Visual Studio Code", path: "/Applications/Visual Studio Code.app", rank: 0),
    AskAppEntry(name: "Notes", path: "/System/Applications/Notes.app", rank: 1),
    AskAppEntry(name: "Calculator", path: "/System/Applications/Calculator.app", rank: 1),
    AskAppEntry(name: "System Settings", path: "/System/Applications/System Settings.app", rank: 1),
    AskAppEntry(name: "FaceTime", path: "/System/Applications/FaceTime.app", rank: 1),
    AskAppEntry(name: "TextEdit", path: "/System/Applications/TextEdit.app", rank: 1),
    AskAppEntry(name: "QuickTime Player", path: "/System/Applications/QuickTime Player.app", rank: 1),
    AskAppEntry(name: "Activity Monitor", path: "/System/Applications/Utilities/Activity Monitor.app", rank: 1),
    AskAppEntry(name: "YouTube", path: "/Users/someone/Applications/YouTube.app", rank: 2),
    AskAppEntry(name: "Slack", path: "/Users/someone/Applications/Slack.app", rank: 2),
]

private func matched(_ said: String) -> String? { AskAppMatch.best(for: said, in: fakeApps)?.name }

/// A Mission Control list like the one SkyLight gives: Desktop 1, then full-screen Slack, Code, Brave.
private func display(current: UInt64) -> [String: Any] {
    func fullScreen(_ id: UInt64, pid: Int32, window: UInt32, name: String) -> [String: Any] {
        ["ManagedSpaceID": NSNumber(value: id), "type": NSNumber(value: 4), "pid": NSNumber(value: pid),
         "fs_wid": NSNumber(value: window),
         "TileLayoutManager": ["TileSpaces": [["pid": NSNumber(value: pid), "TileWindowID": NSNumber(value: window), "appName": name]]]]
    }
    return [
        "Display Identifier": "Main",
        "Current Space": ["ManagedSpaceID": NSNumber(value: current), "type": NSNumber(value: current == 1 ? 0 : 4)],
        "Spaces": [
            ["ManagedSpaceID": NSNumber(value: 1), "type": NSNumber(value: 0)],
            fullScreen(11, pid: 501, window: 7001, name: "Slack"),
            fullScreen(12, pid: 502, window: 7002, name: "Code"),
            fullScreen(13, pid: 503, window: 7003, name: "Brave Browser"),
        ],
    ]
}

/// Answers every report like the relay would (without the network), and keeps what was sent.
@MainActor
private final class FakeRelay {
    var sent: [Data] = []
    var status = 200
    var reply = Data(#"{"ok":true}"#.utf8)
    var fails = false

    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        if fails { throw URLError(.notConnectedToInternet) }
        sent.append(request.httpBody ?? Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        return (reply, response)
    }
}

private let fakeEndpoint = URL(string: "https://script.google.com/macros/s/TEST_ONLY_not_a_real_deployment_0000/exec")!

@MainActor
private func freshReport(endpoint: URL? = fakeEndpoint, relay given: FakeRelay? = nil) -> (AskReport, URL) {
    let relay = given ?? FakeRelay()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hb-ask-report-\(UUID().uuidString)", isDirectory: true)
    let file = folder.appendingPathComponent(AskReport.fileName)
    return (AskReport(fileURL: file, endpoint: endpoint, transport: { try relay.send($0) }), file)
}

let askRound4Tests = TestSuite("AskRound4", [
    // MARK: Open, quit and switch to apps

    test("open and launch any app") {
        expect(isOpen("open Safari", "safari"))
        expect(isOpen("launch Xcode", "xcode"))
        expect(isOpen("open WhatsApp", "whatsapp"))
        expect(isOpen("open System Settings", "system settings"))
        expect(isOpen("open YouTube", "youtube"))
        expect(isOpen("open the Notes app", "notes"))
        expect(isOpen("open Apple Notes", "apple notes"))
        expect(isOpen("launch Calendar", "calendar"))
        expect(isOpen("fire up Spotify", "spotify"))
        expect(isOpen("Open Safari.", "safari"))
    },

    test("misheard app names") {
        expect(isOpen("open what is app", "whatsapp"))
        expect(isOpen("open x code", "xcode"))
        expect(isOpen("launch ex code", "xcode"))
        expect(isOpen("open you tube", "youtube"))
        expect(isOpen("open spot if i", "spotify"))
        expect(isOpen("open face time", "facetime"))
        expect(isOpen("open text edit", "textedit"))
    },

    test("quit and force quit") {
        expect(isQuit("close Safari", "safari"))
        expect(isQuit("quit Spotify", "spotify"))
        expect(isQuit("exit Xcode", "xcode"))
        expect(isQuit("quit the Slack app", "slack"))
        expect(isQuit("force quit Chrome", "chrome", force: true))
        expect(isQuit("kill Spotify", "spotify", force: true))
        expectEqual(parse("quit all apps"), .quitAllApps(confirmed: false))
        expectEqual(parse("close all my apps"), .quitAllApps(confirmed: false))
        expectEqual(parse("quit everything"), .quitAllApps(confirmed: false))
    },

    test("switch to an app") {
        expect(isSwitch("switch to Safari", "safari"))
        expect(isSwitch("go to Xcode", "xcode"))
        expect(isSwitch("show Slack", "slack"))
        expect(isSwitch("bring up Spotify", "spotify"))
        expect(isSwitch("switch to WhatsApp", "whatsapp"))
        expect(isSwitch("take me to Xcode", "xcode"))
    },

    test("close the island stays closing the island") {
        for phrase in ["close", "close it", "close this", "close hoverbird", "stop", "close the island", "dismiss",
                       "quit hoverbird", "quit", "exit hoverbird"] {
            expectEqual(parse(phrase), .dismiss, phrase)
        }
    },

    test("Hoverbird's sections win over apps of the same name") {
        expectEqual(parse("open notes"), .open(.notes))
        expectEqual(parse("open calendar"), .open(.calendar))
        expectEqual(parse("show notifications"), .open(.notifications))
        expectEqual(parse("open clipboard"), .open(.clipboard))
        expectEqual(parse("switch to timers"), .open(.timers))
        expectEqual(parse("open camera"), .mirror(true))
        if case .openSettings? = parse("open settings") {} else { fail("open settings → Hoverbird's Settings, got \(String(describing: parse("open settings")))") }
        expectEqual(parse("open shortcuts settings"), .openSettings("Shortcuts"))
    },

    test("not app names") {
        for phrase in ["open a new tab", "open www.example.com", "open it", "close the door", "open the window",
                       "switch to the next song", "open all"] {
            expect(appIn(parse(phrase)) == nil, "\(phrase) → \(String(describing: parse(phrase)))")
        }
    },

    test("messages questions stay questions") {
        if case .openApp? = parse("latest whatsapp messages") { fail("latest whatsapp messages is a question") }
        expect(parse("latest whatsapp messages") != nil)
        if case .openApp? = parse("what did i miss on slack") { fail("what did i miss on slack is a question") }
    },

    // MARK: Split screen and full-screen Spaces

    test("split with any app") {
        expectEqual(parse("split Safari and Notes"), .split(["Safari", "Notes"], .columns))
        if case .split(let names, _)? = parse("split with Slack") {
            expectEqual(names.count, 2)
            expectEqual(names.first, AskCommand.frontWindow)
            expectEqual(names.last?.lowercased(), "slack")
        } else { fail("split with Slack → \(String(describing: parse("split with Slack")))") }
        if case .split(let names, _)? = parse("put Xcode next to Safari") {
            expectEqual(names.map { $0.lowercased() }, ["safari", "xcode"])
        } else { fail("put Xcode next to Safari → \(String(describing: parse("put Xcode next to Safari")))") }
        expectEqual(parse("split screen"), .split([], .columns))
        expectEqual(parse("split with the next full screen app"), .split([], .columns))
    },

    test("next and previous full-screen app") {
        expectEqual(parse("next full screen window"), .fullScreen(.next))
        expectEqual(parse("next full-screen app"), .fullScreen(.next))
        expectEqual(parse("previous full screen app"), .fullScreen(.previous))
        expectEqual(parse("go to the previous full screen window"), .fullScreen(.previous))
        expectEqual(parse("switch full screen window"), .fullScreen(.next))
        expectEqual(parse("switch between full screen apps"), .fullScreen(.next))
    },

    test("'next one' after a switch goes to the next full-screen app") {
        let now = Date()
        expectEqual(AskHoverbird.fullScreenStep(after: .media(.next), said: "next one", lastSwitch: now.addingTimeInterval(-30), now: now), .next)
        expectEqual(AskHoverbird.fullScreenStep(after: .media(.previous), said: "previous one", lastSwitch: now.addingTimeInterval(-30), now: now), .previous)
        // Long after, or without a switch: it's the music.
        expectNil(AskHoverbird.fullScreenStep(after: .media(.next), said: "next one", lastSwitch: now.addingTimeInterval(-600), now: now))
        expectNil(AskHoverbird.fullScreenStep(after: .media(.next), said: "next one", lastSwitch: nil, now: now))
        // "next song" is always the music.
        expectNil(AskHoverbird.fullScreenStep(after: .media(.next), said: "next song", lastSwitch: now, now: now))
    },

    test("Mission Control order: next and previous wrap around, never the current one") {
        let fromSlack = AskSpaces.parse(display(current: 11))
        expectEqual(fromSlack.spaces.count, 4)
        expect(fromSlack.isOnFullScreen)
        expectEqual(fromSlack.fullScreen(.next)?.id, 12)
        expectEqual(fromSlack.fullScreen(.previous)?.id, 13)
        let fromBrave = AskSpaces.parse(display(current: 13))
        expectEqual(fromBrave.fullScreen(.next)?.id, 11)
        expectEqual(fromBrave.fullScreen(.previous)?.id, 12)
        let fromDesktop = AskSpaces.parse(display(current: 1))
        expect(!fromDesktop.isOnFullScreen)
        expectEqual(fromDesktop.fullScreen(.next)?.id, 11)
        expectEqual(fromDesktop.fullScreen(.previous)?.id, 13)
        expectEqual(fromDesktop.space(holding: 7002)?.id, 12)
        expectEqual(fromDesktop.spaces[2].apps.first?.name, "Code")
        expectEqual(fromDesktop.spaces[2].apps.first?.pid, 502)
        // Only one full-screen app, and it's showing: there's no other.
        let alone = AskDisplaySpaces(current: 11, spaces: [AskSpace(id: 1, isFullScreen: false), AskSpace(id: 11, isFullScreen: true)])
        expectNil(alone.fullScreen(.next))
        expectNil(AskDisplaySpaces(current: 1, spaces: [AskSpace(id: 1, isFullScreen: false)]).fullScreen(.next))
    },

    // MARK: Finding the app

    test("apps behind hidden links are found (Safari on macOS 26)") {
        // /Applications/Safari.app is a link into the system's Cryptex, and macOS marks it hidden.
        if FileManager.default.fileExists(atPath: "/Applications/Safari.app") {
            expectEqual(AskAppFinder.find("safari")?.name, "Safari")
        }
    },

    test("app names match the right app") {
        expectEqual(matched("safari"), "Safari")
        expectEqual(matched("Safari"), "Safari")
        expectEqual(matched("x code"), "Xcode")
        expectEqual(matched("whatsapp"), "WhatsApp")
        expectEqual(matched("face time"), "FaceTime")
        expectEqual(matched("teams"), "Microsoft Teams")
        expectEqual(matched("sublime"), "Sublime Text")
        expectEqual(matched("vs code"), "Visual Studio Code")
        expectEqual(matched("calc"), "Calculator")
        expectEqual(matched("slak"), "Slack")
        expectEqual(matched("apple notes"), "Notes")
        expectEqual(matched("system preferences"), "System Settings")
        expectEqual(matched("quicktime"), "QuickTime Player")
        expectEqual(matched("youtube"), "YouTube")
        expectEqual(matched("activity monitor"), "Activity Monitor")
        expectNil(matched("photoshop"))
        expectNil(matched("zz"))
    },

    test("the same app in two folders: /Applications first") {
        expectEqual(AskAppMatch.best(for: "slack", in: fakeApps)?.path, "/Applications/Slack.app")
    },

    test("Hoverbird itself isn't an app to open or quit") {
        expect(AskAppFinder.isHoverbird("hoverbird"))
        expect(AskAppFinder.isHoverbird("Hover Bird"))
        expect(!AskAppFinder.isHoverbird("safari"))
    },

    test("an app that isn't on this Mac goes to Hoverbird's AI") {
        expect(!AskHoverbird.appKnown(for: .openApp("zzqx not an app")))
        expect(AskHoverbird.appKnown(for: .openApp("notes")))
        expect(AskHoverbird.appKnown(for: .open(.notes)))
    },

    // MARK: The camera

    test("photos and selfies") {
        for phrase in ["take a picture", "take a selfie", "take a photo", "take my picture", "selfie", "click a photo of me",
                       "take a picture with the camera", "say cheese", "snap a selfie", "take a self e"] {
            expectEqual(parse(phrase), .camera(.photo), phrase)
        }
    },

    test("camera videos and their length") {
        expectEqual(parse("record a 10 second video"), .camera(.video(seconds: 10)))
        expectEqual(parse("record video for 2 minutes"), .camera(.video(seconds: 120)))
        expectEqual(parse("record a video for 30 seconds"), .camera(.video(seconds: 30)))
        expectEqual(parse("record a video for a few seconds"), .camera(.video(seconds: 5)))
        expectEqual(parse("record a video"), .camera(.video(seconds: nil)))
        expectEqual(parse("take a video"), .camera(.video(seconds: nil)))
        expectEqual(parse("record a selfie video"), .camera(.video(seconds: nil)))
        expectEqual(parse("record me for 1 minute"), .camera(.video(seconds: 60)))
        expectEqual(parse("film a 15 second clip"), .camera(.video(seconds: 15)))
    },

    test("video lengths are cut at 10 minutes") {
        expectEqual(AskCamera.longestVideo, 600)
        expect(AskCamera.videoLength(10) == (10, false))
        expect(AskCamera.videoLength(600) == (600, false))
        expect(AskCamera.videoLength(1200) == (600, true))
        expect(AskCamera.videoLength(nil) == (600, false))
        expect(AskCamera.videoLength(0) == (1, false))
        expectEqual(AskCamera.clock(7), "0:07")
        expectEqual(AskCamera.clock(125), "2:05")
        expectNil(AskCamera.clock(nil))
    },

    test("screen recordings and screenshots stay the screen") {
        for phrase in ["record my screen", "screen recording", "record the full screen", "record an area",
                       "take a screenshot", "take a picture of my screen", "take a photo of this window",
                       "record the screen for 10 seconds", "stop recording"] {
            let command = parse(phrase)
            expect(!isCamera(command), "\(phrase) → \(String(describing: command))")
            expect(isScreenCapture(command), "\(phrase) → \(String(describing: command))")
        }
    },

    test("not camera videos") {
        for phrase in ["play the video", "pause the video", "stop the video", "start a video call", "record a voice memo",
                       "watch a video", "open the video"] {
            expect(!isCamera(parse(phrase)), "\(phrase) → \(String(describing: parse(phrase)))")
        }
    },

    test("the camera mirror") {
        expectEqual(parse("turn on the camera"), .mirror(true))
        expectEqual(parse("show the mirror"), .mirror(true))
        expectEqual(parse("turn off the camera"), .mirror(false))
        expectEqual(parse("close the camera"), .mirror(false))
        expectEqual(parse("camera off"), .mirror(false))
        expectEqual(parse("toggle the camera"), .mirror(nil))
        expectEqual(parse("turn on the web cam"), .mirror(true))
    },

    test("'stop' while the camera records ends the video") {
        for phrase in ["stop", "stop recording", "stop the video", "Stop.", "that's enough", "done"] {
            expect(AskHoverbird.stopsCamera(phrase), phrase)
        }
        expect(!AskHoverbird.stopsCamera("take a picture"))
        expect(!AskHoverbird.stopsCamera("open safari"))
    },

    // MARK: Can't do, and Report

    test("can't-do suggestions don't match on little words") {
        let offered = AskCatalog.suggestions(for: "frobnicate the zorkmid").map(\.title)
        let starters = AskCatalog.starters.compactMap { AskParser.parse($0)?.title }
        expectEqual(offered, Array(starters.prefix(3)))
        expect(AskCatalog.suggestions(for: "make the window bigger").count > 0)
    },

    test("a guessed shortcut with no real name isn't run") {
        expect(!AskHoverbird.appKnown(for: .runShortcut("shortcut")))
        expect(!AskHoverbird.appKnown(for: .runShortcut("the shortcut")))
        expect(AskHoverbird.appKnown(for: .runShortcut("Morning Routine")))
    },

    test("report that") {
        for phrase in ["report that", "report it", "report", "send a report", "report this to the developer", "report the problem"] {
            expectEqual(parse(phrase), .report, phrase)
        }
    },

    test("chat answers that say Hoverbird can't do it") {
        expect(AskBrain.saysCannot("Hoverbird can't send emails yet."))
        expect(AskBrain.saysCannot("Sorry, I can't order food for you."))
        expect(AskBrain.saysCannot("I’m not able to change your wallpaper."))
        expect(AskBrain.saysCannot("Hoverbird doesn't support that yet."))
        expect(!AskBrain.saysCannot("You can't divide by zero."))
        expect(!AskBrain.saysCannot("I can't wait for the weekend either!"))
        expect(!AskBrain.saysCannot("It's 4 pm in London."))
    },

    test("the model's cannot kind is in its answer format") {
        expect(AskBrainKind.allCases.contains(.cannot))
        expectEqual(AskBrainKind(rawValue: "cannot"), .cannot)
        expect(AskBrain.instructions.contains("\"cannot\""))
    },

    test("report endpoints: only an Apps Script web app URL") {
        expectNotNil(AskReport.validEndpoint(fakeEndpoint.absoluteString))
        expectNotNil(AskReport.validEndpoint("  \(fakeEndpoint.absoluteString)\n"))
        expectNil(AskReport.validEndpoint(nil))
        expectNil(AskReport.validEndpoint(""))
        expectNil(AskReport.validEndpoint("__REPORT_ENDPOINT__"))
        expectNil(AskReport.validEndpoint("http://script.google.com/macros/s/TEST_ONLY_not_a_real_deployment_0000/exec"))
        expectNil(AskReport.validEndpoint("https://example.com/macros/s/TEST_ONLY_not_a_real_deployment_0000/exec"))
        expectNil(AskReport.validEndpoint("https://script.google.com/macros/s/short/exec"))
        expectNil(AskReport.validEndpoint(fakeEndpoint.absoluteString + "?to=someone"))
        // No endpoint: no Report.
        let (report, _) = freshReport(endpoint: nil)
        expect(!report.canReport)
    },

    test("the can't-do log: owner-only, the last 200, kept between launches") {
        let (report, file) = freshReport()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let id = report.log(request: "open the pod bay doors", spoken: true,
                            cantDo: AskCantDo(understood: "Nothing Hoverbird knows", reason: "No word rule matched"))
        guard let entry = expectNotNil(report.entry(id)) else { return }
        expectEqual(entry.request, "open the pod bay doors")
        expectEqual(entry.input, "voice")
        expect(!entry.reported)
        expect(!entry.appVersion.isEmpty && !entry.appBuild.isEmpty && entry.macOS.split(separator: ".").count == 3)
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        expectEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        for n in 0..<210 {
            report.log(request: "request \(n)", spoken: false, cantDo: AskCantDo(understood: "x", reason: "y"))
        }
        expectEqual(report.count, AskReport.keep)
        expectEqual(report.entries.last?.request, "request 209")
        expectEqual(report.entries.last?.input, "typed")
        let again = AskReport(fileURL: file, endpoint: fakeEndpoint)
        expectEqual(again.count, AskReport.keep)
        report.clear()
        expectEqual(report.count, 0)
        expectEqual(AskReport(fileURL: file, endpoint: fakeEndpoint).count, 0)
    },

    test("a report carries the request and versions, nothing else") {
        let entry = AskCantDoEntry(request: "open the pod bay doors", input: "typed", understood: "Nothing Hoverbird knows",
                                   reason: "No word rule matched", appVersion: "1.2.0", appBuild: "640", macOS: "26.6.0")
        let payload = AskReport.payload(for: entry)
        expectEqual(Set(payload.keys), ["kind", "v", "request", "input", "understood", "reason", "version", "build", "macos", "date"])
        expectEqual(payload["request"], "open the pod bay doors")
        expectEqual(payload["version"], "1.2.0")
        expect(!payload.values.contains { $0.contains("@") }, "no address of any kind")
        let long = AskCantDoEntry(request: String(repeating: "a", count: 2000), input: "typed", understood: "", reason: "",
                                  appVersion: "1", appBuild: "1", macOS: "26.6.0")
        expect((AskReport.payload(for: long)["request"]?.count ?? 0) <= AskReport.longestRequest + 1)
    },

    test("Report sends only when asked, and marks the entry sent") {
        let relay = FakeRelay()
        let (report, file) = freshReport(relay: relay)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let id = report.log(request: "open the pod bay doors", spoken: false, cantDo: AskCantDo(understood: "a", reason: "b"))
        expectEqual(relay.sent.count, 0, "logging sends nothing")
        expectEqual(report.latestUnreported()?.id, id)
        let ok = await report.send(id)
        expect(ok)
        expect(report.isSent(id))
        expectNil(report.latestUnreported())
        expectEqual(relay.sent.count, 1)
        let body = try JSONSerialization.jsonObject(with: relay.sent.first ?? Data()) as? [String: String]
        expectEqual(body?["request"], "open the pod bay doors")
        expectEqual(body?["kind"], "hoverbird-ask-cant-do")
        // Sent once: a second click doesn't send again.
        _ = await report.send(id)
        expectEqual(relay.sent.count, 1)
    },

    test("Report: a relay that says no, or fails, can be tried again") {
        let relay = FakeRelay()
        relay.reply = Data(#"{"ok":false,"error":"daily limit"}"#.utf8)
        let (report, file) = freshReport(relay: relay)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let id = report.log(request: "make me a sandwich", spoken: false, cantDo: AskCantDo(understood: "a", reason: "b"))
        let refused = await report.send(id)
        expect(!refused)
        expect(report.failed.contains(id))
        expect(!report.isSent(id))
        relay.status = 500
        relay.reply = Data("oops".utf8)
        let broken = await report.send(id)
        expect(!broken)
        relay.fails = true
        let offline = await report.send(id)
        expect(!offline)
        relay.fails = false
        relay.status = 200
        relay.reply = Data(#"{"ok":true}"#.utf8)
        let sent = await report.send(id)
        expect(sent)
        expect(!report.failed.contains(id))
        // No endpoint: nothing is sent.
        let quiet = FakeRelay()
        let (noEndpoint, noEndpointFile) = freshReport(endpoint: nil, relay: quiet)
        defer { try? FileManager.default.removeItem(at: noEndpointFile.deletingLastPathComponent()) }
        let other = noEndpoint.log(request: "x", spoken: false, cantDo: AskCantDo(understood: "a", reason: "b"))
        let none = await noEndpoint.send(other)
        expect(!none)
        expectEqual(quiet.sent.count, 0)
    },

    test("relay answers") {
        expect(AskReport.relayAccepted(Data(#"{"ok":true}"#.utf8)))
        expect(!AskReport.relayAccepted(Data(#"{"ok":false}"#.utf8)))
        expect(!AskReport.relayAccepted(Data("<html>sign in</html>".utf8)))
        expect(!AskReport.relayAccepted(Data()))
    },

    // MARK: Everything new is in the AI's list and the examples

    test("new abilities are in the AI's list") {
        for phrase in ["open <app>", "quit <app>", "force quit <app>", "switch to <app>", "next full screen app",
                       "split screen", "split with <app>", "take a picture", "record a <number> second video",
                       "turn on the camera mirror", "report that"] {
            expect(AskSkills.catalog.contains(phrase), phrase)
        }
    },

    test("new examples do what they say") {
        for phrase in ["Open Safari", "Quit Calculator", "Switch to Xcode", "Next full-screen app", "Split screen",
                       "Put Xcode next to Safari", "Take a picture", "Record a 10 second video", "Turn on the camera mirror", "Report that"] {
            expect(AskCatalog.examples.contains { $0.phrase == phrase }, "missing example \(phrase)")
            expectNotNil(parse(phrase), phrase)
        }
    },

    test("the new commands confirm when they come from a guess") {
        for command: AskCommand in [.openApp("Safari"), .quitApp("Safari", force: false, confirmed: false), .switchApp("Xcode"),
                                    .fullScreen(.next), .camera(.photo), .camera(.video(seconds: 10)), .mirror(true), .report,
                                    .quitAllApps(confirmed: false)] {
            expect(command.changesSomething, "\(command)")
        }
    },
])
