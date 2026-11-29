//
//  CinemaBrowserSignIn.swift
//  Hoverbird
//
//  The Theater is Hoverbird's own browser window, with its own cookies and storage — so a
//  streaming service sees it as a NEW browser, asks you to sign in again, and counts it as
//  another device on your plan (JioHotstar's Super plan allows only two logins at once, Prime
//  Video and others limit devices too). To avoid that, the Theater reuses the sign-in you
//  already have in the browser you were watching in: it copies that service's cookies — and,
//  for sites that keep their playback token in the page's local storage (JioHotstar), that
//  storage too — into the Theater before the page loads, so the service sees your same browser
//  and the same device. Nothing is written back to your browser. Only the service's own sites are
//  read (TheaterPolicy.cookieDomains: never a public suffix like co.uk or gov.in, nothing for an
//  unknown site), other sites' cookies are skipped while the file is parsed, and the copies stay
//  in memory — the Theater then uses a non-persistent website data store, so they're never
//  written to Hoverbird's website data, where other apps could read them. Off until you turn it on.
//
//  macOS keeps a browser's data in a protected folder, so this needs Full Disk Access for
//  Hoverbird (granted once in System Settings › Privacy & Security › Full Disk Access). Without
//  it, the Theater signs in on its own, as before.
//
//  Safari (and Safari web apps like the Netflix app) keep cookies in the documented
//  "binarycookies" format and local storage in a small SQLite file — both readable with Full
//  Disk Access, no decryption. Chrome and Brave encrypt their cookies with a key in the login
//  Keychain and keep local storage in a LevelDB; reusing those is a planned follow-up (it needs
//  a one-time Keychain permission, which Hoverbird will ask for only when you turn it on).
//

import Foundation
import Defaults
import WebKit
import SQLite3

extension Defaults.Keys {
    /// Reuse the sign-in from the browser you were watching in, in the Theater (no extra login /
    /// device). Needs Full Disk Access. Off until you turn it on: it copies sign-ins (for Prime Video,
    /// your Amazon one) — it shouldn't start the day you grant Full Disk Access for something else.
    static let theaterReuseSafariSignIn = Key<Bool>("theaterReuseSafariSignIn", default: false)
}

enum BrowserSignIn {
    /// A reusable sign-in: the service's cookies and its per-origin local storage.
    struct Session {
        var cookies: [HTTPCookie] = []
        /// "https://www.hotstar.com" → { key: value } to seed before the page loads.
        var storage: [String: [String: String]] = [:]
        /// The browser's data is there but Hoverbird can't read it (no Full Disk Access).
        var blocked = false
        /// The browser you were watching in can't be reused yet (Chrome/Brave — a follow-up).
        var unsupportedBrowser = false

        var isEmpty: Bool { cookies.isEmpty && storage.isEmpty }
    }

    enum Family { case safari, chromium, unknown }

    static func family(ofBundleID id: String?) -> Family {
        guard let id = id?.lowercased() else { return .unknown }
        if id == "com.apple.safari" || id == "com.apple.safaritechnologypreview" || id.hasPrefix("com.apple.safari.webapp") {
            return .safari
        }
        if ["com.google.chrome", "com.brave.browser", "com.microsoft.edgemac", "com.vivaldi.vivaldi"].contains(id) {
            return .chromium
        }
        return .unknown
    }

    /// The reusable sign-in for the page being opened, from the browser you were watching in (an
    /// unknown or no source → Safari, the most common). Reads off the main thread (file I/O).
    static func gather(forURL url: URL, sourceBundleID: String?) -> Session {
        let domains = CinemaTheater.signInDomains(for: url)
        switch family(ofBundleID: sourceBundleID) {
        case .safari, .unknown:
            return gatherSafari(domains: domains, origins: originStrings(for: url, domains: domains))
        case .chromium:
            // Chrome/Brave reuse is a follow-up (encrypted cookies + LevelDB storage): fall back to
            // Safari in case the same sign-in is there too, and mark the browser unsupported.
            var session = gatherSafari(domains: domains, origins: originStrings(for: url, domains: domains))
            session.unsupportedBrowser = session.isEmpty
            return session
        }
    }

