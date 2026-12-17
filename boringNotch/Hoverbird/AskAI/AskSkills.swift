//
//  AskSkills.swift
//  Hoverbird · Ask Hoverbird
//
//  Everything Ask Hoverbird can do, in the one list Hoverbird's AI reads (AskBrain). Each skill is a
//  command line the word rules (AskParser) understand, with <parts> the AI fills in from what you
//  said. The AI never runs anything itself: it writes these lines, and AskParser reads them exactly
//  like typed text, so it can't make Hoverbird do something unknown. Rule for new Hoverbird features:
//  add a line here and a rule in AskParser, and voice can do it too (the tests check every sample).
//

enum AskSkills {
    struct Skill: Equatable {
        /// What the AI copies: one or more lines separated by " | ", with <parts> to fill in.
        let line: String
        /// The line filled in the way the AI should write it; AskParser must read every one.
        let samples: [String]

        init(_ line: String, _ samples: [String]) {
            self.line = line
            self.samples = samples
        }
    }

    static let all: [Skill] = [
        // Going somewhere in the island
        Skill("show notifications", ["show notifications"]),
        Skill("open home | open clipboard | open timers | open notes | open shelf | open capture | open calendar | open windows | open shortcuts | open monitor | open ai usage",
              ["open home", "open clipboard", "open timers", "open notes", "open shelf", "open capture", "open calendar",
               "open windows", "open shortcuts", "open monitor", "open ai usage"]),
        Skill("open <page name> settings", ["open shortcuts settings", "open notifications settings"]),
        // Timers and the stopwatch
        Skill("start a timer for <number> minutes | start a timer for <number> hours | start a timer for <number> seconds",
              ["start a timer for 25 minutes", "start a timer for 2 hours", "start a timer for 45 seconds"]),
        Skill("start a stopwatch | cancel the timer | pause the timer", ["start a stopwatch", "cancel the timer", "pause the timer"]),
        // Notes and to-dos
        Skill("keep a note of <text>", ["keep a note of call the bank tomorrow"]),
        Skill("add <text> to my to-dos", ["add buy milk to my to-dos"]),
        // Coffee (keeps the Mac awake)
        Skill("keep my mac awake | keep my mac awake for <number> minutes | let my mac sleep",
              ["keep my mac awake", "keep my mac awake for 90 minutes", "let my mac sleep"]),
        Skill("turn on coffee by default | turn off coffee by default",
              ["turn on coffee by default", "turn off coffee by default"]),
        // Clipboard history
        Skill("how full is my clipboard | set the text clipboard limit to <number> | set the links clipboard limit to <number> | set the images clipboard limit to <number> | set the files clipboard limit to <number>",
              ["how full is my clipboard", "set the text clipboard limit to 30", "set the links clipboard limit to 40",
               "set the images clipboard limit to 25", "set the files clipboard limit to 15"]),
        // Screenshots, recordings and screen tools
        Skill("take a screenshot of an area | take a screenshot of this window | take a screenshot of the full screen | copy a screenshot of an area",
              ["take a screenshot of an area", "take a screenshot of this window", "take a screenshot of the full screen",
               "copy a screenshot of an area"]),
        Skill("record an area | record the full screen | stop recording", ["record an area", "record the full screen", "stop recording"]),
        Skill("copy text from the screen | pick a colour", ["copy text from the screen", "pick a colour"]),
        // Windows
        Skill("put this window on the left | put this window on the right | make this window fill the screen | put this window back",
              ["put this window on the left", "put this window on the right", "make this window fill the screen", "put this window back"]),
        Skill("put <app> on the left | put <app> on the right", ["put safari on the left", "put notes on the right"]),
        Skill("put <app> on the left and <app> on the right", ["put safari on the left and notes on the right"]),
        Skill("split <app> and <app>", ["split safari and notes"]),
        Skill("arrange all windows", ["arrange all windows"]),
        Skill("split screen | split with <app> | put <app> next to <app>",
              ["split screen", "split with slack", "put xcode next to safari"]),
        // Apps on this Mac (a section of the island has its own line above: "open notes" is Hoverbird's)
        Skill("open <app> | open the <app> app | quit <app> | force quit <app> | switch to <app> | quit all apps",
              ["open safari", "open the notes app", "quit spotify", "force quit chrome", "switch to xcode", "quit all apps"]),
        Skill("next full screen app | previous full screen app", ["next full screen app", "previous full screen app"]),
        // The camera (a photo or a video of you, with the mirror showing in the island)
        Skill("take a picture | record a <number> second video | record a <number> minute video | record a video",
              ["take a picture", "record a 10 second video", "record a 2 minute video", "record a video"]),
        Skill("turn on the camera mirror | turn off the camera mirror", ["turn on the camera mirror", "turn off the camera mirror"]),
        // Telling Hoverbird's developer about something it couldn't do (only when the user asks to report it)
        Skill("report that", ["report that"]),
        // Controls
        Skill("mute the mic | unmute the mic | pin the island | unpin the island",
              ["mute the mic", "unmute the mic", "pin the island", "unpin the island"]),
        Skill("play the music | pause the music | next song | previous song",
              ["play the music", "pause the music", "next song", "previous song"]),
        // Apple Shortcuts
        Skill("run shortcut <shortcut name>", ["run shortcut morning routine"]),
        // Apple's cloud model (Apple Intelligence on Private Cloud Compute, through the "Hoverbird Ask" shortcut)
        Skill("set up apple's cloud model | turn off apple's cloud model | is apple's cloud model set up",
              ["set up apple's cloud model", "turn off apple's cloud model", "is apple's cloud model set up"]),
        // Answers from what Hoverbird knows on this Mac
        Skill("what did i miss | latest messages | latest messages from <app> | latest email",
              ["what did i miss", "latest messages", "latest messages from whatsapp", "latest email"]),
        Skill("how is my mac | what is on", ["how is my mac", "what is on"]),
    ]

    /// The list as the AI reads it, one skill per line.
    static var catalog: String { all.map(\.line).joined(separator: "\n") }
}
