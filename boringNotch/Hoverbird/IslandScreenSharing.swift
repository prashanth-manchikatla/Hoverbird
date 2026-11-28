//
//  IslandScreenSharing.swift
//  Hoverbird
//
//  Settings › Island › "Hide Hoverbird from screenshots & screen sharing" for every Hoverbird
//  window — the Notes panel, AI Usage, the Windows panel, Monitor, the camera's full screen, the
//  Theater — not only the island (whose windows apply it themselves). Windows are updated when
//  they appear and when the setting changes; a brand-new window can show in a capture for the
//  moment before it's on screen.
//

import AppKit
import Combine
import Defaults

@MainActor
enum IslandScreenSharing {
    private static var observers: [Any] = []
    private static var settingObserver: AnyCancellable?

    static func start() {
        guard observers.isEmpty else { return }
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    if let window = note.object as? NSWindow { apply(to: window) }
                }
            })
        }
        settingObserver = Defaults.publisher(.hideFromScreenRecording).sink { _ in
            DispatchQueue.main.async { NSApp.windows.forEach(apply(to:)) }
        }
        NSApp.windows.forEach(apply(to:))
    }

    /// Windows this hid (weakly held: a closed window drops out). Only these are shown again: some
    /// windows stay out of captures on their own (the screenshot region selector) and are left alone.
    private static let hidden = NSHashTable<NSWindow>.weakObjects()

    static func apply(to window: NSWindow) {
        // The island's own windows follow the setting themselves (BoringNotchSkyLightWindow).
        if window is BoringNotchSkyLightWindow { return }
        if Defaults[.hideFromScreenRecording] {
            if window.sharingType != .none {
                window.sharingType = .none
                hidden.add(window)
            }
        } else if hidden.contains(window) {
            hidden.remove(window)
            window.sharingType = .readOnly   // the default for windows
        }
    }
}
