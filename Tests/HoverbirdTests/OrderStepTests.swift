//
//  OrderStepTests.swift
//  HoverbirdTests
//
//  Each app's order steps (food, quick commerce, rides, parcels, shipments), a banner for each step,
//  the apps' own themes (readable on the black island, real symbols), and ads never becoming orders.
//

import AppKit
import Defaults
@testable import Hoverbird

private func activity(_ app: String?, _ title: String, id: String) -> MirroredLiveActivity {
    MirroredLiveActivity(id: id, appName: app, title: title, detail: "", allText: [title], frame: nil)
}

private func note(_ app: String, _ title: String, _ body: String = "", at date: Date) -> MirroredNotification {
    MirroredNotification(id: UUID(), appName: app, title: title, body: body, date: date, isFromIPhone: true, bundleID: nil)
}

/// The steps `texts` tell, one by one, for this kind of app.
private func steps(_ texts: [String], _ kind: OrderKind) -> [OrderStep?] {
    texts.map { OrderStep.detect($0.lowercased(), kind: kind) }
}

/// The step an update tells as the tracker reads it: its time too ("Arriving in 22 mins" is far yet).
@MainActor
private func step(_ text: String, _ kind: OrderKind, now: Date = Date()) -> OrderStep? {
    let lower = text.lowercased()
    let eta = OrderTracker.liveActivityETA(from: lower, now: now)
    return OrderStep.refined(OrderStep.detect(lower, kind: kind), text: lower, kind: kind, eta: eta, now: now)
}

/// A clean tracker whose banners land in `banners` (none reach the island), with step banners on and
/// the arrival alert off unless the test turns it on.
@MainActor
private func withTracker(_ body: (OrderTracker, () -> [IslandBanner]) -> Void) {
    let tracker = OrderTracker.shared
    let (alertsWere, stepsWere) = (Defaults[.orderArrivalAlertEnabled], Defaults[.orderStepAlerts])
    Defaults[.orderArrivalAlertEnabled] = false
    Defaults[.orderStepAlerts] = true
    var banners: [IslandBanner] = []
    tracker.bannerSink = { banners.append($0) }
    tracker.dismissAll()
    defer {
        tracker.dismissAll()
        tracker.bannerSink = nil
        Defaults[.orderArrivalAlertEnabled] = alertsWere
        Defaults[.orderStepAlerts] = stepsWere
    }
    body(tracker) { banners }
}

