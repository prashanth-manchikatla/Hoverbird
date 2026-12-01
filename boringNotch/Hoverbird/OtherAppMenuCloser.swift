//
//  OtherAppMenuCloser.swift
//  Hoverbird
//
//  Another app's menu-bar menu never covers the island or takes its clicks.
//
//  While an app's menu is open, macOS gives that menu every pointer move and click: a click anywhere
//  else only closes the menu, and moving along the menu bar switches menus — even after the open menu
//  disappeared because the pointer left the titles. The island's top bar sits over the menu bar, so
//  with, say, VS Code's Window menu open, sliding to the island's Home tab opened VS Code's Help menu
//  (the title under Home), drawn over the island (menus sit above the island's window level), and the
//  click went to that menu. Raising the island above menus wouldn't help — the open menu would still
//  take the click — and would hide the island's own menus.
//
//  So: when the island opens, the frontmost app's open menu-bar menu is closed; and while the island is
//  open, any app's menu-bar menu that opens over it while the pointer is on the island is closed at once.
//  Closing = AXCancel, which ends that app's whole menu tracking (like Esc), so no further menus open.
//  Nothing runs while the island is closed. While it's open, a 50 ms tick reads the pointer (~13 µs);
//  only while the pointer moves on the island, a button goes down or up, or for 0.25 s after, does it
//  ask the window server about the windows above the island (~0.2 ms) — never while the pointer rests
//  or is elsewhere — and Accessibility only when an app's menu is really over the island.
//

import AppKit
import ApplicationServices
import OSLog

enum OtherAppMenuCloser {
    /// The window level open menus sit at (kCGPopUpMenuWindowLevel).
    static let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
    private static let queue = DispatchQueue(label: "app.hoverbird.other-app-menu", qos: .userInitiated)
    private static let log = Logger(subsystem: "app.hoverbird.mac", category: "island")
    /// The check that runs while the island is open (main thread only).
    private static var watch: DispatchSourceTimer?
    /// Apps whose menu over the island isn't a menu-bar menu (a context menu…): left alone for a moment
    /// instead of asking Accessibility every tick (queue only).
    private static var skipUntil: [pid_t: Date] = [:]
    /// The pointer and left button at the last tick, and ticks since either changed (queue only).
    private static var lastPointer: CGPoint?
    private static var lastButton = false
    private static var quietTicks = 0
    /// Ticks (50 ms each) the window server is still asked after the pointer and button go still.
    static let ticksAfterMovement = 5

    // MARK: Window-list checks (pure, tested)

