//
//  CinemaSignInReuseTests.swift
//  HoverbirdTests
//
//  Settings › Cinema › Reuse my browser sign-in: which of Safari's cookies the Theater may copy.
//  (Ships with the sign-in reuse feature, CinemaBrowserSignIn.swift.)
//

import Defaults
import Foundation
@testable import Hoverbird

/// A Safari "binarycookies" file holding these cookies (one page).
private func binaryCookies(_ cookies: [(domain: String, name: String, value: String)]) -> Data {
    func le32(_ v: Int) -> [UInt8] { [UInt8(v & 0xff), UInt8((v >> 8) & 0xff), UInt8((v >> 16) & 0xff), UInt8((v >> 24) & 0xff)] }
    func be32(_ v: Int) -> [UInt8] { Array(le32(v).reversed()) }
    func f64le(_ d: Double) -> [UInt8] { withUnsafeBytes(of: d.bitPattern.littleEndian) { Array($0) } }
    var records: [[UInt8]] = []
    for cookie in cookies {
        let strings = [cookie.domain, cookie.name, "/", cookie.value].map { Array($0.utf8) + [0] }
        var offsets: [Int] = []
        var position = 56
        for string in strings { offsets.append(position); position += string.count }
        var record = le32(position) + le32(0) + le32(1) + le32(0)
        record += le32(offsets[0]) + le32(offsets[1]) + le32(offsets[2]) + le32(offsets[3])
        record += [UInt8](repeating: 0, count: 8) + f64le(30 * 365 * 24 * 3600) + f64le(0)
        record += strings.flatMap { $0 }
        records.append(record)
    }
    var page: [UInt8] = [0, 0, 1, 0] + le32(records.count)
    var offset = 4 + 4 + 4 * records.count + 4
    for record in records { page += le32(offset); offset += record.count }
    page += le32(0)
    for record in records { page += record }
    return Data(Array("cook".utf8) + be32(1) + be32(page.count) + page)
}

let cinemaSignInReuseTests = TestSuite("Cinema sign-in reuse", [
    test("only the service's own cookies are read from Safari's file") {
        let data = binaryCookies([(".netflix.com", "NetflixId", "n"), (".bank.co.uk", "session", "secret"),
                                  ("nptel.ac.in", "s", "1"), (".evilnetflix.com", "x", "y")])
        expectEqual(BrowserSignIn.parseBinaryCookies(data).count, 4, "the file parses")
        let domains = TheaterPolicy.cookieDomains(for: URL(string: "https://www.netflix.com/watch/1")!)
        let kept = BrowserSignIn.parseBinaryCookies(data, keep: { TheaterPolicy.cookie(domain: $0, isIn: domains) })
        expectEqual(kept.map(\.name), ["NetflixId"])
    },
    test("the Theater's sign-in domains never include a public suffix") {
        let domains = CinemaTheater.signInDomains(for: URL(string: "https://swayam.gov.in/explorer")!)
        expectEqual(domains, ["nptel.ac.in", "swayam.gov.in"])
        expectEqual(CinemaTheater.signInDomains(for: URL(string: "https://www.bbc.co.uk/iplayer")!), [])
    },
    test("reuse is off until you turn it on") {
        expectEqual(Defaults.Keys.theaterReuseSafariSignIn.defaultValue, false)
    },
    test("with reuse's in-memory sign-in, what the Theater plays is still Hoverbird's in Now Playing") {
        let own = "app.hoverbird.mac"
        // WebKit names no app for an in-memory (private-like) session: while the Theater is open, that's the Theater.
        expectEqual(CinemaNowPlaying.nowPlayingApp("com.apple.WebKit.GPU", theaterOpen: true, own: own), own)
        expectEqual(CinemaNowPlaying.nowPlayingApp("com.apple.WebKit.WebContent", theaterOpen: true, own: own), own)
        // With the Theater closed it isn't ours (a private Safari window, say).
        expectEqual(CinemaNowPlaying.nowPlayingApp("com.apple.WebKit.GPU", theaterOpen: false, own: own), "com.apple.WebKit.GPU")
        // A player that names its app is never changed: the Netflix web app, Safari, Prime Video.
        for app in ["com.apple.Safari.WebApp.A98DD369-823C-48CA-A6B3-FFBEFFA6922A", "com.apple.Safari", "com.amazon.aiv.AIVApp", own] {
            expectEqual(CinemaNowPlaying.nowPlayingApp(app, theaterOpen: true, own: own), app)
        }
    },
])
