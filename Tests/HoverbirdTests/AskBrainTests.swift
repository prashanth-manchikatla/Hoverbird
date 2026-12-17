//
//  AskBrainTests.swift
//  HoverbirdTests
//
//  Ask Hoverbird's intelligence around Apple's models: the skill list the on-device model reads, what
//  its lines turn into, several requests in one sentence, a spoken "yes" to "Did you mean…?", what the
//  on-device and the cloud model are sent (nothing from this Mac goes to the cloud), the "Hoverbird Ask"
//  shortcut, how several results show as one, Home's taller island for the Ask field, which requests
//  go to the Notifications AI, and what the Ask field says while you type.
//

import Foundation
@testable import Hoverbird

let askBrainTests = TestSuite("AskBrain", [
    test("every line in Hoverbird's skill list is understood by the word rules") {
        for skill in AskSkills.all {
            for sample in skill.samples {
                expectNotNil(AskParser.parse(sample), "“\(sample)” (from: \(skill.line))")
            }
        }
        expect(AskSkills.catalog.contains("open ai usage"))
        expect(AskBrain.instructions.contains(AskSkills.catalog))
    },

    test("the model's lines become commands in order, without repeats, templates or NONE") {
        let lines = ["start a timer for 25 minutes", "NONE", "put <app> on the left", "keep my mac awake",
                     "start a timer for 25 minutes", "show notifications", "pause the music", "next song"]
        let commands = AskBrain.commands(fromLines: lines)
        expectEqual(commands.count, 4)
        expectEqual(commands.first, .timer(seconds: 1500, label: nil))
        expectEqual(commands[1], .awake(on: true, minutes: nil))
        expectNil(AskBrain.command(fromLine: ""))
        expectNil(AskBrain.command(fromLine: "- none."))
    },

    test("several requests in one sentence run one after another") {
        let both = AskBrain.compound("start a 25 minute timer and turn on coffee")
        expectEqual(both?.count, 2)
        expectEqual(both?.first, .timer(seconds: 1500, label: nil))
        expectEqual(both?.last, .awake(on: true, minutes: nil))
        expectEqual(AskBrain.compound("pause the music, then show notifications")?.count, 2)
        expectEqual(AskBrain.compound("add milk to my to-dos and start a timer for 5 minutes")?.count, 2)
    },

    test("one request with an “and” in it stays one request") {
        expectNil(AskBrain.compound("put safari on the left and notes on the right"))
        expectNil(AskBrain.compound("add milk and eggs to my to-dos"))
        expectNil(AskBrain.compound("remind me to call mom and dad"))
        expectNil(AskBrain.compound("keep a note of eggs and start the oven at six"))
        expectNil(AskBrain.compound("what's 2 plus 2"))
        expectNil(AskBrain.compound("how are you"))
    },

    test("yes and no answer “Did you mean…?”") {
        expectEqual(AskBrain.reply(toConfirm: "Yes."), true)
        expectEqual(AskBrain.reply(toConfirm: "yes, do it"), true)
        expectEqual(AskBrain.reply(toConfirm: "Go ahead"), true)
        expectEqual(AskBrain.reply(toConfirm: "no thanks"), false)
        expectEqual(AskBrain.reply(toConfirm: "Cancel"), false)
        expectNil(AskBrain.reply(toConfirm: "what time is it"))
    },

    test("the on-device model reads the Right now note, the conversation and the request") {
        let prompt = AskBrain.prompt(request: "and tomorrow?", note: "- It's Wednesday.",
                                     history: [AskTurn(question: "what's the weather", answer: "Sunny, 24°")])
        expect(prompt.hasPrefix("Right now:\n- It's Wednesday."))
        expect(prompt.contains("User: what's the weather\nHoverbird: Sunny, 24°"))
        expect(prompt.contains("never repeat an answer from it"), "the conversation is marked as only for follow-ups")
        expect(prompt.hasSuffix("\n\nNew request (answer this one): and tomorrow?"), "the new request comes last, on its own")
        expectEqual(AskBrain.prompt(request: "hi", note: "", history: []), "Request: hi")
    },

    test("an earlier answer given again to a different question is caught, and held back while it's written") {
        let history = [AskTurn(question: "how are you", answer: "Hello! I'm doing well, thanks for asking. How about you?")]
        // What happened live: "what's 15% of 2400" got the answer to "how are you" again.
        expect(AskBrain.repeatsEarlier("Hello! I'm doing well, thanks for asking. How about you?", question: "what's 15% of 2400", history: history))
        expect(AskBrain.repeatsEarlier("hello, I'm doing well, thanks for asking", question: "what's 15% of 2400", history: history),
               "most of the earlier answer")
        expect(!AskBrain.repeatsEarlier("15% of 2400 is 360.", question: "what's 15% of 2400", history: history))
        expect(!AskBrain.repeatsEarlier("Hello! I'm doing well, thanks for asking. How about you?", question: "How are you?", history: history),
               "the same question may get the same answer")
        expect(!AskBrain.repeatsEarlier("Hello!", question: "hi", history: history), "a short answer can match by chance")
        expect(!AskBrain.repeatsEarlier("Anything", question: "x", history: []))
        // While it's being written: held back as long as it's word for word the earlier answer.
        expect(AskBrain.mayRepeatEarlier("Hello! I'm do", question: "what's 15% of 2400", history: history))
        expect(!AskBrain.mayRepeatEarlier("Hello! 15% of 2400", question: "what's 15% of 2400", history: history))
        expect(!AskBrain.mayRepeatEarlier("Hello! I'm do", question: "how are you?", history: history))
        expectEqual(AskBrain.plain("Hello! I'm fine."), "hello i m fine")
    },

    test("Apple's cloud model gets the question and earlier cloud answers, never what's on this Mac") {
        let history = [AskTurn(question: "what's playing", answer: "Song by Artist in Music", local: true),
                       AskTurn(question: "who wrote hamlet", answer: "William Shakespeare.", local: false)]
        let prompt = AskCloud.prompt(question: "when was he born?", history: history, date: Date(timeIntervalSince1970: 1_797_000_000))
        expect(prompt.hasSuffix("Question: when was he born?"))
        expect(prompt.contains("User: who wrote hamlet\nAssistant: William Shakespeare."))
        expect(!prompt.contains("Song by Artist"), "an answer from this Mac went to the cloud")
        expect(!prompt.contains("what's playing"))
        expect(!prompt.contains("Right now"))
    },

    test("the Hoverbird Ask shortcut is Use Model on its input, then Stop and Output the response") {
        let workflow = AskCloud.workflow()
        let actions = workflow["WFWorkflowActions"] as? [[String: Any]] ?? []
        expectEqual(actions.compactMap { $0["WFWorkflowActionIdentifier"] as? String },
                    ["is.workflow.actions.askllm", "is.workflow.actions.output"])
        let model = actions.first?["WFWorkflowActionParameters"] as? [String: Any]
        let step = model?["UUID"] as? String
        expectNotNil(step)
        expectEqual(model?["WFLLMModel"] as? String, "Apple Intelligence")
        let prompt = (model?["WFLLMPrompt"] as? [String: Any])?["Value"] as? [String: Any]
        let input = (prompt?["attachmentsByRange"] as? [String: Any])?["{0, 1}"] as? [String: Any]
        expectEqual(input?["Type"] as? String, "ExtensionInput")
        let output = (actions.last?["WFWorkflowActionParameters"] as? [String: Any])?["WFOutput"] as? [String: Any]
        let ref = ((output?["Value"] as? [String: Any])?["attachmentsByRange"] as? [String: Any])?["{0, 1}"] as? [String: Any]
        expectEqual(ref?["OutputUUID"] as? String, step)
        expectNotNil(try? PropertyListSerialization.data(fromPropertyList: workflow, format: .binary, options: 0))
    },

    test("cloud answers lose the markdown the island can't show") {
        expectEqual(AskCloud.tidy("## Paris\n**Paris** is the capital."), "Paris\nParis is the capital.")
    },

    test("several results show as one: a list, or the section or question that took over") {
        let timer = AskOutcome.done("timer", "Timer · 25:00")
        let coffee = AskOutcome.done("cup.and.saucer.fill", "Coffee on")
        let both = AskRunner.combine([(.timer(seconds: 1500, label: nil), timer), (.awake(on: true, minutes: nil), coffee)])
        expectEqual(both.style, .done)
        expectEqual(both.lines.map(\.text), ["Timer · 25:00", "Coffee on"])
        let opens = AskOutcome(style: .done, symbol: "bell", title: "Notifications", opens: .notifications)
        expectEqual(AskRunner.combine([(.awake(on: true, minutes: nil), coffee), (.open(.notifications), opens)]).opens, .notifications)
        let mixed = AskRunner.combine([(.awake(on: true, minutes: nil), coffee), (.snapApp("safari", .left), .problem("Safari isn't open"))])
        expectEqual(mixed.style, .problem)
        expectEqual(mixed.title, "1 of 2 done")
        let ask = AskOutcome(style: .confirm, symbol: "doc.on.clipboard", title: "Keep 5 text items in the clipboard?",
                             pending: [.clipboardLimit(.text, 5, confirmed: true)])
        let asked = AskRunner.combine([(.awake(on: true, minutes: nil), coffee), (.clipboardLimit(.text, 5, confirmed: false), ask)])
        expectEqual(asked.style, .confirm)
        expectEqual(asked.pending, [.clipboardLimit(.text, 5, confirmed: true)])
        expectEqual(asked.lines.map(\.text), ["Coffee on"])
    },

    test("a reply is the question, the answer, where it came from, and Copy once it's written") {
        let writing = AskOutcome.reply(question: "how are you", text: "Doing", source: .mac, streaming: true)
        expect(writing.buttons.isEmpty)
        expectEqual(writing.style, .reply)
        let done = AskOutcome.reply(question: "how are you", text: "Doing well!", source: .cloud, streaming: false)
        expectEqual(done.buttons.first?.action, .copy("Doing well!"))
        expectEqual(done.summary, "Doing well!")
        expectEqual(AskReplySource.cloud.label, "Apple Intelligence · Private Cloud Compute")
    },

    test("captures and sections run last when several things are asked") {
        expect(AskCommand.capture(.screenshot(.area, toClipboard: false)).takesOver)
        expect(AskCommand.open(.notifications).takesOver)
        expect(!AskCommand.capture(.stopRecording).takesOver)
        expect(!AskCommand.awake(on: true, minutes: nil).takesOver)
    },

    test("only Home is taller, by the Ask field's row; the window has room for it") {
        expectEqual(openIslandSize(for: .home).height, openNotchSize.height + askHomeFieldRowHeight)
        expectEqual(openIslandSize(for: .home).width, openNotchSize.width)
        expectEqual(openIslandSize(for: .clipboard), openNotchSize)
        expectEqual(openIslandSize(for: .notifications), openNotchSize)
        expect(windowSize.height >= openNotchSize.height + askHomeFieldRowHeight + shadowPadding)
        expectEqual(BirdWings.islandOutline(height: openNotchSize.height).boundingRect, BirdWings.islandPath.boundingRect)
    },

    test("the model's lines never ask for two of what can only happen once; timers and notes can repeat") {
        expectEqual(AskBrain.commands(fromLines: ["keep my mac awake", "keep my mac awake for 10 minutes"]),
                    [.awake(on: true, minutes: 10)])
        expectEqual(AskBrain.commands(fromLines: ["open clipboard", "start a stopwatch", "show notifications"]),
                    [.open(.notifications), .stopwatch])
        expectEqual(AskBrain.commands(fromLines: ["start a 5 minute timer", "start a 10 minute timer"]).count, 2)
        expectEqual(AskBrain.commands(fromLines: ["note: buy milk", "note: call the bank"]).count, 2)
    },

    test("a clipboard limit outside what a kind can keep says which way it was moved") {
        expectEqual(AskRunner.clampNote([.text], 3), " (the fewest it keeps)")
        expectEqual(AskRunner.clampNote([.images], 900), " (the most it can keep)")
        expectEqual(AskRunner.clampNote([.text], 40), "")
        expectEqual(AskRunner.clampNote(ClipBucket.allCases, 600), " (the most each can keep)")
        expectEqual(AskRunner.clampNote(ClipBucket.allCases, 2), " (the fewest each keeps)")
        expectEqual(AskRunner.clampNote(ClipBucket.allCases, 50), "")
    },

    test("questions about notifications go to the Notifications AI; a plain jump, notes, to-dos and timers stay") {
        func goes(_ said: String, available: Bool = true) -> Bool {
            AskHoverbird.goesToNotificationsAI(AskParser.parse(said), said: said, available: available)
        }
        for said in ["what did I miss", "summarize my notifications", "mark all as read", "show the unread notifications",
                     "summarize my messages from WhatsApp", "what are my latest messages", "delete the OTP messages",
                     "which notifications are important", "catch me up", "show the last notification"] {
            expect(goes(said), "“\(said)” goes to the Notifications AI")
        }
        for said in ["show notifications", "open notifications", "keep a note to message mom",
                     "add a to-do to reply to the bank's message", "start a 5 minute timer", "what's my last email",
                     "show clipboard"] {
            expect(!goes(said), "“\(said)” stays with Ask Hoverbird")
        }
        // AI (or Notifications AI) off: Ask Hoverbird's own answers.
        expect(!goes("what did I miss", available: false))
        expect(!goes("mark all as read", available: false))
    },

    test("the Ask field says what Return will do, and offers an example for Tab") {
        let empty = AskFieldModel.hints(for: "")
        expectNil(empty.returnHint)
        expectEqual(empty.examples.first, AskCatalog.starters.first)
        expectEqual(AskFieldModel.hints(for: "start a timer for 10 minutes").returnHint, "Start a 10 min timer")
        expectEqual(AskFieldModel.hints(for: "start a 5 minute timer and a stopwatch").returnHint, "Start a 5 min timer + 1 more")
        expectEqual(AskFieldModel.hints(for: "how are you").returnHint, "Ask Hoverbird")
        expectEqual(AskFieldModel.hints(for: "create the apple shortcut").returnHint, "Set up Apple's cloud model")
        expect(AskFieldModel.hints(for: "tim").examples.contains { $0.lowercased().contains("timer") })
        // What's already typed isn't offered again.
        expect(!AskFieldModel.hints(for: "Start a stopwatch").examples.contains("Start a stopwatch"))
    },

    test("the model's lines ask for Apple's cloud model once: the later line wins") {
        expectEqual(AskBrain.commands(fromLines: ["set up apple's cloud model", "turn off apple's cloud model"]),
                    [.cloudModel(.off)])
    },
])
