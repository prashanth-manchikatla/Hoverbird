//
//  AskSpaces.swift
//  Hoverbird · Ask Hoverbird
//
//  The Spaces in Mission Control's order, and which ones hold a full-screen app: "next full-screen
//  window", "previous one", and "split screen" (the front window beside the next full-screen app).
//  macOS has no public API for Spaces, so the list comes from SkyLight's SLSCopyManagedDisplaySpaces
//  (read only; checked on macOS 26.6: a full-screen Space is type 4 with the app's pid and its window
//  number, a Split View Space lists both apps as tiles). Every call is reached by dlsym, so a future macOS
//  without it only turns these requests into a polite "can't" instead of a crash. Going to a full-screen
//  app is done by bringing that app forward (macOS then switches to its Space), never by faking ⌃→, so
//  it works whatever that shortcut is set to.
//

import AppKit

/// One Space in Mission Control.
struct AskSpace: Equatable, Sendable {
    let id: UInt64
    /// A full-screen app's Space (or a Split View of two).
    let isFullScreen: Bool
    /// The apps (and their windows) on a full-screen Space, left to right.
    var apps: [(pid: pid_t, window: CGWindowID, name: String)] = []

    static func == (a: AskSpace, b: AskSpace) -> Bool {
        a.id == b.id && a.isFullScreen == b.isFullScreen && a.apps.map(\.pid) == b.apps.map(\.pid)
            && a.apps.map(\.window) == b.apps.map(\.window) && a.apps.map(\.name) == b.apps.map(\.name)
    }
}

/// The Spaces of one display, in Mission Control's order, and the one showing now.
struct AskDisplaySpaces: Equatable, Sendable {
    var current: UInt64?
    var spaces: [AskSpace]

    /// The full-screen Space after (or before) the current one; past the end it starts again from the
    /// other end. nil when no other app is in full screen.
    func fullScreen(_ step: AskFullScreenStep) -> AskSpace? {
        let full = spaces.filter(\.isFullScreen)
        guard !full.isEmpty else { return nil }
        guard let current, let here = spaces.firstIndex(where: { $0.id == current }) else {
            return step == .next ? full.first : full.last
        }
        let after = spaces[(here + 1)...].filter(\.isFullScreen)
        let before = spaces[..<here].filter(\.isFullScreen)
        let candidates = step == .next ? Array(after) + Array(before) : Array(before.reversed()) + Array(after.reversed())
        return candidates.first { $0.id != current }
    }

    /// The Space a window is on (for full-screen Spaces, which list their windows).
    func space(holding window: CGWindowID) -> AskSpace? {
        spaces.first { $0.apps.contains { $0.window == window } }
    }

    var isOnFullScreen: Bool {
        guard let current else { return false }
        return spaces.first { $0.id == current }?.isFullScreen == true
    }
}

@MainActor
enum AskSpaces {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CopyManagedDisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias GetActiveSpace = @convention(c) (Int32) -> UInt64

    private static let skyLight: UnsafeMutableRawPointer? = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW)
    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        guard let skyLight, let raw = dlsym(skyLight, name) else { return nil }
        return unsafeBitCast(raw, to: type)
    }
    private static let mainConnection = symbol("SLSMainConnectionID", MainConnection.self)
    private static let copySpaces = symbol("SLSCopyManagedDisplaySpaces", CopyManagedDisplaySpaces.self)
    private static let activeSpace = symbol("SLSGetActiveSpace", GetActiveSpace.self)

    static var isAvailable: Bool { mainConnection != nil && copySpaces != nil }

    /// The Spaces of the display under the pointer (or the main one), nil if SkyLight can't say.
    static func current() -> AskDisplaySpaces? {
        guard let mainConnection, let copySpaces else { return nil }
        let connection = mainConnection()
        guard let raw = copySpaces(connection)?.takeRetainedValue() as? [[String: Any]], !raw.isEmpty else { return nil }
        let wanted = (NSScreen.underPointer ?? NSScreen.main)?.displayUUID?.uppercased()
        let display = raw.first { ($0["Display Identifier"] as? String)?.uppercased() == wanted } ?? raw[0]
        return parse(display)
    }

    /// One display's entry from SLSCopyManagedDisplaySpaces (plain dictionaries: tested).
    nonisolated static func parse(_ display: [String: Any]) -> AskDisplaySpaces {
        func number(_ value: Any?) -> UInt64? { (value as? NSNumber)?.uint64Value }
        let current = number((display["Current Space"] as? [String: Any])?["ManagedSpaceID"])
            ?? number((display["Current Space"] as? [String: Any])?["id64"])
        var spaces: [AskSpace] = []
        for entry in (display["Spaces"] as? [[String: Any]]) ?? [] {
            guard let id = number(entry["ManagedSpaceID"]) ?? number(entry["id64"]) else { continue }
            let fullScreen = (entry["type"] as? NSNumber)?.intValue == 4
            var space = AskSpace(id: id, isFullScreen: fullScreen)
            if fullScreen {
                let tiles = ((entry["TileLayoutManager"] as? [String: Any])?["TileSpaces"] as? [[String: Any]]) ?? []
                for tile in tiles {
                    guard let pid = (tile["pid"] as? NSNumber)?.int32Value else { continue }
                    let window = CGWindowID(truncatingIfNeeded: number(tile["TileWindowID"]) ?? number(tile["fs_wid"]) ?? 0)
                    space.apps.append((pid, window, tile["appName"] as? String ?? ""))
                }
                if space.apps.isEmpty, let pid = (entry["pid"] as? NSNumber)?.int32Value {
                    space.apps.append((pid, CGWindowID(truncatingIfNeeded: number(entry["fs_wid"]) ?? 0), ""))
                }
            }
            spaces.append(space)
        }
        return AskDisplaySpaces(current: current, spaces: spaces)
    }

    /// The Space showing now on the active display.
    static func activeSpaceID() -> UInt64? {
        guard let mainConnection, let activeSpace else { return nil }
        let id = activeSpace(mainConnection())
        return id == 0 ? nil : id
    }

    /// Goes to a full-screen Space: its window is raised in its app, and the app comes forward (macOS
    /// switches to the Space with it). True once that Space shows (checked for up to 1.5 s).
    static func go(to space: AskSpace) async -> Bool {
        guard let first = space.apps.first, let app = NSRunningApplication(processIdentifier: first.pid) else { return false }
        if first.window != 0, let window = WindowTiler.shared.window(number: first.window, pid: first.pid) {
            AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        }
        let entry = AskAppEntry(name: app.localizedName ?? first.name, path: app.bundleURL?.path ?? "", bundleID: app.bundleIdentifier, pid: first.pid)
        _ = await AskAppFinder.bringForward(entry)
        for _ in 0..<15 {
            if activeSpaceID() == space.id { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return activeSpaceID() == space.id
    }

    /// A short name for a full-screen Space: "Safari", "Xcode and Safari" (Split View).
    static func name(of space: AskSpace) -> String {
        let names = space.apps.map { app in
            NSRunningApplication(processIdentifier: app.pid)?.localizedName ?? (app.name.isEmpty ? "an app" : app.name)
        }
        return names.isEmpty ? "a full-screen app" : names.joined(separator: " and ")
    }
}
