//
//  UpcomingEventMonitor.swift
//  Hoverbird
//
//  "Standup in 5 min" — shows your next meeting as a Live Activity shortly
//  before it starts, and pops out an alert card (with a one-click Join for
//  Zoom / Meet / Teams / Webex / FaceTime links) when it's about to start and
//  again when it starts. Re-evaluates only at exact time boundaries and on
//  calendar changes (no polling).
//

import AppKit
import Combine
import Defaults
import EventKit
import SwiftUI

struct UpcomingEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let joinURL: URL?
    let color: Color

    /// "Join Zoom", "Join Meet"… — what the Join button says.
    var joinLabel: String { Self.joinLabel(for: joinURL) }

    static func joinLabel(for url: URL?) -> String {
        guard let host = url?.host?.lowercased() else { return "Join" }
        if host.contains("zoom.us") { return "Join Zoom" }
        if host.contains("meet.google.com") { return "Join Meet" }
        if host.contains("teams.") { return "Join Teams" }
        if host.contains("webex.com") { return "Join Webex" }
        if host.contains("facetime.apple.com") { return "Join FaceTime" }
        return "Join"
    }
}

/// The island's alert card for a meeting: "in 10 min" shortly before, "Starting now" at the start.
struct MeetingAlert: Equatable {
    enum Moment: String, Equatable { case soon, now }
    let event: UpcomingEvent
    let moment: Moment
}

@MainActor
final class UpcomingEventMonitor: ObservableObject {
    static let shared = UpcomingEventMonitor()

    @Published private(set) var upcoming: UpcomingEvent?
    /// The alert card the island shows (IslandActivityHub → `.meetingAlert`).
    @Published private(set) var alert: MeetingAlert?

    /// How long each alert stays when you don't touch it (the pointer on it keeps it).
    static let soonAlertShownFor: TimeInterval = 30
    static let nowAlertShownFor: TimeInterval = 120

    private let store = EKEventStore()
    private var boundaryTimer: Timer?
    private var alertHideTask: Task<Void, Never>?
    /// Every few minutes: ask macOS to fetch account changes (Google, Exchange…) if its copy is stale,
    /// so a meeting added or moved shortly before it starts still gets its alert. One cheap call;
    /// macOS decides whether to go to the network. Changes come back as EKEventStoreChanged.
    private var syncTimer: Timer?
    static let syncEvery: TimeInterval = 5 * 60
    /// Alerts already shown (key → the event's start), so each moment pops out once.
    private var alerted: [String: Date] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var storeObserver: Any?

    private init() {
        storeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { _ in MainActor.assumeIsolated { UpcomingEventMonitor.shared.evaluate() } }

        Defaults.publisher(.calendarUpcomingActivity)
            .combineLatest(Defaults.publisher(.calendarUpcomingLeadMinutes), Defaults.publisher(.calendarMeetingAlerts))
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _ in self?.evaluate() }
            .store(in: &cancellables)

