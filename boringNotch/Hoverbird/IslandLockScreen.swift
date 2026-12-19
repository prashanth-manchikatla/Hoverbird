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
    private var sessionCheck: Timer?

    private init() {}

    /// Any app can post macOS's "screen locked / unlocked" notifications, so they're only hints:
    /// "locked" is believed at once (the safe way round), and the island unlocks only when the login
    /// session itself says so — checked every 2 seconds while locked, which also undoes a fake
    /// "locked" within 2 seconds.
    func setLocked(_ locked: Bool) {
        if locked {
            startSessionCheck()
            apply(true)
        } else if !Self.screenIsLockedNow() {
            apply(false)
        }
    }

    private func apply(_ locked: Bool) {
        if !locked {
            sessionCheck?.invalidate()
            sessionCheck = nil
        }
        guard locked != isLocked else { return }
        isLocked = locked
        IslandActivityHub.shared.recompute()
    }

    private func startSessionCheck() {
        guard sessionCheck == nil else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated {
                let lock = IslandLockScreen.shared
                if lock.isLocked, !IslandLockScreen.screenIsLockedNow() { lock.apply(false) }
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        sessionCheck = timer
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
        case .theaterSuggestion:
            return false    // the title you're watching
        case .updateOffer, .permissionAlert, .lidSleepQuestion:
            return false    // their buttons are for when you're at the Mac
        case .meetingAlert:
            return false    // the meeting's title
        }
    }
}

/// The open island while the Mac is locked: what's playing with previous / play-pause / next, as
/// macOS's own lock screen shows it — no artwork (it can be a live picture of the playing window)
/// and none of the player's other buttons — otherwise a short note.
struct LockedIslandView: View {
    let albumArtNamespace: Namespace.ID
    @ObservedObject private var music = MusicManager.shared

    var body: some View {
        if music.hasActiveMedia {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(music.songTitle).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(music.artistName).font(.system(size: 12, weight: .medium)).foregroundStyle(.gray).lineLimit(1)
                }
                Spacer(minLength: 8)
                Button { music.previousTrack() } label: { Image(systemName: "backward.fill") }
                Button { music.togglePlay() } label: { Image(systemName: music.isPlaying ? "pause.fill" : "play.fill") }
                Button { music.nextTrack() } label: { Image(systemName: "forward.fill") }
            }
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(.white)
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
