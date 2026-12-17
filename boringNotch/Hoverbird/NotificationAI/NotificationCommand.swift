//
//  NotificationCommand.swift
//  Hoverbird · AI in Notifications
//
//  What a spoken or typed request about notifications means: the job (summarize, explain, prioritize,
//  read one by one, mark read/unread, delete, open…) and which notifications (all, unread, important,
//  from someone, the first / last / middle one…). Rules, so it's instant and works without the AI model;
//  anything else becomes a question the on-device model answers from the notifications.
//  Pure and tested. Ask Hoverbird uses the same parser (`NotificationIntent`).
//

import Foundation

enum NotificationVerb: String, Equatable {
    case summarize, explain, prioritize, show, markRead, markUnread, delete, open, next, previous, count, ask
}

/// Which notifications. `filters` narrow the list (several `.from` names mean any of them);
/// `position` then picks one.
struct NotificationPick: Equatable {
    enum Filter: Equatable {
        case unread, read, important
        case from(String) // a person, an app, or a word in the message
        case kind(String) // a priority reason: "Code", "Offer", "Call"… ("delete the offers")
    }
    enum Position: Equatable {
        case first, last, middle, newest, oldest
        case number(Int) // 1-based, as listed
        case current     // the one you're looking at
    }
    var filters: [Filter] = []
    var position: Position?

    static let all = NotificationPick()

    var isEverything: Bool { filters.isEmpty && position == nil }

    var names: [String] { filters.compactMap { if case .from(let name) = $0 { return name } else { return nil } } }

    /// "unread from Alex", "the last important"… for headings and "No … notifications".
    var phrase: String {
        var words: [String] = []
        for filter in filters {
            switch filter {
            case .unread: words.append("unread")
            case .read: words.append("read")
            case .important: words.append("important")
            case .kind(let kind): words.append(kind.lowercased())
            case .from: break
            }
        }
        var text = words.joined(separator: " ")
        if !names.isEmpty {
            let who = names.map(NotificationIntent.titleCased).joined(separator: " or ")
            text += (text.isEmpty ? "" : " ") + "from \(who)"
        }
        func with(_ lead: String) -> String { lead + (text.isEmpty ? "" : " " + text) }
        switch position {
        case .first?: return with("the first")
        case .last?: return with("the last")
        case .middle?: return with("the middle")
        case .newest?: return with("the newest")
        case .oldest?: return with("the oldest")
        case .number(let n)?: return with("number \(n)")
        case .current?: return "this one"
        case nil: return text
        }
    }

    /// The notifications this pick means, in list order (newest first, as the island shows them).
    func resolve(in notes: [MirroredNotification], currentID: UUID? = nil,
                 important: (MirroredNotification) -> Bool = { NotificationPriority.rate($0).level == .high }) -> [MirroredNotification] {
        var list = notes
        if !names.isEmpty {
            let wanted = Set(names.flatMap { name in Self.matching(name, in: notes).map(\.id) })
            list = list.filter { wanted.contains($0.id) }
        }
        for filter in filters {
            switch filter {
            case .unread: list = list.filter { !$0.isRead }
            case .read: list = list.filter(\.isRead)
            case .important: list = list.filter(important)
            case .kind(let kind): list = list.filter { NotificationPriority.rate($0).reason == kind }
            case .from: break
            }
        }
        guard let position else { return list }
        if position == .current { return list.filter { $0.id == currentID } }
        guard !list.isEmpty else { return [] }
        switch position {
        case .first: return [list[0]]
        case .last: return [list[list.count - 1]]
        case .middle: return [list[(list.count - 1) / 2]]
        case .newest: return list.max { $0.date < $1.date }.map { [$0] } ?? []
        case .oldest: return list.min { $0.date < $1.date }.map { [$0] } ?? []
        case .number(let n): return list.indices.contains(n - 1) ? [list[n - 1]] : []
        case .current: return []
        }
    }

