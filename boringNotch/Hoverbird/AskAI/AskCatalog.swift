//
//  AskCatalog.swift
//  Hoverbird · Ask Hoverbird
//
//  Example requests: the hints in the Ask field while you type, and what the island offers
//  when it didn't understand. Every example must parse (AskParserTests checks), so a suggestion
//  always does exactly what it says.
//

import Foundation

struct AskExample: Identifiable, Hashable, Sendable {
    var id: String { phrase }
    let phrase: String
    let symbol: String
    /// Extra words it should be found by ("caffeine" finds "Enable coffee").
    var keywords: [String] = []
}

enum AskCatalog {
    static let examples: [AskExample] = [
        AskExample(phrase: "Show notifications", symbol: "bell", keywords: ["alerts"]),
        AskExample(phrase: "What did I miss?", symbol: "bell.badge", keywords: ["important", "priority", "notifications", "brief"]),
        AskExample(phrase: "Latest email", symbol: "envelope", keywords: ["mail", "gmail", "summarize", "last"]),
        AskExample(phrase: "Latest messages", symbol: "message", keywords: ["whatsapp", "slack", "sms", "texts", "summarize", "last"]),
        AskExample(phrase: "Latest WhatsApp messages", symbol: "message", keywords: ["chat"]),
        AskExample(phrase: "Start a timer for 10 minutes", symbol: "timer", keywords: ["countdown", "remind"]),
        AskExample(phrase: "Start a stopwatch", symbol: "stopwatch"),
        AskExample(phrase: "Cancel the timer", symbol: "xmark.circle", keywords: ["stop"]),
        AskExample(phrase: "Pause the timer", symbol: "pause.circle", keywords: ["resume"]),
        AskExample(phrase: "Keep a note of call the bank tomorrow", symbol: "note.text", keywords: ["remember", "write"]),
        AskExample(phrase: "Add buy milk to my to-dos", symbol: "checklist", keywords: ["todo", "task", "list"]),
        AskExample(phrase: "Enable coffee", symbol: "cup.and.saucer", keywords: ["caffeine", "awake", "amphetamine", "sleep"]),
        AskExample(phrase: "Keep my Mac awake for 2 hours", symbol: "cup.and.saucer", keywords: ["coffee", "caffeine"]),
        AskExample(phrase: "Let my Mac sleep", symbol: "moon.zzz", keywords: ["coffee off", "awake off", "disable"]),
        AskExample(phrase: "Take a screenshot of an area", symbol: "camera.viewfinder", keywords: ["capture", "selection", "snip"]),
        AskExample(phrase: "Take a screenshot of this window", symbol: "macwindow", keywords: ["capture"]),
        AskExample(phrase: "Take a screenshot of the full screen", symbol: "rectangle.dashed", keywords: ["capture", "whole"]),
        AskExample(phrase: "Copy a screenshot of an area", symbol: "doc.on.clipboard", keywords: ["clipboard", "capture"]),
        AskExample(phrase: "Record the full screen", symbol: "record.circle", keywords: ["video", "screen recording"]),
        AskExample(phrase: "Record an area", symbol: "rectangle.dashed.badge.record", keywords: ["video", "selection"]),
        AskExample(phrase: "Stop recording", symbol: "stop.circle"),
        AskExample(phrase: "Copy text from the screen", symbol: "text.viewfinder", keywords: ["ocr", "read"]),
        AskExample(phrase: "Pick a colour", symbol: "eyedropper", keywords: ["color", "colour picker"]),
        AskExample(phrase: "Put this window on the left", symbol: "rectangle.lefthalf.filled", keywords: ["snap", "half"]),
        AskExample(phrase: "Put this window on the right", symbol: "rectangle.righthalf.filled", keywords: ["snap", "half"]),
        AskExample(phrase: "Make this window fill the screen", symbol: "rectangle.inset.filled", keywords: ["maximize", "full"]),
        AskExample(phrase: "Put Safari on the left and Notes on the right", symbol: "rectangle.split.2x1", keywords: ["split", "side by side"]),
        AskExample(phrase: "Split Safari and Notes", symbol: "rectangle.split.2x1", keywords: ["side by side", "arrange"]),
        AskExample(phrase: "Arrange all windows", symbol: "square.grid.2x2", keywords: ["tile", "grid", "organize"]),
        AskExample(phrase: "Put this window back", symbol: "arrow.uturn.backward", keywords: ["restore", "undo"]),
        AskExample(phrase: "Split screen", symbol: "rectangle.split.2x1", keywords: ["side by side", "full screen", "tile"]),
        AskExample(phrase: "Put Xcode next to Safari", symbol: "rectangle.split.2x1", keywords: ["split", "side by side", "beside"]),
        AskExample(phrase: "Open Safari", symbol: "app.badge", keywords: ["launch", "app", "start", "run"]),
        AskExample(phrase: "Quit Calculator", symbol: "xmark.app", keywords: ["close", "app", "exit"]),
        AskExample(phrase: "Switch to Xcode", symbol: "macwindow.on.rectangle", keywords: ["go", "app", "show", "front"]),
        AskExample(phrase: "Next full-screen app", symbol: "arrow.right.square", keywords: ["space", "desktop", "switch", "mission control"]),
        AskExample(phrase: "Take a picture", symbol: "camera", keywords: ["photo", "selfie", "camera", "webcam"]),
        AskExample(phrase: "Record a 10 second video", symbol: "video", keywords: ["camera", "webcam", "selfie", "clip"]),
        AskExample(phrase: "Turn on the camera mirror", symbol: "web.camera", keywords: ["webcam", "face", "preview"]),
        AskExample(phrase: "What's my AI usage?", symbol: "sparkle", keywords: ["claude", "codex", "limits", "tokens"]),
        AskExample(phrase: "What's on?", symbol: "switch.2", keywords: ["enabled", "disabled", "features", "status"]),
        AskExample(phrase: "Which keyboard shortcuts are set?", symbol: "keyboard", keywords: ["hotkeys", "enabled"]),
        AskExample(phrase: "How's my Mac?", symbol: "gauge.with.dots.needle.67percent", keywords: ["cpu", "memory", "battery", "resources", "slow", "hot"]),
        AskExample(phrase: "Mute the mic", symbol: "mic.slash", keywords: ["microphone", "unmute"]),
        AskExample(phrase: "Pause the music", symbol: "pause", keywords: ["play", "song", "media"]),
        AskExample(phrase: "Next song", symbol: "forward", keywords: ["skip", "track", "music"]),
        AskExample(phrase: "Pin the island", symbol: "pin", keywords: ["keep open"]),
        AskExample(phrase: "Open clipboard", symbol: "doc.on.clipboard", keywords: ["copied", "history"]),
        AskExample(phrase: "Open notes", symbol: "note.text", keywords: ["todos"]),
        AskExample(phrase: "Open shelf", symbol: "tray", keywords: ["files"]),
        AskExample(phrase: "Open monitor", symbol: "gauge.with.dots.needle.67percent", keywords: ["cpu", "activity"]),
        AskExample(phrase: "Open calendar", symbol: "calendar", keywords: ["meetings", "events"]),
        AskExample(phrase: "Open shortcuts settings", symbol: "gearshape", keywords: ["preferences", "keyboard"]),
        AskExample(phrase: "Set up Apple's cloud model", symbol: "icloud.and.arrow.down",
                   keywords: ["apple intelligence", "siri", "shortcut", "cloud", "private", "pcc", "create"]),
        AskExample(phrase: "Report that", symbol: "paperplane", keywords: ["feedback", "bug", "developer", "send", "can't"]),
    ]

