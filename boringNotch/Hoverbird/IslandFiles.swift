//
//  IslandFiles.swift
//  Hoverbird
//
//  Everything Hoverbird writes is readable only by you: files 0600, folders 0700 (clipboard
//  history and its images, notes, logs, diagnostics, the Theater's key and website data). That
//  keeps it from other accounts on this Mac and from copies of the folder; apps running as you
//  can still read your files, which is why the most sensitive things (one-time codes, passwords,
//  notification text in diagnostics) aren't stored at all.
//

import Foundation

enum IslandFiles {
    /// Call first thing at launch: new files and folders get owner-only permissions (this also
    /// covers helper tools Hoverbird starts), and ones written by older versions are tightened.
    static func makePrivate() {
        umask(0o077)
        let home = FileManager.default.homeDirectoryForCurrentUser
        let bundleID = Bundle.main.bundleIdentifier ?? "app.hoverbird.mac"
        tighten(IslandPaths.appSupportPath)
        for path in ["Library/HTTPStorages/\(bundleID)", "Library/HTTPStorages/\(bundleID).binarycookies",
                     "Library/WebKit/\(bundleID)"] {
            tighten(home.appendingPathComponent(path))
        }
    }

    /// Makes `url` (a file, or a folder and everything in it) readable only by you.
    static func tighten(_ url: URL, limit: Int = 20_000) {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return }
        removeOthersAccess(url)
        guard isDirectory.boolValue,
              let walker = fm.enumerator(at: url, includingPropertiesForKeys: [.isSymbolicLinkKey]) else { return }
        var seen = 0
        for case let item as URL in walker {
            seen += 1
            if seen > limit { break }
            if (try? item.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { continue }
            removeOthersAccess(item)
        }
    }

    /// Drops group and everyone access and keeps yours as it is (0644 → 0600, 0755 → 0700).
    private static func removeOthersAccess(_ url: URL) {
        guard let current = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int else { return }
        let tightened = current & 0o700
        if tightened != current {
            try? FileManager.default.setAttributes([.posixPermissions: tightened], ofItemAtPath: url.path)
        }
    }

    /// Writes `data` atomically, readable only by you.
    @discardableResult
    static func writePrivate(_ data: Data, to url: URL) -> Bool {
        do {
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            return false
        }
    }
}
