//
//  NotificationPriority.swift
//  Hoverbird · AI in Notifications
//
//  How much a notification matters, by rules (instant, no model): codes, calls, security, money,
//  meetings and messages to you first; then messages, email and deliveries; offers last.
//  Each gets a one-word reason shown next to it. Pure and tested; Ask Hoverbird can use it too.
//

import Foundation

enum NotificationPriority {
    enum Level: Int, Comparable {
        case low = 0, normal = 1, high = 2
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    struct Rating: Equatable {
        let level: Level
        let reason: String
    }

    static func rate(_ note: MirroredNotification) -> Rating {
        rate(app: note.appName, title: note.title, body: note.body)
    }

    static func rate(app: String, title: String, body: String) -> Rating {
        let text = NotificationIntent.normalized("\(title) \(body)")
        let appName = NotificationIntent.normalized(app)
        func any(_ phrases: [String]) -> Bool { phrases.contains { NotificationIntent.contains(text, word: $0) } }

        if NotificationMirror.oneTimeCode(in: "\(title) \(body)") != nil { return Rating(level: .high, reason: "Code") }
        if any(["missed call", "incoming call", "calling you", "facetime", "voicemail", "called you"]) {
            return Rating(level: .high, reason: "Call")
        }
        if any(["security alert", "suspicious", "new sign in", "new login", "sign in attempt", "login attempt", "password",
                "verify your", "unusual activity", "account locked", "2fa", "two factor"]) {
            return Rating(level: .high, reason: "Security")
        }
        // Offers before money: "20% off" or "cashback" mention money but aren't urgent.
        let offer = any(["offer", "sale", "off", "discount", "deal", "deals", "coupon", "cashback", "promo", "promotion",
                         "limited time", "subscribe", "newsletter", "flash sale", "% off", "free trial", "win", "reward points"])
        if !offer && (any(["debited", "credited", "payment", "paid", "transaction", "upi", "invoice", "bill due", "due date",
                            "refund", "bank", "transfer", "salary", "emi", "overdue"]) || text.contains("₹") || text.contains("$")
                      || text.contains("rs ") || text.contains("inr")) {
            return Rating(level: .high, reason: "Money")
        }
        if any(["meeting", "starts in", "starting now", "invite", "invitation", "zoom", "google meet", "teams meeting",
                "calendar", "join now", "reminder"]) {
            return Rating(level: .high, reason: "Meeting")
        }
        if any(["mentioned you", "@you", "replied to you", "replied to your", "direct message", "sent you", "asked you",
                "urgent", "asap", "important", "emergency", "call me", "please call"]) {
            return Rating(level: .high, reason: "For you")
        }
        if offer { return Rating(level: .low, reason: "Offer") }
        let messaging = ["whatsapp", "messages", "slack", "telegram", "teams", "microsoft teams", "discord", "signal", "messenger", "instagram"]
        if messaging.contains(where: { NotificationIntent.contains(appName, word: $0) }) { return Rating(level: .normal, reason: "Message") }
        let mail = ["mail", "gmail", "outlook", "spark", "airmail", "superhuman"]
        if mail.contains(where: { NotificationIntent.contains(appName, word: $0) }) { return Rating(level: .normal, reason: "Email") }
        if any(["delivered", "out for delivery", "shipped", "order", "arriving", "delivery"]) { return Rating(level: .normal, reason: "Delivery") }
        return Rating(level: .normal, reason: "Update")
    }

    /// Most important first; newest first within a level.
    static func sorted(_ notes: [MirroredNotification]) -> [(note: MirroredNotification, rating: Rating)] {
        notes.map { ($0, rate($0)) }
            .sorted { a, b in a.1.level != b.1.level ? a.1.level > b.1.level : a.0.date > b.0.date }
            .map { (note: $0.0, rating: $0.1) }
    }
}
