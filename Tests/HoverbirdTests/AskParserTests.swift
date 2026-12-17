//
//  AskParserTests.swift
//  HoverbirdTests
//
//  Ask Hoverbird: what each request turns into. The 14 phrases first are the ones measured with
//  Apple's on-device speech (SpeechTranscriber, en_IN) on 2026-12-16; the mishearings below are
//  what it really wrote for some of them.
//

import Foundation
@testable import Hoverbird

private func parse(_ text: String) -> AskCommand? { AskParser.parse(text, now: fixedNow, calendar: fixedCalendar) }

/// 2026-12-16 14:00 in India.
private let fixedCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return calendar
}()
private let fixedNow: Date = fixedCalendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 14, minute: 0))!

private func apps(_ command: AskCommand?) -> [String]? {
    if case .split(let names, _)? = command { return names.map { $0.lowercased() } }
    return nil
}

let askParserTests = TestSuite("AskParser", [
    // MARK: The measured phrases

    test("the 14 spoken test phrases") {
        expectEqual(parse("Show notifications"), .open(.notifications))
        expectEqual(parse("Start a timer for ten minutes"), .timer(seconds: 600, label: nil))
        expectEqual(parse("Keep a note of call the bank tomorrow morning"), .note("Call the bank tomorrow morning"))
        expectEqual(parse("Add buy milk to my to-do list"), .todo("Buy milk"))
        expectEqual(parse("What's my AI usage"), .open(.ai))
        expectEqual(parse("Enable coffee"), .awake(on: true, minutes: nil))
        expectEqual(apps(parse("Split Safari and VS Code")), ["safari", "vs code"])
        expectEqual(parse("Take a screenshot of this window"), .capture(.screenshot(.window, toClipboard: false)))
        expectEqual(parse("Set a timer for one hour thirty minutes"), .timer(seconds: 5400, label: nil))
        expectEqual(parse("What did I miss? Summarize my notifications"), .ask(.notificationsBrief))
        expectEqual(parse("Turn on caffeine for two hours"), .awake(on: true, minutes: 120))
        expectEqual(parse("Record the full screen"), .capture(.record(.fullScreen)))
        expectEqual(apps(parse("Put Chrome on the left and Slack on the right")), ["chrome", "slack"])
        expectEqual(parse("How is my Mac doing"), .ask(.macHealth))
    },

    test("what speech recognition really wrote") {
        expectEqual(parse("What's my eye usage"), .open(.ai))
        expectEqual(apps(parse("Split Safari end versus code")), ["safari", "vs code"])
        expectEqual(parse("summarise my notifications"), .ask(.notificationsBrief))
        expectEqual(parse("hey hoverbird can you please show notifications thanks"), .open(.notifications))
    },

    // MARK: Timers

    test("timer lengths, said every way") {
        expectEqual(parse("timer 5 min"), .timer(seconds: 300, label: nil))
        expectEqual(parse("set a timer for 1.5 hours"), .timer(seconds: 5400, label: nil))
        expectEqual(parse("start a 10 minute timer"), .timer(seconds: 600, label: nil))
        expectEqual(parse("timer for 90 seconds"), .timer(seconds: 90, label: nil))
        expectEqual(parse("set a timer for half an hour"), .timer(seconds: 1800, label: nil))
        expectEqual(parse("start a timer for an hour"), .timer(seconds: 3600, label: nil))
    },

    test("stopwatch, cancel and pause") {
        expectEqual(parse("start a stopwatch"), .stopwatch)
        expectEqual(parse("cancel the timer"), .cancelTimers)
        expectEqual(parse("pause the timer"), .pauseTimers)
    },

    // MARK: Coffee

    test("coffee on and off, and for how long") {
        expectEqual(parse("keep my mac awake for 2 hours"), .awake(on: true, minutes: 120))
        expectEqual(parse("turn off coffee"), .awake(on: false, minutes: nil))
        expectEqual(parse("let my mac sleep"), .awake(on: false, minutes: nil))
        expectEqual(parse("keep my mac awake until 5 pm"), .awake(on: true, minutes: 180))
    },

    test("'keep it on the left' is about a window, not Coffee") {
        let command = parse("keep it on the left")
        if case .awake? = command { expect(false, "turned into Coffee: \(String(describing: command))") }
    },

    // MARK: Notes and to-dos

    test("notes and to-dos keep the user's words, starting with a capital") {
        expectEqual(parse("note buy eggs"), .note("Buy eggs"))
        expectEqual(parse("add a to do call mom"), .todo("Call mom"))
        expectEqual(parse("add Call Ravi about the PR to my to-dos"), .todo("Call Ravi about the PR"))
    },

    test("'this' means what's selected or copied") {
        expectEqual(parse("keep a note of this"), .note(AskCommand.fromContext))
        expectEqual(parse("add this to my to-dos"), .todo(AskCommand.fromContext))
    },

    // MARK: Captures

    test("captures") {
        expectEqual(parse("take a screenshot of an area"), .capture(.screenshot(.area, toClipboard: false)))
        expectEqual(parse("copy a screenshot of an area"), .capture(.screenshot(.area, toClipboard: true)))
        expectEqual(parse("take a screenshot of the full screen"), .capture(.screenshot(.fullScreen, toClipboard: false)))
        expectEqual(parse("record an area"), .capture(.record(.area)))
        expectEqual(parse("stop recording"), .capture(.stopRecording))
        expectEqual(parse("copy text from the screen"), .capture(.copyText))
    },

    // MARK: Windows

    test("windows") {
        expectEqual(parse("put this window on the left"), .snap(.left))
        expectEqual(parse("put Safari on the right"), .snapApp("Safari", .right))
        expectEqual(parse("make this window fill the screen"), .snap(.fill))
        expectEqual(parse("arrange all windows"), .arrangeAll)
        expectEqual(parse("put this window back"), .restoreWindow)
        expectEqual(parse("maximize this window"), .snap(.fill))
        expectEqual(parse("Put Chrome on the left and Slack on the right"), .split(["Chrome", "Slack"], .columns))
        expectEqual(parse("split Safari and Notes"), .split(["Safari", "Notes"], .columns))
    },

    // MARK: Sections, settings and questions

    test("sections and settings") {
        expectEqual(parse("open clipboard"), .open(.clipboard))
        expectEqual(parse("show my timers"), .open(.timers))
        expectEqual(parse("open shortcuts settings"), .openSettings("Shortcuts"))
        expectEqual(parse("open notification settings"), .openSettings("iPhone"))
    },

    test("questions answered in the island") {
        expectEqual(parse("what's on"), .ask(.whatsOn))
        expectEqual(parse("which keyboard shortcuts are set"), .ask(.whatsOn))
        expectEqual(parse("summarize my last email"), .ask(.lastEmail))
        expectEqual(parse("latest whatsapp messages"), .ask(.lastMessages(app: "whatsapp")))
    },

    test("mic, music and pin") {
        expectEqual(parse("mute the mic"), .mic(mute: true))
        expectEqual(parse("pause the music"), .media(.pause))
        expectEqual(parse("next song"), .media(.next))
        expectEqual(parse("pin the island"), .pin(true))
        expectEqual(parse("keep hoverbird open"), .pin(true))
        expectEqual(parse("keep open the island"), .pin(true))
        expectEqual(parse("keep the hoverbird island open"), .pin(true))
        expectEqual(parse("never mind"), .dismiss)
    },

    test("a long line of repeated words can't stall the parser") {
        // The model's lines are parsed too. The old pin pattern took about 56 ms at 18 repeats
        // and doubled every two more; 24 would take seconds.
        let line = "pin" + String(repeating: " the island", count: 24) + " x"
        let start = Date()
        let command = parse(line)
        let seconds = Date().timeIntervalSince(start)
        expect(command != .pin(true), "not a pin request")
        expect(seconds < 0.25, "parsed in \(String(format: "%.3f", seconds)) s")
    },

    test("things Hoverbird can't do aren't forced into a command") {
        expectNil(parse("what is the capital of France"))
        expectNil(parse(""))
        expectNil(parse("   "))
    },

    test("only commands that change something are confirmed") {
        expect(!AskCommand.open(.notifications).changesSomething)
        expect(!AskCommand.ask(.macHealth).changesSomething)
        expect(AskCommand.timer(seconds: 60, label: nil).changesSomething)
        expect(AskCommand.awake(on: true, minutes: nil).changesSomething)
    },

    // MARK: Suggestions

    test("every example in the Ask field does what it says") {
        for example in AskCatalog.examples {
            expect(AskParser.parse(example.phrase) != nil, "doesn't parse: \(example.phrase)")
        }
        for phrase in AskCatalog.starters {
            expect(AskCatalog.examples.contains { $0.phrase == phrase }, "starter missing from examples: \(phrase)")
        }
    },

    test("typing finds examples by the start of their words") {
        expect(AskCatalog.matches("tim").first?.phrase.lowercased().contains("timer") == true)
        expect(AskCatalog.matches("caffeine").contains { $0.phrase == "Enable coffee" })
        expectEqual(AskCatalog.matches("").count, AskCatalog.starters.count)
        expectEqual(AskCatalog.suggestions(for: "zzzz qqqq").count, 3)
    },

    // MARK: The on-device model's lines

    test("the model's line is parsed like typing, and NONE or a template is ignored") {
        expectNil(AskBrain.command(fromLine: "NONE"))
        expectNil(AskBrain.command(fromLine: "put <app> on the left"))
        expectEqual(AskBrain.command(fromLine: "start a timer for 5 minutes"), .timer(seconds: 300, label: nil))
        expectEqual(AskBrain.command(fromLine: "\"open clipboard\"\nBecause you asked."), .open(.clipboard))
    },

    // MARK: Awake by default and clipboard limits

    test("coffee on by default, and off again") {
        expectEqual(parse("keep coffee on by default"), .awakeByDefault(true))
        expectEqual(parse("turn on coffee by default"), .awakeByDefault(true))
        expectEqual(parse("always keep my mac awake"), .awakeByDefault(true))
        expectEqual(parse("turn off coffee by default"), .awakeByDefault(false))
        expectEqual(parse("stop turning on awake at startup"), .awakeByDefault(false))
        // Plain coffee stays plain.
        expectEqual(parse("turn on coffee"), .awake(on: true, minutes: nil))
        expectEqual(parse("turn off coffee"), .awake(on: false, minutes: nil))
    },

    test("clipboard limits by kind, and how full it is") {
        expectEqual(parse("set the text clipboard limit to 30"), .clipboardLimit(.text, 30, confirmed: false))
        expectEqual(parse("keep 100 links in my clipboard"), .clipboardLimit(.links, 100, confirmed: false))
        expectEqual(parse("clipboard limit for images 40"), .clipboardLimit(.images, 40, confirmed: false))
        expectEqual(parse("set the clipboard limit to 60"), .clipboardLimit(nil, 60, confirmed: false))
        expectEqual(parse("how full is my clipboard"), .ask(.clipboardStatus))
        expectEqual(parse("is my clipboard full"), .ask(.clipboardStatus))
        expectEqual(parse("clipboard limits"), .ask(.clipboardStatus))
        // Opening it and screenshots to it are unchanged.
        expectEqual(parse("open clipboard"), .open(.clipboard))
        expectEqual(parse("show clipboard"), .open(.clipboard))
        expectEqual(parse("copy a screenshot to the clipboard"), .capture(.screenshot(.area, toClipboard: true)))
    },

    // MARK: Apple's cloud model

    test("Apple's cloud model can be set up by asking (\"create the Apple shortcut\"), turned off, and checked") {
        expectEqual(parse("create the apple shortcut"), .cloudModel(.setUp))
        expectEqual(parse("Set up Apple's cloud model"), .cloudModel(.setUp))
        expectEqual(parse("set up apples cloud model"), .cloudModel(.setUp))
        expectEqual(parse("add the Hoverbird Ask shortcut"), .cloudModel(.setUp))
        expectEqual(parse("make the shortcut for Apple Intelligence"), .cloudModel(.setUp))
        expectEqual(parse("connect Hoverbird to Apple Intelligence"), .cloudModel(.setUp))
        expectEqual(parse("turn on private cloud compute"), .cloudModel(.setUp))
        expectEqual(parse("please integrate Siri AI"), .cloudModel(.setUp))
        expectEqual(parse("turn off Apple's cloud model"), .cloudModel(.off))
        expectEqual(parse("is Apple's cloud model set up?"), .cloudModel(.status))
        expectEqual(parse("is the apple shortcut ready"), .cloudModel(.status))
        expect(AskCommand.cloudModel(.setUp).changesSomething)
        expect(!AskCommand.cloudModel(.status).changesSomething)
        expect(AskCommand.cloudModel(.setUp).takesOver)
    },

    test("a question for Apple Intelligence, or some other shortcut, isn't setting it up") {
        expectNil(parse("ask Apple Intelligence who wrote Hamlet"))
        expectNil(parse("use apple intelligence to answer who wrote hamlet"))
        expectNil(parse("create an apple shortcut to open slack"))
        expectNil(parse("what is apple intelligence"))
        expectEqual(parse("run shortcut morning routine"), .runShortcut("morning routine"))
        expectEqual(parse("keep coffee on by default"), .awakeByDefault(true))
    },
])

let askBriefTests = TestSuite("AskBrief", [
    test("codes, money and calls come first; offers last") {
        expectEqual(AskBrief.rate(app: "Messages", title: "VM-HDFCBK", body: "Your OTP is 482913. Do not share it.").priority, .high)
        expectEqual(AskBrief.rate(app: "Messages", title: "AX-SBIINB", body: "Rs. 500 debited from A/c XX1234").reason, "Money")
        expectEqual(AskBrief.rate(app: "FaceTime", title: "Missed call", body: "Amma").reason, "Call")
        expectEqual(AskBrief.rate(app: "Swiggy", title: "50% off tonight", body: "Limited time offer").priority, .low)
        expectEqual(AskBrief.rate(app: "WhatsApp", title: "Ravi", body: "are we still on?").reason, "Message")
        expectEqual(AskBrief.rate(app: "Gmail", title: "Weekly report", body: "Attached").reason, "Email")
    },
])
