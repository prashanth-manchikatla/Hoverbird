//
//  OrderSteps.swift
//  Hoverbird
//
//  The steps an order goes through, finer than its Stage, as each kind of app tells them: a food
//  order is prepared, its delivery partner reaches the restaurant, picks it up…; quick commerce packs
//  it in minutes (no restaurant); a ride finds a driver, who arrives, then the trip; a shipment is
//  shipped, out for delivery, maybe attempted. Apps skip steps; Hoverbird shows each one it's told.
//

import Foundation

/// How an app's orders go: which steps it has, and the words for them.
enum OrderKind: Equatable {
    case food, quickCommerce, ride, parcel, shipment, generic

    static func of(category: OrderActivity.Category, name: String, source: String = "") -> OrderKind {
        switch category {
        case .food: return .food
        case .grocery: return .quickCommerce
        case .ride: return .ride
        case .generic: return .generic
        case .package:
            let lower = (name + " " + source).lowercased()
            let parcel = ["parcel", "connect", "courier", "porter", "genie", "borzo", "send packages"]
            return parcel.contains { lower.contains($0) } ? .parcel : .shipment
        }
    }

    /// The steps this kind of order goes through, in order (for the progress bar).
    var steps: [OrderStep] {
        switch self {
        case .food: return [.placed, .accepted, .preparing, .packed, .partnerAssigned, .atPickup, .pickedUp, .onTheWay,
                            .arriving, .arrived, .delivered]
        case .quickCommerce: return [.placed, .accepted, .packing, .packed, .partnerAssigned, .atPickup, .onTheWay,
                                     .arriving, .arrived, .delivered]
        case .ride: return [.searching, .placed, .partnerAssigned, .onTheWay, .arriving, .arrived, .onTrip, .nearDropOff,
                            .delivered]
        case .parcel: return [.searching, .placed, .partnerAssigned, .atPickup, .pickedUp, .onTheWay, .arriving, .arrived,
                              .delivered]
        case .shipment: return [.placed, .packing, .packed, .shipped, .onTheWay, .arriving, .attempted, .delivered]
        case .generic: return [.placed, .preparing, .onTheWay, .arriving, .delivered]
        }
    }
}

/// A step of an order. Raw values are the order steps come in; an order only moves forward (and to
/// Delivered or Cancelled from anywhere).
enum OrderStep: Int, CaseIterable, Comparable {
    case searching = 0      // finding a driver / delivery partner
    case placed             // order placed / received / ride booked
    case accepted           // confirmed by the restaurant or store
    case preparing          // food being prepared
    case packing            // being packed
    case packed             // packed / food ready
    case shipped            // shipped / in transit
    case partnerAssigned    // a delivery partner or driver is assigned (heading to the restaurant, store or pickup)
    case atPickup           // the partner reached the restaurant, store or parcel pickup
    case pickedUp           // picked up
    case onTheWay           // out for delivery / on the way / the driver is coming
    case arriving           // a few minutes away
    case arrived            // at your door / the driver is at your pickup
    case onTrip             // a ride, on the trip
    case nearDropOff        // a ride, almost at the drop-off
    case attempted          // a shipment: delivery attempted, it'll come again
    case delivered          // delivered / trip completed
    case cancelled          // cancelled

    static func < (a: OrderStep, b: OrderStep) -> Bool { a.rawValue < b.rawValue }

    /// The coarse stage the rest of Hoverbird uses (alerts, the stage bar, sorting).
    var stage: OrderActivity.Stage {
        switch self {
        case .searching, .placed: return .placed
        case .accepted, .preparing, .packing, .packed, .shipped, .partnerAssigned, .atPickup: return .preparing
        case .pickedUp, .onTheWay, .onTrip, .attempted: return .onTheWay
        case .arriving, .arrived, .nearDropOff: return .arriving
        case .delivered, .cancelled: return .delivered
        }
    }

    var isEnd: Bool { self == .delivered || self == .cancelled }

