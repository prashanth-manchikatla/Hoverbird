//
//  AskCloudTests.swift
//  HoverbirdTests
//
//  Every question is answered by Apple Intelligence: which requests count as questions, which answers
//  don't answer (so Apple's cloud model is asked instead), what a finished "Hoverbird Ask" run means,
//  when a failed run is tried again, which Shortcuts banners are Hoverbird's own, and what the island
//  says when the cloud model didn't answer (never its raw error). Names below are made up.
//

import Foundation
@testable import Hoverbird

let askCloudTests = TestSuite("AskCloud", [
    test("questions and requests for information count as questions") {
        for said in ["Who is Ada Lovelace?", "who is ada lovelace", "contact details of the city library",
                     "contect details of the city library", "can you fetch the river museum details",
                     "fetch the river museum details", "why can't you look that up", "what's stopping you",
                     "Can you speak Telugu?", "telugu ?", "tell me about the old fort", "is the old fort open on sundays",
                     "show me the contact details of the town hall", "give me the phone number of the town hall",
                     "hey hoverbird, who wrote hamlet", "Do you remember our conversation?", "meaning of serendipity",
                     "where is the old fort", "how tall is mount everest"] {
            expect(AskBrain.isInfoRequest(said), "“\(said)” is a question")
        }
    },

    test("things to do aren't questions, so Hoverbird's can't-do answer stays") {
        for said in ["send this to apple cloud", "Remove that.", "Lock screen.", "Start a Google Meet.",
                     "Open the movie in Netflix.", "Open VS Code and split the screen.", "restart all the conversations",
                     "show notifications", "can you send a message to mom", "please order a pizza", "turn on coffee",
                     "keep a note to call the bank", "", "   "] {
            expect(!AskBrain.isInfoRequest(said), "“\(said)” is something to do")
        }
    },

    test("an answer that says it can't, or doesn't know, isn't an answer") {
        for answer in ["I can't look up the details of the city library.", "I’m not able to fetch that.",
                       "I don't have information about that person.", "I'm not sure who that is.",
                       "I do not have access to the internet.", "Sorry, I cannot browse the web.",
                       "I don’t know the phone number of that place."] {
            expect(AskBrain.isNonAnswer(answer), "“\(answer)” doesn't answer")
        }
        for answer in ["Paris is the capital of France.", "You can't divide by zero.", "Ada Lovelace was a mathematician.",
                       "I can't wait for the weekend either!", "The library's website lists its phone number."] {
            expect(!AskBrain.isNonAnswer(answer), "“\(answer)” is an answer")
        }
    },

    test("a finished run: answer, missing shortcut, slow, failed or empty — never the tool's own error text") {
        expectEqual(try? AskCloud.outcome(status: 0, err: "", answer: "  Paris.\n").get(), "Paris.")
        func kind(_ result: Result<String, AskCloudError>) -> AskCloudError.Kind? {
            if case .failure(let error) = result { return error.kind }
            return nil
        }
        expectEqual(kind(AskCloud.outcome(status: 0, err: "", answer: " \n")), .empty)
        expectEqual(kind(AskCloud.outcome(status: -2, err: "timed out", answer: "")), .timedOut)
        expectEqual(kind(AskCloud.outcome(status: 1, err: "Error: Couldn’t find shortcut “Hoverbird Ask”", answer: "")), .missing)
        let failed = AskCloud.outcome(status: 1, err: "Error: The operation couldn’t be completed. (WFAskLLMActionErrorDomain error 600.)", answer: "")
        expectEqual(kind(failed), .failed)
        if case .failure(let error) = failed {
            expect(!error.message.contains("WFAskLLM"), "the island shows the tool's raw error")
            expect(!error.message.contains("600"))
        }
    },

    test("a run that failed quickly is tried once more; a missing shortcut or a slow run isn't") {
        let failed = AskCloudError(.failed, message: "x")
        expect(AskCloud.shouldRetry(failed, attempt: 0, elapsed: 0.6))
        expect(AskCloud.shouldRetry(AskCloudError(.empty, message: "x"), attempt: 0, elapsed: 1))
        expect(!AskCloud.shouldRetry(failed, attempt: 1, elapsed: 0.6))
        expect(!AskCloud.shouldRetry(failed, attempt: 0, elapsed: 30))
        expect(!AskCloud.shouldRetry(AskCloudError(.missing, message: "x"), attempt: 0, elapsed: 0.2))
        expect(!AskCloud.shouldRetry(AskCloudError(.timedOut, message: "x"), attempt: 0, elapsed: 40))
        expect(!AskCloud.shouldRetry(AskCloudError(message: "x"), attempt: 0, elapsed: 0.1))
    },

    test("only Shortcuts' banner about Hoverbird Ask, right after Hoverbird's own run, is Hoverbird's") {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let run = now.addingTimeInterval(-3)
        func own(_ bundle: String?, _ app: String, _ title: String, _ body: String, _ last: Date?) -> Bool {
            AskCloud.isOwnErrorBanner(bundleID: bundle, appName: app, title: title, body: body, lastRun: last, now: now)
        }
        expect(own("com.apple.shortcuts", "Shortcuts", "Hoverbird Ask", "There was a problem running the shortcut.", run))
        expect(own(nil, "Shortcuts", "", "“Hoverbird Ask” couldn't finish.", run))
        expect(!own("com.apple.shortcuts", "Shortcuts", "Morning Routine", "There was a problem running the shortcut.", run))
        expect(!own("com.apple.MobileSMS", "Messages", "Hoverbird Ask", "a message that mentions it", run))
        expect(!own(nil, "Script Editor", "Hoverbird Ask", "made-up test banner", run))
        expect(!own("com.apple.shortcuts", "Shortcuts", "Hoverbird Ask", "failed", nil), "no run yet")
        expect(!own("com.apple.shortcuts", "Shortcuts", "Hoverbird Ask", "failed", now.addingTimeInterval(-60)), "run was long ago")
    },

    test("when the cloud model didn't answer, the note says Apple Intelligence on this Mac answered, without errors") {
        for kind in [AskCloudError.Kind.failed, .empty, .timedOut, .missing, .local] {
            let note = AskHoverbird.cloudFallbackNote(for: AskCloudError(kind, message: "Error Domain=PrivateCloudComputeError Code=32035"))
            expect(note.contains("Apple Intelligence on this Mac answered"), note)
            expect(!note.contains("Domain"), "raw error in: \(note)")
        }
        expect(AskHoverbird.cloudFallbackNote(for: AskCloudError(.missing, message: "")).contains("Set Up"))
        expectEqual(AskReplySource.mac.label, "Apple Intelligence · On this Mac")
    },

    test("links in a cloud answer show as plain addresses in the island") {
        expectEqual(AskCloud.tidy("Visit [louvre.fr](https://www.louvre.fr) for more."), "Visit https://www.louvre.fr for more.")
        expectEqual(AskCloud.tidy("See [the museum's site](https://example.org/visit)."), "See the museum's site (https://example.org/visit).")
        expectEqual(AskCloud.tidy("**Paris** [is] (the capital)."), "Paris [is] (the capital).")
        // A long run of brackets can't stall it.
        let long = String(repeating: "[a](", count: 3000)
        let start = Date()
        _ = AskCloud.tidy(long)
        expect(Date().timeIntervalSince(start) < 1, "tidy took too long")
    },

    test("Apple's models are told to answer, and never to make up a number or an address") {
        expect(!AskBrain.answerInstructions.contains("say you can't look that up"))
        expect(AskBrain.answerInstructions.contains("Never make up a phone number"))
        expect(AskCloud.prompt(question: "q", history: [], date: Date()).contains("Never make up a phone number"))
        expect(AskBrain.instructions.contains("contact details"))
        expect(AskBrain.instructions.contains("A question or a request for information is never"))
    },
])