    /// Shown when the island didn't understand, and in the empty Ask field.
    static let starters = ["What did I miss?", "Start a timer for 10 minutes", "Enable coffee", "How's my Mac?"]

    /// Examples that match what's typed so far: every typed word starts a word of the phrase or its
    /// keywords (so "tim 10" finds the timer). Best first.
    static func matches(_ typed: String, limit: Int = 5) -> [AskExample] {
        let words = Self.words(typed)
        guard !words.isEmpty else { return starters.compactMap { phrase in examples.first { $0.phrase == phrase } } }
        var scored: [(AskExample, Int)] = []
        for (index, example) in examples.enumerated() {
            let phraseWords = Self.words(example.phrase)
            let keywordWords = example.keywords.flatMap(Self.words)
            var score = 0
            var all = true
            for word in words {
                if phraseWords.contains(where: { $0.hasPrefix(word) }) { score += 3 }
                else if keywordWords.contains(where: { $0.hasPrefix(word) }) { score += 1 }
                else { all = false; break }
            }
            if all { scored.append((example, score * 100 - index)) }
        }
        return scored.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
    }

    private static let littleWords: Set<String> = [
        "the", "and", "for", "you", "can", "with", "this", "that", "what", "whats", "are", "was", "how", "from",
        "please", "about", "into", "its", "have", "has", "will", "would", "could", "should", "some", "any", "our",
        "their", "them", "then", "than", "there", "here", "who", "why", "when", "where", "which", "does", "did", "not",
        "but", "hey", "all", "out", "too", "very", "just", "your", "yours", "mine", "let", "get",
    ]

    private static func words(_ text: String) -> [String] {
        AskWords.clean(text, lowercase: true).split(separator: " ").map(String.init)
    }

    /// Commands for the examples closest to `text` (for "not sure what you meant").
    static func suggestions(for text: String, limit: Int = 3) -> [AskCommand] {
        var found = matches(text, limit: limit)
        if found.isEmpty {
            // Loosen: any one word in common (not a little word like "the": "frobnicate the zorkmid" isn't about timers).
            let words = Set(Self.words(text).filter { $0.count > 2 && !Self.littleWords.contains($0) })
            found = examples.filter { example in
                let all = Self.words(example.phrase + " " + example.keywords.joined(separator: " "))
                return all.contains(where: words.contains)
            }
        }
        if found.isEmpty { found = starters.compactMap { phrase in examples.first { $0.phrase == phrase } } }
        var commands: [AskCommand] = []
        for example in found {
            if let command = AskParser.parse(example.phrase), !commands.contains(command) { commands.append(command) }
            if commands.count == limit { break }
        }
        return commands
    }
}