    /// The step a stage means when the text said no more than that ("on the way").
    static func standard(for stage: OrderActivity.Stage, kind: OrderKind, trip: Bool = false) -> OrderStep {
        if trip, kind == .ride, stage != .delivered { return stage == .arriving ? .nearDropOff : .onTrip }
        switch stage {
        case .placed: return .placed
        case .preparing:
            switch kind {
            case .ride, .parcel: return .partnerAssigned
            case .quickCommerce: return .packing
            case .shipment: return .shipped
            case .food, .generic: return .preparing
            }
        case .onTheWay: return .onTheWay
        case .arriving: return .arriving
        case .delivered: return .delivered
        }
    }

    // MARK: Reading the text

    private static func has(_ text: String, _ phrases: [String]) -> Bool { phrases.contains { text.contains($0) } }
    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// Pure (tested): what's still to come is no step yet. Blinkit's "We'll assign a delivery partner as
    /// soon as your order is packed", Swiggy's "Our delivery executive will pick it up soon", "will be
    /// delivered by 9 PM": each such clause goes, to the end of its sentence or line.
    static func withoutFutureClauses(_ text: String) -> String {
        text.replacingOccurrences(
            of: #"\b(?:we'll|we will|we would|will be (?!delivering\b|your\b)|will soon|will reach|will arrive|will come|will pick|will get|as soon as|once (?:your|the|it|its|our|we)\b|after (?:your|the|it)\b)[^.!?\n·•|]*"#,
            with: " ", options: .regularExpression)
    }

    /// Pure (tested): another driver or partner instead of the one coming, which isn't the end of the
    /// order: Namma Yatri's "Ride cancelled! We are allocating another driver", Rapido's "We have
    /// updated your captain".
    static func reassignment(in text: String) -> OrderStep? {
        if has(text, ["allocating another", "allocating a new", "finding another", "finding you another", "finding a new",
                      "searching for another", "searching for a new", "looking for another", "looking for a new",
                      "assigning another", "assigning a new", "reassigning", "re-assigning"]) {
            return .searching
        }
        if has(text, ["updated your captain", "updated your driver", "updated your delivery partner", "new captain",
                      "new driver", "new delivery partner", "new valet", "new rider", "reassigned", "re-assigned",
                      "partner has changed", "partner has been changed", "driver has changed", "driver has been changed",
                      "captain has changed", "captain has been changed", "changed your delivery partner"]) {
            return .partnerAssigned
        }
        return nil
    }

    /// Whether the update brings another driver or partner (the order goes back to that step).
    static func isReassignment(_ text: String) -> Bool { reassignment(in: normalized(text)) != nil }

    private static func normalized(_ text: String) -> String {
        withoutFutureClauses(text.lowercased().replacingOccurrences(of: "’", with: "'"))
    }