    /// Notifications from `name`: by app or sender (the title) first; if none, the ones that mention it.
    static func matching(_ name: String, in notes: [MirroredNotification]) -> [MirroredNotification] {
        let bySender = notes.filter { NotificationIntent.contains($0.appName, word: name) || NotificationIntent.contains($0.title, word: name) }
        if !bySender.isEmpty { return bySender }
        return notes.filter { NotificationIntent.contains($0.body, word: name) }
    }
}

struct NotificationCommand: Equatable {
    var verb: NotificationVerb
    var pick: NotificationPick = .all
    /// `.show`: go through them one at a time ("read them one by one") instead of a list.
    var oneByOne = false
    /// Say it out loud ("read it aloud").
    var aloud = false
    /// For `.ask`: the question as said.
    var question: String = ""
    /// It reaches past one notification ("all", "them", "these messages", "one by one"), so it leaves the
    /// notification the ✨ was opened from.
    var wide = false
    /// It points at one notification ("is this important?", "how urgent is it").
    var aboutThis = false
}

enum NotificationIntent {
    /// Turns what you said or typed into a command. `known`: app and sender names in your notifications
    /// right now, so "summarize Alex" or "delete WhatsApp" find them without "from".
    static func parse(_ raw: String, known: [String] = []) -> NotificationCommand {
        let said = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = normalized(said)
        let words = text.split(separator: " ").map(String.init)
        let wordSet = Set(words)
        func has(_ phrase: String) -> Bool { contains(text, word: phrase) }
        func any(_ phrases: [String]) -> Bool { phrases.contains(where: has) }
        let aloud = any(["aloud", "out loud", "speak it", "say it"])
        let wide = any(["all", "everything", "every", "them", "these", "those", "other", "others", "rest", "notifications",
                        "messages", "alerts", "emails", "mails", "texts", "one by one", "one at a time", "each"])
        let aboutThis = any(["this", "it", "this one", "that one"])

        // Moving through the one-by-one reader.
        let bare = words.filter { !["please", "ok", "okay", "now", "the", "one", "message", "notification", "aloud"].contains($0) }
            .joined(separator: " ")
        if ["next", "skip", "go on", "continue", "and next", "show next", "read next"].contains(bare) {
            return NotificationCommand(verb: .next, aloud: aloud)
        }
        if ["previous", "back", "go back", "before that", "show previous", "read previous"].contains(bare) {
            return NotificationCommand(verb: .previous, aloud: aloud)
        }

        // "read" as the verb ("read the messages from Alex") isn't the "read" filter ("show the read ones").
        let leadingRead = ["read ", "please read ", "can you read ", "could you read ", "now read "].first { text.hasPrefix($0) }
        let readIsVerb = leadingRead != nil || text == "read" || any(["read me", "read them", "read it", "read out", "read aloud"])
        var pick = parsePick(leadingRead.map { String(text.dropFirst($0.count)) } ?? text, known: known)
        let verb: NotificationVerb
        let unreadVerb = any(["mark unread", "mark as unread", "mark them unread", "mark them as unread", "mark it unread",
                              "mark it as unread", "make unread", "make them unread", "set unread", "as unread", "as not read",
                              "keep unread", "keep as new", "mark as new", "mark them new", "as new"])
        let asksToSee = any(["show", "what", "which", "list", "see"])
        let readMark = any(["as read", "as seen", "as received", "as done", "mark read", "mark seen", "mark done"])
            || wordSet.contains("mark")
            || (!asksToSee && any(["i've read", "i have read", "i read them", "i've seen", "i have seen", "i've seen them"]))
        if unreadVerb {
            verb = .markUnread
            pick.filters.removeAll { $0 == .unread } // "mark unread" names the job, not which ones
        } else if readMark {
            verb = .markRead
            pick.filters.removeAll { $0 == .read }
        } else if any(["delete", "remove", "clear", "dismiss", "erase", "trash", "get rid of", "throw away", "wipe"]) {
            verb = .delete
        } else if any(["how many", "count", "number of"]) {
            verb = .count
        } else if any(["prioritize", "priority", "priorities", "what should i", "what matters", "triage", "sort", "rank",
                       "order by", "which ones are important", "which are important", "what's important", "what is important",
                       "most important", "look at first", "first look"]) {
            verb = .prioritize
            pick.filters.removeAll { $0 == .important }
            pick.position = nil
        } else if any(["explain", "context", "meaning", "what is this about", "what is it about", "what is that about",
                       "what this about", "help me understand", "why did", "why is", "why are"])
                    || (any(["mean", "means"]) && any(["what", "does", "do"])) {
            verb = .explain
        } else if any(["summarize", "summary", "sum up", "sum it up", "tldr", "tl dr", "gist", "recap", "catch me up",
                       "what did i miss", "brief me", "in short", "what did", "what does", "what has", "what have",
                       "what do", "what are", "what new", "whats new", "anything new", "overview"]) {
            verb = .summarize
        } else if readIsVerb || any(["show", "go through", "one by one", "list", "see", "display", "walk me through",
                                     "bring up", "pull up", "find", "look at", "check"]) {
            verb = .show
        } else if any(["important", "urgent"]) {
            verb = .prioritize
            pick.filters.removeAll { $0 == .important }
        } else if has("open") || (words.count <= 6 && any(["reply", "respond", "go to", "jump to", "take me to"])) {
            // "reply to Alex" opens the conversation; "is anyone waiting for a reply" is a question.
            verb = .open
        } else if !pick.isEverything && words.count <= 5 {
            // Just a name or "the last one": show it.
            verb = .show
        } else {
            return NotificationCommand(verb: .ask, aloud: aloud, question: said, wide: wide, aboutThis: aboutThis)
        }

        // Nothing named: explain/open/delete mean the one you're looking at ("delete all" means all).
        if pick.isEverything {
            switch verb {
            case .explain, .open: pick.position = .current
            case .delete where !any(["all", "everything", "every", "them", "these", "those"]): pick.position = .current
            default: break
            }
        }
        let oneByOne = verb == .show && (readIsVerb || any(["one by one", "one at a time", "go through", "walk me through", "each"]))
        return NotificationCommand(verb: verb, pick: pick, oneByOne: oneByOne, aloud: aloud, wide: wide, aboutThis: aboutThis)
    }

