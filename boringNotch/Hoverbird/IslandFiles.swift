//
//  IslandFiles.swift
//  Hoverbird
//
//  Hoverbird's own data is readable only by you: its folders are 0700 — which protects everything
//  in them, new files included — and its files 0600 (clipboard history and its images, notes,
//  logs, diagnostics, the Shelf, caches, the Theater's key and website data). That keeps it from
//  other accounts on this Mac and from copies of the folders; apps running as you can still read
//  your files, which is why the most sensitive things (one-time codes, passwords, notification
//  text in diagnostics) aren't stored at all. Files you make with Hoverbird (screenshots,
//  recordings, photos, zips) keep macOS's usual permissions.
//

import Foundation
import Defaults

extension Defaults.Keys {
    /// The build whose launch last tightened the folders (done once per build, in the background).
    static let privateFilesBuild = Key<String>("privateFilesBuild", default: "")
}

enum IslandFiles {
    /// At launch: makes Hoverbird's folders owner-only, and the files older versions left readable
    /// by others too — once per build, off the main thread (WebKit's data can be large).
    static func makePrivate() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let bundleID = Bundle.main.bundleIdentifier ?? "app.hoverbird.mac"
        let roots = [IslandPaths.appSupportPath,
                     home.appendingPathComponent("Library/Application Support/boringNotch"),   // the Shelf
                     home.appendingPathComponent("Library/Caches/\(bundleID)"),
                     home.appendingPathComponent("Library/HTTPStorages/\(bundleID)"),
                     home.appendingPathComponent("Library/HTTPStorages/\(bundleID).binarycookies"),
                     home.appendingPathComponent("Library/WebKit/\(bundleID)")]
        // The folders themselves right away (cheap), so nothing written from now on is readable by others.
        for root in roots { removeOthersAccess(root) }
        let build = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "?"
        guard Defaults[.privateFilesBuild] != build else { return }
        DispatchQueue.global(qos: .utility).async {
            for root in roots { tighten(root) }
            DispatchQueue.main.async { Defaults[.privateFilesBuild] = build }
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
    static func removeOthersAccess(_ url: URL) {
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
