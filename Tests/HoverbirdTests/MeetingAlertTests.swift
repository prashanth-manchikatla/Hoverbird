//
//  MeetingAlertTests.swift
//  HoverbirdTests
//
//  The island's meeting alert (UpcomingEventMonitor): when it pops out, that it pops out once,
//  the Join link it finds, and that it stays private over the lock screen.
//

import Foundation
@testable import Hoverbird

let meetingAlertTests = TestSuite("Meeting alert", [
    test("\"about to start\" before the start, \"starting now\" from 30 s before it") {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        expectEqual(UpcomingEventMonitor.alertMoment(start: start, now: start.addingTimeInterval(-600)), .soon)
        expectEqual(UpcomingEventMonitor.alertMoment(start: start, now: start.addingTimeInterval(-31)), .soon)
        expectEqual(UpcomingEventMonitor.alertMoment(start: start, now: start.addingTimeInterval(-30)), .now)
        expectEqual(UpcomingEventMonitor.alertMoment(start: start, now: start.addingTimeInterval(0.5)), .now)
        expectEqual(UpcomingEventMonitor.alertMoment(start: start, now: start.addingTimeInterval(240)), .now, "woke up just after the start")
    },
    test("each moment of a meeting alerts once; a moved meeting alerts again") {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let soon = UpcomingEventMonitor.alertKey(id: "e1", start: start, moment: .soon)
        let now = UpcomingEventMonitor.alertKey(id: "e1", start: start, moment: .now)
        expect(soon != now, "about-to-start and starting-now are two alerts")
        expectEqual(soon, UpcomingEventMonitor.alertKey(id: "e1", start: start, moment: .soon), "same meeting, same key")
        expect(soon != UpcomingEventMonitor.alertKey(id: "e1", start: start.addingTimeInterval(1800), moment: .soon), "moved")
        expect(soon != UpcomingEventMonitor.alertKey(id: "e2", start: start, moment: .soon), "another meeting")
    },
    test("finds the Join link in a Google Calendar Zoom invite") {
        // The shape Zoom webinar invites have in Google Calendar (made-up link): in the location and the notes.
        let location = "https://us02web.zoom.us/w/81234567890?tk=Example-Token_0123.DQkAAAAexample&uuid=WN_ExampleUuid000000"
        let notes = "Topic:  Weekly standup\nJoin from PC, Mac, iPad, or Android:\n\(location)\n\n"
        let url = UpcomingEventMonitor.meetingURL(in: [location, notes].joined(separator: " "))
        expectEqual(url?.absoluteString, location)
        expectEqual(UpcomingEvent.joinLabel(for: url), "Join Zoom")
        expectEqual(UpcomingEventMonitor.meetingURL(in: "Room 4 <https://meet.google.com/abc-defg-hij>")?.absoluteString,
                    "https://meet.google.com/abc-defg-hij")
        expectEqual(UpcomingEvent.joinLabel(for: URL(string: "https://meet.google.com/abc-defg-hij")), "Join Meet")
        expectEqual(UpcomingEvent.joinLabel(for: URL(string: "https://teams.microsoft.com/l/meetup-join/x")), "Join Teams")
        expectEqual(UpcomingEvent.joinLabel(for: nil), "Join")
        expectNil(UpcomingEventMonitor.meetingURL(in: "Conference room B, https://example.com/agenda"))
    },
    test("a Join link counts only when its own host is the meeting service") {
        // Anyone can put an invitation in your calendar: a link that merely mentions zoom.us must not
        // get a "Join Zoom" button.
        for fake in ["https://zoom.us.example.net/j/123", "https://example.net/zoom.us/j/123",
                     "https://example.net/?u=https://zoom.us/j/1", "https://notzoom.us/j/123",
                     "https://meet.google.com.example.net/abc", "https://example.net/meet.google.com/abc",
                     "https://teams.example.net/l/meetup-join/1", "ftp://zoom.us/j/1", "zoom.us/j/123"] {
            expectNil(UpcomingEventMonitor.meetingURL(in: "Join here: \(fake)"), fake)
        }
        expectEqual(UpcomingEventMonitor.meetingURL(in: "https://example.net/zoom.us then https://us02web.zoom.us/j/81234567890")?.absoluteString,
                    "https://us02web.zoom.us/j/81234567890", "the first real one after a fake one")
        expectEqual(UpcomingEventMonitor.meetingURL(in: "Join (https://meet.google.com/abc-defg-hij).")?.absoluteString,
                    "https://meet.google.com/abc-defg-hij", "brackets and a full stop around it")
        expectEqual(UpcomingEventMonitor.meetingURL(in: "HTTPS://ZOOM.US/j/1")?.host, "ZOOM.US")
        expectEqual(UpcomingEvent.joinLabel(for: URL(string: "https://zoom.us.example.net/j/1")), "Join")
        expectEqual(UpcomingEvent.joinLabel(for: URL(string: "https://teams.example.net/x")), "Join")
        expectEqual(UpcomingEvent.joinLabel(for: URL(string: "https://us02web.zoom.us/j/1")), "Join Zoom")
        expectEqual(UpcomingEvent.joinLabel(for: URL(string: "https://teams.live.com/meet/1")), "Join Teams")
        expect(MeetingLink.host("Zoom.US.", isIn: ["zoom.us"]), "case and a trailing dot")
        expect(!MeetingLink.host("evilzoom.us", isIn: ["zoom.us"]))
    },
    test("the card says how far off the start is") {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let event = UpcomingEvent(id: "e", title: "Standup", start: start, end: start.addingTimeInterval(4 * 3600),
                                  joinURL: nil, color: .blue)
        expectEqual(IslandMeetingAlertView.status(event, now: start.addingTimeInterval(-600)), "in 10 min")
        expectEqual(IslandMeetingAlertView.status(event, now: start.addingTimeInterval(-61)), "in 2 min")
        expectEqual(IslandMeetingAlertView.status(event, now: start.addingTimeInterval(-10)), "Starting now")
        expectEqual(IslandMeetingAlertView.status(event, now: start.addingTimeInterval(60)), "Starting now")
        expectEqual(IslandMeetingAlertView.status(event, now: start.addingTimeInterval(200)), "Started 3 min ago")
    },
    test("private over the lock screen, shown over a full-screen film, opens the Calendar section") {
        expect(!IslandLockScreen.allowsWhileLocked(.meetingAlert("e")), "the title stays private while locked")
        expect(IslandCompactActivity.meetingAlert("e").showsOverFullScreen)
        expect(IslandCompactActivity.meetingAlert("e").keepsIslandClosedOnHover, "hovering its buttons doesn't open the island")
        expect(IslandContextRouter.routesFirst(.meetingAlert("e")))
    },
])