    /// Whether Hoverbird can read a browser's data at all right now (Full Disk Access granted).
    static func canReadSafari() -> Bool {
        for url in safariCookieFiles() where FileManager.default.isReadableFile(atPath: url.path) {
            if (try? Data(contentsOf: url, options: .mappedIfSafe)) != nil { return true }
        }
        return false
    }

    // MARK: Safari

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// Every Safari-family container (Safari itself and each web app), plus the pre-sandbox path.
    private static func safariContainers() -> [URL] {
        let containers = home.appendingPathComponent("Library/Containers", isDirectory: true)
        var dirs: [URL] = []
        if let entries = try? FileManager.default.contentsOfDirectory(at: containers, includingPropertiesForKeys: nil) {
            for dir in entries where dir.lastPathComponent.hasPrefix("com.apple.Safari") {
                dirs.append(dir.appendingPathComponent("Data", isDirectory: true))
            }
        }
        dirs.append(home.appendingPathComponent("Library", isDirectory: true)) // pre-sandbox
        return dirs
    }

    private static func safariCookieFiles() -> [URL] {
        safariContainers().map { $0.appendingPathComponent("Library/Cookies/Cookies.binarycookies") }
    }

    private static func gatherSafari(domains: [String], origins: [String]) -> Session {
        var session = Session()
        let hosts = domains.map { $0.lowercased() }
        // Cookies.
        for file in safariCookieFiles() {
            do {
                let data = try Data(contentsOf: file, options: .mappedIfSafe)
                // Only the service's cookies are even built; every other site's are skipped unread.
                session.cookies += parseBinaryCookies(data, keep: { TheaterPolicy.cookie(domain: $0, isIn: hosts) })
            } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError {
                session.blocked = true
            } catch { /* not there: next container */ }
        }
        session.cookies = dedupe(session.cookies)
        // Local storage (the token some sites keep out of cookies).
        let debug = IslandTuning.current.cinemaDebug == true
        for container in safariContainers() {
            for (origin, values) in localStorage(inContainer: container, hosts: hosts, log: debug) {
                session.storage[origin] = session.storage[origin].map { $0.merging(values) { _, new in new } } ?? values
            }
        }
        return session
    }

    // MARK: Local storage

    /// Safari keeps per-origin local storage either in the modern WebKit layout (a salted folder with
    /// an `origin` marker and a `localstorage.sqlite3`) or in the older flat layout (a
    /// `scheme_host_port.localstorage` file). Both are SQLite with an ItemTable (key, UTF-16 value).
    /// We search both under the container's WebKit and Safari data. Read-only; nothing is written.
    private static func localStorage(inContainer container: URL, hosts: [String], log: Bool) -> [String: [String: String]] {
        var out: [String: [String: String]] = [:]
        let roots = [
            container.appendingPathComponent("Library/WebKit/WebsiteData", isDirectory: true),
            container.appendingPathComponent("Library/Safari/LocalStorage", isDirectory: true),
            container.appendingPathComponent("Library/Safari/Databases", isDirectory: true),
        ]
        func wanted(_ origin: String?) -> String? {
            guard let origin, let host = URL(string: origin)?.host?.lowercased() else { return nil }
            return TheaterPolicy.host(host, isIn: hosts) ? origin : nil
        }
        var flatSeen = 0, markerSeen = 0, rootsSeen = 0, matched = 0
        for root in roots {
            guard FileManager.default.fileExists(atPath: root.path),
                  let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { continue }
            rootsSeen += 1
            var visited = 0
            for case let url as URL in walker {
                visited += 1
                if visited > 8000 { break }
                let name = url.lastPathComponent
                if name.hasSuffix(".localstorage") {
                    // Flat layout: the origin is the file name.
                    flatSeen += 1
                    guard let origin = wanted(canonicalOrigin(fromFileName: name)) else { continue }
                    let values = readItemTable(url)
                    if !values.isEmpty { out[origin] = (out[origin] ?? [:]).merging(values) { _, new in new } ; matched += 1 }
                } else if name == "origin" {
                    // Modern layout: an origin marker next to a LocalStorage folder.
                    markerSeen += 1
                    guard let raw = try? String(contentsOf: url, encoding: .utf8),
                          let origin = wanted(canonicalOrigin(fromMarker: raw)) else { continue }
                    let sqlite = url.deletingLastPathComponent().appendingPathComponent("LocalStorage/localstorage.sqlite3")
                    let values = readItemTable(sqlite)
                    if !values.isEmpty { out[origin] = (out[origin] ?? [:]).merging(values) { _, new in new } ; matched += 1 }
                }
            }
        }
        if log {
            IslandDebugLog.write("cinema-debug.txt", "ls \(container.lastPathComponent) roots=\(rootsSeen) flat=\(flatSeen) markers=\(markerSeen) matched=\(matched)")
        }
        return out
    }