    /// Opened from inside a notification, does this stay about that one? Yes unless it names others
    /// (someone, a kind, unread…), a place in the list, or reaches wider ("all", "them"). Ranking is about
    /// the whole list unless it points at this one ("is this important?"); counting always is.
    static func staysInScope(_ command: NotificationCommand) -> Bool {
        guard !command.wide, command.pick.filters.isEmpty else { return false }
        if let position = command.pick.position, position != .current { return false }
        switch command.verb {
        case .summarize, .explain, .show, .markRead, .markUnread, .delete, .open, .ask: return true
        case .prioritize: return command.aboutThis
        case .count, .next, .previous: return false
        }
    }

    /// True when the request is about notifications or messages (for Ask Hoverbird's router).
    static func isAboutNotifications(_ raw: String) -> Bool {
        let text = normalized(raw)
        return ["notification", "notifications", "message", "messages", "unread", "inbox", "what did i miss",
                "catch me up", "banner", "banners", "mark all read", "mark all as read", "mark all as unread"]
            .contains { contains(text, word: $0) }
    }

    // MARK: Which ones

    private static func parsePick(_ text: String, known: [String]) -> NotificationPick {
        var pick = NotificationPick()
        func has(_ phrase: String) -> Bool { contains(text, word: phrase) }

        if has("unread") || has("not read") || has("haven't read") || has("new ones") || has("new messages")
            || has("new notifications") {
            pick.filters.append(.unread)
        } else if has("read ones") || has("read messages") || has("read notifications") || has("already read") || has("show read")
                    || has("the read") || has("list read") || has("ones i read") || has("ones i've read")
                    || has("what i've read") || has("what i have read") || has("what i read") {
            pick.filters.append(.read)
        }
        if has("important") || has("urgent") || has("high priority") || has("priority ones") {
            pick.filters.append(.important)
        }
        if let kind = kind(in: text) { pick.filters.append(.kind(kind)) }
        let named = names(after: text)
        if !named.isEmpty {
            pick.filters += named.map(NotificationPick.Filter.from)
        } else {
            pick.filters += knownNames(in: text, known: known).map(NotificationPick.Filter.from)
        }

        if has("this one") || has("this message") || has("this notification") || has("that one") || has("that message")
            || ["this", "it", "that"].contains(text) || has("delete this") || has("delete it") || has("explain this")
            || has("explain it") || has("open it") || has("open this") || has("mark it") || has("summarize it")
            || has("summarize this") || has("remove it") || has("clear it") || text == "it" || text.hasPrefix("it ") {
            pick.position = .current
        } else if has("middle") {
            pick.position = .middle
        } else if has("newest") || has("latest") || has("most recent") {
            pick.position = .newest
        } else if has("oldest") || has("earliest") {
            pick.position = .oldest
        } else if let position = ordinal(in: text) {
            pick.position = position
        }
        return pick
    }

