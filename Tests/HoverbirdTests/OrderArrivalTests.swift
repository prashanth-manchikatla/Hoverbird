//
//  OrderArrivalTests.swift
//  HoverbirdTests
//
//  Orders follow the app's own Live Activity (menu bar, macOS 26): the ETA in its text, which app
//  it belongs to, that a notification's older "in 30 min" doesn't overwrite it, and the one-time
//  "arriving" alert a few minutes before.
//

import AppKit
import Defaults
@testable import Hoverbird

/// Today at hh:mm in this Mac's time zone (the parser reads clock times the same way).
private func today(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
    var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
    comps.hour = hour
    comps.minute = minute
    comps.second = second
    return Calendar.current.date(from: comps)!
}

private func seconds(_ eta: Date?, from now: Date) -> Int? {
    eta.map { Int($0.timeIntervalSince(now).rounded()) }
}

private func activity(_ app: String?, _ title: String, detail: String = "", id: String? = nil) -> MirroredLiveActivity {
    MirroredLiveActivity(id: id ?? "la-\(app ?? title)", appName: app, title: title, detail: detail,
                         allText: [title, detail].filter { !$0.isEmpty }, frame: nil)
}

private func notification(_ app: String, _ title: String, _ body: String = "", at date: Date) -> MirroredNotification {
    MirroredNotification(id: UUID(), appName: app, title: title, body: body, date: date, isFromIPhone: true, bundleID: nil)
}

/// Runs `body` with a clean tracker and the arrival alert off (no banners or sounds from tests).
@MainActor
private func withCleanTracker(_ body: (OrderTracker) -> Void) {
    let tracker = OrderTracker.shared
    let alertsWere = Defaults[.orderArrivalAlertEnabled]
    Defaults[.orderArrivalAlertEnabled] = false
    tracker.bannerSink = { _ in }  // banners stay in the test
    tracker.dismissAll()
    defer { tracker.dismissAll(); tracker.bannerSink = nil; Defaults[.orderArrivalAlertEnabled] = alertsWere }
    body(tracker)
}

@MainActor
private func service(_ app: String?, _ title: String, detail: String = "") -> String? {
    OrderTracker.knownApp(for: activity(app, title, detail: detail)).map { "\($0.0)/\($0.1.rawValue)" }
}