let orderStepTests = TestSuite("Order steps", [
    // MARK: Each app's steps

    test("food orders: every step, the restaurant ones included") {
        expectEqual(steps([
            "Order received",
            "Your order has been confirmed by the restaurant",
            "Your food is being prepared",
            "<name> is on the way to the restaurant",
            "<name> has reached the restaurant",
            "<name> has picked up your order",
            "Your order is on the way",
            "<name> is arriving",
            "<name> has reached your location",
            "Your order has been delivered. Enjoy your meal!",
        ], .food), [.placed, .accepted, .preparing, .partnerAssigned, .atPickup, .pickedUp, .onTheWay, .arriving,
                    .arrived, .delivered])
        expectEqual(steps(["<name> is your delivery partner", "Food is ready", "Valet is waiting at the restaurant",
                           "Order picked up", "Out for delivery"], .food),
                    [.partnerAssigned, .packed, .atPickup, .pickedUp, .onTheWay])
    },
    test("quick commerce: packing instead of preparing, no restaurant") {
        expectEqual(steps([
            "Order placed successfully",
            "Packing your order",
            "Your order is being prepared",   // quick commerce: that's packing
            "Order packed",
            "Delivery partner assigned",
            "Your order is out for delivery",
            "Order dispatched",
            "Delivery partner is at your doorstep",
            "Order delivered in 9 minutes",
        ], .quickCommerce), [.placed, .packing, .packing, .packed, .partnerAssigned, .onTheWay, .onTheWay, .arrived, .delivered])
    },
    test("rides: finding a driver, pickup, the trip, the end") {
        expectEqual(steps([
            "Looking for nearby drivers",
            "<name> accepted your ride",
            "<name> is on the way",
            "<name> is 2 min away",
            "<name> has arrived",
            "Trip started",
            "Approaching your destination",
            "You've arrived at your destination",
            "Thanks for riding with Uber",
        ], .ride), [.searching, .partnerAssigned, .onTheWay, .arriving, .arrived, .onTrip, .nearDropOff, .delivered,
                    .delivered])
        expectEqual(steps(["Captain assigned", "Captain is on the way to pick you up", "Captain has arrived. Share OTP",
                           "Ride started", "Ride completed", "Your ride was cancelled"], .ride),
                    [.partnerAssigned, .onTheWay, .arrived, .onTrip, .delivered, .cancelled])
    },
    test("parcels: the pickup, then the drop") {
        expectEqual(steps([
            "Finding a delivery partner",
            "Partner assigned to your order",
            "Partner reached the pickup location",
            "Parcel picked up",
            "Your parcel is on the way",
            "Parcel delivered",
        ], .parcel), [.searching, .partnerAssigned, .atPickup, .pickedUp, .onTheWay, .delivered])
    },
    test("shipments: shipped, out for delivery, a missed attempt") {
        expectEqual(steps([
            "Ordered",
            "Shipped",
            "Arriving tomorrow by 9 PM",
            "Arriving today",           // the day, before it's out
            "Out for delivery",
            "You're the next stop",
            "Delivery attempted. We'll try again tomorrow",
            "Delivered",
        ], .shipment), [.placed, .shipped, .shipped, .shipped, .onTheWay, .arriving, .attempted, .delivered])
        expectEqual(steps(["Your package has arrived at the hub", "Your order will be delivered by 9 PM"], .shipment),
                    [.shipped, nil])
    },
    test("what isn't a step: a delivery to come, a reached restaurant isn't you") {
        expectNil(OrderStep.detect("your order will be delivered in 30 mins", kind: .food))
        expectEqual(OrderStep.detect("delivery partner has reached the restaurant", kind: .food), .atPickup)
        expectEqual(OrderStep.detect("delivery partner has reached the restaurant", kind: .food)?.stage, .preparing)
        expectNil(OrderStep.detect("get it delivered in 10 minutes", kind: .quickCommerce))
    },
    test("food apps, in their own words (Swiggy, Zomato, Domino's, Uber Eats, EatClub)") {
        let cases: [(String, OrderStep?)] = [
            // Swiggy's Live Activity, then its notifications.
            ("Restaurant is preparing your order\nArriving in 40 mins", OrderStep.preparing),
            ("Delivery partner is at the restaurant\nArriving in 22 mins", .atPickup),
            ("Your order is out for delivery\nArriving in 6 mins", .onTheWay),
            ("Arrived at location\nGet ready to collect your order", .arrived),
            ("Order Delivered Successfully", .delivered),
            ("Spice Garden has started preparing your order. Our delivery executive will pick it up soon.", .preparing),
            ("Arrived at Restaurant\nOur delivery executive <name> has arrived at Spice Garden and will pick up your order before time.", .atPickup),
            ("Early Pick Up\nYour order has been picked up by our delivery executive <name> and is expected to arrive before time.", .pickedUp),
            ("Arrived before time!\n<name> reached your location in 35 minutes! They will come to your doorstep shortly.", .arrived),
            ("Order Delivered!\n<name> has delivered your order successfully. Thank them for this timely delivery by adding a tip!", .delivered),
            // Zomato's Live Activity.
            ("Waiting for restaurant confirmation\nOrder placed at 11:06 AM", .placed),
            ("Preparing your order\nArriving in 24 mins", .preparing),
            ("Collecting your order\nArriving in 7 mins", .atPickup),
            ("Order is on the way\nArriving in 9 mins", .onTheWay),
            ("Arrived at 11:38 AM\nOrder delivered 1 min early. Enjoy your meal!", .delivered),
            ("Uh-oh! Your order could not be fulfilled\nWe hope to serve you again soon", .cancelled),
            // Domino's, Uber Eats, EatClub.
            ("Your pizza is in the oven", .preparing),
            ("Your order has been dispatched", .onTheWay),
            ("Reached at Doorstep", .arrived),
            ("Confirming order with restaurant", .placed),
            ("Heading your way", .onTheWay),
            ("<name> is assigned, will be delivered by 8:30 PM", .partnerAssigned),
        ]
        for (text, expected) in cases {
            expectEqual(step(text, .food), expected, text)
        }
    },
    test("quick commerce, in its own words (Blinkit, Zepto, Instamart, Amazon Now, Flipkart Minutes…)") {
        let cases: [(String, OrderStep?)] = [
            // Blinkit's Live Activity, then its app.
            ("Order is packed\nArriving in 9 mins", .packed),
            ("Order is on the way\nArriving in 9 mins", .onTheWay),
            ("Be there to collect your order\nArriving now", .arriving),
            ("Order arrived ✅\nThank you for placing the order!", .delivered),
            ("Order is confirmed\nWe'll assign a delivery partner as soon as your order is packed", .accepted),
            ("Packing your order\nI'm <name>, your delivery partner", .partnerAssigned),
            ("I've reached the store and will pick up your order soon", .atPickup),
            ("I have picked up your order, and I am on the way", .onTheWay),
            ("Order arrived in 10 minutes\nYour delivery partner <name> reached your location at 1:13 PM", .delivered),
            // Zepto, Instamart, Amazon Now, Flipkart Minutes, FirstClub, Uber Eats' groceries.
            ("Your order is being packed", .packing),
            ("Packed", .packed),
            ("Arriving in 10 mins", .onTheWay),
            ("Order is being packed…", .packing),
            ("Arriving in 3 minutes.", .arriving),
            ("All items are being packed", .packing),
            ("Delivery agent will be assigned soon", nil),
            ("Our Delivery partner will reach you in Minutes", nil),
            ("Your order is packed and will be out for delivery soon", .packed),
            ("Heading to store", .partnerAssigned),
            ("Shopping in progress", .packing),
            ("Almost here", .arriving),
        ]
        for (text, expected) in cases {
            expectEqual(step(text, .quickCommerce), expected, text)
        }
    },
    test("rides, in the apps' own words (Uber, Ola, Rapido, Namma Yatri)") {
        let cases: [(String, OrderStep?)] = [
            ("Pickup in 7 min\nMeet at the main gate", OrderStep.onTheWay),
            ("Your driver is arriving now", .arriving),
            ("Your driver is approaching", .arriving),
            ("3:42 PM dropoff\nHeading to Koramangala", .onTrip),
            ("Thanks for riding, <name>", .delivered),
            ("You rode with <name>", .delivered),
            ("Your ride is on the way", .onTheWay),
            ("Your ride is here", .arrived),
            ("Your ride is arriving", .arriving),
            ("Searching for a captain…", .searching),
            ("Your ride is confirmed! Captain is on the way.", .onTheWay),
            ("We have updated your captain", .partnerAssigned),
            ("Searching for a New Driver!", .searching),
            ("Ride cancelled! We are allocating another driver", .searching),
            ("Sorry, No drivers found!", .cancelled),
            ("Your ride search has expired!!", .cancelled),
            ("Driver assigned!", .partnerAssigned),
            ("Driver On The Way!", .onTheWay),
            ("Driver Arriving Now!\nYour driver is arriving now! Please be at the pickup location", .arriving),
            ("Driver Has Reached!\nUse OTP 1234 to verify the ride with Vehicle No. KA01AB1234", .arrived),
            ("Your Auto ride has started!\nYour Auto ride with <name> has started. Enjoy the ride!", .onTrip),
            ("Trip finished!\nHope you enjoyed your trip with <name>. Total Fare ₹230", .delivered),
            ("The driver had to cancel the ride!", .cancelled),
        ]
        for (text, expected) in cases {
            expectEqual(step(text, .ride), expected, text)
        }
    },
    test("parcels and shipments, in the apps' own words (Porter, Uber, Amazon, Flipkart, Delhivery)") {
        let cases: [(String, OrderStep?)] = [
            ("Rider assigned", OrderStep.partnerAssigned),
            ("On the way to the customer", .onTheWay),
            ("Trip started", .onTheWay),
            ("Your driver is arriving for pickup", .partnerAssigned),
            ("Your driver has arrived at pickup", .atPickup),
            ("It's on the way! Your delivery person <name> has your order.", .onTheWay),
            ("Delivered! Your order from Spice Garden has been delivered.", .delivered),
        ]
        for (text, expected) in cases {
            expectEqual(step(text, .parcel), expected, text)
        }
        let shipments: [(String, OrderStep?)] = [
            ("Arriving Thursday", OrderStep.shipped),
            ("Arriving today", .shipped),
            ("Out for delivery", .onTheWay),
            ("It's 8 stops away, see where your package is on a map", .onTheWay),
            ("You're the next stop", .arriving),
            ("Almost there! The driver is on the way to you.", .arriving),
            ("Delivered today", .delivered),
            ("Undeliverable", .attempted),
            ("Arrived at your Nearest Hub", .shipped),
            ("Out for Delivery: shoes with tracking ID FMPC000 from flipkart.com, will be delivered between 08AM-08PM today by an EKART Wish Master", .onTheWay),
            ("Ekart Update: We tried reaching you for shipment FMPC000.", .attempted),
            ("Shipment Manifested", .placed),
            ("Picked up", .shipped),
            ("Out for delivery with OTP", .onTheWay),
            ("Shipment not delivered", .attempted),
            ("Placed", .placed),
        ]
        for (text, expected) in shipments {
            expectEqual(step(text, .shipment), expected, text)
        }
    },
    test("a time something happened is no arrival time") {
        let now = Date()
        expectNil(OrderTracker.liveActivityETA(from: "waiting for restaurant confirmation order placed at 11:06 am", now: now))
        expectNil(OrderTracker.liveActivityETA(from: "order arrived. delivered at 1:13 pm", now: now))
        expectNil(OrderTracker.eta(from: "<name> reached your location in 35 minutes!", now: now))
        expectNil(OrderTracker.eta(from: "order placed at 11:06 am", now: now))
        expectNotNil(OrderTracker.liveActivityETA(from: "arriving by 11:50 pm", now: now))
        expectEqual(OrderTracker.eta(from: "arriving in 12 mins", now: now), now.addingTimeInterval(720))
    },
    test("Arriving in 25 mins is what the rest says, until it's close") {
        let now = Date()
        let far = now.addingTimeInterval(25 * 60)
        expectEqual(OrderStep.refined(.arriving, text: "preparing your order · arriving in 25 mins", kind: .food,
                                      eta: far, now: now), .preparing)
        expectEqual(OrderStep.refined(.arriving, text: "arriving in 25 mins", kind: .food, eta: far, now: now), .onTheWay)
        expectEqual(OrderStep.refined(.arriving, text: "arriving in 4 mins", kind: .food,
                                      eta: now.addingTimeInterval(240), now: now), .arriving)
        expectEqual(OrderStep.refined(.arriving, text: "arriving today", kind: .shipment, eta: far, now: now), .arriving)
    },
    test("each step's words, in the app's terms") {
        expectEqual(OrderStep.atPickup.label(kind: .food, appName: "Swiggy"), "Delivery partner at the restaurant")
        expectEqual(OrderStep.atPickup.label(kind: .quickCommerce, appName: "Blinkit"), "Delivery partner at the store")
        expectEqual(OrderStep.arrived.label(kind: .ride, appName: "Rapido"), "Captain has arrived")
        expectEqual(OrderStep.arrived.label(kind: .ride, appName: "Uber"), "Driver has arrived")
        expectEqual(OrderStep.delivered.label(kind: .ride, appName: "Rapido"), "Ride completed")
        expectEqual(OrderStep.onTheWay.label(kind: .shipment, appName: "Amazon"), "Out for delivery")
        expectEqual(OrderStep.arrived.label(kind: .shipment, appName: "Amazon"), "Delivery associate at your door")
        expectEqual(OrderStep.atPickup.label(kind: .food, appName: "Uber Eats"), "Courier at the restaurant")
        expectEqual(OrderStep.partnerAssigned.label(kind: .parcel, appName: "Porter"), "Driver partner assigned")
        expectEqual(OrderStep.atPickup.label(kind: .parcel, appName: "Ola Parcel"), "Delivery partner at the pickup")
        expectEqual(OrderStep.searching.label(kind: .ride, appName: "Rapido"), "Finding your captain")
        expectEqual(OrderStep.packing.label(kind: .quickCommerce, appName: "Zepto"), "Packing your order")
        expectEqual(OrderKind.of(category: .package, name: "Uber Parcel"), .parcel)
        expectEqual(OrderKind.of(category: .package, name: "Amazon"), .shipment)
        expectEqual(OrderKind.of(category: .grocery, name: "Blinkit"), .quickCommerce)
    },
    test("the progress bar only moves forward, and gets close at the end") {
        let now = Date()
        for kind in [OrderKind.food, .quickCommerce, .ride, .parcel, .shipment, .generic] {
            let values = kind.steps.map { $0.progress(kind: kind, eta: nil, now: now) }
            expectEqual(values, values.sorted(), "\(kind)")
            expectEqual(values.last, 1, "\(kind)")
        }
        let far = OrderStep.onTheWay.progress(kind: .food, eta: now.addingTimeInterval(18 * 60), now: now)
        let near = OrderStep.onTheWay.progress(kind: .food, eta: now.addingTimeInterval(6 * 60), now: now)
        expect(near > far)
        expect(OrderStep.arriving.progress(kind: .food, eta: now.addingTimeInterval(60), now: now)
               > OrderStep.arriving.progress(kind: .food, eta: now.addingTimeInterval(240), now: now))
    },

    // MARK: Orders follow the steps

    test("a reached restaurant is no arrival: no alert, the stage stays preparing") {
        withTracker { tracker, _ in
            let now = Date()
            tracker.ingestLiveActivities([activity("Swiggy", "Valet has reached the restaurant · 3 mins", id: "s")], now: now)
            expectEqual(tracker.orders.first?.step, .atPickup)
            expectEqual(tracker.orders.first?.stage, .preparing)
        }
    },
    test("a Live Activity's every step gets a banner, once") {
        withTracker { tracker, banners in
            let now = Date()
            tracker.ingestLiveActivities([activity("Swiggy", "Food is being prepared · Arriving in 30 mins", id: "s")], now: now)
            expectEqual(banners().count, 0, "a moment later, not at once")
            tracker.showStepBanners(now: now.addingTimeInterval(OrderTracker.stepBannerDelay))
            expectEqual(banners().map(\.title), ["Preparing your food"])
            expectNotNil(banners().first?.orderID, "an order banner (the app's look)")
            let t1 = now.addingTimeInterval(300)
            tracker.ingestLiveActivities([activity("Swiggy", "Valet has reached the restaurant · Arriving in 22 mins", id: "s")], now: t1)
            tracker.showStepBanners(now: t1.addingTimeInterval(OrderTracker.stepBannerDelay))
            // The same step read again: nothing new.
            let t2 = t1.addingTimeInterval(20)
            tracker.ingestLiveActivities([activity("Swiggy", "Valet has reached the restaurant · Arriving in 22 mins", id: "s")], now: t2)
            tracker.showStepBanners(now: t2.addingTimeInterval(OrderTracker.stepBannerDelay))
            expectEqual(banners().map(\.title), ["Preparing your food", "Delivery partner at the restaurant"])
        }
    },
    test("the app's own notification for a step is its banner: no second one") {
        withTracker { tracker, banners in
            let now = Date()
            tracker.ingestLiveActivities([activity("Zomato", "Order picked up · Arriving in 15 mins", id: "z")], now: now)
            expect(tracker.ingest(note("Zomato", "Order picked up", "<name> has picked up your order", at: now), now: now))
            tracker.showStepBanners(now: now.addingTimeInterval(OrderTracker.stepBannerDelay))
            expectEqual(banners().count, 0)
        }
    },
    test("no step banners when that's off, and none for an order first seen delivered") {
        withTracker { tracker, banners in
            let now = Date()
            tracker.ingestLiveActivities([activity("Blinkit", "Order delivered in 9 minutes", id: "b")], now: now)
            tracker.showStepBanners(now: now.addingTimeInterval(OrderTracker.stepBannerDelay))
            expectEqual(banners().count, 0)
            Defaults[.orderStepAlerts] = false
            tracker.ingestLiveActivities([activity("Zepto", "Packing your order", id: "z")], now: now)
            tracker.showStepBanners(now: now.addingTimeInterval(OrderTracker.stepBannerDelay))
            expectEqual(banners().count, 0)
        }
    },
    test("a step that brings the order close is the arrival alert too: one banner") {
        withTracker { tracker, banners in
            let soundWas = Defaults[.orderArrivalAlertSound]
            Defaults[.orderArrivalAlertEnabled] = true
            Defaults[.orderArrivalAlertSound] = false
            defer { Defaults[.orderArrivalAlertSound] = soundWas }
            let now = Date()
            tracker.ingestLiveActivities([activity("Swiggy", "Out for delivery · Arriving in 12 mins", id: "s")], now: now)
            tracker.showStepBanners(now: now.addingTimeInterval(OrderTracker.stepBannerDelay))
            let t1 = now.addingTimeInterval(9 * 60)
            tracker.ingestLiveActivities([activity("Swiggy", "Arriving in 3 mins", id: "s")], now: t1)
            tracker.showStepBanners(now: t1.addingTimeInterval(OrderTracker.stepBannerDelay))
            // On the way (step), then the arrival alert, which tells the Arriving step: no third banner.
            expectEqual(banners().map(\.title), ["On the way", "Swiggy: arriving in about 3 min"])
            expect(tracker.hasArrivalAlert(tracker.orders[0]))
        }
    },
    test("the island's right side: the time left, else the step in a word; redrawn as the minutes change") {
        let now = Date()
        func order(_ step: OrderStep, _ category: OrderActivity.Category, eta: TimeInterval? = nil) -> OrderActivity {
            OrderActivity(id: UUID(), appName: "App", bundleID: nil, category: category, stage: step.stage, headline: "",
                          detail: "", eta: eta.map { now.addingTimeInterval($0) }, updated: now, isFromIPhone: true,
                          step: step)
        }
        expectEqual(OrderTracker.compactText(for: order(.onTheWay, .food, eta: 22 * 60 - 1), now: now), "22 min")
        expectEqual(OrderTracker.compactText(for: order(.atPickup, .package), now: now), "Picking up")
        expectEqual(OrderTracker.compactText(for: order(.arrived, .ride, eta: 30), now: now), "Arrived")
        expectEqual(OrderTracker.compactText(for: order(.packed, .grocery), now: now), "Packed")
        expectEqual(OrderTracker.compactText(for: order(.delivered, .ride), now: now), "Done")
        let changes = OrderTracker.compactTextChanges(for: order(.onTheWay, .food, eta: 150), now: now)
        expectEqual(changes.map { Int($0.timeIntervalSince(now).rounded()) }, [0, 30, 90, 150])
        let texts = changes.map { OrderTracker.compactText(for: order(.onTheWay, .food, eta: 150), now: $0) }
        expectEqual(texts, ["3 min", "2 min", "1 min", "Now"])
    },
    test("cancelled ends the order as cancelled") {
        withTracker { tracker, _ in
            let now = Date()
            expect(tracker.ingest(note("Rapido", "Captain is on the way", "Arriving in 6 mins", at: now), now: now))
            expect(tracker.ingest(note("Rapido", "Ride cancelled", "Your ride was cancelled by the captain", at: now), now: now))
            expectEqual(tracker.orders.first?.step, .cancelled)
            expectEqual(tracker.orders.first?.stage, .delivered)
            expectNil(tracker.orders.first?.eta)
            expectEqual(tracker.orders.first.map { OrderTracker.compactText(for: $0, now: now) }, "Cancelled")
        }
    },
    test("ads never become orders, even with order words in them") {
        withTracker { tracker, _ in
            let now = Date()
            for (app, title, body) in [
                ("Uber Eats", "50% off", "Try Uber Eats today – 50% off your next order"),
                ("Swiggy", "Flat ₹150 off", "On your order! Use code TASTY"),
                ("Zomato", "Hungry?", "Free delivery on orders above ₹199"),
                ("Blinkit", "Running low on milk?", "Get it delivered in 10 minutes – order now"),
                ("Zepto", "Super Saver sale", "Lowest prices on 5000+ items, delivered in minutes"),
                ("Swiggy", "Enjoy your meal", "with 20% off on your next order"),
            ] {
                expect(!tracker.ingest(note(app, title, body, at: now), now: now), "\(app): \(body)")
            }
            expectEqual(tracker.orders.count, 0)
            expect(!OrderTracker.isPromo("your wholesale order is out for delivery"), "whole words only")
            expect(OrderTracker.isPromo("hungry? order from 500+ restaurants"))
            expect(!OrderTracker.isPromo("your order is on the way. arriving in 10 mins"))
            expect(OrderTracker.isQuestion("Heading to the airport?"))
            expect(!OrderTracker.isQuestion("Your order is on the way"))
            // A real update whose body asks something is still the update.
            expect(tracker.ingest(note("Swiggy", "Your order is on the way", "Want to add a tip for <name>?", at: now), now: now))
            expectEqual(tracker.orders.count, 1)
        }
    },
    test("another driver isn't the end of the ride: back to finding one, a new arrival alert") {
        withTracker { tracker, banners in
            let now = Date()
            tracker.ingestLiveActivities([activity("Uber", "Driver is on the way · 4 min away", id: "u")], now: now)
            expectEqual(tracker.orders.first?.step, .arriving)
            let t1 = now.addingTimeInterval(60)
            tracker.ingestLiveActivities([activity("Uber", "Ride cancelled! We are allocating another driver", id: "u")], now: t1)
            expectEqual(tracker.orders.first?.step, .searching)
            expectEqual(tracker.orders.first?.stage, .placed)
            expectNil(tracker.orders.first?.eta, "the old driver's time is gone")
            expectEqual(tracker.orders.first.map { OrderTracker.compactText(for: $0, now: t1) }, "Finding")
            let t2 = t1.addingTimeInterval(30)
            tracker.ingestLiveActivities([activity("Uber", "Driver assigned", id: "u")], now: t2)
            expectEqual(tracker.orders.first?.step, .partnerAssigned)
            tracker.showStepBanners(now: t2.addingTimeInterval(OrderTracker.stepBannerDelay))
            expectEqual(banners().last?.title, "Driver assigned")
        }
    },
    test("an ad never starts an order, nor shows in the app's colours; an ad that ends one ends it") {
        withTracker { tracker, _ in
            let now = Date()
            expect(!tracker.ingest(note("Uber", "Get 20% off on your ride today", "", at: now), now: now))
            expect(!tracker.ingest(note("Uber", "Heading to the airport?", "Book a ride in a tap", at: now), now: now))
            expectEqual(tracker.orders.count, 0)
            expect(tracker.ingest(note("Swiggy", "Your order is on the way", "Arriving in 12 mins", at: now), now: now))
            expect(!tracker.ingest(note("Swiggy", "Delivered! Enjoy your meal", "Use code TASTY for 20% off your next order",
                                        at: now), now: now), "shown plain")
            expectEqual(tracker.orders.first?.stage, .delivered)
            expectEqual(tracker.orders.count, 1)
        }
    },
    test("an order whose Live Activity ended after its time is delivered, its step too") {
        withTracker { tracker, _ in
            let now = Date()
            tracker.ingestLiveActivities([activity("Swiggy", "Out for delivery · Arriving in 3 mins", id: "s")], now: now)
            let gone = now.addingTimeInterval(4 * 60)
            tracker.ingestLiveActivities([], now: gone)
            tracker.ingestLiveActivities([], now: gone.addingTimeInterval(OrderTracker.liveActivityGoneAfter))
            expectEqual(tracker.orders.first?.stage, .delivered)
            expectEqual(tracker.orders.first?.step, .delivered, "not still On the way")
        }
    },
    test("a closed order stays closed while its Live Activity stays; a new one is a new order") {
        withTracker { tracker, _ in
            let now = Date()
            tracker.ingestLiveActivities([activity("Swiggy", "Out for delivery · Arriving in 12 mins", id: "s")], now: now)
            guard let order = tracker.orders.first else { expect(false, "no order"); return }
            tracker.dismiss(order)
            tracker.ingestLiveActivities([activity("Swiggy", "Out for delivery · Arriving in 11 mins", id: "s")],
                                         now: now.addingTimeInterval(4))
            expectEqual(tracker.orders.count, 0)
            tracker.ingestLiveActivities([], now: now.addingTimeInterval(8))
            tracker.ingestLiveActivities([activity("Swiggy", "Preparing your order · Arriving in 30 mins", id: "s")],
                                         now: now.addingTimeInterval(600))
            expectEqual(tracker.orders.count, 1)
        }
    },
    test("a missed delivery comes again; no arrival alert once it's there") {
        var order = OrderActivity(id: UUID(), appName: "Amazon", bundleID: nil, category: .package, stage: .onTheWay,
                                  headline: "", detail: "", eta: nil, updated: Date(), isFromIPhone: true, step: .attempted)
        OrderTracker.advanceStep(&order, to: .onTheWay)
        expectEqual(order.step, .onTheWay)
        OrderTracker.advanceStep(&order, to: .shipped)
        expectEqual(order.step, .onTheWay, "never back to shipped")
        var ride = OrderActivity(id: UUID(), appName: "Uber", bundleID: nil, category: .ride, stage: .arriving, headline: "",
                                 detail: "", eta: Date().addingTimeInterval(180), updated: Date(), isFromIPhone: true,
                                 step: .arriving)
        expect(OrderTracker.alertsOnArrival(ride))
        ride.step = .arrived
        expect(!OrderTracker.alertsOnArrival(ride), "the driver is here")
    },
    test("times: a past one isn't the arrival; one after it is; an ETA 'updated' still counts") {
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = 19
        comps.minute = 20
        let evening = Calendar.current.date(from: comps)!
        let eta = OrderTracker.liveActivityETA(from: "placed at 7:10 · arriving by 7:45", now: evening)
        expectEqual(eta.map { Int($0.timeIntervalSince(evening)) }, 25 * 60)
        expectNotNil(OrderTracker.eta(from: "delivery time updated: 7:45 pm", now: evening))
        let soon = OrderTracker.eta(from: "<name> reached the restaurant, will arrive in 10 mins", now: evening)
        expectEqual(soon.map { Int($0.timeIntervalSince(evening)) }, 10 * 60)
    },
    test("a first update with an ad under it starts its order; the banner and card leave the ad out") {
        withTracker { tracker, _ in
            let now = Date()
            expect(tracker.ingest(note("Zomato", "Order placed!", "Get 20% off your next order", at: now), now: now))
            guard let order = tracker.orders.first else { expect(false, "no order"); return }
            expectEqual(order.step, .placed)
            let banner = OrderBannerContent(order: order, banner: IslandBanner(
                appName: "Zomato", bundleID: nil, title: "Order placed!", body: "Get 20% off your next order",
                isFromIPhone: true, symbol: nil, notificationID: UUID(), orderID: order.id))
            expectNil(banner.detailLine)
            expectNil(OrderBannerContent.cardWords(for: order))
            expect(!OrderTracker.isPromo("driver accepted your offer"), "a ride's offer isn't an ad")
        }
    },
    test("a notification's title can carry the OTP: it shows, with the body") {
        let order = OrderActivity(id: UUID(), appName: "Rapido", bundleID: nil, category: .ride, stage: .arriving,
                                  headline: "", detail: "", eta: nil, updated: Date(), isFromIPhone: true, step: .arriving)
        let banner = OrderBannerContent(order: order, banner: IslandBanner(
            appName: "Rapido", bundleID: nil, title: "OTP 4521 for your Rapido ride", body: "Captain <name> is arriving",
            isFromIPhone: true, symbol: nil, notificationID: UUID(), orderID: order.id))
        expectEqual(banner.mainLine, "Captain arriving")
        expectEqual(banner.detailLine, "OTP 4521 for your Rapido ride · Captain <name> is arriving")
        expect(OrderBannerContent.isFiller("Order update"))
        expect(!OrderBannerContent.isFiller("Share OTP 4821"))
    },
    test("the island shows the order arriving soonest; the next one in the bubble") {
        let now = Date()
        func order(_ name: String, eta: TimeInterval?, stage: OrderActivity.Stage = .onTheWay, updated: TimeInterval = 0) -> OrderActivity {
            OrderActivity(id: UUID(), appName: name, bundleID: nil, category: .food, stage: stage, headline: "", detail: "",
                          eta: eta.map { now.addingTimeInterval($0) }, updated: now.addingTimeInterval(updated), isFromIPhone: true)
        }
        let list = [order("Newest, no ETA", eta: nil), order("Delivered", eta: nil, stage: .delivered, updated: -60),
                    order("Twenty", eta: 1200), order("Three", eta: 180),
                    order("Delivered long ago", eta: nil, stage: .delivered, updated: -900)]
        expectEqual(OrderTracker.byUrgency(list, now: now).map(\.appName), ["Three", "Twenty", "Newest, no ETA", "Delivered"])
    },

    // MARK: The apps' themes

    test("each app has its own colours; others the plain look") {
        func theme(_ name: String) -> String? { OrderTheme.brand(forAppNamed: name)?.name }
        expectEqual(theme("Swiggy"), "Swiggy")
        expectEqual(theme("Swiggy Instamart"), "Instamart")
        expectEqual(theme("Swiggy Genie"), "Swiggy")
        expectEqual(theme("Zomato"), "Zomato")
        expectEqual(theme("Uber Eats"), "Uber Eats")
        expectEqual(theme("Uber"), "Uber")
        expectEqual(theme("Uber Parcel"), "Uber")
        expectEqual(theme("Rapido"), "Rapido")
        expectEqual(theme("Ola"), "Ola")
        expectEqual(theme("Ola Parcel"), "Ola")
        expectEqual(theme("Blinkit"), "Blinkit")
        expectEqual(theme("Zepto"), "Zepto")
        expectEqual(theme("Zepto Café"), "Zepto")
        expectEqual(theme("Amazon Now"), "Amazon")
        expectEqual(theme("Flipkart Minutes"), "Flipkart")
        expectEqual(theme("BB Now"), "bigbasket")
        expectEqual(theme("EatClub"), "EatClub")
        expectEqual(theme("Porter"), "Porter")
        expectEqual(theme("Namma Yatri"), "Namma Yatri")
        expectNil(theme("Coca-Cola"), "whole words: not Ola")
        expectNil(theme("FirstClub"), "no published colours: the plain look")
        expectEqual(OrderTheme.brand(forAppNamed: "Swiggy")?.accent, OrderRGB(0xFF5200))
        let instamart = OrderActivity(id: UUID(), appName: "Swiggy Instamart", bundleID: nil, category: .grocery,
                                      stage: .onTheWay, headline: "", detail: "", eta: nil, updated: Date(),
                                      isFromIPhone: true, source: "swiggy")
        expectEqual(OrderTheme.theme(for: instamart).name, "Instamart")
        let unknown = OrderActivity(id: UUID(), appName: "FirstClub", bundleID: nil, category: .grocery, stage: .onTheWay,
                                    headline: "", detail: "", eta: nil, updated: Date(), isFromIPhone: true)
        expectEqual(OrderTheme.theme(for: unknown).isBrand, false)
    },
    test("every theme reads on the black island") {
        for (key, theme) in OrderTheme.brands {
            expect(theme.text.contrast(with: .black) >= 4.5, "\(key) text \(theme.text.contrast(with: .black))")
            expect(theme.onAccent.contrast(with: theme.accent) >= 3, "\(key) symbol \(theme.onAccent.contrast(with: theme.accent))")
        }
        for category in [OrderActivity.Category.food, .grocery, .ride, .package, .generic] {
            let theme = OrderTheme.standard(for: category)
            expect(theme.text.contrast(with: .black) >= 4.5, "\(category)")
            expect(theme.onAccent.contrast(with: theme.accent) >= 3, "\(category)")
        }
    },
    test("every step symbol exists on this Mac") {
        for name in OrderStep.allSymbols {
            expectNotNil(NSImage(systemSymbolName: name, accessibilityDescription: nil), name)
        }
    },
    test("the order banner: the step, then the app's own words") {
        let order = OrderActivity(id: UUID(), appName: "Swiggy", bundleID: nil, category: .food, stage: .preparing,
                                  headline: "Valet has reached the restaurant", detail: "Arriving in 22 mins", eta: nil,
                                  updated: Date(), isFromIPhone: true, step: .atPickup)
        let step = OrderBannerContent(order: order, banner: IslandBanner(
            appName: "Swiggy", bundleID: nil, title: "Delivery partner at the restaurant",
            body: "Valet has reached the restaurant", isFromIPhone: true, symbol: nil, orderID: order.id))
        expectEqual(step.mainLine, "Delivery partner at the restaurant")
        expectEqual(step.detailLine, "Arriving in 22 mins", "the Live Activity's line that says more than the step")
        let oneLine = OrderActivity(id: UUID(), appName: "Swiggy", bundleID: nil, category: .food, stage: .preparing,
                                    headline: "Delivery partner is at the restaurant · Arriving in 22 mins", detail: "",
                                    eta: nil, updated: Date(), isFromIPhone: true, step: .atPickup)
        let parts = OrderBannerContent(order: oneLine, banner: IslandBanner(
            appName: "Swiggy", bundleID: nil, title: "Delivery partner at the restaurant", body: oneLine.headline,
            isFromIPhone: true, symbol: nil, orderID: oneLine.id))
        expectEqual(parts.detailLine, "Arriving in 22 mins", "the part that says more")
        expect(OrderBannerContent.similar("Delivery partner is at the restaurant", "Delivery partner at the restaurant"))
        expect(OrderBannerContent.similar("On trip", "On your trip"))
        expect(!OrderBannerContent.similar("Share OTP 4821", "Captain has arrived"))
        let alert = OrderBannerContent(order: order, banner: IslandBanner(
            appName: "Swiggy", bundleID: nil, title: "Swiggy: arriving in about 4 min", body: "", isFromIPhone: true,
            symbol: nil, orderID: order.id))
        expectEqual(alert.mainLine, "Arriving in about 4 min")
        expectEqual(alert.detailLine, "Arriving in 22 mins")
        let fromNotification = OrderBannerContent(order: order, banner: IslandBanner(
            appName: "Swiggy", bundleID: nil, title: "Order update", body: "Share OTP 4821 with <name>",
            isFromIPhone: true, symbol: nil, notificationID: UUID(), orderID: order.id))
        expectEqual(fromNotification.mainLine, "Delivery partner at the restaurant")
        expectEqual(fromNotification.detailLine, "Share OTP 4821 with <name>")
    },
])