    /// "the offers", "OTPs", "missed calls"… → the priority reason they have.
    static func kind(in text: String) -> String? {
        let table: [(String, [String])] = [
            ("Code", ["otp", "otps", "code", "codes", "verification code", "verification codes", "one time password"]),
            ("Offer", ["offer", "offers", "promotion", "promotions", "promo", "promos", "ads", "deals", "sale", "sales", "spam"]),
            ("Call", ["call", "calls", "missed call", "missed calls", "voicemail", "voicemails"]),
            ("Money", ["payment", "payments", "transaction", "transactions", "money", "bank alerts", "debit", "debits", "credit"]),
            ("Meeting", ["meeting", "meetings", "invite", "invites", "invitation", "invitations", "reminder", "reminders"]),
            ("Delivery", ["delivery", "deliveries", "order", "orders", "package", "packages", "parcel", "parcels", "shipment"]),
            ("Email", ["email", "emails", "e mail", "e mails", "mails"]),
            ("Security", ["security", "security alerts", "login alerts", "sign in alerts"]),
        ]
        for (kind, words) in table where words.contains(where: { contains(text, word: $0) }) {
            // "order by" sorts; "call me" is in a message, not a kind.
            if kind == "Delivery", contains(text, word: "order by") { continue }
            return kind
        }
        return nil
    }