    private static let deliveredPhrases = [
        "has been delivered", "was delivered", "is delivered", "order delivered", "delivered successfully",
        "successfully delivered", "delivered in ", "delivered at ", "parcel delivered", "package delivered",
        "has delivered your", "delivered your order", "order arrived", "deliver ho", "enjoy your meal",
        "enjoy your food", "enjoy your order", "order complete", "trip complete", "ride complete", "trip ended",
        "ride ended", "trip finished", "ride finished", "trip is complete", "ride is complete", "trip has been completed",
        "ride has been completed", "trip has ended", "ride has ended", "you have arrived", "you've arrived",
        "you have reached your destination", "reached your destination", "reached the destination",
        "arrived at your destination", "dropped off", "thanks for riding", "you rode with", "hope you enjoyed",
        "please pay your", "rate your", "how was your", "delivered!", "delivered.",
    ]
    private static let notDeliveredPhrases = [
        "to be delivered", "be delivered by", "being delivered", "get delivered", "gets delivered", "delivered within",
        "will deliver", "get it delivered", "get them delivered", "delivered to your door in", "can be delivered",
        "not delivered", "not been delivered", "undeliver", "couldn't be delivered", "could not be delivered",
        "wasn't delivered", "yet to be delivered",
    ]
    private static let cancelledPhrases = [
        "has been cancelled", "has been canceled", "was cancelled", "was canceled", "order cancelled", "order canceled",
        "ride cancelled", "ride canceled", "trip cancelled", "trip canceled", "booking cancelled", "booking canceled",
        "cancelled your", "canceled your", "is cancelled", "is canceled", "got cancelled", "had to cancel",
        "cancelled the ride", "canceled the ride", "cancelled the trip", "canceled the trip", "cancelled the order",
        "canceled the order", "could not be fulfilled", "couldn't be fulfilled", "unable to fulfil", "no drivers found",
        "no driver found", "no captains found", "no captain found", "couldn't find a driver", "could not find a driver",
        "couldn't find a captain", "could not find a captain", "search has expired", "request has expired",
        "booking has expired",
    ]
    private static let attemptPhrases = [
        "delivery attempt", "attempted delivery", "delivery was attempted", "couldn't deliver", "could not deliver",
        "unable to deliver", "missed your delivery", "we missed you", "delivery failed", "failed delivery",
        "delivery unsuccessful", "unsuccessful delivery", "reattempt", "re-attempt", "undeliverable", "not delivered",
        "tried reaching you", "tried to reach you", "tried to deliver", "tried delivering",
    ]
    private static let searchingPhrases = ["looking for", "finding", "searching for", "connecting you", "requesting a",
                                           "allocating"]
    private static let arrivingPhrases = [
        "arriving", "arrives in", "almost there", "almost here", "nearby", "around the corner", "few minutes away",
        "mins away", "min away", "minutes away", "minute away", "close to you", "about to reach", "reaching soon",
        "reaching you", "approaching", "be there to collect", "get ready to collect", "be ready to collect",
        "get ready to meet", "next stop",
    ]
    private static let onTheWayPhrases = [
        "out for delivery", "out-for-delivery", "on the way", "on its way", "on his way", "on her way", "is coming",
        "en route", "heading your way", "heading to you", "headed your way", "heading to your", "on the move",
        "coming to you", "rushing to you", "zooming", "dispatched", "in transit",
    ]
    private static let assignedPhrases = [
        "is your delivery partner", "is your delivery executive", "is your valet", "is your rider", "is your courier",
        ", your delivery partner", "will be your", "is delivering your", "will be delivering", "delivery partner assigned",
        "partner assigned", "rider assigned", "valet assigned", "executive assigned", "agent assigned", "courier assigned",
        "has been assigned", "is assigned", "assigned to your", "partner allotted", "partner allocated",
    ]
    /// Who's said to be there, so "at the restaurant" is the partner and not the food.
    private static let partnerWords = ["partner", "valet", "executive", "rider", "driver", "captain", "agent", "associate",
                                       "courier", "i'm", "i am", "he's", "she's", "is waiting"]

    /// Pure (tested): the step an update's text tells, for this kind of app; nil when it doesn't say.
    /// The most specific rule wins: "reached the restaurant" isn't "arrived"; "on the way to the
    /// restaurant" isn't on the way to you; "Arriving tomorrow" is a shipment's day, not its minutes.
    static func detect(_ raw: String, kind: OrderKind) -> OrderStep? {
        let text = normalized(raw)
        if let step = reassignment(in: text) { return step }
        if !has(text, notDeliveredPhrases),
           has(text, deliveredPhrases) || text.hasSuffix("delivered") || matches(text, #"^\W*delivered\b"#) {
            return .delivered
        }
        if has(text, cancelledPhrases) { return .cancelled }
        if has(text, attemptPhrases) { return kind == .shipment || kind == .parcel ? .attempted : nil }
        switch kind {
        case .ride: return rideStep(text)
        case .shipment: return shipmentStep(text)
        case .food, .quickCommerce, .parcel, .generic: break
        }
        if let step = pickupStep(text, kind: kind) { return step }
        if has(text, ["reached your location", "reached your address", "reached your doorstep", "at your doorstep",
                      "at doorstep", "at your door", "is at your location", "at your location", "is outside",
                      "waiting outside", "has arrived", "arrived at your", "arrived at location", "arrived at the location",
                      "arrived at the drop", "is here", "reached your building", "at your gate", "reached the drop",
                      "at the drop location", "reached your home", "i've arrived", "i have arrived", "i'm here", "i am here"]) {
            return .arrived
        }
        if has(text, searchingPhrases) { return .searching }
        if has(text, arrivingPhrases) { return .arriving }
        let moving = has(text, onTheWayPhrases)
        if has(text, ["picked up", "collected your", "pick up done"]),
           !has(text, ["to be picked up", "yet to be picked up", "not picked up", "not been picked up"]) {
            return moving ? .onTheWay : .pickedUp  // "picked up your order and on the way"
        }
        if moving { return .onTheWay }
        if has(text, assignedPhrases) { return .partnerAssigned }
        return earlyStep(text, kind: kind)
    }