let orderArrivalTests = TestSuite("Order arrival", [
    test("reads durations from a Live Activity") {
        let now = today(12, 40)
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "Arriving in 12 mins", now: now), from: now), 720)
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "On the way · 10-12 min", now: now), from: now), 720, "a range counts as its end")
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "Driver 8m away", now: now), from: now), 480)
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "Arriving in 1 hr", now: now), from: now), 3600)
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "Arriving · 0 min", now: now), from: now), 0)
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "Captain is 150 m away · 2 min", now: now), from: now), 120,
                    "a distance isn't minutes")
    },
    test("reads clock times and countdowns") {
        let now = today(12, 40)
        expectEqual(OrderTracker.liveActivityETA(from: "Arriving by 1:20 PM", now: now), today(13, 20))
        expectEqual(OrderTracker.liveActivityETA(from: "Arriving 13:05", now: now), today(13, 5), "a 24-hour time in the next 3 hours")
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "08:41", now: now), from: now), 8 * 60 + 41,
                    "not a time in the next 3 hours, so a countdown")
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "1:02:03", now: now), from: now), 3723)
    },
    test("no ETA in text that has none") {
        let now = today(12, 40)
        for text in ["Order placed", "Rider assigned", "Preparing your food · 2 items", "Captain Ravi · TS09 EM 4821", "4.2 km", "Captain is 150 m away", "300m away"] {
            expectNil(OrderTracker.liveActivityETA(from: text, now: now), text)
        }
    },
    test("which app a Live Activity belongs to") {
        expectEqual(OrderTracker.knownApp(for: activity("Swiggy", "Arriving in 9 mins"))?.1, .food)
        expectEqual(OrderTracker.knownApp(for: activity("Uber", "Driver 4 min away"))?.1, .ride)
        expectEqual(OrderTracker.knownApp(for: activity("Uber Eats", "Arriving in 9 mins"))?.1, .food)
        expectEqual(OrderTracker.knownApp(for: activity(nil, "Rapido · Captain 3 min away"))?.1, .ride)
        expectNil(OrderTracker.knownApp(for: activity("Cricbuzz", "IND 212/4 · 38 ov")), "a score isn't an order")
        expectNil(OrderTracker.knownApp(for: activity("Clock", "Timer 04:59")))
    },
    test("the arrival alert is due within the lead time, once") {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        expect(!OrderTracker.arrivalAlertDue(eta: now.addingTimeInterval(6 * 60), now: now, leadMinutes: 5))
        expect(OrderTracker.arrivalAlertDue(eta: now.addingTimeInterval(5 * 60), now: now, leadMinutes: 5))
        expect(OrderTracker.arrivalAlertDue(eta: now.addingTimeInterval(30), now: now, leadMinutes: 5))
        expect(!OrderTracker.arrivalAlertDue(eta: now.addingTimeInterval(-180), now: now, leadMinutes: 5), "long past")
        expect(!OrderTracker.arrivalAlertDue(eta: nil, now: now, leadMinutes: 5))
        let eta = now.addingTimeInterval(240)
        expect(OrderTracker.shouldAlertAgain(previousETA: nil, newETA: eta, leadMinutes: 5))
        expect(!OrderTracker.shouldAlertAgain(previousETA: eta, newETA: eta.addingTimeInterval(120), leadMinutes: 5), "a small delay")
        expect(OrderTracker.shouldAlertAgain(previousETA: eta, newETA: eta.addingTimeInterval(7 * 60), leadMinutes: 5),
               "delayed past the lead time, then close again")
    },
    test("alert wording for rides and deliveries") {
        expectEqual(OrderTracker.arrivalAlertTitle(appName: "Uber", category: .ride, minutes: 5), "Uber: your ride is about 5 min away")
        expectEqual(OrderTracker.arrivalAlertTitle(appName: "Swiggy", category: .food, minutes: 4), "Swiggy: arriving in about 4 min")
        expectEqual(OrderTracker.arrivalAlertTitle(appName: "Swiggy", category: .food, minutes: 1), "Swiggy: arriving in about a minute")
    },
    test("a Live Activity sets the order's ETA, and an older notification doesn't overwrite it") {
        let tracker = OrderTracker.shared
        let alertsWere = Defaults[.orderArrivalAlertEnabled]
        Defaults[.orderArrivalAlertEnabled] = false
        defer { tracker.dismissAll(); Defaults[.orderArrivalAlertEnabled] = alertsWere }
        tracker.dismissAll()

        let now = Date()
        tracker.ingestLiveActivities([activity("Swiggy", "Arriving in 12 mins")], now: now)
        let order = expectNotNil(tracker.orders.first)
        expectEqual(order?.appName, "Swiggy")
        expectEqual(order?.etaSource, .liveActivity)
        expectEqual(seconds(order?.eta, from: now), 720)

        let note = MirroredNotification(id: UUID(), appName: "Swiggy", title: "Your order is on the way",
                                        body: "It will reach you in 30 mins", date: now, isFromIPhone: true, bundleID: nil)
        expect(tracker.ingest(note))
        expectEqual(tracker.orders.count, 1, "the same order")
        expectEqual(seconds(tracker.orders.first?.eta, from: now), 720, "the live value stays")
        expectEqual(tracker.orders.first?.headline, "Your order is on the way", "the newest words show")

        // The app moves its ETA (a delay): the order follows.
        tracker.ingestLiveActivities([activity("Swiggy", "Arriving in 18 mins")], now: now.addingTimeInterval(30))
        expectEqual(seconds(tracker.orders.first?.eta, from: now), 30 + 18 * 60)
    },

    // MARK: - Every platform

    test("food, quick-commerce, ride and parcel apps are recognised, with the service inside the app") {
        // Food
        expectEqual(service("Swiggy", "Arriving in 12 mins", detail: "Valet is on the way"), "Swiggy/food")
        expectEqual(service("Zomato", "Arriving in 15 mins", detail: "Order picked up"), "Zomato/food")
        expectEqual(service("EatClub", "Out for delivery", detail: "18 mins"), "EatClub/food")
        expectEqual(service("Uber Eats", "Arriving at 8:05 PM"), "Uber Eats/food")
        expectEqual(service("Uber", "Your Uber Eats order is on the way"), "Uber Eats/food")
        expectEqual(service("Zepto", "Zepto Cafe order on its way"), "Zepto Café/food")
        // Quick commerce
        expectEqual(service("Swiggy", "Instamart order arriving in 8 mins"), "Swiggy Instamart/grocery")
        expectEqual(service("Swiggy Instamart", "Arriving in 8 mins"), "Swiggy Instamart/grocery")
        expectEqual(service("Instamart", "Arriving in 8 mins"), "Instamart/grocery")
        expectEqual(service("Blinkit", "Arriving in 9 minutes"), "Blinkit/grocery")
        expectEqual(service("Zepto", "Arriving in 7 mins"), "Zepto/grocery")
        expectEqual(service("FirstClub", "Arriving in 20 mins"), "FirstClub/grocery")
        expectEqual(service("Amazon", "Amazon Now · Arriving in 11 mins"), "Amazon Now/grocery")
        expectEqual(service("Amazon Now", "Arriving in 11 mins"), "Amazon Now/grocery")
        expectEqual(service("Flipkart", "Flipkart Minutes · Arriving in 14 mins"), "Flipkart Minutes/grocery")
        expectEqual(service("Flipkart Minutes", "Arriving in 14 mins"), "Flipkart Minutes/grocery")
        expectEqual(service("BigBasket", "BB Now order arriving in 10 mins"), "BigBasket/grocery")
        // Rides
        expectEqual(service("Uber", "Driver is 4 min away", detail: "KA01AB1234 · Swift Dzire"), "Uber/ride")
        expectEqual(service("Uber", "Connecting you to a driver"), "Uber/ride", "\"connecting\" isn't Uber Connect")
        expectEqual(service("Rapido", "Captain arriving in 3 mins", detail: "OTP 4821"), "Rapido/ride")
        expectEqual(service("Ola", "Driver arriving in 5 mins", detail: "CRN 6123456789"), "Ola/ride")
        expectEqual(service("Namma Yatri", "Driver 2 min away"), "Namma Yatri/ride")
        // Parcels
        expectEqual(service("Uber", "Courier is picking up your package", detail: "6 min"), "Uber Parcel/package")
        expectEqual(service("Rapido", "Parcel picked up", detail: "Arriving in 14 mins"), "Rapido Parcel/package")
        expectEqual(service("Ola", "Your parcel is on the way"), "Ola Parcel/package")
        expectEqual(service("Amazon", "Arriving today by 9 PM"), "Amazon/package")
        expectEqual(service("Flipkart", "Arriving tomorrow"), "Flipkart/package")
        // Only the text names the app.
        expectEqual(service(nil, "Zepto · Arriving in 6 mins"), "Zepto/grocery")
        expectEqual(service(nil, "EatClub · Out for delivery"), "EatClub/food")
        expectEqual(service(nil, "Uber Eats · Arriving in 9 mins"), "Uber Eats/food")
        expectEqual(service(nil, "Swiggy Instamart · Arriving in 6 mins"), "Swiggy Instamart/grocery")
        // A label that isn't "App, status": the app is found in the text.
        expectEqual(service("Arriving in 12 mins", "Swiggy", detail: "Arriving in 12 mins"), "Swiggy/food")
        // Not orders.
        expectNil(service("Cricbuzz", "IND 212/4 · 38 ov"))
        expectNil(service(nil, "Granola bar · Timer 04:59"), "\"ola\" only as a word")
        expectNil(service(nil, "Something delicious is cooking"), "not Licious")
        expectNil(service("Delicious Bites", "Table for 2 at 8 PM"), "not Licious")
        expectNil(service(nil, "Live Activity · Reporter on air"), "not Porter")
        expectEqual(service(nil, "Licious · Arriving in 20 mins"), "Licious/grocery")
        // An app found only in the text must read like an order: "UPS" in "line-ups" isn't one.
        expectNil(service("Cricbuzz", "IND vs AUS", detail: "Line-ups announced"))
        expectNil(service(nil, "IND vs AUS · Line-ups announced"))
        expectNil(service(nil, "Bolt from the blue · Grab a seat"))
        expectNil(service("Cricbuzz", "Bolt delivered a yorker", detail: "over completed"),
                  "an app found only in the text needs an order phrase, not just \"delivered\"")
        // Words that aren't a service's name don't make it that service.
        expectEqual(service("Zepto", "Blue Tokai Cafe cold brew", detail: "Arriving in 8 mins"), "Zepto/grocery")
        expectEqual(service("Uber", "Driver is 3 min away", detail: "Room for a package in the boot"), "Uber/ride")
        expectEqual(service("Uber", "Eats? Not today", detail: "Driver is 3 min away"), "Uber/ride")
    },
    test("notification-only apps get the same services") {
        withCleanTracker { tracker in
            let now = Date()
            expect(tracker.ingest(notification("Swiggy", "Your Instamart order is on the way", "Arriving in 8 mins", at: now), now: now))
            expect(tracker.ingest(notification("Swiggy", "Your food is being prepared", "Arriving in 30 mins", at: now), now: now))
            expect(tracker.ingest(notification("Uber", "Your courier has picked up the package", "Arriving in 12 min", at: now), now: now))
            expectEqual(Set(tracker.orders.map { "\($0.appName)/\($0.category.rawValue)" }),
                        ["Swiggy Instamart/grocery", "Swiggy/food", "Uber Parcel/package"])
            let instamart = tracker.orders.first { $0.appName == "Swiggy Instamart" }
            expectEqual(seconds(instamart?.eta, from: now), 8 * 60, "each order keeps its own ETA")
        }
    },

    // MARK: - ETA and stage

    test("hours with minutes, and clock times without minutes") {
        let now = today(12, 40)
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "Arriving in 1 hr 10 mins", now: now), from: now), 70 * 60,
                    "not 10 minutes")
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "1h 5m left", now: now), from: now), 65 * 60)
        expectEqual(seconds(OrderTracker.eta(from: "arriving in 2 hours and 15 minutes", now: now), from: now), 135 * 60)
        expectEqual(OrderTracker.liveActivityETA(from: "Arriving today by 9 PM", now: now), today(21, 0))
        expectEqual(OrderTracker.liveActivityETA(from: "Arriving by 9 p.m.", now: now), today(21, 0))
        expectEqual(OrderTracker.eta(from: "your order will arrive by 1 pm", now: now), today(13, 0))
        expectEqual(OrderTracker.eta(from: "arriving at 12 am", now: today(23, 0)),
                    Calendar.current.date(byAdding: .day, value: 1, to: today(0, 0)), "midnight is tomorrow")
        expectNil(OrderTracker.liveActivityETA(from: "Order #4821 · 2 items", now: now))
    },
    test("12-hour times without AM/PM, and time gone by") {
        let evening = today(19, 0)
        expectEqual(OrderTracker.liveActivityETA(from: "Arriving by 7:45", now: evening), today(19, 45),
                    "7:45 PM, not a 7m45s countdown")
        expectEqual(OrderTracker.eta(from: "your order will arrive by 7:45", now: evening), today(19, 45))
        expectEqual(OrderTracker.eta(from: "arriving at 7:45", now: today(7, 30)), today(7, 45), "the morning one comes first")
        expectEqual(OrderTracker.liveActivityETA(from: "Arriving at 2:30", now: today(12, 40)), today(14, 30))
        expectNil(OrderTracker.liveActivityETA(from: "Arriving by 11:50", now: today(12, 40)),
                  "a clock time, but not a near one: never a countdown")
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "8:41", now: evening), from: evening), 8 * 60 + 41,
                    "without \"by\" or \"at\" it's still a countdown")
        expectEqual(OrderTracker.liveActivityETA(from: "Arriving 8:41", now: evening), today(20, 41))
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "Arriving in 8:41", now: evening), from: evening), 8 * 60 + 41)
        expectEqual(OrderTracker.liveActivityETA(from: "Arriving · 8:05 · PM", now: evening), today(20, 5),
                    "AM/PM drawn as a label of its own")
        expectEqual(OrderTracker.eta(from: "arriving at 8:05 · pm", now: evening), today(20, 5))

        let now = today(12, 40)
        expectNil(OrderTracker.liveActivityETA(from: "Driver has been waiting for 2 min", now: now))
        expectNil(OrderTracker.liveActivityETA(from: "Order placed 5 mins ago", now: now))
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "Delayed by 10 mins · Arriving in 25 mins", now: now), from: now),
                    25 * 60)
        expectEqual(seconds(OrderTracker.eta(from: "order placed 5 mins ago. arriving in 20 mins", now: now), from: now), 20 * 60)
        expectEqual(seconds(OrderTracker.eta(from: "will reach you in 20 mins. thanks for waiting", now: now), from: now), 20 * 60)
        expectEqual(seconds(OrderTracker.liveActivityETA(from: "Waiting for driver · 3 min", now: now), from: now), 3 * 60,
                    "the driver is 3 min away")
    },
    test("Arriving starts a few minutes out; delivery windows and trips are told apart") {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        expectEqual(OrderTracker.refinedStage(.arriving, eta: now.addingTimeInterval(12 * 60), now: now), .onTheWay,
                    "\"arriving in 12 mins\" is on the way")
        expectEqual(OrderTracker.refinedStage(.arriving, eta: now.addingTimeInterval(3 * 60), now: now), .arriving)
        expectEqual(OrderTracker.refinedStage(.arriving, eta: nil, now: now), .arriving)
        expectEqual(OrderTracker.refinedStage(.preparing, eta: now.addingTimeInterval(30 * 60), now: now), .preparing)
        expectEqual(OrderTracker.refinedStage(.arriving, text: "Being prepared · Arriving in 32 mins",
                                              eta: now.addingTimeInterval(32 * 60), now: now), .preparing,
                    "the rest of the text says where it is")
        expectEqual(OrderTracker.refinedStage(.arriving, text: "Order placed · arriving in 30 mins",
                                              eta: now.addingTimeInterval(30 * 60), now: now), .placed)

        expect(OrderTracker.isDeadline("Arriving today by 9 PM"))
        expect(OrderTracker.isDeadline("Delivery between 7 - 9 PM"))
        expect(!OrderTracker.isDeadline("Arriving at 8:05 PM"))
        expect(!OrderTracker.isDeadline("Arriving in 12 mins"))

        expect(OrderTracker.isTrip("On trip · Drop-off at 8:40 PM"))
        expect(OrderTracker.isTrip("Heading to your destination · 14 min"))
        expect(OrderTracker.isTrip("Drop-off 8:40 PM"))
        expect(!OrderTracker.isTrip("Driver is 4 min away · Drop-off 8:40 PM"), "still coming to pick you up")
        expect(!OrderTracker.isTrip("Captain arriving in 3 mins · OTP 4821"))
    },

    // MARK: - Orders that follow Live Activities

    test("two activities from one app are two orders") {
        withCleanTracker { tracker in
            let now = Date()
            tracker.ingestLiveActivities([activity("Swiggy", "Arriving in 12 mins", id: "food"),
                                          activity("Swiggy", "Instamart order arriving in 6 mins", id: "mart")], now: now)
            expectEqual(tracker.orders.count, 2)
            let food = tracker.orders.first { $0.liveActivityID == "food" }
            let mart = tracker.orders.first { $0.liveActivityID == "mart" }
            expectEqual(food?.appName, "Swiggy")
            expectEqual(mart?.appName, "Swiggy Instamart")
            expectEqual(seconds(food?.eta, from: now), 12 * 60)
            expectEqual(seconds(mart?.eta, from: now), 6 * 60)

            // Read again a few seconds later: the same two orders, each with its own ETA.
            tracker.ingestLiveActivities([activity("Swiggy", "Arriving in 11 mins", id: "food"),
                                          activity("Swiggy", "Instamart order arriving in 5 mins", id: "mart")],
                                         now: now.addingTimeInterval(60))
            expectEqual(tracker.orders.count, 2)
            expectEqual(seconds(tracker.orders.first { $0.liveActivityID == "food" }?.eta, from: now), 60 + 11 * 60)
            expectEqual(seconds(tracker.orders.first { $0.liveActivityID == "mart" }?.eta, from: now), 60 + 5 * 60)
        }
    },
    test("re-reading \"12 min\" every few seconds doesn't move the countdown back and forth") {
        withCleanTracker { tracker in
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            // The app shows the minutes left, rounded up; the real arrival is start + 12 min.
            let arrival = start.addingTimeInterval(12 * 60)
            var etas = Set<Date>()
            for step in stride(from: 0, through: 180, by: 4) {
                let now = start.addingTimeInterval(TimeInterval(step))
                let minutes = Int((arrival.timeIntervalSince(now) / 60).rounded(.up))
                tracker.ingestLiveActivities([activity("Zomato", "Arriving in \(minutes) mins", id: "z")], now: now)
                if let eta = tracker.orders.first?.eta { etas.insert(eta) }
            }
            expectEqual(etas.count, 1, "one ETA for the whole three minutes")
            expect(abs((etas.first ?? .distantPast).timeIntervalSince(arrival)) <= 60)
        }
    },
    test("a Live Activity that says delivered ends the order without an ETA") {
        withCleanTracker { tracker in
            let now = Date()
            tracker.ingestLiveActivities([activity("Zepto", "Arriving in 7 mins", id: "z")], now: now)
            expectEqual(tracker.orders.first?.stage, .onTheWay)
            tracker.ingestLiveActivities([activity("Zepto", "Delivered in 9 mins", id: "z")], now: now.addingTimeInterval(540))
            expectEqual(tracker.orders.count, 1)
            expectEqual(tracker.orders.first?.stage, .delivered)
            expectNil(tracker.orders.first?.eta, "\"in 9 mins\" is how long it took")
        }
    },
    test("an ended Live Activity ends its order once it has been gone a minute") {
        withCleanTracker { tracker in
            let now = Date()
            tracker.ingestLiveActivities([activity("Blinkit", "Arriving in 2 mins", id: "b"),
                                          activity("Amazon", "Amazon Now · Arriving in 25 mins", id: "a")], now: now)
            // A missed read isn't the end.
            tracker.ingestLiveActivities([], now: now.addingTimeInterval(20))
            expectEqual(tracker.orders.first { $0.appName == "Blinkit" }?.stage, .arriving)
            expectEqual(tracker.orders.first { $0.appName == "Blinkit" }?.liveActivityID, "b")
            // Back again: still the same order.
            tracker.ingestLiveActivities([activity("Blinkit", "Arriving in 1 min", id: "b"),
                                          activity("Amazon", "Amazon Now · Arriving in 24 mins", id: "a")],
                                         now: now.addingTimeInterval(40))
            expectEqual(tracker.orders.count, 2)
            // Gone for good.
            tracker.ingestLiveActivities([], now: now.addingTimeInterval(60))
            tracker.ingestLiveActivities([], now: now.addingTimeInterval(130))
            let blinkit = tracker.orders.first { $0.appName == "Blinkit" }
            expectEqual(blinkit?.stage, .delivered, "its time had passed")
            expectNil(blinkit?.liveActivityID)
            let amazon = tracker.orders.first { $0.appName == "Amazon Now" }
            expectEqual(amazon?.stage, .onTheWay, "24 minutes out: carries on from notifications")
            expectNil(amazon?.liveActivityID)
            expectNotNil(amazon?.eta)
        }
    },
    test("a delivered order doesn't take the app's next order") {
        withCleanTracker { tracker in
            let now = Date()
            tracker.ingestLiveActivities([activity("Swiggy", "Order delivered", id: "s")], now: now)
            expectEqual(tracker.orders.first?.stage, .delivered)
            tracker.ingestLiveActivities([activity("Swiggy", "Arriving in 25 mins", id: "s")], now: now.addingTimeInterval(120))
            expectEqual(tracker.orders.count, 2, "a new order")
            expectEqual(tracker.orders.first?.stage, .onTheWay)
            expectEqual(seconds(tracker.orders.first?.eta, from: now), 120 + 25 * 60)

            // Text without a stage or a time stays with the order it was.
            tracker.ingestLiveActivities([activity("Swiggy", "Order #4821", id: "s")], now: now.addingTimeInterval(130))
            expectEqual(tracker.orders.count, 2)
            // Its "delivered" notification ends the new order, without starting a third.
            expect(tracker.ingest(notification("Swiggy", "Your order has been delivered", "Enjoy your meal!", at: now), now: now))
            expectEqual(tracker.orders.count, 2)
            expectEqual(tracker.orders.filter { $0.stage == .delivered }.count, 2)
        }
    },
    test("a notification for the app's next order doesn't land on the delivered one") {
        withCleanTracker { tracker in
            let now = Date()
            expect(tracker.ingest(notification("Zomato", "Your order has been delivered", "Enjoy your meal", at: now), now: now))
            expectEqual(tracker.orders.first?.stage, .delivered)
            expect(tracker.ingest(notification("Zomato", "Order update", "Your food will reach you in 25 mins",
                                               at: now.addingTimeInterval(600)), now: now.addingTimeInterval(600)))
            expectEqual(tracker.orders.count, 2, "a new order")
            expectEqual(seconds(tracker.orders.first?.eta, from: now), 600 + 25 * 60)
            // "Rate your order" is about the delivered one: the new order stays on its way.
            expect(tracker.ingest(notification("Zomato", "Rate your order", "", at: now.addingTimeInterval(660)),
                                  now: now.addingTimeInterval(660)))
            expectEqual(tracker.orders.count, 2)
            expectEqual(tracker.orders.filter { $0.stage == .delivered }.count, 1)
            expectNotNil(tracker.orders.first { $0.stage != .delivered }?.eta)
        }
    },
    test("a Live Activity lost before its time is a missed connection, not a delivery") {
        withCleanTracker { tracker in
            let now = Date()
            tracker.ingestLiveActivities([activity("Swiggy", "Arriving in 3 mins", detail: "Valet nearby", id: "s")], now: now)
            expectEqual(tracker.orders.first?.stage, .arriving)
            // The iPhone goes out of range for 70 s.
            tracker.ingestLiveActivities([], now: now.addingTimeInterval(10))
            tracker.ingestLiveActivities([], now: now.addingTimeInterval(80))
            expectEqual(tracker.orders.first?.stage, .arriving, "not delivered: its time hasn't come")
            expectNil(tracker.orders.first?.liveActivityID)
            expectNotNil(tracker.orders.first?.eta)
            // Back in range: the same order follows it again.
            tracker.ingestLiveActivities([activity("Swiggy", "Arriving in 1 min", id: "s")], now: now.addingTimeInterval(120))
            expectEqual(tracker.orders.count, 1)
            expectEqual(tracker.orders.first?.liveActivityID, "s")
        }
    },
    test("promos never start an order") {
        withCleanTracker { tracker in
            let now = Date()
            tracker.ingestLiveActivities([activity("Uber", "Driver is 4 min away", id: "u")], now: now)
            expect(!tracker.ingest(notification("Uber", "Try Uber Eats", "50% off tonight", at: now), now: now))
            expect(!tracker.ingest(notification("Swiggy", "Craving biryani?", "Flat 60% off", at: now), now: now))
            expectEqual(tracker.orders.map(\.appName), ["Uber"])
        }
    },
    test("a notification that brings its order within the alert time is the alert") {
        withCleanTracker { tracker in
            let soundWas = Defaults[.orderArrivalAlertSound]
            Defaults[.orderArrivalAlertEnabled] = true
            Defaults[.orderArrivalAlertSound] = false
            defer { Defaults[.orderArrivalAlertSound] = soundWas; Defaults[.orderArrivalAlertEnabled] = false }
            let now = Date()
            // Far out: no alert yet.
            expect(tracker.ingest(notification("Rapido", "Captain is on the way", "Arriving in 12 mins", at: now), now: now))
            expect(!tracker.hasArrivalAlert(tracker.orders[0]))
            // Within 5 minutes, with the OTP: this banner is the alert; no second banner replaces it.
            expect(tracker.ingest(notification("Rapido", "Captain arriving in 3 mins", "Share OTP 4821",
                                               at: now.addingTimeInterval(540)), now: now.addingTimeInterval(540)))
            expect(tracker.hasArrivalAlert(tracker.orders[0]))
            tracker.dismissAll()
        }
    },
    test("orders stop following Live Activities that aren't read any more") {
        withCleanTracker { tracker in
            let now = Date()
            tracker.ingestLiveActivities([activity("Swiggy", "Arriving in 12 mins", id: "s")], now: now)
            expectEqual(tracker.orders.first?.liveActivityID, "s")
            tracker.forgetLiveActivities()
            expectNil(tracker.orders.first?.liveActivityID)
            expectEqual(tracker.orders.first?.stage, .onTheWay, "the order itself carries on")
            expect(!tracker.hasFreshLiveETA(tracker.orders[0], now: now), "notifications may set its ETA again")
        }
    },
    test("a ride is coming to you, then on the trip to the drop-off") {
        withCleanTracker { tracker in
            let now = today(19, 0)
            tracker.ingestLiveActivities([activity("Uber", "Driver is 3 min away", detail: "KA01AB1234", id: "u")], now: now)
            var ride = tracker.orders.first
            expectEqual(ride?.category, .ride)
            expectEqual(ride?.isTrip, false)
            expectEqual(seconds(ride?.eta, from: now), 3 * 60)
            tracker.ingestLiveActivities([activity("Uber", "Driver has arrived", id: "u")], now: now.addingTimeInterval(180))
            expectEqual(tracker.orders.first?.stage, .arriving)
            tracker.ingestLiveActivities([activity("Uber", "On trip", detail: "Drop-off at 7:40 PM", id: "u")],
                                         now: now.addingTimeInterval(300))
            ride = tracker.orders.first
            expectEqual(tracker.orders.count, 1)
            expectEqual(ride?.isTrip, true)
            expectEqual(ride?.stage, .onTheWay, "on the way to the drop-off")
            expectEqual(ride?.eta, today(19, 40))
            expectEqual(OrderTracker.arrivalAlertTitle(appName: "Uber", category: .ride, minutes: 5, trip: true),
                        "Uber: about 5 min to your drop-off")
        }
    },
    test("who gets an arrival alert") {
        func order(_ category: OrderActivity.Category, deadline: Bool, stage: OrderActivity.Stage = .onTheWay) -> OrderActivity {
            OrderActivity(id: UUID(), appName: "x", bundleID: nil, category: category, stage: stage, headline: "",
                          detail: "", eta: Date(), updated: Date(), isFromIPhone: true, etaIsDeadline: deadline)
        }
        expect(OrderTracker.alertsOnArrival(order(.food, deadline: false)))
        expect(OrderTracker.alertsOnArrival(order(.grocery, deadline: false)))
        expect(OrderTracker.alertsOnArrival(order(.ride, deadline: false)))
        expect(OrderTracker.alertsOnArrival(order(.package, deadline: false)), "Uber Parcel: 6 min away")
        expect(OrderTracker.alertsOnArrival(order(.food, deadline: true)), "a restaurant's \"by 8:05 PM\" is an arrival time")
        expect(!OrderTracker.alertsOnArrival(order(.package, deadline: true)), "Amazon's \"by 9 PM\" is a window")
        expect(!OrderTracker.alertsOnArrival(order(.food, deadline: false, stage: .delivered)))
        expectEqual(OrderTracker.arrivalAlertTitle(appName: "Uber Parcel", category: .package, minutes: 5),
                    "Uber Parcel: arriving in about 5 min")
        expectEqual(OrderTracker.arrivalAlertTitle(appName: "Rapido", category: .ride, minutes: 3),
                    "Rapido: your ride is about 3 min away")
    },
])