    /// A window's bounds from the window list (global coordinates, top-left origin).
    static func bounds(_ window: [String: Any]) -> CGRect? {
        guard let b = window[kCGWindowBounds as String] as? [String: Any],
              let x = (b["X"] as? NSNumber)?.doubleValue, let y = (b["Y"] as? NSNumber)?.doubleValue,
              let w = (b["Width"] as? NSNumber)?.doubleValue, let h = (b["Height"] as? NSNumber)?.doubleValue else { return nil }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// Whether a window-list entry is a visible menu (pop-up menu level, not empty, not invisible).
    static func isMenu(_ window: [String: Any]) -> Bool {
        guard (window[kCGWindowLayer as String] as? NSNumber)?.intValue == menuLevel,
              ((window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0,
              let rect = bounds(window) else { return false }
        return rect.width > 1 && rect.height > 1
    }

    /// Whether the window list (CGWindowListCopyWindowInfo) shows an open menu of `pid`.
    static func showsMenu(pid: pid_t, in windows: [[String: Any]]) -> Bool {
        windows.contains { ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid && isMenu($0) }
    }

    /// Apps (other than `own`) with an open menu that overlaps `island` (global, top-left origin).
    static func menuOwners(over island: CGRect, in windows: [[String: Any]], excluding own: pid_t) -> Set<pid_t> {
        Set(windows.compactMap { window -> pid_t? in
            guard let pid = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pid != own,
                  isMenu(window), let rect = bounds(window), rect.intersects(island) else { return nil }
            return pid
        })
    }

    // MARK: The island's open/close (main thread)

    /// The island opened: close the frontmost app's open menu-bar menu, and watch for menus over it.
    static func islandOpened(screenUUID: String?) {
        let own = ProcessInfo.processInfo.processIdentifier
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != own {
            let pid = app.processIdentifier
            queue.async { if menuShown(pid: pid) { closeMenu(of: pid) } }
        }
        startWatching(screenUUID: screenUUID)
    }

    /// The island closed: stop watching.
    static func islandClosed() {
        watch?.cancel()
        watch = nil
    }

    private static func startWatching(screenUUID: String?) {
        islandClosed()
        guard let window = NSApp.windows.first(where: {
                  $0 is BoringNotchSkyLightWindow && $0.isVisible && (screenUUID == nil || $0.screen?.displayUUID == screenUUID)
              }),
              let primaryTop = NSScreen.screens.first?.frame.maxY else { return }
        let id = CGWindowID(window.windowNumber)
        // The island window in global coordinates (top-left origin of the main display), like the window list.
        let island = CGRect(x: window.frame.minX, y: primaryTop - window.frame.maxY, width: window.frame.width, height: window.frame.height)
        queue.async { lastPointer = nil; quietTicks = 0 }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(50), repeating: .milliseconds(50), leeway: .milliseconds(10))
        timer.setEventHandler { closeMenusOverIsland(windowID: id, island: island) }
        timer.resume()
        watch = timer
    }

    // MARK: Closing (queue)

    private static func closeMenusOverIsland(windowID: CGWindowID, island: CGRect) {
        guard let pointer = CGEvent(source: nil)?.location else { return }
        let button = CGEventSource.buttonState(.combinedSessionState, button: .left)
        if pointer != lastPointer || button != lastButton {
            lastPointer = pointer
            lastButton = button
            quietTicks = 0
        } else {
            quietTicks += 1
        }
        // A menu only opens over the island as the pointer crosses a menu title or a button goes down
        // or up, and it's only in the way while the pointer is on the island: look then (and briefly
        // after), never while the pointer rests or is elsewhere.
        guard island.contains(pointer), quietTicks <= ticksAfterMovement,
              let above = CGWindowListCopyWindowInfo([.optionOnScreenAboveWindow], windowID) as? [[String: Any]] else { return }
        let now = Date()
        for pid in menuOwners(over: island, in: above, excluding: ProcessInfo.processInfo.processIdentifier)
        where (skipUntil[pid] ?? .distantPast) < now {
            if !closeMenu(of: pid) { skipUntil[pid] = now.addingTimeInterval(0.5) }
        }
    }

    static func menuShown(pid: pid_t) -> Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return showsMenu(pid: pid, in: windows)
    }

    /// The menu-bar item whose menu is open, if any.
    static func openMenuBarItem(of app: AXUIElement) -> AXUIElement? {
        guard let bar = AX.elements(app, kAXMenuBarAttribute as String).first else { return nil }
        return AX.children(bar).first { (AX.attribute($0, kAXSelectedAttribute as String) as? Bool) == true }
    }

    /// Closes `pid`'s open menu-bar menu. Returns whether one was open and closed.
    ///
    /// Only asks the menu to cancel (AXCancel, what Esc does; it ends the app's whole menu tracking).
    /// No key presses and no clicks are sent, so nothing can reach the app if its menu closes by itself
    /// meanwhile, and a menu that ignores the request just stays open (Esc still works).
    @discardableResult
    static func closeMenu(of pid: pid_t) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let app = AX.app(pid: pid)
        // A menu window that isn't from the menu bar (a context menu, a pop-up button) is left alone.
        guard let item = openMenuBarItem(of: app) else { return false }
        let menu = AX.children(item).first { AX.role($0) == kAXMenuRole as String }
        AXUIElementPerformAction(menu ?? item, kAXCancelAction as CFString)
        for _ in 0..<5 {
            usleep(50_000)
            if openMenuBarItem(of: app) == nil {
                log.notice("closed another app's open menu for the island")
                return true
            }
        }
        log.notice("another app's open menu didn't close on cancel")
        return false
    }
}