    /// A ride: the driver (Rapido's captain) is found, comes, arrives; then the trip.
    private static func rideStep(_ text: String) -> OrderStep? {
        if has(text, ["has arrived", "is here", "is waiting", "waiting for you", "arrived at your pickup", "at your pickup",
                      "reached your pickup", "reached the pickup", "at the pickup point", "has reached", "is outside",
                      "reached your location", "driver arrived", "captain arrived", "i've arrived", "i have arrived",
                      "i'm here", "i am here"]) {
            return .arrived
        }
        if has(text, ["approaching your destination", "almost at your destination", "nearing your destination",
                      "about to reach your destination", "close to your destination", "approaching your drop",
                      "nearing your drop", "almost at your drop", "close to your drop", "near your drop"])
            || (text.contains("almost there") && has(text, ["destination", "drop"])) {
            return .nearDropOff
        }
        if OrderTracker.isTrip(text) { return .onTrip }
        if has(text, searchingPhrases) { return .searching }
        if has(text, arrivingPhrases) { return .arriving }
        if has(text, ["on the way", "on its way", "on his way", "on her way", "is coming", "en route", "heading your way",
                      "heading to you", "coming to pick you up", "coming to you", "pickup in", "pick-up in", "pick up in",
                      "zooming"]) {
            return .onTheWay
        }
        if has(text, ["is your driver", "is your captain", "will be your", "driver assigned", "captain assigned",
                      "driver allotted", "captain allotted", "driver allocated", "accepted your ride", "accepted your request",
                      "accepted your booking", "has been assigned", "is assigned", "assigned to your"]) {
            return .partnerAssigned
        }
        if has(text, ["confirmed", "accepted", "booked"]) { return .placed }
        return nil
    }