    private static func ordinal(in text: String) -> NotificationPick.Position? {
        let table: [(String, NotificationPick.Position)] = [
            ("first", .first), ("1st", .first), ("top one", .first), ("top message", .first),
            ("last", .last), ("bottom one", .last),
            ("second", .number(2)), ("2nd", .number(2)), ("third", .number(3)), ("3rd", .number(3)),
            ("fourth", .number(4)), ("4th", .number(4)), ("fifth", .number(5)), ("5th", .number(5)),
            ("sixth", .number(6)), ("6th", .number(6)), ("seventh", .number(7)), ("7th", .number(7)),
            ("eighth", .number(8)), ("8th", .number(8)), ("ninth", .number(9)), ("9th", .number(9)), ("tenth", .number(10)),
        ]
        for (word, position) in table where contains(text, word: word) {
            // "the last one" picks; "what did I miss last night" doesn't.
            if word == "last", !(["last one", "last message", "last notification", "the last", "last from", "last important",
                                  "last unread"].contains { contains(text, word: $0) } || text.hasSuffix(" last") || text == "last") { continue }
            if word == "first", contains(text, word: "first look") { continue }
            return position
        }
        if let match = text.range(of: #"\b(number|no) (\d{1,2})\b"#, options: .regularExpression),
           let n = Int(text[match].split(separator: " ").last ?? "") {
            return .number(n)
        }
        return nil
    }

    /// The names after "from", "by" or "sent by": "from alex and sam" → ["alex", "sam"].
    static func names(after text: String) -> [String] {
        guard let range = text.range(of: #"\b(from|by)\s+"#, options: .regularExpression) else { return [] }
        var names: [String] = []
        var current: [String] = []
        func flush() {
            if !current.isEmpty { names.append(current.joined(separator: " ")) }
            current = []
        }
        for word in text[range.upperBound...].split(separator: " ").map(String.init) {
            if current.isEmpty && ["the", "my"].contains(word) { continue }
            if ["and", "or"].contains(word) {
                flush()
                continue
            }
            if stopWords.contains(word) { break }
            current.append(word)
            if current.count == 3 { flush() }
        }
        flush()
        return names
    }

    /// Names of apps or senders you have notifications from, said without "from" ("summarize Alex").
    static func knownNames(in text: String, known: [String]) -> [String] {
        let candidates = Set(known.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 && !genericNames.contains(normalized($0)) && !stopWords.contains(normalized($0)) })
            .sorted { $0.count > $1.count }
        var found: [String] = []
        var rest = " " + normalized(text) + " "
        for name in candidates {
            let needle = " " + normalized(name) + " "
            guard !needle.trimmingCharacters(in: .whitespaces).isEmpty, rest.contains(needle) else { continue }
            found.append(name)
            rest = rest.replacingOccurrences(of: needle, with: " _ ")
        }
        return found
    }

    /// Words that end a name: "from alex as read", "from the bank today".
    private static let stopWords: Set<String> = [
        "as", "one", "ones", "only", "please", "now", "today", "yesterday", "tonight", "this", "that", "which", "who",
        "read", "unread", "the", "to", "in", "on", "at", "for", "with", "about", "messages", "message", "notifications",
        "notification", "mark", "delete", "remove", "clear", "summarize", "show", "open", "explain", "them", "it", "all",
        "is", "are", "was", "were", "say", "said", "says", "want", "wants", "aloud", "first", "last", "middle",
        "again", "too", "also", "then", "so", "but", "if", "me", "my", "i", "you", "we", "what", "and", "or",
        "these", "those", "people", "person", "anyone", "everyone", "anybody", "everybody", "someone", "him", "her", "us",
        "priority", "importance", "date", "time", "app", "sender", "newest", "oldest", "latest",
    ]

    /// App names that are also ordinary words ("summarize my messages" isn't "from Messages").
    private static let genericNames: Set<String> = [
        "messages", "message", "mail", "notes", "reminders", "calendar", "phone", "photos", "news", "music", "home",
        "settings", "clock", "maps", "find my", "wallet", "notifications", "your", "new", "you", "a", "an",
    ]

    // MARK: Words

    /// Lowercased, punctuation to spaces, "Alex's" → "alex", British spellings and short forms folded.
    static func normalized(_ raw: String) -> String {
        var text = raw.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "summarise", with: "summarize")
            .replacingOccurrences(of: "prioritise", with: "prioritize")
            .replacingOccurrences(of: "notifs", with: "notifications")
            .replacingOccurrences(of: "msgs", with: "messages")
        text = text.replacingOccurrences(of: #"'s\b"#, with: "", options: .regularExpression)
        text = String(text.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "'" || scalar == "@" || scalar == "#" ? Character(scalar) : " "
        })
        return text.split(separator: " ").joined(separator: " ")
    }

    /// `phrase` appears in `text` as whole words (both normalized).
    static func contains(_ text: String, word phrase: String) -> Bool {
        let needle = normalized(phrase)
        guard !needle.isEmpty else { return false }
        return (" " + normalized(text) + " ").contains(" " + needle + " ")
    }

    static func titleCased(_ name: String) -> String {
        name.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}
