//
//  OrderTracker.swift
//  Hoverbird
//
//  Turns order / delivery / ride notifications (mirrored from your iPhone)
//  into a persistent Live Activity in the island: who, what stage, and a
//  live ETA countdown — like the iPhone's Dynamic Island.
//
//  The ETA comes from the app's own Live Activity when there is one (read from
//  the menu bar by IPhoneLiveActivityMirror every few seconds, so it follows
//  delays and early arrivals), and from notification text otherwise. A few
//  minutes before arrival the island pops a one-time "arriving" banner.
//

import AppKit
import Combine
import Defaults
import SwiftUI

struct OrderActivity: Identifiable, Equatable {
    enum Category: String { case food, grocery, ride, package, generic }

    enum Stage: Int, Comparable, CaseIterable {
        case placed = 0, preparing, onTheWay, arriving, delivered
        static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }

        var label: String {
            switch self {
            case .placed: return "Placed"
            case .preparing: return "Preparing"
            case .onTheWay: return "On the way"
            case .arriving: return "Arriving"
            case .delivered: return "Delivered"
            }
        }
    }

    let id: UUID
    var appName: String
    var bundleID: String?
    var category: Category
    var stage: Stage
    var headline: String
    var detail: String
    var eta: Date?
    var updated: Date
    var isFromIPhone: Bool
    /// Where `eta` came from. A Live Activity is the app's own live value; notification text is a snapshot.
    var etaSource: ETASource = .notification
    /// The menu-bar Live Activity this order follows, while it's shown.
    var liveActivityID: String? = nil
    /// The app the updates come from, lowercased ("swiggy" for both Swiggy and its Instamart orders).
    var source: String = ""
    /// The ETA is a delivery window's end ("arriving by 9 PM"), not an arrival time.
    var etaIsDeadline = false
    /// A ride that has picked you up: its ETA is the drop-off.
    var isTrip = false
    /// The step the order is at, finer than `stage` ("Delivery partner at the restaurant").
    var step: OrderStep? = nil

    /// How this app's orders go (food, quick commerce, ride, parcel, shipment).
    var kind: OrderKind { OrderKind.of(category: category, name: appName, source: source) }
    /// The step shown: the one an update named, or what the stage means.
    var shownStep: OrderStep { step ?? OrderStep.standard(for: stage, kind: kind, trip: isTrip) }

    enum ETASource: Equatable { case notification, liveActivity }

    var tint: Color {
        switch stage {
        case .placed, .preparing: return .orange
        case .onTheWay: return .cyan
        case .arriving: return .green
        case .delivered: return .green
        }
    }
}

@MainActor
final class OrderTracker: ObservableObject {
    static let shared = OrderTracker()

    @Published private(set) var orders: [OrderActivity] = []
    private var cleanupTimer: Timer?
    /// Fires when the next arrival alert is due (none while nothing is on its way).
    private var arrivalTimer: Timer?
    /// Orders that already had their "arriving" alert, with the ETA it was for.
    private var arrivalAlerted: [UUID: Date] = [:]
    /// When each order's Live Activity was last read. Kept out of `orders` so the read every few
    /// seconds doesn't redraw the island when nothing changed.
    private var liveSeen: [UUID: Date] = [:]
    /// Since when an order's Live Activity has been missing from the menu bar.
    private var liveGone: [UUID: Date] = [:]
    /// The step each order's last banner told (its notification, its arrival alert, a step banner).
    private var announcedStep: [UUID: OrderStep] = [:]
    /// Orders whose Live Activity moved to a new step, with when its banner shows: a little later, so
    /// the app's own notification for that step, which usually comes at the same time, shows alone.
    private var pendingSteps: [UUID: Date] = [:]
    private var stepTimer: Timer?
    static let stepBannerDelay: TimeInterval = 6
    /// Live Activities whose order was closed: not followed again while they stay on the iPhone.
    private var dismissedLiveActivities: Set<String> = []
    /// Where order banners go (tests catch them here); nil: the island.
    var bannerSink: ((IslandBanner) -> Void)?
    /// A Live Activity's ETA counts as live for this long after it was last read; until then a
    /// notification's "in 20 min" doesn't overwrite it.
    static let liveETAFreshness: TimeInterval = 90
    /// An order whose Live Activity has been gone from the menu bar this long has ended on the iPhone.
    static let liveActivityGoneAfter: TimeInterval = 60
    /// "Arriving in 12 mins" is still on the way: the stage turns to Arriving within this time.
    static let arrivingWithin: TimeInterval = 5 * 60

    /// The order shown in the compact island: the one arriving soonest.
    var primaryOrder: OrderActivity? { ordersByUrgency.first }

    /// The orders the island shows, most urgent first: those still on their way before delivered ones
    /// (shown for 5 minutes), then the soonest ETA, then the latest update.
    var ordersByUrgency: [OrderActivity] { Self.byUrgency(orders, now: Date()) }

    /// The order the last notification that `ingest` took belonged to (for its banner).
    private(set) var lastIngestedOrderID: UUID?

    nonisolated static func byUrgency(_ orders: [OrderActivity], now: Date) -> [OrderActivity] {
        orders.enumerated()
            .filter { $0.element.stage != .delivered || now.timeIntervalSince($0.element.updated) < 300 }
            .sorted { a, b in
                let (x, y) = (a.element, b.element)
                let (xActive, yActive) = (x.stage != .delivered, y.stage != .delivered)
                if xActive != yActive { return xActive }
                switch (x.eta, y.eta) {
                case let (first?, second?) where first != second: return first < second
                case (.some, nil): return true
                case (nil, .some): return false
                default: return a.offset < b.offset  // `orders` is newest first
                }
            }
            .map(\.element)
    }

    // App name fragments (lowercased) → category.
    private static let knownApps: [(String, OrderActivity.Category)] = [
        ("swiggy", .food), ("zomato", .food), ("uber eats", .food), ("doordash", .food), ("grubhub", .food),
        ("deliveroo", .food), ("just eat", .food), ("postmates", .food), ("eatsure", .food), ("domino", .food),
        ("mcdonald", .food), ("kfc", .food), ("pizza hut", .food), ("starbucks", .food), ("magicpin", .food),
        ("talabat", .food), ("foodpanda", .food), ("grabfood", .food), ("wolt", .food), ("box8", .food),
        ("blinkit", .grocery), ("zepto", .grocery), ("instamart", .grocery), ("bigbasket", .grocery),
        ("bb now", .grocery), ("dunzo", .grocery), ("jiomart", .grocery), ("instacart", .grocery),
        ("gopuff", .grocery), ("flipkart minutes", .grocery), ("swiggy instamart", .grocery), ("getir", .grocery),
        ("uber", .ride), ("ola", .ride), ("rapido", .ride), ("lyft", .ride), ("bolt", .ride),
        ("namma yatri", .ride), ("blusmart", .ride), ("indrive", .ride), ("careem", .ride), ("grab", .ride),
        ("amazon", .package), ("flipkart", .package), ("myntra", .package), ("meesho", .package),
        ("ajio", .package), ("nykaa", .package), ("fedex", .package), ("ups", .package), ("usps", .package),
        ("dhl", .package), ("blue dart", .package), ("bluedart", .package), ("delhivery", .package),
        ("ekart", .package), ("shiprocket", .package), ("aliexpress", .package), ("temu", .package),
        ("shein", .package), ("ebay", .package), ("etsy", .package), ("apple store", .package),
        ("tata cliq", .package), ("croma", .package), ("reliance digital", .package),
        // Quick commerce, food and on-demand parcels (India). The longest name that matches wins,
        // so "swiggy instamart" beats "swiggy" and "uber eats" beats "uber".
        ("eatclub", .food), ("eat club", .food), ("swish", .food), ("zepto cafe", .food), ("zepto café", .food),
        ("firstclub", .grocery), ("first club", .grocery), ("amazon now", .grocery), ("amazon fresh", .grocery),
        ("bbnow", .grocery), ("kpn fresh", .grocery), ("licious", .grocery), ("country delight", .grocery),
        ("dmart ready", .grocery), ("milkbasket", .grocery),
        ("uber parcel", .package), ("uber connect", .package), ("uber courier", .package),
        ("rapido parcel", .package), ("ola parcel", .package), ("swiggy genie", .package), ("porter", .package),
        ("borzo", .package), ("shadowfax", .package),
        ("uber moto", .ride), ("uber auto", .ride), ("yatri sathi", .ride), ("quick ride", .ride),
    ]

