//
//  IslandLockScreen.swift
//  Hoverbird
//
//  With Settings › Island › "Show on lock screen" on, the island draws above the Mac's lock
//  screen, where anyone at the Mac can see it and use it. So while the Mac is locked the island
//  shows only what macOS's own lock screen shows — what's playing, timers, charging, the
//  recording and microphone indicators — and nothing personal: no notifications, clipboard,
//  notes, AI prompts, calendar or iPhone activities, and none of its tools (Shortcuts, Windows,
//  Quit All, camera, capture). When the Mac locks, an open island closes.
//

import AppKit
import SwiftUI

@MainActor
final class IslandLockScreen: ObservableObject {
    static let shared = IslandLockScreen()

    @Published private(set) var isLocked = false

    private init() {}

    func setLocked(_ locked: Bool) {
        guard locked != isLocked else { return }
        isLocked = locked
        IslandActivityHub.shared.recompute()
    }

    /// macOS's own answer, for the state at launch.
    nonisolated static func screenIsLockedNow() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        if let locked = session["CGSSessionScreenIsLocked"] as? Bool { return locked }
        return (session["CGSSessionScreenIsLocked"] as? Int) == 1
    }

    /// What the closed island may show while the Mac is locked. Every activity is listed on
    /// purpose (no default): a new one has to be decided here.
    nonisolated static func allowsWhileLocked(_ activity: IslandCompactActivity) -> Bool {
        switch activity {
        case .recording, .cameraRecording, .recordingCountdown, .micMuted:
            return true     // privacy indicators: you should always see these
        case .timerRinging, .timer, .stopwatch, .focus, .awake, .music, .monitor:
            return true     // no personal content
        case .pill(let pill):
            if case .awake = pill.kind { return true }
            return false    // copied text, saved captures, device names, downloads, other notes
        case .banner, .order, .iPhoneActivity, .calendarSoon, .aiAttention, .aiWorking, .aiUsage:
            return false    // notification text, orders, Live Activities, events, prompts, usage
        }
    }
}

/// The open island while the Mac is locked: the player if something plays (macOS's lock screen
/// shows the same), otherwise a short note.
struct LockedIslandView: View {
    let albumArtNamespace: Namespace.ID
    @ObservedObject private var music = MusicManager.shared

    var body: some View {
        if music.hasActiveMedia {
            MusicPlayerView(albumArtNamespace: albumArtNamespace)
        } else {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill").font(.system(size: 15, weight: .semibold))
                Text("Unlock your Mac to use Hoverbird").font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.7))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
