//
//  CinemaSafariControl.swift
//  Hoverbird
//
//  Keeps a single playback for OTT sites watched in Safari. Hoverbird's Theater is its own web
//  view — a second copy of the stream — so without this the movie plays in both Safari and the
//  Theater at once, out of sync. When the Theater takes over, this moves the Safari tab off the
//  movie (to the service's home) so its video stops; when the Theater closes, it puts the tab back
//  on the movie, so you return to where you were.
//
//  It uses Apple Events to Safari — the "Automation" permission the user grants once — and only
//  reads and sets a tab's address, a standard Safari scripting command. It never uses "Allow
//  JavaScript from Apple Events" (the hidden developer setting), so nothing new needs enabling.
//
//  Care taken so it never touches the wrong tab or relaunches Safari:
//   • a tab is matched on its HOST (netflix.com, not a path that merely mentions it);
//   • the window is remembered by its stable `id`, not its front-to-back position;
//   • on restore it only changes the remembered tab if it's still on the service's host;
//   • it never runs if Safari isn't running (so closing the Theater can't reopen Safari).
//

import AppKit

enum SafariControl {
    /// A Safari tab Hoverbird moved off a movie, remembered so it can be put back.
    struct MovedTab: Sendable {
        let windowID: Int     // Safari's stable window id (survives reordering)
        let tabIndex: Int
        let host: String      // the service host the tab was on (checked before restoring)
        let url: String       // the movie address to restore
    }

    /// Finds the first Safari tab whose HOST is one of `domains`, navigates it to `parkURL` (so its
    /// video stops), and returns where it was — nil if there's no such tab or Safari can't be
    /// scripted. Run off the main thread (Apple Events can block).
    static func moveTabOff(domains: [String], parkURL: String) -> MovedTab? {
        let hosts = domains.map { $0.lowercased() }.filter { !$0.isEmpty }
        guard !hosts.isEmpty, !parkURL.isEmpty, isSafariRunning() else { return nil }
        let list = hosts.map { "\"\(escape($0))\"" }.joined(separator: ", ")
        let script = """
        tell application "Safari"
            set theDomains to {\(list)}
            repeat with w in windows
                try
                    set wid to (id of w)
                    set ti to 0
                    repeat with t in (tabs of w)
                        set ti to ti + 1
                        set u to (URL of t)
                        if u is not missing value and (u starts with "https://") then
                            set AppleScript's text item delimiters to "/"
                            set h to text item 3 of u
                            set AppleScript's text item delimiters to ""
                            set matched to false
                            repeat with d in theDomains
                                if (h is (d as string)) or (h ends with ("." & (d as string))) then
                                    set matched to true
                                    exit repeat
                                end if
                            end repeat
                            if matched then
                                set URL of t to "\(escape(parkURL))"
                                return (wid as string) & "|" & (ti as string) & "|" & h & "|" & u
                            end if
                        end if
                    end repeat
                end try
            end repeat
        end tell
        return ""
        """
        guard let out = run(script), !out.isEmpty else { return nil }
        let parts = out.components(separatedBy: "|")
        guard parts.count >= 4, let wid = Int(parts[0]), let ti = Int(parts[1]) else { return nil }
        let host = parts[2]
        let url = parts[3...].joined(separator: "|")   // the address may itself contain "|"
        return MovedTab(windowID: wid, tabIndex: ti, host: host, url: url)
    }

    /// Puts a moved tab on `url` instead — where the Theater stopped (the episode it reached, Netflix's
    /// second) — when that's the same site the tab was on; else back where it was.
    static func restore(_ tab: MovedTab, to url: URL) {
        guard url.scheme == "https", url.host?.lowercased() == tab.host.lowercased() else { return restore(tab) }
        restore(MovedTab(windowID: tab.windowID, tabIndex: tab.tabIndex, host: tab.host, url: url.absoluteString))
    }

    /// Puts a moved tab back on the movie — but only if that exact window still exists and the tab
    /// is still on the service's host (so a tab the user has since navigated is never touched).
    static func restore(_ tab: MovedTab) {
        guard isSafariRunning() else { return }   // never relaunch Safari if the user quit it
        let script = """
        tell application "Safari"
            try
                set targetW to (first window whose id is \(tab.windowID))
                set t to tab \(tab.tabIndex) of targetW
                set u to (URL of t)
                if u is not missing value and (u starts with "https://") then
                    set AppleScript's text item delimiters to "/"
                    set h to text item 3 of u
                    set AppleScript's text item delimiters to ""
                    if h is "\(escape(tab.host))" then
                        set URL of t to "\(escape(tab.url))"
                    end if
                end if
            end try
        end tell
        """
        _ = run(script)
    }

    // MARK: Internals

    private static func isSafariRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").isEmpty
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func run(_ source: String) -> String? {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        let result = script.executeAndReturnError(&error)
        if error != nil { return nil }
        return result.stringValue
    }
}