    /// How an app's name is written when only its text named it.
    private static let displayNames: [String: String] = [
        "eatclub": "EatClub", "eat club": "EatClub", "firstclub": "FirstClub", "first club": "FirstClub",
        "zepto cafe": "Zepto Café", "zepto café": "Zepto Café", "bb now": "BB Now", "bbnow": "BB Now",
        "bigbasket": "BigBasket", "jiomart": "JioMart", "kfc": "KFC", "doordash": "DoorDash",
        "grabfood": "GrabFood", "indrive": "inDrive", "blusmart": "BluSmart", "box8": "Box8",
        "mcdonald": "McDonald's", "kpn fresh": "KPN Fresh", "dmart ready": "DMart Ready",
        "dhl": "DHL", "ups": "UPS", "usps": "USPS", "fedex": "FedEx", "aliexpress": "AliExpress",
    ]

    /// Services inside one app, named in an update's text: Swiggy's Instamart, Uber's Eats and
    /// parcels, Amazon Now… An update that names one becomes its own order, beside the app's others.
    private static let services: [String: [(words: [String], name: String, category: OrderActivity.Category)]] = [
        // Full names, or words only that service uses: "cafe" alone is a Zepto grocery item too.
        "swiggy": [(["instamart"], "Swiggy Instamart", .grocery), (["swiggy genie"], "Swiggy Genie", .package)],
        "uber": [(["uber eats"], "Uber Eats", .food),
                 (["parcel", "courier", "uber connect"], "Uber Parcel", .package)],
        "rapido": [(["parcel"], "Rapido Parcel", .package)],
        "ola": [(["parcel"], "Ola Parcel", .package)],
        "amazon": [(["amazon now"], "Amazon Now", .grocery), (["amazon fresh"], "Amazon Fresh", .grocery)],
        "flipkart": [(["flipkart minutes"], "Flipkart Minutes", .grocery)],
        "zepto": [(["zepto cafe", "zepto café"], "Zepto Café", .food)],
    ]

    /// What an update is about: the delivery, ride or parcel service, its kind, and the app it came from.
    struct Service: Equatable {
        var name: String
        var category: OrderActivity.Category
        /// The app the update came from, lowercased.
        var source: String
        /// The text named a service inside the app (Instamart, Uber Eats…), not just the app.
        var isNamedInText: Bool
        /// The text says which of the app's services it's about: a named one, or the app's own kind
        /// (food words from Swiggy, a driver from Uber). Such an update doesn't fall back to the
        /// app's other order.
        var isSpecific: Bool
    }

    /// Pure (tested): the text talks about an order, a delivery or a ride in so many words ("arriving
    /// in", "your order", "min away"), not just a word like "delivered" ("Bolt delivered a yorker").
    static func looksLikeOrder(_ text: String) -> Bool {
        strongPhrases.contains { matches(text, $0) }
    }

    /// The known app whose name appears in `text`: the longest one, so "uber eats" wins over "uber".
    static func knownEntry(in text: String) -> (String, OrderActivity.Category)? {
        knownApps.filter { appMatches(text, $0.0) }.max { $0.0.count < $1.0.count }
    }

    /// An app or service name in text: a whole word when it's short ("ola", "ups"), else from the start
    /// of a word, so "licious" isn't found in "delicious" nor "porter" in "reporter".
    static func appMatches(_ haystack: String, _ needle: String) -> Bool {
        if needle.count <= 4 { return matches(haystack, needle) }
        return haystack.range(of: "\\b" + NSRegularExpression.escapedPattern(for: needle), options: .regularExpression) != nil
    }

    /// Pure (tested): the service an update from `appName` is about. Nil when it isn't a known delivery,
    /// ride or parcel app. With `nameInText`, an app name that isn't one (or none) is looked for in the
    /// text instead: a Live Activity's label isn't always "App, status".
    static func service(appName: String?, text: String, nameInText: Bool = false) -> Service? {
        let lowerText = text.lowercased()
        var name = appName?.trimmingCharacters(in: .whitespaces) ?? ""
        let key: String
        let category: OrderActivity.Category
        let baseName: String
        if !name.isEmpty, let known = knownEntry(in: name.lowercased()) {
            (key, category, baseName) = (known.0, known.1, name)
        } else if name.isEmpty || nameInText, let known = knownEntry(in: lowerText), looksLikeOrder(lowerText) {
            // Found only in the text: it must also read like an order ("UPS" in "line-ups" doesn't).
            (key, category, baseName) = (known.0, known.1, displayNames[known.0] ?? known.0.capitalized)
            name = ""
        } else {
            return nil
        }
        let source = name.isEmpty ? key : name.lowercased()
        // A service inside the app ("Uber" + "Uber Eats" in the text). An app already named for one
        // ("Uber Eats", "Swiggy Instamart") is that service.
        if let inner = services[key]?.first(where: { entry in entry.words.contains { appMatches(lowerText, $0) } }) {
            return Service(name: inner.name, category: inner.category, source: source, isNamedInText: true, isSpecific: true)
        }
        let guessed = guessCategory(lowerText)
        return Service(name: baseName, category: category, source: source, isNamedInText: false,
                       isSpecific: guessed != .generic && guessed == category)
    }

    private static let strongPhrases = [
        "out for delivery", "on the way", "on its way", "arriving in", "arriving at", "will arrive", "will reach you",
        "is arriving", "picked up your", "order has been", "your order", "delivery partner", "has been delivered",
        "was delivered", "driver is", "your driver", "your ride", "captain is", "valet", "mins away", "min away",
        "minutes away", "is nearby", "reached your", "order is ready", "order placed", "order confirmed",
        "shipped", "dispatched", "out-for-delivery", "track your order", "eta",
    ]

