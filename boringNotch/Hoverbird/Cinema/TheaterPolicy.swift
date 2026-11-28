//
//  TheaterPolicy.swift
//  Hoverbird · Cinema
//
//  The rules that keep the Theater — a full-screen browser with no address bar, signed in to your
//  streaming services — to those services:
//   • A page replaces the Theater's page only when it belongs to a streaming or learning service
//     Hoverbird knows, or to a sign-in page they use. A link you click to anywhere else opens in
//     your browser, which shows the address and has its own phishing protection; anything else (an
//     ad's redirect, a link into an app) doesn't open at all.
//   • Reusing a browser sign-in copies only the cookies of the service's own sites — never a whole
//     public suffix such as co.uk or gov.in, which unrelated sites share.
//   • Sign-in pages show their address under the notch, and a page whose renderer keeps crashing
//     isn't reloaded forever.
//

import Foundation
import Defaults

extension Defaults.Keys {
    /// Keep the Theater's sign-in cookies for 30 days, even the ones a site drops when Hoverbird
    /// quits. Off by default: ticking "Keep me signed in" on the site does the same, the site's way.
    static let theaterKeepSignIns = Key<Bool>("theaterKeepSignIns", default: false)
}

enum TheaterPolicy {
    // MARK: Navigation

    enum Decision: Equatable {
        case allow
        /// Open it in your browser (or mail app) instead.
        case openOutside
        case block
    }

    /// Sign-in pages services send you through (the services' own sites come from OTTDetector).
    static let signInHosts = [
        "accounts.google.com", "appleid.apple.com", "idmsa.apple.com",
        "login.microsoftonline.com", "login.live.com", "www.facebook.com", "m.facebook.com",
    ]

    /// Amazon's stores: Prime Video signs you in through the one for your country.
    static let amazonStores = [
        "amazon.com", "amazon.in", "amazon.co.uk", "amazon.de", "amazon.fr", "amazon.it", "amazon.es",
        "amazon.nl", "amazon.se", "amazon.pl", "amazon.com.be", "amazon.com.tr", "amazon.ca",
        "amazon.com.mx", "amazon.com.br", "amazon.co.jp", "amazon.com.au", "amazon.sg", "amazon.ae",
        "amazon.sa", "amazon.eg",
    ]

    /// `host` is one of `domains` or a subdomain of one ("www.netflix.com" is in ["netflix.com"]).
    static func host(_ host: String, isIn domains: [String]) -> Bool {
        let host = host.lowercased()
        return domains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// A page with this host may replace the Theater's page.
    static func isAllowedHost(_ host: String?, opened: URL?) -> Bool {
        guard let host = host?.lowercased(), !host.isEmpty else { return false }
        if let openedHost = opened?.host?.lowercased(), !openedHost.isEmpty,
           host == openedHost || host.hasSuffix("." + openedHost) {
            return true
        }
        return Self.host(host, isIn: OTTDetector.allDomains + signInHosts + amazonStores)
    }

    /// What to do with a navigation in the Theater.
    /// - Parameters:
    ///   - mainFrame: it would replace the Theater's page. Frames (players, DRM, ads) always load.
    ///   - clicked: you clicked a link. A page can't send you outside the Theater on its own.
    ///   - opened: the page Hoverbird opened in the Theater.
    static func decide(_ url: URL?, mainFrame: Bool, clicked: Bool, opened: URL?) -> Decision {
        guard mainFrame else { return .allow }
        guard let url, let scheme = url.scheme?.lowercased() else { return .block }
        switch scheme {
        case "about":
            return .allow                                   // about:blank (new windows)
        case "file":
            guard let opened, opened.isFileURL else { return .block }
            return url.standardizedFileURL == opened.standardizedFileURL ? .allow : .block
        case "https":
            if isAllowedHost(url.host, opened: opened) { return .allow }
            return clicked ? .openOutside : .block
        case "http", "mailto":
            return clicked ? .openOutside : .block
        default:
            return .block                                   // data:, blob:, javascript:, app links
        }
    }

    // MARK: Sign-in reuse

    /// A suffix that unrelated sites share ("co.uk", "gov.in", "com.au"): never a cookie domain.
    static func isSharedSuffix(_ domain: String) -> Bool {
        let labels = domain.lowercased().split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return true }
        let generic: Set<String> = ["ac", "co", "com", "edu", "gen", "go", "gov", "gob", "ind", "ltd",
                                    "mil", "ne", "net", "nic", "nhs", "or", "org", "plc", "res", "sch"]
        return labels.count == 2 && generic.contains(labels[0]) && labels[1].count == 2
    }

    /// The cookie domains the Theater may copy from your browser for a page: the sites of the
    /// service that page belongs to (Prime Video: primevideo.com and the Amazon stores it plays on).
    /// Empty for any page that isn't a service Hoverbird knows.
    static func cookieDomains(for url: URL) -> [String] {
        guard let host = url.host?.lowercased(), !host.isEmpty,
              let domains = OTTDetector.siteDomains(forHost: host) else { return [] }
        return domains.filter { !isSharedSuffix($0) }
    }

    /// A cookie set for `cookieDomain` (".netflix.com" or "www.netflix.com") belongs to `domains`.
    static func cookie(domain cookieDomain: String, isIn domains: [String]) -> Bool {
        let host = cookieDomain.hasPrefix(".") ? String(cookieDomain.dropFirst()) : cookieDomain
        return !host.isEmpty && Self.host(host, isIn: domains)
    }

    // MARK: Sign-in note

    /// The note under the notch on a sign-in page: the site's address, because the Theater has no
    /// address bar and you should see where you're typing your password.
    static func signInNote(for url: URL?) -> (title: String, detail: String) {
        let host = url?.host ?? "this page"
        guard url?.scheme?.lowercased() == "https" else {
            return ("Not a secure page: \(host)", "Don't type a password here")
        }
        return ("Signing in on \(host)", "Check that's your service · Tick “Keep me signed in” if it's offered")
    }

    // MARK: Crashes

    /// A page whose renderer keeps crashing is reloaded at most 3 times a minute.
    struct CrashReloads {
        private(set) var recent: [Date] = []

        mutating func shouldReload(at now: Date = Date()) -> Bool {
            recent.removeAll { now.timeIntervalSince($0) >= 60 }
            guard recent.count < 3 else { return false }
            recent.append(now)
            return true
        }
    }
}
