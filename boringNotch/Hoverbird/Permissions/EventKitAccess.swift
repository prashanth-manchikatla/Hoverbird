//
//  EventKitAccess.swift
//  Hoverbird
//
//  Calendar and Reminders access as it really is right now.
//
//  EventKit's class-level `EKEventStore.authorizationStatus(for:)` can keep answering what it knew
//  before a grant until the app restarts: on macOS 26, after `requestFullAccessToReminders()` said YES
//  (and EventKit itself logged "remindersAuth = 3"), it went on returning `.notDetermined` — so
//  Settings › Permissions never ticked Reminders off, every "Allow" asked again, and the reminders
//  stayed hidden until a restart. What a request answered during this run therefore wins; before any
//  request, the class-level status is all there is.
//

import EventKit
import Foundation

enum EventKitAccess {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var answered: [EKEntityType: Bool] = [:]

    /// A request's answer (requestFullAccessToEvents / requestFullAccessToReminders / requestAccess).
    static func record(_ type: EKEntityType, granted: Bool) {
        lock.lock()
        answered[type] = granted
        lock.unlock()
    }

    static func status(for type: EKEntityType) -> EKAuthorizationStatus {
        lock.lock()
        let known = answered[type]
        lock.unlock()
        return resolved(classStatus: { EKEventStore.authorizationStatus(for: type) }, answered: known)
    }

    static var hasFullAccessToEvents: Bool { status(for: .event) == .fullAccess }
    static var hasFullAccessToReminders: Bool { status(for: .reminder) == .fullAccess }

    /// Pure (tested): a request's answer wins over the class-level status.
    static func resolved(classStatus: () -> EKAuthorizationStatus, answered: Bool?) -> EKAuthorizationStatus {
        if let answered { return answered ? .fullAccess : .denied }
        return classStatus()
    }

    /// Tests only: forget the answers.
    static func forgetAnswers() {
        lock.lock()
        answered.removeAll()
        lock.unlock()
    }
}