    /// The WebsiteData `origin` marker is "scheme host" or "scheme host port" → "scheme://host".
    private static func canonicalOrigin(fromMarker raw: String) -> String? {
        let parts = raw.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map(String.init)
        guard parts.count >= 2, parts[0].hasPrefix("http") else { return nil }
        return parts[0] + "://" + parts[1].lowercased()
    }

    /// A flat file name "https_www.hotstar.com_0.localstorage" → "https://www.hotstar.com".
    private static func canonicalOrigin(fromFileName name: String) -> String? {
        let base = name.hasSuffix(".localstorage") ? String(name.dropLast(".localstorage".count)) : name
        let parts = base.split(separator: "_").map(String.init)
        guard parts.count >= 3, parts[0].hasPrefix("http") else { return nil }
        let host = parts[1...(parts.count - 2)].joined(separator: "_").lowercased()
        return host.isEmpty ? nil : parts[0] + "://" + host
    }

    /// Reads ItemTable (key, UTF-16 value) from a copy of the SQLite file (the browser may hold the
    /// original open with a WAL sidecar). Read-only; never writes.
    private static func readItemTable(_ sqlite: URL) -> [String: String] {
        guard FileManager.default.isReadableFile(atPath: sqlite.path) else { return [:] }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("hb-ls-\(UUID().uuidString).sqlite3")
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(at: URL(fileURLWithPath: temp.path + suffix))
            }
        }
        do {
            try FileManager.default.copyItem(at: sqlite, to: temp)
            for suffix in ["-wal", "-shm"] {
                let side = URL(fileURLWithPath: sqlite.path + suffix)
                if FileManager.default.fileExists(atPath: side.path) {
                    try? FileManager.default.copyItem(at: side, to: URL(fileURLWithPath: temp.path + suffix))
                }
            }
        } catch { return [:] }
        var db: OpaquePointer?
        guard sqlite3_open_v2(temp.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(db); return [:]
        }
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT key, value FROM ItemTable", -1, &statement, nil) == SQLITE_OK else {
            sqlite3_finalize(statement); return [:]
        }
        defer { sqlite3_finalize(statement) }
        var out: [String: String] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let keyC = sqlite3_column_text(statement, 0) else { continue }
            let key = String(cString: keyC)
            var value = ""
            if let blob = sqlite3_column_blob(statement, 1) {
                let count = Int(sqlite3_column_bytes(statement, 1))
                let data = Data(bytes: blob, count: count)
                value = String(data: data, encoding: .utf16LittleEndian) ?? String(data: data, encoding: .utf8) ?? ""
            } else if let textC = sqlite3_column_text(statement, 1) {
                value = String(cString: textC)
            }
            if !key.isEmpty { out[key] = value }
        }
        return out
    }

    // MARK: Origins / matching

    /// The origins to copy local storage for: the exact page host and the service's own hosts.
    private static func originStrings(for url: URL, domains: [String]) -> [String] {
        var origins = Set<String>()
        if let host = url.host?.lowercased() { origins.insert("https://" + host) }
        for domain in domains {
            origins.insert("https://" + domain)
            origins.insert("https://www." + domain)
        }
        return Array(origins)
    }

    private static func dedupe(_ cookies: [HTTPCookie]) -> [HTTPCookie] {
        var byKey: [String: HTTPCookie] = [:]
        var order: [String] = []
        for cookie in cookies {
            let key = cookie.name + "\n" + cookie.domain + "\n" + cookie.path
            if byKey[key] == nil { order.append(key) }
            byKey[key] = cookie
        }
        return order.compactMap { byKey[$0] }
    }

    // MARK: binarycookies

    /// Parses Apple's "binarycookies" format into cookies — only those whose domain `keep` accepts:
    /// the others are skipped before their names and values are read. Defensive: a malformed file
    /// yields whatever parsed cleanly, never a crash.
    static func parseBinaryCookies(_ data: Data, keep: (String) -> Bool = { _ in true }) -> [HTTPCookie] {
        let bytes = [UInt8](data)
        guard bytes.count > 8, bytes[0] == 0x63, bytes[1] == 0x6F, bytes[2] == 0x6F, bytes[3] == 0x6B else { return [] } // "cook"
        func u32be(_ b: [UInt8], _ o: Int) -> Int { Int(b[o]) << 24 | Int(b[o+1]) << 16 | Int(b[o+2]) << 8 | Int(b[o+3]) }
        func u32le(_ b: [UInt8], _ o: Int) -> Int { Int(b[o]) | Int(b[o+1]) << 8 | Int(b[o+2]) << 16 | Int(b[o+3]) << 24 }
        func f64le(_ b: [UInt8], _ o: Int) -> Double {
            var raw: UInt64 = 0
            for i in 0..<8 { raw |= UInt64(b[o+i]) << (8 * i) }
            return Double(bitPattern: raw)
        }
        let pageCount = u32be(bytes, 4)
        guard pageCount >= 0, pageCount < 100_000 else { return [] }
        var sizes: [Int] = []
        var offset = 8
        for _ in 0..<pageCount {
            guard offset + 4 <= bytes.count else { return [] }
            sizes.append(u32be(bytes, offset)); offset += 4
        }
        let referenceDate = Date(timeIntervalSinceReferenceDate: 0) // 2001-01-01
        var cookies: [HTTPCookie] = []
        var pageStart = offset
        for size in sizes {
            guard size > 8, pageStart + size <= bytes.count else { break }
            let page = Array(bytes[pageStart..<pageStart + size]); pageStart += size
            let count = u32le(page, 4)
            guard count >= 0, count < 100_000 else { continue }
            for j in 0..<count {
                let p = 8 + 4 * j
                guard p + 4 <= page.count else { break }
                let co = u32le(page, p)
                guard co >= 0, co + 48 <= page.count else { continue }
                let rec = Array(page[co...])
                let flags = u32le(rec, 8)
                let domainOffset = u32le(rec, 16), nameOffset = u32le(rec, 20)
                let pathOffset = u32le(rec, 24), valueOffset = u32le(rec, 28)
                let expiry = f64le(rec, 40)
                func string(at start: Int) -> String {
                    guard start > 0, start < rec.count else { return "" }
                    var end = start
                    while end < rec.count, rec[end] != 0 { end += 1 }
                    return String(bytes: rec[start..<end], encoding: .utf8) ?? ""
                }
                let domain = string(at: domainOffset)
                guard !domain.isEmpty, keep(domain) else { continue }
                let name = string(at: nameOffset)
                let path = string(at: pathOffset), value = string(at: valueOffset)
                guard !name.isEmpty else { continue }
                var properties: [HTTPCookiePropertyKey: Any] = [
                    .name: name, .value: value, .domain: domain, .path: path.isEmpty ? "/" : path,
                ]
                if expiry > 0 { properties[.expires] = referenceDate.addingTimeInterval(expiry) }
                if flags & 0x1 != 0 { properties[.secure] = "TRUE" }
                if flags & 0x4 != 0 { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
                if let cookie = HTTPCookie(properties: properties) { cookies.append(cookie) }
            }
        }
        return cookies
    }
}