        // Calendar permission may be granted later from the Calendar tab.
        CalendarManager.shared.$calendarAuthorizationStatus
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.evaluate() }
            .store(in: &cancellables)

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                // After sleep, ask macOS to fetch calendar changes now (EKEventStoreChanged follows).
                UpcomingEventMonitor.shared.store.refreshSourcesIfNecessary()
                UpcomingEventMonitor.shared.evaluate()
            }
        }
    }

    private var hasAccess: Bool {
        EventKitAccess.hasFullAccessToEvents
    }

    func evaluate() {
        boundaryTimer?.invalidate()
        boundaryTimer = nil
        let showActivity = Defaults[.calendarUpcomingActivity]
        let showAlerts = Defaults[.calendarMeetingAlerts]
        updateSyncTimer(running: (showActivity || showAlerts) && hasAccess)
        guard showActivity || showAlerts, hasAccess else {
            CalendarDebug.log("next-meeting check skipped: activity=\(showActivity) alerts=\(showAlerts) access=\(CalendarDebug.name(EventKitAccess.status(for: .event)))")
            if upcoming != nil { upcoming = nil }
            if alert != nil { dismissAlert() }
            return
        }
        let now = Date()
        let lead = TimeInterval(max(1, Defaults[.calendarUpcomingLeadMinutes]) * 60)
        let grace: TimeInterval = 5 * 60
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-grace),
                                                 end: now.addingTimeInterval(12 * 3600), calendars: nil)
        let events = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.status != .canceled && !Self.isDeclined($0) }
            .sorted { $0.startDate < $1.startDate }

        // Show from `lead` before the start until 5 minutes after it.
        let current = events.first { $0.startDate.addingTimeInterval(-lead) <= now && now < $0.startDate.addingTimeInterval(grace) }
        if CalendarDebug.enabled {
            CalendarDebug.snapshot("next-meeting check", store: store)
            let next = events.first { $0.startDate > now }.map { "next in \(Int($0.startDate.timeIntervalSince(now) / 60)) min" } ?? "no next"
            CalendarDebug.log("next-meeting check: timed events in the next 12 h=\(events.count), \(next), showing=\(current != nil)")
        }
        let soon = current.map { event in
            UpcomingEvent(id: Self.identifier(of: event), title: event.title ?? "Event",
                          start: event.startDate, end: event.endDate, joinURL: Self.meetingURL(for: event),
                          color: Color(nsColor: event.calendar?.color ?? .systemBlue))
        }
        let newValue = showActivity ? soon : nil
        if newValue != upcoming {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { upcoming = newValue }
        }

        // The alert card: gone with its event (deleted, declined, moved away); otherwise once per moment.
        if let shown = alert, !showAlerts || soon?.id != shown.event.id || soon?.start != shown.event.start {
            dismissAlert()
        }
        if showAlerts, let soon {
            presentAlertIfNew(soon, moment: Self.alertMoment(start: soon.start, now: now), now: now)
        }

        // Next moment anything can change.
        var boundaries: [Date] = []
        if let current {
            boundaries.append(current.startDate.addingTimeInterval(grace))
            if current.startDate > now { boundaries.append(current.startDate) }
        }
        if let next = events.first(where: { $0.startDate.addingTimeInterval(-lead) > now }) {
            boundaries.append(next.startDate.addingTimeInterval(-lead))
        }
        if let fire = boundaries.min() {
            let timer = Timer(fire: fire.addingTimeInterval(0.5), interval: 0, repeats: false) { _ in
                MainActor.assumeIsolated { UpcomingEventMonitor.shared.evaluate() }
            }
            timer.tolerance = 1
            RunLoop.main.add(timer, forMode: .common)
            boundaryTimer = timer
        }
    }

    private func updateSyncTimer(running: Bool) {
        if !running {
            syncTimer?.invalidate()
            syncTimer = nil
            return
        }
        guard syncTimer == nil else { return }
        let timer = Timer(timeInterval: Self.syncEvery, repeats: true) { _ in
            MainActor.assumeIsolated {
                CalendarDebug.log("sync check: asked macOS to fetch account changes if stale")
                UpcomingEventMonitor.shared.store.refreshSourcesIfNecessary()
            }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        syncTimer = timer
    }

    // MARK: Alert card

    /// Pure (tested): "Starting now" from 30 s before the start; before that "about to start".
    nonisolated static func alertMoment(start: Date, now: Date) -> MeetingAlert.Moment {
        now >= start.addingTimeInterval(-30) ? .now : .soon
    }

    /// Pure (tested): one alert per event, start time and moment — a moved meeting alerts again.
    nonisolated static func alertKey(id: String, start: Date, moment: MeetingAlert.Moment) -> String {
        "\(id)|\(Int(start.timeIntervalSince1970))|\(moment.rawValue)"
    }

    private func presentAlertIfNew(_ event: UpcomingEvent, moment: MeetingAlert.Moment, now: Date) {
        let key = Self.alertKey(id: event.id, start: event.start, moment: moment)
        guard alerted[key] == nil else { return }
        alerted = alerted.filter { $0.value > now.addingTimeInterval(-86_400) }
        alerted[key] = event.start
        alert = MeetingAlert(event: event, moment: moment)
        hideAlertLater(after: moment == .now ? Self.nowAlertShownFor : Self.soonAlertShownFor)
    }

    /// The pointer on the card keeps it; leaving gives it a few more seconds.
    func holdAlert(_ hovering: Bool) {
        guard alert != nil else { return }
        alertHideTask?.cancel()
        if !hovering { hideAlertLater(after: 4) }
    }

    func dismissAlert() {
        alertHideTask?.cancel()
        alert = nil
    }

    func joinFromAlert() {
        if let event = alert?.event { join(event) }
        dismissAlert()
    }

    private func hideAlertLater(after seconds: TimeInterval) {
        alertHideTask?.cancel()
        alertHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.alert = nil
        }
    }

    func join(_ event: UpcomingEvent) {
        if let url = event.joinURL { NSWorkspace.shared.open(url) }
    }

    // MARK: Helpers

    /// Stable across evaluations (a random fallback would alert again every time).
    private static func identifier(of event: EKEvent) -> String {
        event.eventIdentifier ?? event.calendarItemIdentifier
    }

    private static func isDeclined(_ event: EKEvent) -> Bool {
        event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
    }

    static func meetingURL(for event: EKEvent) -> URL? {
        meetingURL(in: [event.url?.absoluteString, event.location, event.notes].compactMap { $0 }.joined(separator: " "))
    }

    /// Pure (tested): the first Zoom / Meet / Teams / Webex / FaceTime / … link in the text.
    nonisolated static func meetingURL(in haystack: String) -> URL? {
        let pattern = #"https?://[^\s<>"]*(zoom\.us|meet\.google\.com|teams\.microsoft\.com|teams\.live\.com|webex\.com|facetime\.apple\.com|whereby\.com|gotomeet|chime\.aws)[^\s<>"]*"#
        if let range = haystack.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
            return URL(string: String(haystack[range]))
        }
        return nil
    }
}
