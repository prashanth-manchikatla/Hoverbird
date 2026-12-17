//
//  AskNow.swift
//  Hoverbird · Ask Hoverbird
//
//  The "Right now" note Hoverbird's AI reads with each request, so "what's playing?", "how long is
//  left on my timer?", "do I have time before my next meeting?" or "pause this" make sense: the time,
//  what's playing, timers, Coffee, the battery, the weather, the next event, unread notifications and
//  the app in front. Only for the on-device model: it never goes to Apple's cloud model (AskCloud).
//

import AppKit
import Foundation

@MainActor
enum AskNow {
    static func note(at date: Date = Date()) -> String {
        var lines: [String] = []
        lines.append("It's \(dayAndTime(date)) (\(TimeZone.current.identifier)).")

        let music = MusicManager.shared
        if music.hasActiveMedia {
            var playing = "Playing: “\(music.songTitle)”"
            if !music.artistName.isEmpty { playing += " by \(music.artistName)" }
            if let app = appName(music.bundleIdentifier) { playing += " in \(app)" }
            playing += music.isPlaying ? "." : " (paused)."
            lines.append(playing)
        } else {
            lines.append("Nothing is playing.")
        }

        let timers = IslandTimerManager.shared
        if let timer = timers.primaryTimer {
            var line = "Timer\(timer.label.isEmpty ? "" : " “\(timer.label)”"): \(AskFormat.clock(Int(timer.remaining(at: date).rounded()))) left"
            if timer.isPaused { line += " (paused)" }
            if timers.timers.count > 1 { line += "; \(timers.timers.count - 1) more running" }
            lines.append(line + ".")
        } else {
            lines.append("No timers are running.")
        }
        if timers.isStopwatchActive { lines.append("A stopwatch is \(timers.isStopwatchRunning ? "running" : "paused").") }

        let awake = AwakeManager.shared
        if awake.isActive {
            lines.append(awake.endDate.map { "Coffee (keeps the Mac awake) is on until \(time($0))." } ?? "Coffee (keeps the Mac awake) is on.")
        } else {
            lines.append("Coffee (keeps the Mac awake) is off.")
        }

        let battery = BatteryStatusViewModel.shared
        if battery.levelBattery > 0 {
            let state = battery.isCharging ? ", charging" : (battery.isPluggedIn ? ", plugged in" : "")
            lines.append("Battery: \(Int(battery.levelBattery.rounded()))%\(state).")
        }

        if let weather = WeatherManager.shared.snapshot, date.timeIntervalSince(weather.fetched) < 3 * 3600 {
            var line = "Weather\(weather.city.map { " in \($0)" } ?? ""): \(degrees(weather.temperature)), "
                + "\(WeatherManager.describe(weather.code).lowercased()); today \(degrees(weather.high)) / \(degrees(weather.low))"
            if let tomorrow = weather.days.first(where: { Calendar.current.isDateInTomorrow($0.day) }) {
                line += "; tomorrow \(WeatherManager.describe(tomorrow.code).lowercased()), \(degrees(tomorrow.high)) / \(degrees(tomorrow.low))"
            }
            lines.append(line + ".")
        }

        if let next = CalendarManager.shared.events
            .filter({ !$0.isAllDay && $0.end > date })
            .min(by: { $0.start < $1.start }) {
            lines.append("Next event: “\(next.title)” \(when(next.start, end: next.end, now: date)).")
        }

        let unread = NotificationMirror.shared.unreadCount
        lines.append(unread == 0 ? "No unread notifications." : "\(unread) unread notification\(unread == 1 ? "" : "s").")

        if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier != Bundle.main.bundleIdentifier,
           let name = front.localizedName {
            lines.append("The app in front: \(name).")
        }
        return lines.map { "- " + $0 }.joined(separator: "\n")
    }

    // MARK: Words

    static func dayAndTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE d MMMM yyyy, h:mm a"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }

    static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }

    static func when(_ start: Date, end: Date, now: Date) -> String {
        if start <= now { return "is on now, until \(time(end))" }
        let calendar = Calendar.current
        if calendar.isDate(start, inSameDayAs: now) { return "today at \(time(start))" }
        if calendar.isDateInTomorrow(start) { return "tomorrow at \(time(start))" }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE d MMMM"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return "on \(formatter.string(from: start)) at \(time(start))"
    }

    private static func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }

    private static func appName(_ bundleID: String?) -> String? {
        guard let bundleID else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName
    }
}
