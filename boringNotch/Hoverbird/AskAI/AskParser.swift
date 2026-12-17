//
//  AskParser.swift
//  Hoverbird · Ask Hoverbird
//
//  Words → AskCommand, with word rules only: instant (well under a millisecond), offline, and
//  predictable. When no rule is sure, it returns nil and AskHoverbird asks the on-device model or
//  shows suggestions; it never guesses an action.
//
//  The text first goes through AskWords.prepare: lower case, no punctuation, "ten" → "10",
//  "what's" → "what is", common mishearings fixed ("eye usage" → "ai usage", "versus code" →
//  "vs code"; measured with Apple's on-device recognizer on 2026-12-16), and polite openers
//  removed ("hey hoverbird, could you please …").
//

import Foundation

enum AskParser {
    /// The command for `text`, or nil when no rule is sure.
    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> AskCommand? {
        let prepared = AskWords.prepare(text)
        guard !prepared.isEmpty else { return nil }
        let c = AskContext(s: prepared, original: text, now: now, calendar: calendar)
        for rule in rules {
            if let command = rule(c) { return command }
        }
        return nil
    }

    /// The rules, in the order they're tried (the first sure one wins).
    private static let rules: [(AskContext) -> AskCommand?] = [
        dismiss, camera, capture, timer, note, todo, awake, cloudModel, clipboard, windows, controls, settings, question, navigation,
        apps,
    ]

    // MARK: Close

    private static let dismissPhrases: Set<String> = [
        "cancel", "never mind", "nevermind", "close", "close it", "close this", "close the island",
        "close hoverbird", "hide", "hide it", "hide hoverbird", "dismiss", "stop", "stop listening",
        "nothing", "forget it", "go away", "exit", "that is all", "no thanks", "no",
        // "quit hoverbird" (its name comes off as a polite word): the island closes; Hoverbird never quits itself.
        "quit",
    ]

    static func dismiss(_ c: AskContext) -> AskCommand? {
        dismissPhrases.contains(c.s) ? .dismiss : nil
    }

    // MARK: The camera

    /// Words that make a picture or a recording about the screen, not the camera.
    private static let screenishWords = ["screen", "display", "window", "desktop", "area", "region", "selection", "part",
                                         "portion", "full screen", "whole screen", "entire screen", "clipboard", "tab"]

