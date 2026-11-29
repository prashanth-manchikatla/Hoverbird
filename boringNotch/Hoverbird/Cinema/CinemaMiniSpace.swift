//
//  CinemaMiniSpace.swift
//  Hoverbird
//
//  The mini player's own SkyLight overlay space, so it stays pinned to the SCREEN across every
//  Space — fixed during a three-finger swipe between desktops and full-screen apps, like the notch
//  and macOS's native Picture-in-Picture — instead of being drawn onto each Space (which is what
//  `.canJoinAllSpaces` does, and why it used to slide along with whichever Space was moving).
//
//  Crucially this is NOT the shared SkyLight space `SkyLightOperator.shared` uses: that one sits at
//  absolute level 400 (NotificationCenterAtScreenLock), ABOVE the lock screen (300) and the macOS
//  password dialog (SecurityAgent, 200) — a film there could render over the lock screen or over a
//  real password prompt. This space is created at absolute level 50: ABOVE the user's Spaces and
//  full-screen apps (so the mini floats over whatever you're doing), but BELOW SetupAssistant (100),
//  SecurityAgent (200) and ScreenLock (300) — so the lock screen and real password prompts always
//  cover it, even if a lock signal is late, missed, or spoofed.
//
//  Every SkyLight call is reached by dlsym and cast to an optional function type, so a future macOS
//  that renames or drops one of them just leaves the mini unpinned (it slides) — never a crash, and
//  never a window stuck on a layer it shouldn't be on. Verified in isolation: a window added here
//  reads CGSCopySpacesForWindows == [] (off every user Space) and the level call returns success.
//

import AppKit

@MainActor
enum CinemaMiniSpace {
    private typealias F_MainConn = @convention(c) () -> Int32
    private typealias F_SpaceCreate = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias F_SetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias F_ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias F_AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32
    private typealias F_RemoveWindows = @convention(c) (Int32, CFArray, CFArray) -> Int32

    /// Above the user's Spaces and full-screen apps, below SetupAssistant (100), SecurityAgent (200)
    /// and ScreenLock (300).
    private static let absoluteLevel: Int32 = 50
    /// Remove the window from all of the user's Spaces when adding it here.
    private static let allUserSpacesMask: Int32 = 7

    private struct Handles {
        let cid: Int32
        let space: Int32
        let add: F_AddWindows
        let remove: F_RemoveWindows
    }

    /// Created once, lazily. nil if SkyLight can't be reached — then pin/unpin are no-ops and the
    /// mini simply isn't pinned (safe).
    private static let handles: Handles? = {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW) else { return nil }
        func sym<T>(_ name: String, _ type: T.Type) -> T? {
            guard let p = dlsym(lib, name) else { return nil }
            return unsafeBitCast(p, to: type)
        }
        guard let mainConn = sym("SLSMainConnectionID", F_MainConn.self),
              let create = sym("SLSSpaceCreate", F_SpaceCreate.self),
              let setLevel = sym("SLSSpaceSetAbsoluteLevel", F_SetLevel.self),
              let show = sym("SLSShowSpaces", F_ShowSpaces.self),
              let add = sym("SLSSpaceAddWindowsAndRemoveFromSpaces", F_AddWindows.self),
              let remove = sym("SLSRemoveWindowsFromSpaces", F_RemoveWindows.self)
        else { return nil }
        let cid = mainConn()
        let space = create(cid, 1, 0)
        guard space != 0 else { return nil }
        // If the level can't be set, treat the space as unusable. A space left at an unknown or
        // default level could sit ABOVE the lock screen; "not pinned" (the mini slides) is always
        // safe, "pinned at an unknown level" is not. (0a security review.)
        guard setLevel(cid, space, absoluteLevel) == 0 else { return nil }
        _ = show(cid, [space] as CFArray)
        return Handles(cid: cid, space: space, add: add, remove: remove)
    }()

    static var isAvailable: Bool { handles != nil }

    /// Pins the window to the mini-player overlay space: fixed across Spaces, and always covered by
    /// the lock screen and password dialogs.
    static func pin(_ window: NSWindow) {
        guard let h = handles, window.windowNumber != 0 else { return }
        _ = h.add(h.cid, h.space, [window.windowNumber] as CFArray, allUserSpacesMask)
    }

    /// Returns the window to the ordinary Spaces.
    static func unpin(_ window: NSWindow) {
        guard let h = handles, window.windowNumber != 0 else { return }
        _ = h.remove(h.cid, [window.windowNumber] as CFArray, [h.space] as CFArray)
    }
}