    /// A shipment (Amazon, Flipkart, couriers): its days in transit, then the last mile.
    private static func shipmentStep(_ text: String) -> OrderStep? {
        if has(text, ["at your doorstep", "at your door", "at doorstep"]) { return .arrived }
        if has(text, ["next stop", "almost there", "arriving now", "around the corner", "few minutes away", "mins away",
                      "min away", "minutes away", "nearby"])
            || matches(text, #"\b(?:arriving|arrives)\s+in\s+\d{1,3}\s*(?:mins?|minutes?)\b"#)
            || matches(text, #"\b[1-3]\s+stops?\s+away\b"#) {
            return .arriving
        }
        if has(text, ["out for delivery", "out-for-delivery", "stops away", "on the way to you", "on its way to you",
                      "coming to you", "heading to you", "heading your way", "driver is on the way"]) {
            return .onTheWay
        }
        if has(text, ["manifested", "label created"]) { return .placed }
        // "Arriving Thursday", "Arriving today" (before it's out for delivery), "At your nearest hub".
        if has(text, ["shipped", "dispatched", "in transit", "on the way", "on its way", "hub", "facility", "has left",
                      "picked up", "arriving", "arrives", "expected", "delivery by", "delivery on", "estimated delivery"]) {
            return .shipped
        }
        return earlyStep(text, kind: .shipment)
    }

    /// At the restaurant, store or parcel pickup, or heading there.
    private static func pickupStep(_ text: String, kind: OrderKind) -> OrderStep? {
        let places = "(?:restaurant|store|outlet|shop|kitchen|dark store|warehouse)"
        if kind == .parcel {
            if has(text, ["reached the pickup", "reached pickup", "reached your pickup", "arrived at pickup",
                          "arrived at the pickup", "arrived at your pickup", "arrived at my pickup", "at the pickup location",
                          "at pickup location", "at your pickup", "at the pickup point"]) {
                return .atPickup
            }
            if has(text, ["trip started", "trip has started", "started the trip"]) { return .onTheWay }  // Porter: loaded, off to the drop
            if has(text, ["for pickup", "for pick up", "for pick-up", "to pick up", "to pickup", "to the pickup", "pickup in",
                          "pick up in"]),
               has(text, ["arriving", "on the way", "on his way", "on her way", "heading", "min away", "mins away",
                          "minutes away", "coming", "en route"]) {
                return .partnerAssigned
            }
        }
        // "Delivery partner is at the restaurant", "I've reached the store", Zomato's "Collecting your order".
        if matches(text, #"\b(?:reached(?: at)?|arrived at|waiting at|is at|are at)\s+(?:the\s+)?"# + places + #"\b"#)
            || (matches(text, #"\bat the "# + places + #"\b"#) && has(text, partnerWords))
            || has(text, ["collecting your order", "collecting the order", "waiting for your order at", "waiting for the food",
                          "waiting for your food", "waiting for the order"]) {
            return .atPickup
        }
        // Swiggy's "<name> has arrived at <the restaurant's name>": somewhere that isn't you.
        if kind == .food, matches(text, #"\b(?:arrived at|reached)\s+(?!(?:at\b|your|you|my|the location|location|the drop|drop|doorstep|the door|door|destination|the destination|home|near|the gate|gate|the building|building|the society|society|the entrance|entrance|the lobby|lobby|security|the security|\d))\w"#) {
            return .atPickup
        }
        // "<name> is on the way to the restaurant", Uber Eats' "Heading to store".
        if matches(text, #"\b(?:on (?:the|his|her|their|its) way|heading|headed|going|en route|rushing) to (?:the )?"# + places + #"\b"#)
            || matches(text, #"\b(?:on (?:the|his|her|their) way|heading|going|coming) to pick ?up (?:your|the) (?:order|food|items)"#) {
            return .partnerAssigned
        }
        return nil
    }

    /// Before anyone's on the way: packed, packing, preparing, confirmed, placed.
    private static func earlyStep(_ text: String, kind: OrderKind) -> OrderStep? {
        let packed = ["is packed", "are packed", "been packed", "order packed", "items packed", "packed and", "packed!",
                      "packed.", "packing done", "packing complete"]
        if has(text, ["packing", "being packed", "getting packed", "packed soon", "shopping in progress", "shopping for your",
                      "being picked"]), !has(text, packed) {
            return .packing
        }
        if has(text, packed + ["is ready", "food is ready", "order is ready", "ready for pickup", "ready to ship"])
            || text.hasSuffix("packed") {
            return .packed
        }
        if has(text, ["preparing", "being prepared", "cooking", "in the kitchen", "being made", "getting your food ready",
                      "getting ready", "baking", "in the oven"]) {
            return kind == .quickCommerce ? .packing : .preparing
        }
        if has(text, ["accepted", "confirmed"]) { return kind == .parcel ? .placed : .accepted }
        if has(text, ["order placed", "placed your order", "placed successfully", "order received", "received your order",
                      "we've got your order", "got your order", "booked", "ordered", "confirming", "waiting for restaurant",
                      "waiting for the restaurant", "under process"])
            || matches(text, #"^\W*placed\b"#) {
            return .placed
        }
        if has(text, searchingPhrases) { return .searching }
        return nil
    }

    /// Pure (tested): "Arriving in 12 mins" isn't Arriving yet (that starts a few minutes out): it's
    /// what the rest of the text says ("being prepared"), or on the way. A shipment's "Arriving today"
    /// stays: it's the day, not the minutes.
    static func refined(_ step: OrderStep?, text: String, kind: OrderKind, eta: Date?, now: Date,
                        within: TimeInterval = 5 * 60) -> OrderStep? {
        guard step == .arriving, kind != .shipment, let eta, eta.timeIntervalSince(now) > within else { return step }
        let rest = detect(text.lowercased().replacingOccurrences(of: "arriving", with: ""), kind: kind)
        if let rest, rest < .arriving { return rest }
        return .onTheWay
    }

    // MARK: Words and symbols

    /// Who brings it, in the app's own word: Rapido's "Captain", Uber Eats' "Courier", Porter's "Driver
    /// partner", Amazon's "Delivery associate"; else a ride's "Driver", everyone else's "Delivery partner".
    static func partnerNoun(kind: OrderKind, appName: String) -> String {
        let app = appName.lowercased()
        if app.contains("rapido") { return "Captain" }
        if app.contains("uber eats") { return "Courier" }
        if app.contains("porter") { return "Driver partner" }
        if app.contains("amazon") { return "Delivery associate" }
        switch kind {
        case .ride: return "Driver"
        case .parcel: return app.contains("uber") ? "Driver" : "Delivery partner"
        case .food, .quickCommerce, .shipment, .generic: return "Delivery partner"
        }
    }

    /// The island's short line for this step ("Delivery partner at the restaurant", "Captain has arrived").
    func label(kind: OrderKind, appName: String) -> String {
        let who = Self.partnerNoun(kind: kind, appName: appName)
        let ride = kind == .ride
        switch self {
        case .searching: return ride ? "Finding your \(who.lowercased())" : "Finding a \(who.lowercased())"
        case .placed:
            switch kind {
            case .ride: return "Ride booked"
            case .parcel: return "Parcel booked"
            case .shipment: return "Ordered"
            default: return "Order placed"
            }
        case .accepted: return "Order confirmed"
        case .preparing: return kind == .food ? "Preparing your food" : "Preparing your order"
        case .packing: return "Packing your order"
        case .packed: return kind == .food ? "Food is ready" : "Order packed"
        case .shipped: return "Shipped"
        case .partnerAssigned: return "\(who) assigned"
        case .atPickup:
            switch kind {
            case .food: return "\(who) at the restaurant"
            case .parcel: return "\(who) at the pickup"
            default: return "\(who) at the store"
            }
        case .pickedUp: return kind == .parcel ? "Parcel picked up" : "Order picked up"
        case .onTheWay:
            switch kind {
            case .ride: return "\(who) on the way"
            case .shipment: return "Out for delivery"
            case .parcel: return "Parcel on the way"
            default: return "On the way"
            }
        case .arriving:
            switch kind {
            case .ride: return "\(who) arriving"
            case .shipment: return "Arriving soon"
            default: return "Arriving"
            }
        case .arrived: return ride ? "\(who) has arrived" : "\(who) at your door"
        case .onTrip: return "On your trip"
        case .nearDropOff: return "Almost at your drop-off"
        case .attempted: return "Delivery attempted"
        case .delivered:
            switch kind {
            case .ride: return appName.lowercased().contains("rapido") ? "Ride completed" : "Trip completed"
            case .parcel: return "Parcel delivered"
            default: return "Delivered"
            }
        case .cancelled: return ride ? "Ride cancelled" : "Order cancelled"
        }
    }

    /// The step in a word, for the island's right side when there's no time to show.
    func shortLabel(kind: OrderKind) -> String {
        switch self {
        case .searching: return "Finding"
        case .placed: return kind == .ride ? "Booked" : "Placed"
        case .accepted: return "Confirmed"
        case .preparing: return "Preparing"
        case .packing: return "Packing"
        case .packed: return kind == .food ? "Ready" : "Packed"
        case .shipped: return "Shipped"
        case .partnerAssigned: return "Assigned"
        case .atPickup: return "Picking up"
        case .pickedUp: return "Picked up"
        case .onTheWay: return "On way"
        case .arriving: return "Arriving"
        case .arrived: return "Arrived"
        case .onTrip: return "On trip"
        case .nearDropOff: return "Almost"
        case .attempted: return "Missed"
        case .delivered: return kind == .ride ? "Done" : "Delivered"
        case .cancelled: return "Cancelled"
        }
    }

    /// The step as a symbol: Swiggy's compact island shows exactly this (the stage's icon on the left,
    /// the ETA on the right).
    func symbol(kind: OrderKind) -> String {
        switch self {
        case .searching: return "magnifyingglass"
        case .placed:
            switch kind {
            case .food: return "takeoutbag.and.cup.and.straw.fill"
            case .ride: return "car.fill"
            case .parcel, .shipment: return "shippingbox.fill"
            case .quickCommerce, .generic: return "bag.fill"
            }
        case .accepted: return "hand.thumbsup.fill"
        case .preparing: return kind == .food ? "frying.pan.fill" : "basket.fill"
        case .packing: return "basket.fill"
        case .packed: return kind == .food ? "takeoutbag.and.cup.and.straw.fill" : "shippingbox.fill"
        case .shipped: return "box.truck.fill"
        case .partnerAssigned: return kind == .ride ? "car.fill" : "person.fill.checkmark"
        case .atPickup: return kind == .food ? "fork.knife" : (kind == .parcel ? "mappin.and.ellipse" : "storefront.fill")
        case .pickedUp: return kind == .parcel ? "shippingbox.fill" : "bag.fill"
        case .onTheWay:
            switch kind {
            case .ride: return "car.fill"
            case .shipment: return "box.truck.fill"
            default: return "scooter"
            }
        case .arriving: return kind == .ride ? "car.fill" : "location.fill"
        case .arrived: return kind == .ride ? "hand.wave.fill" : "house.fill"
        case .onTrip: return "point.topleft.down.to.point.bottomright.curvepath.fill"
        case .nearDropOff: return "flag.checkered"
        case .attempted: return "exclamationmark.triangle.fill"
        case .delivered: return "checkmark"
        case .cancelled: return "xmark"
        }
    }

    /// Every symbol the steps use (tests check each exists on this macOS).
    static var allSymbols: [String] {
        let kinds: [OrderKind] = [.food, .quickCommerce, .ride, .parcel, .shipment, .generic]
        return Array(Set(kinds.flatMap { kind in allCases.map { $0.symbol(kind: kind) } })).sorted()
    }

    // MARK: Progress

    /// How far along the order is (0…1), for the progress bar: the step's place in its kind's
    /// sequence; while it's moving (on the way, on the trip, arriving) the ETA carries it toward the
    /// next step, the last stretch being the last 5 minutes (like Uber's, where the end of the bar is
    /// the last minutes), so the bar never sits still while it's close.
    func progress(kind: OrderKind, eta: Date?, now: Date) -> Double {
        if isEnd { return 1 }
        let steps = kind.steps
        let index = steps.firstIndex(of: self)
            ?? steps.lastIndex(where: { $0 < self }) ?? 0
        let span: TimeInterval
        switch self {
        case .onTheWay, .pickedUp: span = 20 * 60
        case .onTrip: span = 30 * 60
        case .arriving, .nearDropOff: span = 5 * 60
        default: span = 0
        }
        var position = Double(index)
        if span > 0, let eta {
            let left = min(max(eta.timeIntervalSince(now), 0), span)
            position += 0.9 * (1 - left / span)
        }
        return min(1, max(0.04, position / Double(max(1, steps.count - 1))))
    }
}