    /// "take a picture", "take a selfie", "record a 10 second video", "record video for 2 minutes",
    /// "record me" (the camera), and the island's mirror ("open camera", "turn off the camera").
    /// "record my screen", "screen recording", "record an area" stay screen recordings (capture).
    static func camera(_ c: AskContext) -> AskCommand? {
        let device = #"(?:camera|webcam|mirror|camera mirror|front camera|face camera|facetime camera)"#
        if c.matches(#"^(?:open|show|turn on|switch on|start|enable)(?: the| my)? "# + device + "$")
            || ["camera", "mirror", "camera on", "mirror on"].contains(c.s) {
            return .mirror(true)
        }
        if c.matches(#"^(?:close|hide|turn off|switch off|stop|disable)(?: the| my)? "# + device + "$")
            || ["camera off", "mirror off"].contains(c.s) {
            return .mirror(false)
        }
        if c.matches(#"^toggle(?: the| my)? "# + device + "$") { return .mirror(nil) }
        guard !c.hasAny(screenishWords) else { return nil }
        let photo = #"(?:picture|photo|pic|selfie|photograph|portrait)"#
        if c.matches(#"^(?:take|click|capture|snap|shoot|grab|get|make)(?: me| us)?(?: a| an| my| one| the| our)?(?: quick| new| nice)? "# + photo
                     + #"(?: of me| of myself| of us| with the camera| with my camera| with the webcam| from the camera| using the camera| on the camera)?$"#)
            || ["selfie", "say cheese", "take my picture", "take my photo"].contains(c.s) {
            return .camera(.photo)
        }
        let video = c.hasAny(["video", "videos", "clip", "movie", "vlog", "selfie video"])
        let ofMe = c.hasAny(["camera", "webcam", "selfie", "me", "myself", "my face", "us"])
        let verb = c.hasAny(["record", "recording", "take", "shoot", "film", "make", "capture"])
        // Not a camera video: stopping or playing one, a call, a voice memo.
        let other = c.hasAny(["stop", "end", "finish", "cancel", "pause", "play", "resume", "watch", "open", "show",
                              "call", "meeting", "chat", "voice", "audio", "memo", "sound"])
        if !other && ((video && verb) || (c.hasAny(["record", "film"]) && ofMe)) {
            return .camera(.video(seconds: videoSeconds(c)))
        }
        return nil
    }

    /// How long a camera video should be: "10 second", "for 2 minutes", "a few seconds" (5); nil = until stopped.
    static func videoSeconds(_ c: AskContext) -> Int? {
        if c.hasAny(["a few seconds", "few seconds", "some seconds", "couple of seconds"]) { return 5 }
        return AskDurations.seconds(in: c.s)
    }

    // MARK: Capture

    private static let areaWords = ["area", "region", "selection", "select", "selected", "part", "portion",
                                    "section", "rectangle", "piece", "bit"]
    private static let screenWords = ["screen", "display", "window", "area", "region", "selection", "part",
                                      "portion", "full", "whole", "entire", "clipboard", "fullscreen"]

    static func capture(_ c: AskContext) -> AskCommand? {
        // Seeing your captures, not taking one.
        if c.matches(#"^(?:open|show|see|view|check|go to|show me)(?: my| the)? (?:screenshots|captures|recordings|screen recordings|capture tab|capture|capture section)$"#) {
            return .open(.capture)
        }
        if c.hasAny(["stop recording", "stop the recording", "end recording", "end the recording", "finish recording",
                     "finish the recording", "stop screen recording", "stop the screen recording", "stop record",
                     "stop recording the screen", "end screen recording"]) {
            return .capture(.stopRecording)
        }
        if c.hasAny(["color picker", "colour picker", "pick color", "pick a color", "pick the color", "pick colour",
                     "eyedropper", "eye dropper", "pick a colour"]) {
            return .capture(.pickColor)
        }
        let textWords = ["copy text", "copy the text", "grab text", "grab the text", "extract text", "extract the text",
                         "read text", "read the text", "get text", "get the text", "scan text", "scan the text"]
        if (c.hasAny(textWords) && c.hasAny(["screen", "from", "on", "this", "here"])) || c.has("ocr")
            || c.hasAny(["text from screen", "text from the screen", "text on screen", "text on the screen", "live text"]) {
            return .capture(.copyText)
        }
        let saysRecord = c.hasAny(["record", "recording"])
        if (saysRecord && c.hasAny(screenWords + ["video", "start", "begin"]))
            || c.hasAny(["screen record", "screen recording", "screencast", "start a recording", "start recording"]) {
            return .capture(.record(c.hasAny(areaWords) ? .area : .fullScreen))
        }
        // "window selection", "full screen capture", "area screenshot", "clipboard capture" …
        let shotWords = ["screenshot", "screenshots", "screen capture", "screen grab", "print screen"]
        let saysShot = c.hasAny(shotWords)
            || (c.hasAny(["capture", "snapshot", "grab", "snap", "picture", "photo", "pic"]) && c.hasAny(screenWords))
            || c.matches(#"^(?:window|area|region|full screen|fullscreen|whole screen|entire screen) (?:selection|capture|shot)$"#)
        guard saysShot else { return nil }
        let toClipboard = c.has("clipboard") || c.hasAny(["copy a screenshot", "copy screenshot", "copy the screen",
                                                          "screenshot and copy", "and copy it", "copy it"])
        let area: AskShotArea
        if c.has("window") {
            area = .window
        } else if c.hasAny(areaWords) {
            area = .area
        } else if c.hasAny(["full", "whole", "entire", "fullscreen", "everything", "display", "screen"])
                    && !(toClipboard && !c.hasAny(["full", "whole", "entire", "fullscreen", "everything"])) {
            area = .fullScreen
        } else {
            // A clipboard capture is a selection (like ⌃⇧⌘4); a plain screenshot takes the screen.
            area = toClipboard ? .area : .fullScreen
        }
        return .capture(.screenshot(area, toClipboard: toClipboard))
    }

    // MARK: Timers

    static func timer(_ c: AskContext) -> AskCommand? {
        let timerWord = c.hasAny(["timer", "timers", "countdown"])
        if c.has("stopwatch") {
            if c.hasAny(["show", "open", "see", "view", "check"]) { return .open(.timers) }
            if c.hasAny(["stop", "pause", "resume", "continue", "end"]) { return .pauseTimers }
            return .stopwatch
        }
        if timerWord && c.hasAny(["cancel", "stop", "end", "clear", "delete", "remove", "kill", "dismiss", "turn off", "silence", "close"]) {
            return .cancelTimers
        }
        if timerWord && c.hasAny(["pause", "resume", "continue", "unpause"]) { return .pauseTimers }

        // "remind me in 10 minutes (to stretch)", "remind me to stretch in 10 minutes"
        if let g = c.groups(#"^remind me (?:in|after) (.+?)(?: to (.+))?$"#), let seconds = AskDurations.seconds(in: g[1]) {
            return .timer(seconds: seconds, label: g[2].isEmpty ? nil : c.recase(g[2]))
        }
        if let g = c.groups(#"^remind me to (.+) (?:in|after) (.+)$"#), let seconds = AskDurations.seconds(in: g[2]) {
            return .timer(seconds: seconds, label: c.recase(g[1]))
        }

        if let seconds = AskDurations.seconds(in: c.s) {
            let label = c.groups(#"(?:called|named|labell?ed|titled|for the) ([a-z][a-z ]*)$"#).map { c.recase($0[1]) }
            if timerWord || c.hasAny(["alarm", "count"]) {
                return .timer(seconds: seconds, label: label)
            }
            // Just a length ("10 minutes", "for 5 min") is a timer.
            if c.matches(#"^(?:for |in )?(?:\d+(?:\.\d+)? ?(?:hours|hour|hrs|hr|h|minutes|minute|mins|min|m|seconds|second|secs|sec|s)(?: and)? ?)+$"#) {
                return .timer(seconds: seconds, label: nil)
            }
        } else if timerWord, let g = c.groups(#"(?:timer|countdown)(?: for| of)? (\d+)$"#), let minutes = Int(g[1]), minutes > 0, minutes <= 24 * 60 {
            return .timer(seconds: minutes * 60, label: nil) // "timer for 10" → minutes
        } else if let g = c.groups(#"^(\d+) (?:timer|countdown)$"#), let minutes = Int(g[1]), minutes > 0, minutes <= 24 * 60 {
            return .timer(seconds: minutes * 60, label: nil)
        }
        if timerWord && c.hasAny(["set", "start", "new", "create", "make", "begin", "add", "show", "open", "see", "view", "check"]) {
            return .open(.timers) // no length said: show the timers, where the presets are
        }
        return nil
    }

    // MARK: Notes and to-dos

    static func note(_ c: AskContext) -> AskCommand? {
        let patterns = [
            #"^(?:keep|take|make|add|save|create|write|jot|put|leave)(?: down)?(?: me)?(?: a| an| this| the| my)?(?: quick| new| short)? note(?: down)?(?: of| that| about| to say| saying| for me| for| on)?(?: that)?:?(?: (.+))?$"#,
            #"^note(?: down| that| this| it)?(?: that)?:? (.+)$"#,
            #"^(?:write|jot|put) (?:this |that |it )?down(?: that)?:?(?: (.+))?$"#,
            #"^add (.+?) (?:to|in|into) (?:my |the )?notes?$"#,
            #"^remember that (.+)$"#,
        ]
        for pattern in patterns {
            guard let g = c.groups(pattern) else { continue }
            let text = g.count > 1 ? g[1] : ""
            if text.isEmpty { return .open(.notes) }
            if AskParser.meansThis(text) { return .note(AskCommand.fromContext) }
            return .note(AskFormat.sentence(c.recase(text)))
        }
        return nil
    }

    static func todo(_ c: AskContext) -> AskCommand? {
        let list = #"(?:todo list|todo|list|task list|tasks|task|checklist|reminders|reminder list)"#
        let patterns = [
            #"^add (.+?) (?:to|on|in|into) (?:my |the |a )?"# + list + "$",
            #"^(?:add|create|make|new|set|put)(?: a| an| new| one)? (?:todo|task|reminder|todo item)(?: item)?(?: to| that| for| saying| called| named)?:? (.+)$"#,
            #"^(?:add )?(?:to|on|in) (?:my |the )?"# + list + #"(?: that)?:? (.+)$"#,
            #"^add (.+?) (?:to|on) (?:my |the |a )?to ?do(?: list)?$"#,
            #"^add (?:a |an )?to do(?: item)?(?: that| saying)?:? (.+)$"#,
            #"^todo:? (.+)$"#,
            #"^remind me to (.+)$"#,
            #"^(?:i )?(?:need|have|got) to remember to (.+)$"#,
            #"^remember to (.+)$"#,
        ]
        for pattern in patterns {
            guard let g = c.groups(pattern) else { continue }
            let text = g[1]
            // "add milk to my todo" → "milk"; "add this to my to-dos" → the selection or what you copied.
            guard !text.isEmpty else { return .open(.notes) }
            if AskParser.meansThis(text) { return .todo(AskCommand.fromContext) }
            return .todo(AskFormat.sentence(c.recase(text)))
        }
        return nil
    }

    /// "this", "that", "what i copied", "the selection" … — the text in front of you, not words to save.
    static func meansThis(_ text: String) -> Bool {
        ["this", "that", "it", "this thing", "that thing", "this one", "this text", "the text", "what i copied",
         "what i just copied", "the clipboard", "my clipboard", "clipboard", "the selection", "my selection",
         "what i selected", "the selected text", "selected text", "this selection", "this message", "this email",
         "this link"].contains(text)
    }

    // MARK: Awake (the coffee cup)

    static func awake(_ c: AskContext) -> AskCommand? {
        if c.matches(#"^(?:let|allow)(?: my| the)? (?:mac|computer|laptop|macbook|screen|display|system)(?: to)? (?:go to )?sleep(?: again| normally)?$"#)
            || c.hasAny(["allow sleep", "can sleep again", "sleep normally"]) {
            return .awake(on: false, minutes: nil)
        }
        let cup = c.hasAny(["coffee", "caffeine", "caffeinate", "caffeinated", "awake", "amphetamine"])
        let keepAwake = c.matches(#"(?:keep|leave)(?: my| the| this)? (?:mac|computer|laptop|macbook|screen|display|system) (?:awake|on|up|alive)\b"#)
            || c.hasAny(["stay awake", "keep awake", "keep it awake", "do not sleep", "do not let my mac sleep", "do not let the mac sleep", "do not let it sleep",
                         "prevent sleep", "no sleep", "stop sleeping", "stop my mac from sleeping",
                         "stop the mac from sleeping", "do not go to sleep"])
        guard cup || keepAwake else { return nil }
        if c.s.hasPrefix("is ") || c.s.hasPrefix("are ") { return .ask(.whatsOn) } // "is coffee on?"
        // "keep coffee on by default", "always keep my mac awake", "turn off awake at startup"
        if c.hasAny(["by default", "every start", "every startup", "at startup", "at start up", "every launch", "at launch",
                     "at login", "every time i start", "every time it starts", "always"]) {
            let off = c.hasAny(["turn off", "switch off", "disable", "no longer", "not by default", "off by default"])
                || (!keepAwake && c.hasAny(["stop", "off", "do not", "never"]))
            return .awakeByDefault(!off)
        }
        if c.has("toggle") { return .awake(on: nil, minutes: nil) }
        if keepAwake { return .awake(on: true, minutes: awakeMinutes(c)) }
        if c.hasAny(["turn off", "switch off", "disable", "stop", "end", "cancel", "deactivate", "kill", "no more",
                     "remove", "quit", "off", "enough"]) {
            return .awake(on: false, minutes: nil)
        }
        return .awake(on: true, minutes: awakeMinutes(c))
    }

    private static func awakeMinutes(_ c: AskContext) -> Int? {
        if let seconds = AskDurations.seconds(in: c.s) { return max(1, (seconds + 59) / 60) }
        if let minutes = AskDurations.minutesUntil(in: c.s, now: c.now, calendar: c.calendar) { return minutes }
        return nil
    }

    // MARK: Clipboard limits

    /// "how full is my clipboard", "set the text clipboard limit to 30", "keep 100 links in my clipboard".
    static func clipboard(_ c: AskContext) -> AskCommand? {
        guard c.has("clipboard") else { return nil }
        if c.matches(#"^(?:how full is|is)(?: my| the)? clipboard(?: history)?(?: full| getting full)?$"#)
            || c.matches(#"^how many (?:items|things|copies|texts|links|images|pictures|files)(?: are| do i have)? (?:in|on)(?: my| the)? clipboard(?: history)?$"#)
            || c.matches(#"^(?:what are |show(?: me)? |check )?(?:my |the )?clipboard(?: history)? (?:limits?|status|space|usage)$"#) {
            return .ask(.clipboardStatus)
        }
        guard c.hasAny(["limit", "keep", "store", "hold", "remember", "maximum", "max", "up to", "save"]),
              let g = c.groups(#"\b(\d+)\b"#), let limit = Int(g[1]), limit > 0, limit <= 10_000 else { return nil }
        let bucket: ClipBucket?
        if c.hasAny(["link", "links", "url", "urls"]) {
            bucket = .links
        } else if c.hasAny(["image", "images", "picture", "pictures", "photo", "photos", "screenshot", "screenshots"]) {
            bucket = .images
        } else if c.hasAny(["file", "files", "document", "documents"]) {
            bucket = .files
        } else if c.hasAny(["text", "texts"]) {
            bucket = .text
        } else {
            bucket = nil
        }
        return .clipboardLimit(bucket, limit, confirmed: false)
    }

    // MARK: Windows

    static func windows(_ c: AskContext) -> AskCommand? {
        if c.matches(#"^(?:restore|undo|reset|move back)(?: the| my| this)?(?: window| snap| layout| last snap)?(?: back)?$"#)
            || c.hasAny(["put it back", "put the window back", "put this window back", "undo snap", "undo the snap"]) {
            return .restoreWindow
        }
        if c.matches(#"^(?:arrange|tile|organi[sz]e|tidy|tidy up|clean up|sort|lay out|layout|grid|fix)(?: all| my| the| all my| all the| every)?(?: open)? (?:windows|apps|applications|desktop)(?: in a grid| into a grid| evenly| neatly)?$"#)
            || ["grid", "tile", "tile everything", "arrange everything", "arrange", "tile all"].contains(c.s) {
            return .arrangeAll
        }
        if c.matches(#"^(?:split|divide)(?: the| my)? (?:screen|display|windows|desktop)(?: in half| in 2| into 2| in two| into two)?$"#)
            || ["side by side", "split screen", "split view", "split"].contains(c.s) {
            return .split([], .columns) // the front window and the next full-screen app (else the two front windows)
        }
        // "next full-screen window", "go to the previous full screen app", "switch full screen windows"
        if let g = c.groups(#"^(?:switch to |go to |go back to |show |move to |jump to |take me to |open )?(?:the )?(next|previous|prev|last|other) full screen(?: window| app| application| space| desktop)?s?$"#) {
            return .fullScreen(g[1] == "next" || g[1] == "other" ? .next : .previous)
        }
        if c.matches(#"^(?:switch|change|cycle|flip|toggle|swap)(?: between)?(?: the| my)? full screen(?: window| app| application| space)?s?$"#) {
            return .fullScreen(.next)
        }
        // "split with slack", "split screen with xcode", "split with the next full screen app"
        if let g = c.groups(#"^(?:split|share|divide)(?: the| my)?(?: screen| view| display)? with (?:the |my )?(.+)$"#) {
            if AskRegex.groups(#"^(?:next|other) full screen(?: window| app| application)?$"#, in: g[1]) != nil { return .split([], .columns) }
            let apps = AskWindowWords.apps(in: g[1])
            if apps.count == 1, let app = apps.first, app.split(separator: " ").count <= 4 {
                return .split([AskCommand.frontWindow, AskWindowWords.isFrontWindow(app) ? AskCommand.frontWindow : c.recase(app)], .columns)
            }
        }
        // "put chrome on the left and slack on the right"
        let placed = AskWindowWords.placements(in: c.s)
        if placed.count >= 2 {
            let rows = placed.allSatisfy { $0.side == .top || $0.side == .bottom }
            let ordered = placed.sorted { AskWindowWords.order($0.side) < AskWindowWords.order($1.side) }
            return .split(ordered.map { c.recase($0.app) }, rows ? .rows : .columns)
        }
        // "split safari and vs code", "safari and slack side by side", "stack mail and notes"
        if let g = c.groups(#"^(?:put |place |show |open )?(.+?) (?:side by side|next to each other|in split screen|in split view|split screen|split view)$"#) {
            let apps = AskWindowWords.apps(in: g[1])
            if apps.count >= 2 { return .split(apps.map(c.recase), .columns) }
        }
        if let g = c.groups(#"^(?:split|tile|arrange|divide)(?: the screen| my screen| screen)?(?: between| with| for| into| in)? (.+)$"#) {
            let apps = AskWindowWords.apps(in: g[1])
            if apps.count >= 2 { return .split(apps.map(c.recase), .columns) }
        }
        // "put xcode next to safari": Safari stays on the left, Xcode goes beside it.
        if let g = c.groups(#"^(?:put |place |move |show |open |snap )?(.+?) next to (.+)$"#) {
            let moving = AskWindowWords.clean(g[1]), staying = AskWindowWords.clean(g[2])
            let short = { (s: String) in !s.isEmpty && s.split(separator: " ").count <= 4 }
            if short(moving), short(staying), staying != "each other", !moving.contains(" and ") {
                let side = { (s: String) in AskWindowWords.isFrontWindow(s) ? AskCommand.frontWindow : c.recase(s) }
                return .split([side(staying), side(moving)], .columns)
            }
        }
        if let g = c.groups(#"^stack (.+)$"#) {
            let apps = AskWindowWords.apps(in: g[1])
            if apps.count >= 2 { return .split(apps.map(c.recase), .rows) }
        }
        if placed.count == 1, let only = placed.first {
            return AskWindowWords.isFrontWindow(only.app) ? .snap(only.side) : .snapApp(c.recase(only.app), only.side)
        }
        if let side = AskWindowWords.frontSnap(c) { return .snap(side) }
        return nil
    }

    // MARK: Apple's cloud model

    /// Apple's cloud model as people name it ("Apple's cloud model", "Apple Intelligence", "Private Cloud
    /// Compute", "Siri AI", "the Apple shortcut"), or its "Hoverbird Ask" shortcut.
    private static let cloudNames = #"\b(?:(?:the|a|an|my) )?(?:hoverbird ask(?: shortcut)?|shortcut for (?:apple(?:'s|s)? )?(?:intelligence|cloud model|cloud|ai|siri)|apple(?:'s|s)? (?:cloud model|cloud ai|cloud|intelligence cloud model|intelligence cloud|intelligence|ai|private cloud compute|private cloud|shortcut)|cloud model|private cloud compute|private cloud|pcc|siri ai|siri intelligence|cloud ai)(?: shortcut| model)?\b"#

    /// "Set up Apple's cloud model", "create the Apple shortcut", "connect Hoverbird to Apple Intelligence",
    /// "turn off Apple's cloud model", "is Apple's cloud model set up?". Only when that's the whole
    /// request: "ask Apple Intelligence who wrote Hamlet" is a question, "create a shortcut to open Slack"
    /// isn't about it.
    static func cloudModel(_ c: AskContext) -> AskCommand? {
        // The thing itself as one word: "set up apple's cloud model" → "set up CLOUD".
        let s = AskRegex.replace(cloudNames, in: c.s, with: "CLOUD")
        guard s != c.s else { return nil }
        func says(_ pattern: String) -> Bool { AskRegex.groups(pattern, in: s) != nil }
        let tail = #"(?: up| for me| for hoverbird| for questions| in hoverbird| with hoverbird| now| again| today)*$"#
        if says(#"^(?:is|are|has|have)(?: the| my)? CLOUD (?:been )?(?:set up|setup|ready|on|working|enabled|connected|added|installed|there|done)(?: yet| now)?$"#)
            || says(#"^(?:check|test)(?: if| whether)? CLOUD(?: is)?(?: set up| ready| working| on)?$"#)
            || says(#"^CLOUD status$"#) {
            return .cloudModel(.status)
        }
        if says(#"^(?:turn off|switch off|disable|stop using|do not use|stop sending questions to|stop asking)(?: the| my)? CLOUD"# + tail) {
            return .cloudModel(.off)
        }
        if says(#"^(?:set up|setup|set|create|make|add|install|connect|enable|turn on|switch on|start using|use|get|configure|activate|integrate|link|build)(?: up)?(?: me)?(?: the| my)? CLOUD"# + tail)
            || says(#"^(?:connect|link|integrate)(?: hoverbird| ask hoverbird)? (?:to|with) CLOUD"# + tail)
            || says(#"^CLOUD (?:set up|setup)$"#) {
            return .cloudModel(.setUp)
        }
        return nil
    }

    // MARK: Mic, pin, media, Apple shortcuts

    static func controls(_ c: AskContext) -> AskCommand? {
        if c.matches(#"^(?:mute|silence|turn off|switch off|disable)(?: my| the)? (?:mic|microphone)$"#) { return .mic(mute: true) }
        if c.matches(#"^(?:unmute(?: my| the)?(?: mic| microphone)?|(?:turn on|switch on|enable)(?: my| the)? (?:mic|microphone))$"#) { return .mic(mute: false) }
        if c.matches(#"^(?:toggle|switch)(?: my| the)? (?:mic|microphone)(?: mute)?$"#) { return .mic(mute: nil) }

        if c.matches(#"^(?:unpin|stop pinning|let go of)(?: the| hoverbird| the island| island)?$"#) { return .pin(false) }
        // Each word has one place, so no text can be split two ways: a repeated group here
        // (" the island" read as one or as two) backtracked exponentially on a long line.
        if c.matches(#"^(?:pin|keep open|keep)(?: the(?: hoverbird)?(?: island)?| hoverbird(?: island)?| island)(?: open)?$"#) || c.s == "pin" { return .pin(true) }

        if c.matches(#"^(?:play pause|toggle play|toggle playback|play or pause)$"#) { return .media(.toggle) }
        if c.matches(#"^(?:play|resume|continue|unpause)(?: the| my)?(?: music| song| video| track| media| playback| audio| it)?$"#) { return .media(.play) }
        if c.matches(#"^(?:pause|stop)(?: the| my)? (?:music|song|video|track|media|playback|audio|it)$"#) || c.s == "pause" { return .media(.pause) }
        if c.matches(#"^(?:(?:play )?(?:the )?next(?: song| track| video| 1| one)?|skip(?: this| the)?(?: song| track| video)?)$"#)
            || c.matches(#"^(?:switch to|go to|skip to|play) the next (?:song|track|video)$"#) { return .media(.next) }
        if c.matches(#"^(?:(?:play )?(?:the )?previous(?: song| track| video| 1| one)?|prev|go back a (?:song|track)|last (?:song|track))$"#)
            || c.matches(#"^(?:switch to|go to|go back to|play) the (?:previous|last) (?:song|track|video)$"#) { return .media(.previous) }

        if c.matches(#"^(?:report|send|submit)(?: it| that| this| the last one| the problem| a report| the request)?(?: to the developer| to hoverbird| to the developers)?$"#)
            || ["send a report", "send feedback", "report a problem", "report this problem"].contains(c.s) {
            return .report
        }

        if let g = c.groups(#"^(?:run|start|launch|do)(?: the| my)? shortcut (.+)$"#) ?? c.groups(#"^run(?: the| my)? (.+?)(?: shortcut)?$"#) {
            return .runShortcut(c.recase(g[1]))
        }
        return nil
    }

    // MARK: Settings

    static func settings(_ c: AskContext) -> AskCommand? {
        if c.matches(#"^(?:open |show |go to |take me to )?(?:the |my )?(?:hoverbird )?(?:settings|preferences|prefs)$"#) {
            return .openSettings(nil)
        }
        if let g = c.groups(#"^(?:open |show |go to |take me to )?(?:the |my |hoverbird )*(.+?) (?:settings|preferences|setting)$"#),
           let page = AskSettingsPages.id(for: g[1]) {
            return .openSettings(page)
        }
        if let g = c.groups(#"^(?:open |show |go to )?(?:hoverbird )?(?:settings|preferences) (?:for|of|on) (?:the )?(.+)$"#),
           let page = AskSettingsPages.id(for: g[1]) {
            return .openSettings(page)
        }
        return nil
    }

    // MARK: Questions answered in the island

    static func question(_ c: AskContext) -> AskCommand? {
        if c.hasAny(["what is enabled", "what is on", "what is turned on", "what is switched on", "what is active",
                     "what is disabled", "what is off", "what is not enabled", "what is turned off", "which shortcuts",
                     "what shortcuts", "keyboard shortcuts", "check shortcuts", "check my shortcuts", "check the shortcuts",
                     "enabled and disabled", "enabled and what is not", "which features", "what features",
                     "which settings are on", "what settings are on", "what is enabled and what is not"]) {
            return .ask(.whatsOn)
        }
        if c.hasAny(["how is my mac", "how is the mac", "how is my computer", "how is my laptop", "how is my macbook",
                     "how is my system", "mac health", "system health", "system status", "mac status", "resource usage",
                     "my resources", "system resources", "cpu usage", "memory usage", "ram usage", "battery drain",
                     "what is using", "what is eating", "what is hogging", "what is draining", "what is slowing",
                     "why is my mac", "why is the mac", "why is my laptop", "why is my computer", "is my mac hot",
                     "is my mac slow", "how hot", "mac temperature", "summarize my mac", "summarize the system",
                     "what is happening on my mac", "check my mac", "check the system", "monitor my mac"]) {
            return .ask(.macHealth)
        }
        if c.hasAny(["what did i miss", "what have i missed", "catch me up", "summarize my notifications",
                     "summarize notifications", "summarize the notifications", "summary of my notifications",
                     "notification summary", "notifications summary", "what is important", "anything important",
                     "any important", "what should i prioritize", "what should i check", "what should i look at",
                     "what should i not miss", "should not miss", "must not miss", "important notifications",
                     "priority notifications", "urgent notifications", "prioritize my notifications",
                     "what notifications", "which notifications", "what kind of notifications", "any notifications",
                     "new notifications", "unread notifications", "any updates", "what is new", "brief me", "my brief"]) {
            return .ask(.notificationsBrief)
        }
        let asking = ["last", "latest", "recent", "new", "newest", "summarize", "summary", "read", "check", "any",
                      "unread", "what", "who", "show", "did i get", "got"]
        if c.hasAny(["email", "emails", "mail", "mails", "gmail", "inbox", "outlook"]) && c.hasAny(asking) {
            return .ask(.lastEmail)
        }
        let messengers: [(words: [String], app: String)] = [
            (["whatsapp"], "whatsapp"), (["slack"], "slack"), (["sms", "imessage", "text messages", "texts"], "messages"),
            (["telegram"], "telegram"), (["teams"], "teams"), (["discord"], "discord"), (["signal"], "signal"),
        ]
        // "show slack" / "go to whatsapp" bring the app forward (apps rule); "check slack" reads its messages.
        if c.matches(#"^(?:show|open|switch to|go to|bring up|pull up|launch|quit|close)(?: the| my)? (?:slack|whatsapp|telegram|teams|discord|signal)(?: app)?$"#) {
            return nil
        }
        let app = messengers.first { c.hasAny($0.words) }?.app
        if (app != nil || c.hasAny(["message", "messages", "dm", "dms", "chats", "chat"])) && c.hasAny(asking) {
            return .ask(.lastMessages(app: app))
        }
        return nil
    }

    // MARK: Sections

    private static let sectionWords: [(words: Set<String>, section: AskSection)] = [
        (["notifications", "notification", "alerts", "alert", "banners", "notification centre"], .notifications),
        (["ai usage", "ai", "usage", "claude usage", "codex usage", "ai limits", "limits", "my limits", "tokens",
          "agents", "ai agents", "quota", "credits", "rate limit", "rate limits", "claude limits", "usage limits",
          "my ai usage", "ai usage section", "ai section"], .ai),
        (["timers", "timer", "stopwatch", "countdown"], .timers),
        (["notes", "note", "todo", "todo list", "tasks", "task list", "checklist", "my todo", "my notes"], .notes),
        (["clipboard", "clipboard history", "copied", "copies", "what i copied", "pasteboard", "copy history"], .clipboard),
        (["capture", "captures", "screenshots", "recordings", "screen recordings"], .capture),
        (["calendar", "schedule", "agenda", "meetings", "events", "my day", "today", "weather", "my schedule",
          "my calendar", "next meeting", "my next meeting", "the weather"], .calendar),
        (["wifi", "bluetooth", "network", "connectivity", "connections", "internet", "hotspot", "devices",
          "airpods", "headphones"], .connectivity),
        (["windows", "window manager", "window layout", "tiling", "window tiling"], .windows),
        (["shortcuts", "apple shortcuts", "siri shortcuts", "my shortcuts"], .shortcuts),
        (["monitor", "system monitor", "activity", "activity monitor", "cpu", "memory", "ram", "stats",
          "performance", "processes"], .monitor),
        (["shelf", "files", "tray", "dropped files", "file shelf", "downloads"], .shelf),
        (["home", "music", "now playing", "player", "media", "song", "the song", "video"], .home),
    ]

    static func sectionByWords(_ words: String) -> AskSection? {
        sectionWords.first { $0.words.contains(words) }?.section
    }

    static func navigation(_ c: AskContext) -> AskCommand? {
        var rest = c.s
        for pattern in [
            #"^(?:open|show|show me|go to|go back to|switch to|take me to|display|view|check|bring up|pull up|see|jump to|navigate to|go|let me see|i want to see|what is|what are|how is|how are|how much|tell me|give me)(?: the| my| our)? "#,
        ] {
            rest = AskRegex.replace(pattern, in: rest, with: "")
        }
        rest = AskRegex.replace(#" (?:tab|section|page|panel|view|screen|list|section please)$"#, in: rest, with: "")
        rest = rest.trimmingCharacters(in: .whitespaces)
        if let hit = sectionByWords(rest) { return .open(hit) }
        // "how much claude have i used", "how much is left on my plan"
        if c.hasAny(["how much claude", "how much codex", "how much ai", "how much is left", "how much have i used",
                     "my usage", "usage left", "limit left", "limits left"]) {
            return .open(.ai)
        }
        return nil
    }
}

extension AskParser {
    // MARK: Apps (open, quit, switch to)

    /// The section a name stands for ("notes", "my timers"), if any.
    static func section(named name: String) -> AskSection? {
        let rest = AskRegex.replace(#" (?:tab|section|page|panel|view|screen|list)$"#, in: AskWindowWords.clean(name.lowercased()), with: "")
        return sectionByWords(rest)
    }

    /// "open safari", "launch xcode", "open the notes app", "open apple notes", "quit spotify", "close
    /// safari", "force quit chrome", "quit all apps", "switch to xcode", "go to slack", "show whatsapp".
    /// Runs after the sections: "open notes", "open calendar", "switch to timers" stay Hoverbird's own
    /// (say "app", "Apple Notes" or "launch" for the app). "close", "close it" and "close hoverbird"
    /// close the island (dismiss, the first rule).
    static func apps(_ c: AskContext) -> AskCommand? {
        if c.matches(#"^(?:quit|close|exit)(?: all| every| all of)?(?: the| my)? (?:apps|applications|programs|open apps|running apps|open applications|other apps)$"#)
            || ["quit everything", "close everything", "quit all", "close all"].contains(c.s) {
            return .quitAllApps(confirmed: false)
        }
        if let g = c.groups(#"^(?:force quit|force close|force kill|kill)(?: the| my)? (.+)$"#), let app = appName(g[1]) {
            return .quitApp(c.recase(app), force: true, confirmed: false)
        }
        if let g = c.groups(#"^(?:quit|close|exit|terminate)(?: the| my)? (.+)$"#), let app = appName(g[1]) {
            return .quitApp(c.recase(app), force: false, confirmed: false)
        }
        if let g = c.groups(#"^(?:open|launch|open up|fire up|start up)(?: the| my| up)? (.+)$"#), let app = appName(g[1]) {
            return .openApp(c.recase(app))
        }
        if let g = c.groups(#"^(?:switch to|go to|go back to|show me|show|bring up|pull up|jump to|focus on|focus|activate|take me to|bring)(?: the| my)? (.+?)(?: to the front| forward| to front| up)?$"#),
           let app = appName(g[1]) {
            return .switchApp(c.recase(app))
        }
        return nil
    }

    /// An app's name from the words after "open", "quit"… ("the safari app" → "safari"); nil when it
    /// can't be one: the front window, a website, a new tab, more than four words.
    static func appName(_ phrase: String) -> String? {
        let name = AskWindowWords.clean(phrase)
        guard !name.isEmpty, name.split(separator: " ").count <= 4, !AskWindowWords.isFrontWindow(name) else { return nil }
        guard !name.contains("http"), !name.contains("www"), !name.contains(".com"), !name.hasPrefix("new ") else { return nil }
        let notApps: Set<String> = ["it", "this", "that", "them", "everything", "all", "window", "windows", "tab", "tabs",
                                    "new tab", "new window", "door", "the door", "lid", "the lid", "app", "apps", "one", "1"]
        // "the last notification", "unread messages": Hoverbird's notifications ("open messages" is the app).
        let notificationWords: Set<String> = ["notification", "notifications", "message", "messages", "alert", "alerts",
                                              "unread", "email", "emails", "texts", "otp", "otps"]
        let words = name.split(separator: " ").map(String.init)
        if words.count > 1, words.contains(where: notificationWords.contains) { return nil }
        // "the next one", "the previous song": a step, not an app.
        if AskRegex.groups(#"^(?:next|previous|prev|last|other|first)(?: 1| one| song| track| video| app| window| space| desktop| tab)?$"#, in: name) != nil { return nil }
        return notApps.contains(name) ? nil : name
    }
}

// MARK: - Window words

enum AskWindowWords {
    struct Placement: Equatable { let app: String; let side: AskSnap }

    static func order(_ side: AskSnap) -> Int {
        switch side {
        case .left, .top, .leftThird: return 0
        case .centerThird, .center: return 1
        case .right, .bottom, .rightThird: return 2
        case .fill: return 3
        }
    }

    /// "<app> on the left (and|end|,) <app> on the right" → each app with its side.
    static func placements(in s: String) -> [Placement] {
        let side = #"(left|right|top|bottom|upper|lower)"#
        let pattern = #"(?:^|\band\b|\bend\b|,|\bthen\b)\s*(?:put |place |move |snap |show |open |keep )?(?:the |my )?([a-z0-9][a-z0-9 .]*?) (?:on|to|at|in)(?: the)? "# + side + #"(?: half| side| part)?(?=\s|$)"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        var result: [Placement] = []
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let app = clean(ns.substring(with: m.range(at: 1)))
            let word = ns.substring(with: m.range(at: 2))
            guard !app.isEmpty, let side = sideFor(word),
                  !["what", "who", "how", "is", "are", "which", "where", "why", "whats"].contains(app.split(separator: " ").first.map(String.init) ?? "")
            else { continue }
            result.append(Placement(app: app, side: side))
        }
        return result
    }

    private static func sideFor(_ word: String) -> AskSnap? {
        switch word {
        case "left": return .left
        case "right": return .right
        case "top", "upper": return .top
        case "bottom", "lower": return .bottom
        default: return nil
        }
    }

    /// "safari, vs code and slack" → ["safari", "vs code", "slack"].
    static func apps(in text: String) -> [String] {
        let parts = AskRegex.split(#"\s*(?:,|\band\b|\bend\b|&|\bwith\b|\bplus\b|\bnext to\b)\s*"#, text)
        return parts.map(clean).filter { !$0.isEmpty }
    }

    static func clean(_ phrase: String) -> String {
        var p = phrase.trimmingCharacters(in: .whitespaces)
        p = AskRegex.replace(#"^(?:the|my|a|an) "#, in: p, with: "")
        p = AskRegex.replace(#" (?:window|windows|app|application)$"#, in: p, with: "")
        return p.trimmingCharacters(in: .whitespaces)
    }

    static func isFrontWindow(_ app: String) -> Bool {
        ["it", "this", "that", "this window", "window", "the window", "current window", "this app", "the app",
         "front window", "my window", "this one", "the current window"].contains(app)
    }

    /// Words that move the front window: "snap left", "move it to the right half", "maximize", "left third".
    static func frontSnap(_ c: AskContext) -> AskSnap? {
        if let g = c.groups(#"\b(left|center|centre|middle|right) third\b"#) {
            switch g[1] {
            case "left": return .leftThird
            case "right": return .rightThird
            default: return .centerThird
            }
        }
        if c.matches(#"^(?:maximi[sz]e|fill|fill the screen|make it full|make it fill|(?:make|let) (?:it|this|that|the window|this window|my window|the app|this app) (?:full screen|fullscreen|bigger|fill the screen|fill the display|fill up the screen|full|take the whole screen|take up the whole screen)|(?:make |go )?full ?screen|fill screen|full)(?: it| this| the window| window| this window)?$"#) {
            return .fill
        }
        if c.matches(#"^(?:cent(?:er|re)|middle)(?: it| this| the window| window| this window)?$"#) { return .center }
        if let g = c.groups(#"^(?:snap|move|put|send|push|place|throw|tile|make)?(?: it| this| that| the window| this window| the current window| my window| window| the app| this app)?(?: to| on| into| at)?(?: the)? (left|right|top|bottom|upper|lower)(?: half| side| part)?$"#),
           let side = sideFor(g[1]) {
            return side
        }
        return nil
    }
}

// MARK: - Durations

enum AskDurations {
    private static let unit = #"(hours|hour|hrs|hr|h|minutes|minute|mins|min|m|seconds|second|secs|sec|s)"#

    /// Every "<number> <unit>" (and "m:ss" / "h:mm:ss") in the text added up, in seconds;
    /// nil when there's none or the total isn't between 1 second and 24 hours.
    static func seconds(in s: String) -> Int? {
        var total = 0.0
        var found = false
        if let re = try? NSRegularExpression(pattern: #"(\d+(?:\.\d+)?) ?"# + unit + #"(?=\s|$)"#) {
            let ns = s as NSString
            for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                guard let value = Double(ns.substring(with: m.range(at: 1))) else { continue }
                switch ns.substring(with: m.range(at: 2)) {
                case "hours", "hour", "hrs", "hr", "h": total += value * 3600
                case "minutes", "minute", "mins", "min", "m": total += value * 60
                default: total += value
                }
                found = true
            }
        }
        if !found, let g = AskRegex.groups(#"\b(\d{1,2}):(\d{2})(?::(\d{2}))?\b"#, in: s) {
            let a = Double(g[1]) ?? 0, b = Double(g[2]) ?? 0
            if g[3].isEmpty {
                total = a * 60 + b // m:ss
            } else {
                total = a * 3600 + b * 60 + (Double(g[3]) ?? 0)
            }
            found = true
        }
        guard found else { return nil }
        let seconds = Int(total.rounded())
        return (1...(24 * 3600)).contains(seconds) ? seconds : nil
    }

    /// "until 5 pm" / "till 17:30" → minutes from now (the next such time), nil if none said.
    static func minutesUntil(in s: String, now: Date, calendar: Calendar) -> Int? {
        guard let g = AskRegex.groups(#"\b(?:until|till|til|to) (\d{1,2})(?::(\d{2}))? ?(am|pm|a m|p m)?\b"#, in: s),
              var hour = Int(g[1]) else { return nil }
        let minute = Int(g[2]) ?? 0
        let meridiem = g[3].replacingOccurrences(of: " ", with: "")
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        if meridiem == "pm", hour < 12 { hour += 12 }
        if meridiem == "am", hour == 12 { hour = 0 }
        var parts = calendar.dateComponents([.year, .month, .day], from: now)
        parts.hour = hour
        parts.minute = minute
        guard var target = calendar.date(from: parts) else { return nil }
        // "until 5" with no am/pm at 2 pm means 5 pm.
        if meridiem.isEmpty, hour < 12, target <= now, let later = calendar.date(byAdding: .hour, value: 12, to: target), later > now {
            target = later
        }
        while target <= now { target = calendar.date(byAdding: .day, value: 1, to: target) ?? target.addingTimeInterval(86_400) }
        return max(1, Int((target.timeIntervalSince(now) / 60).rounded(.up)))
    }
}

// MARK: - The prepared text

struct AskContext {
    /// Prepared: lower case, digits, no punctuation or polite openers.
    let s: String
    /// As said or typed (for the words of a note or to-do, with their capitals).
    let original: String
    let now: Date
    let calendar: Calendar

    func has(_ phrase: String) -> Bool { " \(s) ".contains(" \(phrase) ") }
    func hasAny(_ phrases: [String]) -> Bool { phrases.contains(where: has) }
    func matches(_ pattern: String) -> Bool { AskRegex.groups(pattern, in: s) != nil }
    func groups(_ pattern: String) -> [String]? { AskRegex.groups(pattern, in: s) }

    /// The same words as `phrase` with their capitals from the original text, when they can be found
    /// there ("call ravi" → "call Ravi"); otherwise `phrase` as it is.
    func recase(_ phrase: String) -> String {
        let plain = AskWords.clean(original, lowercase: false)
        guard !phrase.isEmpty, let range = plain.range(of: phrase, options: [.caseInsensitive]) else { return phrase }
        return String(plain[range])
    }
}

enum AskRegex {
    /// Capture groups of the first match (index 0 = the whole match; unmatched groups are "").
    static func groups(_ pattern: String, in s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
    }

    static func replace(_ pattern: String, in s: String, with template: String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return s }
        return re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: template)
    }

    static func split(_ pattern: String, _ s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [s] }
        let ns = s as NSString
        var parts: [String] = []
        var start = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            parts.append(ns.substring(with: NSRange(location: start, length: m.range.location - start)))
            start = m.range.location + m.range.length
        }
        parts.append(ns.substring(from: start))
        return parts
    }
}

// MARK: - Normalizing words

enum AskWords {
    static func prepare(_ raw: String) -> String {
        var s = clean(raw, lowercase: true)
        s = replacing(s, contractions)
        s = replacing(s, spellings)
        s = replacing(s, mishearings)
        s = numbersToDigits(s)
        s = replacing(s, durationWords)
        s = halves(s)
        s = withoutFillers(s)
        return s
    }

    /// Punctuation becomes spaces (except "1.5" and "10:30"), quotes and dashes are unified,
    /// spaces are collapsed.
    static func clean(_ raw: String, lowercase: Bool) -> String {
        let chars = Array(lowercase ? raw.lowercased() : raw)
        var out = ""
        out.reserveCapacity(chars.count)
        for (i, ch) in chars.enumerated() {
            switch ch {
            case "’", "‘", "`", "´": out.append("'")
            case ".", ":":
                let between = i > 0 && chars[i - 1].isNumber && i + 1 < chars.count && chars[i + 1].isNumber
                out.append(between ? ch : " ")
            case "&": out.append(" and ")
            case "-", "–", "—", "_", "/", "\\", ",", "!", "?", ";", "\"", "(", ")", "[", "]", "{", "}", "“", "”", "…", "*", "#", "~", "<", ">", "|", "+", "=":
                out.append(" ")
            default:
                out.append(ch.isNewline ? " " : ch)
            }
        }
        // Apostrophes only inside words ("what's"), never alone.
        let words = out.split(whereSeparator: \.isWhitespace).map { w -> Substring in
            var w = w
            while w.first == "'" { w = w.dropFirst() }
            while w.last == "'" { w = w.dropLast() }
            return w
        }
        return words.filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static let contractions: [(String, String)] = [
        ("what's", "what is"), ("whats", "what is"), ("how's", "how is"), ("it's", "it is"), ("that's", "that is"),
        ("there's", "there is"), ("who's", "who is"), ("where's", "where is"), ("when's", "when is"),
        ("don't", "do not"), ("dont", "do not"), ("doesn't", "does not"), ("didn't", "did not"), ("can't", "cannot"),
        ("cant", "cannot"), ("won't", "will not"), ("i'm", "i am"), ("let's", "let us"), ("i'd", "i would"),
        ("i'll", "i will"), ("you're", "you are"), ("what're", "what are"), ("isn't", "is not"), ("aren't", "are not"),
        ("shouldn't", "should not"), ("i've", "i have"), ("wasn't", "was not"), ("haven't", "have not"),
        ("todo's", "todo"), ("to do's", "todo"), ("mac's", "mac"),
    ]

    private static let spellings: [(String, String)] = [
        ("summarise", "summarize"), ("summarised", "summarized"), ("summarising", "summarizing"),
        ("prioritise", "prioritize"), ("prioritised", "prioritized"), ("organise", "organize"), ("colour", "color"),
        ("centre", "center"), ("maximise", "maximize"), ("minimise", "minimize"), ("favourite", "favorite"),
        ("labelled", "labeled"),
    ]

    /// What Apple's recognizer writes for words Hoverbird needs (measured 2026-12-16), and spoken
    /// spellings of names.
    private static let mishearings: [(String, String)] = [
        ("eye usage", "ai usage"), ("a i", "ai"), ("ai's", "ai"), ("ay eye", "ai"), ("a eye", "ai"),
        ("versus code", "vs code"), ("visual studio code", "vs code"), ("v s code", "vs code"), ("vscode", "vs code"),
        ("wi fi", "wifi"), ("why fi", "wifi"),
        ("screen shot", "screenshot"), ("screen shots", "screenshots"), ("screengrab", "screen grab"),
        ("hover bird", "hoverbird"), ("hoverboard", "hoverbird"), ("over bird", "hoverbird"),
        ("stop watch", "stopwatch"), ("count down", "countdown"),
        ("to do list", "todo list"), ("to do lists", "todo list"), ("todo lists", "todo list"),
        ("to dos", "todo"), ("todos", "todo"), ("my to do", "my todo"), ("the to do", "the todo"),
        ("a to do", "a todo"), ("new to do", "new todo"), ("to do item", "todo item"),
        ("whats app", "whatsapp"), ("what is app message", "whatsapp message"),
        ("what is app messages", "whatsapp messages"), ("check what is app", "check whatsapp"),
        ("open what is app", "open whatsapp"), ("on what is app", "on whatsapp"), ("from what is app", "from whatsapp"),
        ("in what is app", "in whatsapp"), ("g mail", "gmail"), ("e mail", "email"),
        ("e mails", "emails"), ("notification center", "notifications"), ("i message", "imessage"),
        ("fullscreen", "full screen"), ("chat gpt", "chatgpt"),
        ("coffee mode", "coffee"), ("caffeine mode", "caffeine"), ("awake mode", "awake"),
        ("what is app", "whatsapp"), ("x code", "xcode"), ("ex code", "xcode"), ("you tube", "youtube"),
        ("spot if i", "spotify"), ("spotify's", "spotify"), ("face time", "facetime"), ("eye term", "iterm"),
        ("i term", "iterm"), ("text edit", "textedit"), ("self e", "selfie"), ("selfy", "selfie"), ("web cam", "webcam"),
    ]

    private static let durationWords: [(String, String)] = [
        ("half 1 hour", "30 minutes"), ("half an hour", "30 minutes"), ("half a hour", "30 minutes"), ("half hour", "30 minutes"),
        ("1 hour and a half", "90 minutes"), ("1 and a half hours", "90 minutes"), ("1 and a half hour", "90 minutes"),
        ("a quarter of 1 hour", "15 minutes"), ("quarter of 1 hour", "15 minutes"), ("quarter hour", "15 minutes"),
        ("a couple of", "2"), ("couple of", "2"), ("a couple", "2"),
        ("1 and a half minutes", "90 seconds"), ("1 minute and a half", "90 seconds"),
    ]

    /// "2 and a half hours" → "150 minutes", "3 and a half minutes" → "210 seconds".
    private static func halves(_ s: String) -> String {
        var out = s
        if let g = AskRegex.groups(#"\b(\d+) and a half (?:hours|hour|hrs|hr)\b"#, in: out), let n = Int(g[1]) {
            out = out.replacingOccurrences(of: g[0], with: "\(n * 60 + 30) minutes")
        }
        if let g = AskRegex.groups(#"\b(\d+) (?:hours|hour) and a half\b"#, in: out), let n = Int(g[1]) {
            out = out.replacingOccurrences(of: g[0], with: "\(n * 60 + 30) minutes")
        }
        if let g = AskRegex.groups(#"\b(\d+) and a half (?:minutes|minute|mins|min)\b"#, in: out), let n = Int(g[1]) {
            out = out.replacingOccurrences(of: g[0], with: "\(n * 60 + 30) seconds")
        }
        return out
    }

    /// Whole-phrase replacements, longest first so "to do list" wins over "to do".
    private static func replacing(_ s: String, _ pairs: [(String, String)]) -> String {
        var padded = " \(s) "
        for (from, to) in pairs.sorted(by: { $0.0.count > $1.0.count }) {
            let needle = " \(from) "
            while let range = padded.range(of: needle) {
                padded.replaceSubrange(range, with: " \(to) ")
            }
        }
        return padded.trimmingCharacters(in: .whitespaces)
    }

    private static let units: [String: Int] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
        "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
        "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
    ]
    private static let tens: [String: Int] = [
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]
    private static let unitWords: Set<String> = ["hour", "hours", "minute", "minutes", "second", "seconds", "min",
                                                 "mins", "hr", "hrs", "sec", "secs"]

    /// "twenty five minutes" → "25 minutes", "an hour" → "1 hour", "one hundred" → "100".
    static func numbersToDigits(_ s: String) -> String {
        let words = s.split(separator: " ").map(String.init)
        var out: [String] = []
        var i = 0
        func value(at j: Int) -> (Int, Int)? { // (value, words used)
            guard j < words.count else { return nil }
            if let t = tens[words[j]] {
                if j + 1 < words.count, let u = units[words[j + 1]], (1...9).contains(u) { return (t + u, 2) }
                return (t, 1)
            }
            if let u = units[words[j]] { return (u, 1) }
            return nil
        }
        while i < words.count {
            let w = words[i]
            if (w == "a" || w == "an"), i + 1 < words.count, unitWords.contains(words[i + 1]) {
                out.append("1")
                i += 1
                continue
            }
            if (w == "a" || w == "one"), i + 1 < words.count, words[i + 1] == "hundred" {
                out.append("100")
                i += 2
                continue
            }
            if let (v, used) = value(at: i) {
                var total = v
                var step = used
                if i + step < words.count, words[i + step] == "hundred" {
                    total *= 100
                    step += 1
                    if i + step < words.count, words[i + step] == "and", let (rest, n) = value(at: i + step + 1) {
                        total += rest
                        step += 1 + n
                    } else if let (rest, n) = value(at: i + step) {
                        total += rest
                        step += n
                    }
                }
                out.append(String(total))
                i += step
                continue
            }
            out.append(w)
            i += 1
        }
        return out.joined(separator: " ")
    }

    private static let openers: [String] = [
        "hey hoverbird", "hi hoverbird", "ok hoverbird", "okay hoverbird", "hello hoverbird", "hoverbird",
        "could you please", "can you please", "would you please", "will you please", "could you", "can you",
        "would you", "will you", "i want you to", "i would like you to", "i need you to", "i want to",
        "i would like to", "i need to", "i wanna", "please", "go ahead and", "quickly", "just", "now", "so", "um",
        "uh", "hmm", "and", "then", "also", "hey", "hi", "hello", "okay", "ok", "alright", "right", "yeah", "yes",
        "kindly", "pls",
    ]
    private static let closers: [String] = [
        "please", "for me", "right now", "now", "thanks", "thank you", "hoverbird", "quickly", "asap", "pls",
        "if you can", "okay", "ok",
    ]

    /// Polite openers and closers off ("hey hoverbird can you please … thanks").
    static func withoutFillers(_ s: String) -> String {
        var t = s
        var changed = true
        while changed && !t.isEmpty {
            changed = false
            for opener in openers where t == opener || t.hasPrefix(opener + " ") {
                // Keep a lone "now"/"so" etc. if it's the whole request (nothing would be left).
                guard t != opener else { break }
                t = String(t.dropFirst(opener.count + 1))
                changed = true
                break
            }
            for closer in closers where t.hasSuffix(" " + closer) {
                t = String(t.dropLast(closer.count + 1))
                changed = true
                break
            }
        }
        return t.trimmingCharacters(in: .whitespaces)
    }
}
