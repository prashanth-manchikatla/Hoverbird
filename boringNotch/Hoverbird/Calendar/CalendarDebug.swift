//
//  CalendarDebug.swift
//  Hoverbird
//
//  tuning.json {"calendarDebug": true} → calendar-debug.txt: what EventKit gives Hoverbird —
//  access as EventKit and Hoverbird see it, calendars per kind of account, how many events
//  today — so "my meeting isn't in the island" can be told apart from "macOS doesn't have it".
//  Counts and kinds only: never event or calendar titles.
//

import EventKit
import Foundation

enum CalendarDebug {
    static var enabled: Bool { IslandTuning.current.calendarDebug == true }

    static func log(_ line: @autoclosure () -> String) {
        guard enabled else { return }
        IslandDebugLog.write("calendar-debug.txt", line())
    }

    /// One line about what `store` can see right now.
    static func snapshot(_ label: String, store: EKEventStore) {
        guard enabled else { return }
        let calendars = store.calendars(for: .event)
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let today = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
        log("\(label): access class=\(name(EKEventStore.authorizationStatus(for: .event))) hoverbird=\(name(EventKitAccess.status(for: .event)))"
            + " sources=\(store.sources.count) eventCalendars=\(calendars.count) [\(countByKind(calendars.map { $0.source?.sourceType }))]"
            + " todayEvents=\(today.count) [\(countByKind(today.map { $0.calendar?.source?.sourceType }))]"
            + " todayTimed=\(today.filter { !$0.isAllDay }.count)")
    }

    static func name(_ status: EKAuthorizationStatus) -> String {
        switch status {
        case .notDetermined: "notDetermined"
        case .restricted: "restricted"
        case .denied: "denied"
        case .fullAccess: "fullAccess"
        case .writeOnly: "writeOnly"
        @unknown default: "unknown(\(status.rawValue))"
        }
    }

    private static func countByKind(_ kinds: [EKSourceType?]) -> String {
        var counts: [String: Int] = [:]
        for kind in kinds { counts[kindName(kind), default: 0] += 1 }
        return counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
    }

    private static func kindName(_ kind: EKSourceType?) -> String {
        switch kind {
        case .local?: "local"
        case .exchange?: "exchange"
        case .calDAV?: "caldav"
        case .mobileMe?: "icloud"
        case .subscribed?: "subscribed"
        case .birthdays?: "birthdays"
        case nil: "none"
        @unknown default: "other"
        }
    }
}
