//
//  IslandMeetingAlertView.swift
//  Hoverbird
//
//  The island's meeting alert (UpcomingEventMonitor.alert): the title, the time, and
//  Join / Dismiss — shortly before a meeting starts and again when it starts.
//

import SwiftUI

struct IslandMeetingAlertView: View {
    @ObservedObject private var monitor = UpcomingEventMonitor.shared

    var body: some View {
        if let alert = monitor.alert {
            card(alert)
        }
    }

    private func card(_ alert: MeetingAlert) -> some View {
        let event = alert.event
        return VStack(alignment: .center, spacing: 6) {
            IslandCompactRow(sideWidth: 60) {
                Image(systemName: "calendar")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(event.color)
            } trailing: {
                TimelineView(.periodic(from: .now, by: 10)) { context in
                    Text(Self.status(event, now: context.date))
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(event.color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(Self.timeRange(event))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
            .frame(width: 330, alignment: .leading)
            .padding(.horizontal, 4)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button { monitor.dismissAlert() } label: {
                    Text("Dismiss")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.white.opacity(0.14)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("meeting.alert.dismiss")
                if event.joinURL != nil {
                    Button { monitor.joinFromAlert() } label: {
                        Label(event.joinLabel, systemImage: "video.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(.white))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(event.joinURL?.host ?? "")
                    .accessibilityIdentifier("meeting.alert.join")
                }
            }
            .frame(width: 330)
            .padding(.horizontal, 4)
            .padding(.bottom, 12)
        }
        .contentShape(Rectangle())
        .onHover { monitor.holdAlert($0) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("meeting.alert")
    }

    /// "in 10 min", "Starting now", "Started 3 min ago".
    static func status(_ event: UpcomingEvent, now: Date) -> String {
        let seconds = event.start.timeIntervalSince(now)
        if seconds > 30 { return "in \(Int((seconds / 60).rounded(.up))) min" }
        if seconds > -90 { return "Starting now" }
        return "Started \(Int((-seconds / 60).rounded(.down))) min ago"
    }

    /// "7:30 – 11:30 PM".
    static func timeRange(_ event: UpcomingEvent) -> String {
        (event.start..<max(event.end, event.start)).formatted(.interval.hour().minute())
    }
}