    /// Offers and ads ("50% off your next order", "use code…"): never an order update by themselves.
    nonisolated private static let promoPhrases = [
        "% off", "off on", "off your", "flat ₹", "flat rs", "discount", "coupon", "cashback", "use code",
        "promo", "offers", "special offer", "exclusive offer", "limited offer", "offer ends", "offer valid", "best offer",
        "free delivery on", "next order", "first order", "limited time", "hurry", "craving",
        "hungry?", "buy 1 get 1", "bogo", "save ₹", "save up to", "upto ₹", "up to ₹", "sale",
        "order now", "shop now", "order again", "reorder", "get it delivered", "try now", "download", "just launched",
        "introducing", "new on ", "explore", "don't miss", "last chance", "ends tonight", "ends today", "deals",
        "special price", "lowest price", "free item", "on us",
    ]

    /// Pure (tested): the text reads like an ad. Single words match whole ("sale", not "wholesale").
    nonisolated static func isPromo(_ text: String) -> Bool {
        promoPhrases.contains { phrase in
            guard phrase.allSatisfy({ $0.isLetter }) else { return text.contains(phrase) }
            return text.range(of: "\\b" + phrase + "\\b", options: .regularExpression) != nil
        }
    }

    /// Pure (tested): a title that asks ("Hungry?", "Heading to the airport?") is an ad's or a survey's;
    /// an order update tells.
    nonisolated static func isQuestion(_ title: String) -> Bool {
        title.range(of: #"^\W*[^.!?\n]{1,60}\?\W*$"#, options: .regularExpression) != nil
    }

    /// Order words an ad uses too ("your order", "eta" inside "beta"…): not enough to make an ad an update.
    private static let genericStrongPhrases: Set<String> = ["your order", "eta", "track your order"]

    private static let weakWords = [
        "order", "delivery", "delivered", "rider", "driver", "pickup", "picked", "arriving", "arrived",
        "preparing", "packed", "otp", "trip", "parcel", "package", "shipment", "courier",
    ]

    private init() {
        let timer = Timer(timeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated {
                OrderTracker.shared.cleanup()
                OrderTracker.shared.checkArrivalAlerts()
            }
        }
        timer.tolerance = 20
        RunLoop.main.add(timer, forMode: .common)
        cleanupTimer = timer
    }

    // MARK: - Ingest

    /// Returns true if the notification looked like an order / ride update.
    @discardableResult
    func ingest(_ note: MirroredNotification, now: Date = Date()) -> Bool {
        let app = note.appName.lowercased()
        let text = (note.title + " " + note.body).lowercased()
        let extra = Defaults[.orderTrackingExtraKeywords].map { $0.lowercased() }.filter { !$0.isEmpty }

        let service = Self.service(appName: note.appName, text: text)
        let strong = Self.strongPhrases.contains { Self.matches(text, $0) } || extra.contains { text.contains($0) || app.contains($0) }
        let weakHits = Self.weakWords.filter { Self.matches(text, $0) }.count
        guard service != nil || strong || weakHits >= 2 else { return false }
        let promo = (Self.isPromo(text) || Self.isQuestion(note.title)) && !extra.contains(where: { text.contains($0) })
        let source = service?.source ?? app
        let name = service?.name ?? note.appName
        // A known app that isn't talking about an order (a promo: "Try Uber Eats, 50% off") never
        // starts one; it only refreshes that service's order, if there is one.
        if service != nil && !strong && weakHits == 0 {
            let same = orders.contains { $0.appName.caseInsensitiveCompare(name) == .orderedSame }
            let fromApp = service?.isSpecific == false && orders.contains { $0.source == source }
            if !same && !fromApp { return false }
        }

        let category = service?.category ?? Self.guessCategory(text)
        let kind = OrderKind.of(category: category, name: name, source: source)
        var eta = Self.eta(from: text, now: now)
        // The step from each line on its own ("will be…" in the title doesn't run into the body).
        let stepText = (note.title + "\n" + note.body).lowercased()
        let detected = OrderStep.refined(OrderStep.detect(stepText, kind: kind), text: stepText, kind: kind, eta: eta, now: now)
        let reassigned = OrderStep.isReassignment(stepText)
        // An ad ("Try Uber Eats today – 50% off your next order") never starts an order or shows in the
        // app's colours, even with order words in it. One that also tells the step of an order the app
        // has is that order's update; one that says it ended ("Delivered! Use code…") ends it, shown plain.
        // A first update with an ad under it ("Order placed!" / "Get 20% off your next order") starts its
        // order when its title alone tells the step; its banner leaves the ad out.
        if promo {
            guard let step = detected else { return false }
            let index = Self.matchingOrder(in: orders, name: name, source: source, specific: service?.isSpecific ?? false,
                                           excluding: { $0.stage == .delivered })
            if step.isEnd {
                if let index {
                    var order = orders[index]
                    Self.advanceStep(&order, to: step)
                    order.updated = now
                    orders[index] = order
                }
                return false
            }
            let title = note.title.lowercased()
            let titleTells = OrderStep.detect(title, kind: kind).map { !$0.isEnd } == true
                && !Self.isPromo(title) && !Self.isQuestion(note.title)
            guard index != nil || titleTells else { return false }
        }
        let parsed = detected?.stage ?? Self.stage(from: text)
        if parsed == .delivered { eta = nil }
        let stage = detected?.stage ?? Self.refinedStage(parsed, text: text, eta: eta, now: now)
        let trip = category == .ride && Self.isTrip(text)
        let deadline = Self.isDeadline(text)

        // A delivered order doesn't take the next order's "placed", "on the way" or "in 25 mins";
        // "rate your order" is about the delivered one, not the one on its way.
        let isActiveUpdate = stage.map { $0 != .delivered } ?? (eta != nil)
        let isAfterDelivery = ["rate your", "how was your", "rate us", "review your", "thanks for riding"].contains { text.contains($0) }
        let delivered = isAfterDelivery
            ? orders.firstIndex { $0.stage == .delivered && $0.appName.caseInsensitiveCompare(name) == .orderedSame }
            : nil
        if let index = delivered ?? Self.matchingOrder(in: orders, name: name, source: source,
                                                       specific: service?.isSpecific ?? false,
                                                       excluding: { isActiveUpdate && $0.stage == .delivered }) {
            var order = orders[index]
            if service?.isNamedInText == true { (order.appName, order.category) = (name, category) }
            // Don't let a stray "order placed" reminder move a delivery backwards.
            Self.advance(&order, to: stage, trip: trip)
            let before = order.step
            Self.advanceStep(&order, to: detected, restart: reassigned)
            if reassigned, order.step != before {
                // Another driver: the old one's time and alert are gone.
                arrivalAlerted[order.id] = nil
                if eta == nil { order.eta = nil }
            }
            order.headline = note.title
            order.detail = note.body
            if order.stage == .delivered {
                order.eta = nil
            } else if let eta, !hasFreshLiveETA(order, now: now) {
                order.eta = eta
                order.etaSource = .notification
                order.etaIsDeadline = deadline
            }
            order.updated = now
            order.isFromIPhone = order.isFromIPhone || note.isFromIPhone
            if order.bundleID == nil { order.bundleID = note.bundleID }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                orders.remove(at: index)
                orders.insert(order, at: 0)
            }
        } else {
            // A new order only from an update that says what an order is doing: not from an app's other
            // notifications that happen to use order words.
            guard detected != nil || Self.strongPhrases.contains(where: {
                !Self.genericStrongPhrases.contains($0) && Self.matches(text, $0)
            }) || extra.contains(where: { text.contains($0) }) else { return false }
            let order = OrderActivity(
                id: UUID(), appName: name, bundleID: note.bundleID, category: category,
                stage: stage ?? .placed, headline: note.title, detail: note.body, eta: eta,
                updated: now, isFromIPhone: note.isFromIPhone,
                source: source, etaIsDeadline: deadline, isTrip: trip,
                step: detected ?? OrderStep.standard(for: stage ?? .placed, kind: kind, trip: trip))
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                orders.insert(order, at: 0)
            }
        }
        // NotificationMirror shows this notification's own banner when this returns. If it's what
        // brings the order within the alert time, that banner is the alert (it may carry the OTP):
        // only the sound plays. Other orders' alerts come from their timer.
        if let order = orders.first {  // just moved to the top
            markArrivalAlertIfDue(order, now: now)
            // This notification's banner tells this step: no step banner for it from the Live Activity.
            announcedStep[order.id] = order.shownStep
            pendingSteps[order.id] = nil
        }
        lastIngestedOrderID = orders.first?.id
        scheduleArrivalCheck(now: now)
        return true
    }

    /// The order an update belongs to: the same service; or, when the text doesn't say which service,
    /// the app's latest order (Swiggy's "your order is on its way" after an Instamart order).
    private static func matchingOrder(in orders: [OrderActivity], name: String, source: String, specific: Bool,
                                      excluding: (OrderActivity) -> Bool) -> Int? {
        if let index = orders.firstIndex(where: { !excluding($0) && $0.appName.caseInsensitiveCompare(name) == .orderedSame }) {
            return index
        }
        guard !specific else { return nil }
        return orders.firstIndex { !excluding($0) && $0.source == source }
    }

    /// Moves an order to `stage`: forward only, except to Delivered, and a ride that has picked you
    /// up, which is on the way again, to the drop-off.
    private static func advance(_ order: inout OrderActivity, to stage: OrderActivity.Stage?, trip: Bool) {
        if trip, order.category == .ride, !order.isTrip, order.stage != .delivered {
            order.isTrip = true
            order.stage = .onTheWay
        }
        if let stage, stage >= order.stage || stage == .delivered { order.stage = stage }
    }

    /// Moves an order to the step an update named: forward only, except to Delivered or Cancelled,
    /// and back to the search or a new partner when the driver or partner is replaced (`restart`) before
    /// the pickup. With no step named, the step is what the (possibly new) stage means. The stage
    /// follows the step.
    static func advanceStep(_ order: inout OrderActivity, to detected: OrderStep?, restart: Bool = false) {
        let current = order.step
        let candidate = detected ?? OrderStep.standard(for: order.stage, kind: order.kind, trip: order.isTrip)
        guard let current else {
            order.step = candidate
            return
        }
        if restart, candidate == .searching || candidate == .partnerAssigned, candidate < current, !current.isEnd,
           current < (order.kind == .ride ? .onTrip : .pickedUp) {
            order.step = candidate
            order.stage = candidate.stage
            return
        }
        // A missed delivery comes again: out for delivery, arriving, at your door.
        let again = current == .attempted && [.onTheWay, .arriving, .arrived].contains(candidate)
        guard current != candidate, candidate > current || candidate.isEnd || again, !current.isEnd || candidate.isEnd else { return }
        order.step = candidate
        if candidate.stage != order.stage {
            order.stage = candidate.stage
            if order.stage == .delivered { order.eta = nil }
        }
        if candidate == .onTrip || candidate == .nearDropOff { order.isTrip = true }
    }

    /// Pure (tested): "Arriving in 12 mins" isn't Arriving yet, which starts a few minutes out: it's
    /// what the rest of the text says ("being prepared"), or on the way.
    static func refinedStage(_ stage: OrderActivity.Stage?, text: String = "", eta: Date?, now: Date) -> OrderActivity.Stage? {
        guard stage == .arriving, let eta, eta.timeIntervalSince(now) > arrivingWithin else { return stage }
        let rest = Self.stage(from: text.lowercased().replacingOccurrences(of: "arriving", with: ""))
        if let rest, rest < .arriving { return rest }
        return .onTheWay
    }

    /// Pure (tested): a ride's text once it has picked you up ("On trip", "Drop-off at 8:40 PM").
    nonisolated static func isTrip(_ text: String) -> Bool {
        let lower = text.lowercased()
        let trip = ["on trip", "trip started", "ride started", "trip has started", "ride has started", "started your trip",
                    "started your ride", "trip in progress", "ride in progress", "enjoy your ride", "enjoy the ride",
                    "heading to your destination", "on the way to your destination", "reach your destination",
                    "reaching your destination", "towards your destination"]
        if trip.contains(where: { lower.contains($0) }) { return true }
        // "Drop-off" alone: only when nothing says the driver is still coming to you.
        let dropOff = ["drop-off", "dropoff", "drop off"].contains { lower.contains($0) }
        let pickup = ["pickup", "pick-up", "pick up", "away", "meet", "otp", "pin ", "arriving in", "arrives in", "on the way to you"]
        return dropOff && !pickup.contains { lower.contains($0) }
    }

    /// Pure (tested): the time is the end of a delivery window ("by 9 PM", "between 7–9 PM").
    static func isDeadline(_ text: String) -> Bool {
        text.lowercased().range(of: #"\b(?:by|before|until|till|between)\s+\d"#, options: .regularExpression) != nil
    }

    // MARK: - Live Activities

    /// Follows the iPhone Live Activities shown in the menu bar: an activity from a known delivery or
    /// ride app becomes (or updates) that app's order, and its text sets the ETA. Called on every
    /// refresh of IPhoneLiveActivityMirror (every few seconds while one is live).
    func ingestLiveActivities(_ activities: [MirroredLiveActivity], now: Date = Date()) {
        // A closed order's activity that has ended can come back as a new order.
        if !dismissedLiveActivities.isEmpty { dismissedLiveActivities.formIntersection(activities.map(\.id)) }
        // Nothing live and nothing that was: the usual case, every 20 s. Nothing to do.
        if activities.isEmpty, !orders.contains(where: { $0.liveActivityID != nil }) { return }
        var next = orders
        var changed = false
        /// Orders that followed an activity in this read: each follows one activity.
        var claimed = Set<UUID>()
        for activity in activities where !dismissedLiveActivities.contains(activity.id) {
            let text = ([activity.title, activity.detail] + activity.allText).joined(separator: " ").lowercased()
            guard let service = Self.service(appName: activity.appName, text: text, nameInText: true) else { continue }
            var eta = Self.liveActivityETA(from: text, now: now)
            let kind = OrderKind.of(category: service.category, name: service.name, source: service.source)
            let stepText = ([activity.title, activity.detail] + activity.allText).joined(separator: "\n").lowercased()
            let detected = OrderStep.refined(OrderStep.detect(stepText, kind: kind), text: stepText, kind: kind, eta: eta, now: now)
            let reassigned = OrderStep.isReassignment(stepText)
            let parsed = detected?.stage ?? Self.stage(from: text)
            if parsed == .delivered { eta = nil }  // "Delivered in 9 mins" is how long it took.
            let stage = detected?.stage ?? Self.refinedStage(parsed, text: text, eta: eta, now: now)
            let trip = service.category == .ride && Self.isTrip(text)
            let deadline = Self.isDeadline(text)
            // Not an order already following another activity in this read, and not a delivered
            // order when this one is still coming (the app's next order).
            let isActiveUpdate = stage.map { $0 != .delivered } ?? (eta != nil)
            let taken: (OrderActivity) -> Bool = { order in
                claimed.contains(order.id) || (order.stage == .delivered && isActiveUpdate)
            }
            let index = next.firstIndex { !taken($0) && $0.liveActivityID == activity.id && $0.source == service.source }
                ?? Self.matchingOrder(in: next, name: service.name, source: service.source,
                                      specific: service.isSpecific,
                                      excluding: { order in
                                          taken(order) || (order.liveActivityID != nil && order.liveActivityID != activity.id
                                                           && activities.contains { $0.id == order.liveActivityID })
                                      })

            if let index {
                var order = next[index]
                if service.isNamedInText { (order.appName, order.category) = (service.name, service.category) }
                Self.advance(&order, to: stage, trip: trip)
                let before = order.step
                Self.advanceStep(&order, to: detected, restart: reassigned)
                if reassigned, order.step != before {
                    arrivalAlerted[order.id] = nil
                    if eta == nil { order.eta = nil }
                }
                if order.stage == .delivered {
                    order.eta = nil
                } else if let eta {
                    // "12 min" stands for anything up to a minute: re-read every few seconds it gives a
                    // time that slides by up to 60 s. Keep the one we have unless it moved by more.
                    if order.etaSource != .liveActivity || order.eta.map({ abs($0.timeIntervalSince(eta)) > 75 }) ?? true {
                        order.eta = eta
                    }
                    order.etaSource = .liveActivity
                    order.etaIsDeadline = deadline
                }
                order.liveActivityID = activity.id
                order.isFromIPhone = true
                if !activity.title.isEmpty { order.headline = activity.title }
                if !activity.detail.isEmpty { order.detail = activity.detail }
                if order != next[index] {
                    order.updated = now
                    next[index] = order
                    changed = true
                }
                claimed.insert(order.id)
                liveSeen[order.id] = now
            } else {
                let order = OrderActivity(
                    id: UUID(), appName: service.name, bundleID: nil, category: service.category,
                    stage: stage ?? .onTheWay, headline: activity.title, detail: activity.detail, eta: eta,
                    updated: now, isFromIPhone: true,
                    etaSource: eta == nil ? .notification : .liveActivity,
                    liveActivityID: activity.id, source: service.source, etaIsDeadline: deadline, isTrip: trip,
                    step: detected ?? OrderStep.standard(for: stage ?? .onTheWay, kind: kind, trip: trip))
                next.insert(order, at: 0)
                claimed.insert(order.id)
                liveSeen[order.id] = now
                changed = true
            }
        }
        // Activities that ended on the iPhone. The app ends its Live Activity when the order is
        // delivered or the ride is over, but it also vanishes when the iPhone goes out of range: one
        // gone for a minute ends its order only if its time has passed. Otherwise the order carries on
        // from notifications.
        for index in next.indices where next[index].liveActivityID != nil {
            let id = next[index].id
            guard !claimed.contains(id) else { liveGone[id] = nil; continue }
            let since = liveGone[id] ?? now
            liveGone[id] = since
            guard now.timeIntervalSince(since) >= Self.liveActivityGoneAfter else { continue }
            liveGone[id] = nil
            var order = next[index]
            order.liveActivityID = nil
            if order.stage != .delivered, let eta = order.eta, eta <= now {
                Self.advanceStep(&order, to: .delivered)
                order.stage = .delivered
                order.eta = nil
            }
            order.updated = now
            next[index] = order
            changed = true
        }
        if changed {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { orders = next }
        }
        checkArrivalAlerts(now: now)
        queueStepBanners(for: claimed, now: now)
    }

    // MARK: - A banner for each step

    /// Orders whose Live Activity shows a step no banner told yet get one, a little later (see
    /// `pendingSteps`). An order first seen already delivered gets none.
    private func queueStepBanners(for ids: Set<UUID>, now: Date) {
        for order in orders where ids.contains(order.id) {
            let step = order.shownStep
            guard announcedStep[order.id] != step, pendingSteps[order.id] == nil else { continue }
            if announcedStep[order.id] == nil, step.isEnd {
                announcedStep[order.id] = step
                continue
            }
            pendingSteps[order.id] = now.addingTimeInterval(Self.stepBannerDelay)
        }
        scheduleStepBanners(now: now)
    }

    private func scheduleStepBanners(now: Date) {
        stepTimer?.invalidate()
        stepTimer = nil
        guard let due = pendingSteps.values.min() else { return }
        let timer = Timer(timeInterval: max(0.5, due.timeIntervalSince(now)), repeats: false) { _ in
            MainActor.assumeIsolated { OrderTracker.shared.showStepBanners() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        stepTimer = timer
    }

    /// Shows the step banners that are due: the step in the app's colours, what the app said under it.
    /// When the step also brings the order within the alert time, it's the arrival alert too (its sound).
    func showStepBanners(now: Date = Date()) {
        for (id, due) in pendingSteps where due <= now {
            pendingSteps[id] = nil
            guard let order = orders.first(where: { $0.id == id }) else { continue }
            let step = order.shownStep
            guard announcedStep[id] != step else { continue }
            announcedStep[id] = step
            guard Defaults[.orderStepAlerts] else { continue }
            var sound = false
            if Defaults[.orderArrivalAlertEnabled], Self.alertsOnArrival(order), let eta = order.eta {
                let lead = max(1, Defaults[.orderArrivalAlertMinutes])
                if Self.arrivalAlertDue(eta: eta, now: now, leadMinutes: lead),
                   arrivalAlerted[id].map({ Self.shouldAlertAgain(previousETA: $0, newETA: eta, leadMinutes: lead) }) ?? true {
                    arrivalAlerted[id] = eta
                    sound = Defaults[.orderArrivalAlertSound]
                }
            }
            showBanner(IslandBanner(
                appName: order.appName, bundleID: order.bundleID,
                title: step.label(kind: order.kind, appName: order.appName),
                body: order.headline, isFromIPhone: order.isFromIPhone,
                symbol: step.symbol(kind: order.kind), orderID: order.id))
            if sound { NSSound(named: "Glass")?.play() }
        }
        scheduleStepBanners(now: now)
    }

    private func showBanner(_ banner: IslandBanner) {
        if let bannerSink { bannerSink(banner) } else { IslandActivityHub.shared.showBanner(banner) }
    }

    /// Live Activities aren't read any more (mirroring or order tracking turned off): orders stop
    /// following them, and carry on from notifications.
    func forgetLiveActivities() {
        liveSeen.removeAll()
        liveGone.removeAll()
        guard orders.contains(where: { $0.liveActivityID != nil }) else { return }
        orders = orders.map { order in
            var order = order
            order.liveActivityID = nil
            return order
        }
    }

    /// Pure (tested): the delivery, ride or parcel service a Live Activity belongs to, from its app
    /// name or, failing that, its text, and the service named in it (Swiggy's Instamart…).
    static func knownApp(for activity: MirroredLiveActivity) -> (String, OrderActivity.Category)? {
        let text = ([activity.title, activity.detail] + activity.allText).joined(separator: " ")
        return service(appName: activity.appName, text: text, nameInText: true).map { ($0.name, $0.category) }
    }

    /// Whether the order's ETA came from its Live Activity and that was read recently.
    func hasFreshLiveETA(_ order: OrderActivity, now: Date) -> Bool {
        guard order.etaSource == .liveActivity, let seen = liveSeen[order.id] else { return false }
        return now.timeIntervalSince(seen) < Self.liveETAFreshness
    }

    /// Pure (tested): the arrival time in a Live Activity's text. Live Activities show either a
    /// duration ("12 min", "Arriving in 10-12 mins", "8m"), a clock time ("by 7:45 PM", "19:45"), or a
    /// running countdown ("08:41"). Clock times without AM/PM count only within the next 3 hours;
    /// otherwise "mm:ss" is read as a countdown.
    static func liveActivityETA(from text: String, now: Date = Date()) -> Date? {
        let lower = normalizedTimes(text)
        // "1 hr 10 mins" is 70 minutes, not 10.
        if let combined = hoursAndMinutes(in: lower) { return now.addingTimeInterval(combined) }
        // Durations: "10-12 mins", "12 min", and "8m" written without a space. "150 m away" is a
        // distance, not 150 minutes: a bare "m" counts only up to 60, glued to its number.
        for (pattern, limit) in [(#"(\d{1,3})\s*(?:-|–|to)?\s*(\d{1,3})?\s*(?:mins?|minutes?)\b"#, 180),
                                 (#"\b(\d{1,2})m\b"#, 61)] {
            var searchRange = lower.startIndex..<lower.endIndex
            while let match = lower.range(of: pattern, options: .regularExpression, range: searchRange) {
                let numbers = lower[match].components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init)
                if let minutes = numbers.max(), minutes < limit, !isElapsed(lower, match) {
                    return now.addingTimeInterval(TimeInterval(minutes * 60))
                }
                searchRange = match.upperBound..<lower.endIndex
            }
        }
        if let match = lower.range(of: #"(\d{1,2})\s*(?:hrs?|hours?)\b"#, options: .regularExpression) {
            let numbers = lower[match].components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init)
            if let hours = numbers.first, hours > 0, hours < 12 { return now.addingTimeInterval(TimeInterval(hours * 3600)) }
        }
        // A clock time with AM/PM is unambiguous: "8:05 PM", "9 PM" without minutes, and "8:05 · PM"
        // when the Live Activity draws AM/PM as a label of its own.
        if lower.range(of: #"\b\d{1,2}(?::\d{2})?\s*[·•,]?\s*(?:am|pm)\b"#, options: .regularExpression) != nil {
            return eta(from: lower, now: now)
        }
        // "h:mm:ss" is a countdown.
        if let match = lower.range(of: #"\b(\d{1,2}):(\d{2}):(\d{2})\b"#, options: .regularExpression) {
            let parts = lower[match].split(separator: ":").compactMap { Int($0) }
            if parts.count == 3, parts[1] < 60, parts[2] < 60 {
                return now.addingTimeInterval(TimeInterval(parts[0] * 3600 + parts[1] * 60 + parts[2]))
            }
        }
        // "hh:mm": a clock time if it falls in the next 3 hours, else an "mm:ss" countdown. After
        // "by" or "at" it's always a clock time, in 12-hour form too ("by 7:45" at 7 PM is 7:45 PM).
        if let match = firstClock(in: lower, #"\b(\d{1,2}):(\d{2})\b"#) {
            let parts = lower[match].split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2, parts[1] < 60 else { return nil }
            let before = String(lower[..<match.lowerBound].suffix(12))
            let saysClock = before.range(of: #"\b(?:by|at|before|until|till|eta|arriving|arrives|arrival)\s*:?\s*$"#,
                                         options: .regularExpression) != nil
            if parts[0] < 24 {
                let hours = saysClock && (1...11).contains(parts[0]) ? [parts[0], parts[0] + 12] : [parts[0]]
                for hour in hours {
                    var comps = Calendar.current.dateComponents([.year, .month, .day], from: now)
                    comps.hour = hour
                    comps.minute = parts[1]
                    guard var clock = Calendar.current.date(from: comps) else { continue }
                    if clock < now.addingTimeInterval(-600) { clock = clock.addingTimeInterval(86_400) }
                    let ahead = clock.timeIntervalSince(now)
                    if ahead >= -600, ahead <= 3 * 3600 { return clock }
                }
                if saysClock { return nil }
            }
            if parts[0] < 60 { return now.addingTimeInterval(TimeInterval(parts[0] * 60 + parts[1])) }
        }
        return nil
    }

    // MARK: - Arrival alert

    /// Pure (tested): whether an order arriving at `eta` is now within `leadMinutes` and not long past.
    nonisolated static func arrivalAlertDue(eta: Date?, now: Date, leadMinutes: Int) -> Bool {
        guard let eta, leadMinutes > 0 else { return false }
        let remaining = eta.timeIntervalSince(now)
        return remaining <= TimeInterval(leadMinutes * 60) && remaining > -120
    }

    /// Pure (tested): an order alerts once; it alerts again only if it was delayed past the lead time
    /// after the first alert and then comes back within it.
    nonisolated static func shouldAlertAgain(previousETA: Date?, newETA: Date, leadMinutes: Int) -> Bool {
        guard let previousETA else { return true }
        return newETA.timeIntervalSince(previousETA) > TimeInterval(leadMinutes * 60)
    }

    /// The banner's words. Rides say the driver is close, or, once you're in, how far the drop-off is;
    /// deliveries and parcels say the order is close.
    nonisolated static func arrivalAlertTitle(appName: String, category: OrderActivity.Category, minutes: Int,
                                              trip: Bool = false) -> String {
        let when = minutes <= 1 ? "about a minute" : "about \(minutes) min"
        switch category {
        case .ride where trip: return "\(appName): \(when) to your drop-off"
        case .ride: return "\(appName): your ride is \(when) away"
        default: return "\(appName): arriving in \(when)"
        }
    }

    /// Pure (tested): whether this order gets an arrival alert at all. A shipment's "by 9 PM" is the end
    /// of a delivery window, not an arrival time.
    nonisolated static func alertsOnArrival(_ order: OrderActivity) -> Bool {
        order.stage != .delivered && order.shownStep != .arrived && order.shownStep != .attempted
            && !(order.category == .package && order.etaIsDeadline)
    }

    /// The arrival alert for an order whose notification banner is on screen: the sound, and no
    /// banner of its own later.
    private func markArrivalAlertIfDue(_ order: OrderActivity, now: Date) {
        guard Defaults[.orderArrivalAlertEnabled], Self.alertsOnArrival(order), let eta = order.eta else { return }
        let lead = max(1, Defaults[.orderArrivalAlertMinutes])
        guard Self.arrivalAlertDue(eta: eta, now: now, leadMinutes: lead) else { return }
        if let previous = arrivalAlerted[order.id],
           !Self.shouldAlertAgain(previousETA: previous, newETA: eta, leadMinutes: lead) { return }
        arrivalAlerted[order.id] = eta
        if Defaults[.orderArrivalAlertSound] { NSSound(named: "Glass")?.play() }
    }

    /// Whether this order already had its arrival alert.
    func hasArrivalAlert(_ order: OrderActivity) -> Bool { arrivalAlerted[order.id] != nil }

    func checkArrivalAlerts(now: Date = Date()) {
        let ids = Set(orders.map(\.id))
        if arrivalAlerted.keys.contains(where: { !ids.contains($0) }) { arrivalAlerted = arrivalAlerted.filter { ids.contains($0.key) } }
        if liveSeen.keys.contains(where: { !ids.contains($0) }) { liveSeen = liveSeen.filter { ids.contains($0.key) } }
        if liveGone.keys.contains(where: { !ids.contains($0) }) { liveGone = liveGone.filter { ids.contains($0.key) } }
        if announcedStep.keys.contains(where: { !ids.contains($0) }) { announcedStep = announcedStep.filter { ids.contains($0.key) } }
        defer { scheduleArrivalCheck(now: now) }
        guard Defaults[.orderArrivalAlertEnabled] else { return }
        let lead = max(1, Defaults[.orderArrivalAlertMinutes])
        for order in orders where Self.alertsOnArrival(order) {
            guard let eta = order.eta, Self.arrivalAlertDue(eta: eta, now: now, leadMinutes: lead) else { continue }
            if let previous = arrivalAlerted[order.id],
               !Self.shouldAlertAgain(previousETA: previous, newETA: eta, leadMinutes: lead) { continue }
            arrivalAlerted[order.id] = eta
            announcedStep[order.id] = order.shownStep
            pendingSteps[order.id] = nil
            let minutes = max(1, Int((eta.timeIntervalSince(now) / 60).rounded(.up)))
            showBanner(IslandBanner(
                appName: order.appName, bundleID: order.bundleID,
                title: Self.arrivalAlertTitle(appName: order.appName, category: order.category, minutes: minutes,
                                              trip: order.isTrip),
                body: order.headline, isFromIPhone: order.isFromIPhone,
                symbol: Self.symbol(for: order.category), orderID: order.id))
            if Defaults[.orderArrivalAlertSound] { NSSound(named: "Glass")?.play() }
        }
    }

    /// Wakes up when the next order's alert is due, so a notification's "in 30 mins" alerts on time
    /// without polling. Orders that follow a Live Activity are also checked on every read of it.
    private func scheduleArrivalCheck(now: Date) {
        var due: Date?
        if Defaults[.orderArrivalAlertEnabled] {
            let lead = max(1, Defaults[.orderArrivalAlertMinutes])
            due = orders.compactMap { order -> Date? in
                guard Self.alertsOnArrival(order), let eta = order.eta else { return nil }
                if let previous = arrivalAlerted[order.id],
                   !Self.shouldAlertAgain(previousETA: previous, newETA: eta, leadMinutes: lead) { return nil }
                let at = eta.addingTimeInterval(-TimeInterval(lead * 60))
                return at > now ? at : nil
            }.min()
        }
        if let timer = arrivalTimer, let due, timer.isValid, abs(timer.fireDate.timeIntervalSince(due)) < 2 { return }
        arrivalTimer?.invalidate()
        arrivalTimer = nil
        guard let due else { return }
        let timer = Timer(fire: due, interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { OrderTracker.shared.checkArrivalAlerts() }
        }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
        arrivalTimer = timer
    }

    func dismiss(_ order: OrderActivity) {
        if let live = (orders.first { $0.id == order.id } ?? order).liveActivityID { dismissedLiveActivities.insert(live) }
        withAnimation { orders.removeAll { $0.id == order.id } }
        arrivalAlerted[order.id] = nil
        liveSeen[order.id] = nil
        liveGone[order.id] = nil
        announcedStep[order.id] = nil
        pendingSteps[order.id] = nil
        scheduleArrivalCheck(now: Date())
    }

    func dismissAll() {
        withAnimation { orders.removeAll() }
        arrivalAlerted.removeAll()
        liveSeen.removeAll()
        liveGone.removeAll()
        announcedStep.removeAll()
        pendingSteps.removeAll()
        dismissedLiveActivities.removeAll()
        scheduleArrivalCheck(now: Date())
    }

    func symbol(forAppNamed name: String) -> String {
        let app = name.lowercased()
        let category = Self.knownEntry(in: app)?.1 ?? .generic
        return Self.symbol(for: category)
    }

    static func symbol(for category: OrderActivity.Category) -> String {
        switch category {
        case .food: return "takeoutbag.and.cup.and.straw.fill"
        case .grocery: return "cart.fill"
        case .ride: return "car.fill"
        case .package: return "shippingbox.fill"
        case .generic: return "bag.fill"
        }
    }

    /// Short trailing text for the compact island: the time left, or the step in a word.
    static func compactText(for order: OrderActivity, now: Date = Date()) -> String {
        let step = order.shownStep
        if order.stage == .delivered || step.isEnd {
            if step == .cancelled { return "Cancelled" }
            return order.category == .ride ? "Done" : "Delivered"
        }
        if let eta = order.eta, step != .arrived {
            let minutes = Int((eta.timeIntervalSince(now) / 60).rounded(.up))
            if minutes <= 0 { return "Now" }
            if minutes < 60 { return "\(minutes) min" }
            return Self.timeFormatter.string(from: eta)
        }
        return step.shortLabel(kind: order.kind)
    }

    /// When the compact text changes: now, then each whole minute before the ETA.
    static func compactTextChanges(for order: OrderActivity, now: Date) -> [Date] {
        guard let eta = order.eta, eta > now else { return [now] }
        let whole = min(Int(eta.timeIntervalSince(now) / 60), 180)
        return [now] + stride(from: whole, through: 0, by: -1)
            .map { eta.addingTimeInterval(-Double($0) * 60) }
            .filter { $0 > now }
    }

    // MARK: - Parsing

    /// Substring match for longer phrases; whole-word match for short tokens
    /// ("ups", "ola", "eta") so they don't fire inside other words.
    static func matches(_ haystack: String, _ needle: String) -> Bool {
        if needle.count > 4 { return haystack.contains(needle) }
        let pattern = "\\b" + NSRegularExpression.escapedPattern(for: needle) + "\\b"
        return haystack.range(of: pattern, options: .regularExpression) != nil
    }

    private func cleanup() {
        let now = Date()
        let kept = orders.filter { order in
            if order.stage == .delivered { return now.timeIntervalSince(order.updated) < 15 * 60 }
            // An order its Live Activity still shows stays, however long its text hasn't changed.
            if order.liveActivityID != nil, let seen = liveSeen[order.id], now.timeIntervalSince(seen) < 120 { return true }
            return now.timeIntervalSince(order.updated) < 3 * 3600
        }
        if kept.count != orders.count { withAnimation { orders = kept } }
    }

    static func guessCategory(_ text: String) -> OrderActivity.Category {
        if text.contains("ride") || text.contains("driver") || text.contains("trip") || text.contains("captain") { return .ride }
        if text.contains("shipped") || text.contains("package") || text.contains("parcel") || text.contains("courier") { return .package }
        if text.contains("food") || text.contains("restaurant") || text.contains("meal") { return .food }
        return .generic
    }

    static func stage(from text: String) -> OrderActivity.Stage? {
        let rules: [(OrderActivity.Stage, [String])] = [
            (.delivered, ["has been delivered", "was delivered", "delivered", "enjoy your", "order complete",
                          "completed", "trip ended", "you have arrived", "thanks for riding", "rate your"]),
            (.arriving, ["arriving", "nearby", "almost there", "reached", "at your door", "has arrived", "is here",
                         "arrived", "outside", "at your location", "few minutes away", "1 min away", "2 mins away"]),
            (.onTheWay, ["on the way", "on its way", "out for delivery", "out-for-delivery", "picked up", "en route",
                         "heading to", "is coming", "started", "dispatched from", "in transit"]),
            (.preparing, ["preparing", "being prepared", "packed", "packing", "accepted", "confirmed", "assigned",
                          "shipped", "dispatched", "ready", "cooking", "getting your order"]),
            (.placed, ["placed", "received your order", "booked", "order received"]),
        ]
        for (stage, words) in rules where words.contains(where: { text.contains($0) }) {
            return stage
        }
        return nil
    }

    /// Lowercased, with "p.m." written "pm".
    private static func normalizedTimes(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "a.m.", with: "am").replacingOccurrences(of: "p.m.", with: "pm")
    }

    /// Pure (tested): "1 hr 10 mins", "1h 5m", "2 hours and 15 minutes", in seconds.
    static func hoursAndMinutes(in text: String) -> TimeInterval? {
        let pattern = #"\b(\d{1,2})\s*(?:h|hrs?|hours?)\s*(?:and\s+)?(\d{1,2})\s*(?:m|mins?|minutes?)\b"#
        let lower = text.lowercased()
        guard let match = lower.range(of: pattern, options: .regularExpression), !isElapsed(lower, match) else { return nil }
        let numbers = lower[match].components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init)
        guard numbers.count == 2, numbers[0] < 24, numbers[1] < 60 else { return nil }
        return TimeInterval(numbers[0] * 3600 + numbers[1] * 60)
    }

    /// Pure (tested): the duration at `match` is time gone by, not time left: "5 mins ago", "waiting
    /// for 2 min", "delayed by 10 mins".
    static func isElapsed(_ text: String, _ match: Range<String.Index>) -> Bool {
        let after = text[match.upperBound...].prefix(6).trimmingCharacters(in: .whitespaces)
        if after.hasPrefix("ago") { return true }
        let before = String(text[..<match.lowerBound].suffix(24)).trimmingCharacters(in: .whitespaces)
        if before.range(of: #"\b(?:waiting|waited|for|since|took|taken|spent|delayed by|late by)$"#,
                        options: .regularExpression) != nil { return true }
        // How long it took: "<name> reached your location in 35 minutes", "Order arrived in 10 minutes".
        let sentence = String(text[..<match.lowerBound].suffix(48)).trimmingCharacters(in: .whitespaces)
        return sentence.range(of: #"\b(?:reached|arrived|delivered|came)\b(?:(?!will|arriv|reach)[^.!?\n,]){0,30}\bin$"#,
                              options: .regularExpression) != nil
    }

    static func eta(from rawText: String, now: Date = Date()) -> Date? {
        let text = normalizedTimes(rawText)
        if let combined = hoursAndMinutes(in: text) { return now.addingTimeInterval(combined) }
        // "in 10-12 mins", "12 min away", "arriving in 5 minutes"; not "placed 5 mins ago".
        var searchRange = text.startIndex..<text.endIndex
        while let match = text.range(of: #"(\d{1,3})\s*(?:-|–|to)?\s*(\d{1,3})?\s*(?:mins?|minutes?)\b"#,
                                     options: .regularExpression, range: searchRange) {
            let numbers = text[match].components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init)
            if let minutes = numbers.max(), minutes > 0, minutes < 600, !isElapsed(text, match) {
                return now.addingTimeInterval(TimeInterval(minutes * 60))
            }
            searchRange = match.upperBound..<text.endIndex
        }
        // "in 1 hr", "2 hours"
        if let match = text.range(of: #"(\d{1,2})\s*(?:hrs?|hours?)\b"#, options: .regularExpression) {
            let numbers = text[match].components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init)
            if let hours = numbers.first, hours > 0, hours < 24 { return now.addingTimeInterval(TimeInterval(hours * 3600)) }
        }
        // "by 7:45 pm", "by 9 pm" without minutes, "7:45 · pm" from two labels; not "placed at 11:06 am".
        if let match = firstClock(in: text, #"(\d{1,2}):(\d{2})(?:\s*[·•,]?\s*(am|pm)\b)?"#)
            ?? firstClock(in: text, #"(?<![:\d])\b(\d{1,2})\s*(am|pm)\b"#) {
            let token = String(text[match])
            let digits = token.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init)
            guard let first = digits.first, first <= 24, (digits.count == 1 ? true : digits[1] < 60) else { return nil }
            var hour = first
            let minute = digits.count >= 2 ? digits[1] : 0
            if token.contains("pm"), hour < 12 { hour += 12 }
            if token.contains("am"), hour == 12 { hour = 0 }
            // Without AM/PM, "7:45" is whichever 7:45 comes first.
            let saysHalf = token.contains("am") || token.contains("pm")
            let hours = !saysHalf && (1...11).contains(hour) ? [hour, hour + 12] : [hour]
            let dates = hours.compactMap { hour -> Date? in
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: now)
                comps.hour = hour
                comps.minute = minute
                guard var date = Calendar.current.date(from: comps) else { return nil }
                if date < now.addingTimeInterval(-600) { date = date.addingTimeInterval(86400) }
                return date.timeIntervalSince(now) < 12 * 3600 ? date : nil
            }
            return dates.min()
        }
        return nil
    }

    /// The first clock time matching `pattern` that isn't when something already happened.
    private static func firstClock(in text: String, _ pattern: String) -> Range<String.Index>? {
        var searchRange = text.startIndex..<text.endIndex
        while let match = text.range(of: pattern, options: .regularExpression, range: searchRange) {
            if !isPastEvent(text, match) { return match }
            searchRange = match.upperBound..<text.endIndex
        }
        return nil
    }

    /// Pure (tested): the time at `match` is when something happened, not when it will: Zomato's
    /// "Order placed at 11:06 AM", "Arrived at 11:38 AM", "Delivered at 1:13 PM".
    static func isPastEvent(_ text: String, _ match: Range<String.Index>) -> Bool {
        let before = String(text[..<match.lowerBound].suffix(28))
        return before.range(of: #"\b(?:placed|ordered|arrived|delivered|booked|picked up|confirmed|accepted|reached|started|completed|paid|received|cancell?ed|canceled|dispatched|shipped|packed)\s+(?:at|on)\s*:?\s*$"#,
                            options: .regularExpression) != nil
    }

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        return f
    }()
}
