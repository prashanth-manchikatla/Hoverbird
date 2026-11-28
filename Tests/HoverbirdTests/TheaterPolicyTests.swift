//
//  TheaterPolicyTests.swift
//  HoverbirdTests
//
//  The Theater's rules (TheaterPolicy): where pages may go, which cookies sign-in reuse may
//  copy, the sign-in note and the crash-reload cap.
//

import Foundation
@testable import Hoverbird

private func url(_ string: String) -> URL { URL(string: string)! }

let theaterPolicyTests = TestSuite("TheaterPolicy", [
    test("cookie domains are the service's own sites, never a public suffix") {
        expectEqual(TheaterPolicy.cookieDomains(for: url("https://onlinecourses.nptel.ac.in/noc24/course")),
                    ["nptel.ac.in", "swayam.gov.in"])
        expect(!TheaterPolicy.cookieDomains(for: url("https://swayam.gov.in/explorer")).contains("gov.in"))
        expect(!TheaterPolicy.cookieDomains(for: url("https://nptel.ac.in")).contains("ac.in"))
        let prime = TheaterPolicy.cookieDomains(for: url("https://www.amazon.co.uk/gp/video/detail/x"))
        expect(prime.contains("amazon.co.uk"), "\(prime)")
        expect(!prime.contains("co.uk"), "\(prime)")
        expectEqual(TheaterPolicy.cookieDomains(for: url("https://www.netflix.com/watch/1")), ["netflix.com"])
    },
    test("a site that isn't a known service gets no cookies at all") {
        expectEqual(TheaterPolicy.cookieDomains(for: url("https://www.bbc.co.uk/iplayer")), [])
        expectEqual(TheaterPolicy.cookieDomains(for: url("https://incometax.gov.in/")), [])
        expectEqual(TheaterPolicy.cookieDomains(for: url("https://evil.example/netflix.com")), [])
    },
    test("suffixes that unrelated sites share are recognised") {
        for suffix in ["co.uk", "gov.in", "ac.in", "com.au", "co.jp", "org.in", "uk", "in"] {
            expect(TheaterPolicy.isSharedSuffix(suffix), suffix)
        }
        for domain in ["netflix.com", "amazon.in", "amazon.co.uk", "nptel.ac.in", "jio.com", "max.com"] {
            expect(!TheaterPolicy.isSharedSuffix(domain), domain)
        }
    },
    test("cookie domains match on a dot boundary") {
        expect(TheaterPolicy.cookie(domain: ".netflix.com", isIn: ["netflix.com"]))
        expect(TheaterPolicy.cookie(domain: "www.netflix.com", isIn: ["netflix.com"]))
        expect(!TheaterPolicy.cookie(domain: "evilnetflix.com", isIn: ["netflix.com"]))
        expect(!TheaterPolicy.cookie(domain: ".bank.co.uk", isIn: ["amazon.co.uk"]))
        expect(!TheaterPolicy.cookie(domain: "", isIn: ["netflix.com"]))
    },
    test("the opened service's pages and sign-in pages load in the Theater") {
        let netflix = url("https://www.netflix.com/watch/1")
        expectEqual(TheaterPolicy.decide(url("https://www.netflix.com/login"), mainFrame: true, clicked: false, opened: netflix), .allow)
        expectEqual(TheaterPolicy.decide(url("https://help.netflix.com/x"), mainFrame: true, clicked: false, opened: netflix), .allow)
        expectEqual(TheaterPolicy.decide(url("https://accounts.google.com/o/oauth2"), mainFrame: true, clicked: false, opened: netflix), .allow)
        expectEqual(TheaterPolicy.decide(url("https://accounts.youtube.com/accounts/SetSID"), mainFrame: true, clicked: false, opened: netflix), .allow)
        expectEqual(TheaterPolicy.decide(url("about:blank"), mainFrame: true, clicked: false, opened: netflix), .allow)
        let prime = url("https://www.primevideo.com/detail/x")
        expectEqual(TheaterPolicy.decide(url("https://www.amazon.in/ap/signin"), mainFrame: true, clicked: false, opened: prime), .allow,
                    "Prime Video signs in through Amazon")
    },
    test("another service's pages don't load in the Theater") {
        let netflix = url("https://www.netflix.com/watch/1")
        expectEqual(TheaterPolicy.decide(url("https://www.amazon.in/ap/signin"), mainFrame: true, clicked: false, opened: netflix), .block,
                    "Amazon is Prime Video's, not Netflix's")
        expectEqual(TheaterPolicy.decide(url("https://www.hotstar.com/in"), mainFrame: true, clicked: false, opened: netflix), .block)
        expectEqual(TheaterPolicy.decide(url("https://anyone.teachable.com/login"), mainFrame: true, clicked: false, opened: netflix), .block,
                    "a page anybody can publish")
    },
    test("on a shared course platform, only the creator's own site counts") {
        let school = url("https://myschool.teachable.com/courses/1")
        expectEqual(TheaterPolicy.decide(url("https://myschool.teachable.com/lecture/2"), mainFrame: true, clicked: false, opened: school), .allow)
        expectEqual(TheaterPolicy.decide(url("https://evil.teachable.com/login"), mainFrame: true, clicked: false, opened: school), .block)
        expectEqual(TheaterPolicy.decide(url("https://evil.thinkific.com/login"), mainFrame: true, clicked: false, opened: school), .block)
        expectEqual(TheaterPolicy.cookieDomains(for: school), ["myschool.teachable.com"])
        expectEqual(TheaterPolicy.cookieDomains(for: url("https://teachable.com/")), [], "the bare platform shares its cookies")
    },
    test("links you click open outside at most once every 2 seconds and 5 times a minute") {
        var opens = TheaterPolicy.OutsideOpens()
        let start = Date(timeIntervalSince1970: 2_000_000)
        expect(opens.mayOpen(at: start))
        expect(!opens.mayOpen(at: start + 1), "within 2 s")
        for i in 1...4 { expect(opens.mayOpen(at: start + Double(i) * 3), "open \(i + 1)") }
        expect(!opens.mayOpen(at: start + 15), "a 6th within the minute")
        expect(opens.mayOpen(at: start + 61), "the minute is over")
    },
    test("other sites open in your browser only when you click; otherwise nothing opens") {
        let opened = url("https://www.hotstar.com/in")
        expectEqual(TheaterPolicy.decide(url("https://www.jiohotstar.com/x"), mainFrame: true, clicked: false, opened: opened), .allow,
                    "JioHotstar's other site")
        expectEqual(TheaterPolicy.decide(url("https://phish.example/login"), mainFrame: true, clicked: true, opened: opened), .openOutside)
        expectEqual(TheaterPolicy.decide(url("https://phish.example/login"), mainFrame: true, clicked: false, opened: opened), .block)
        expectEqual(TheaterPolicy.decide(url("http://www.netflix.com/"), mainFrame: true, clicked: false, opened: opened), .block,
                    "cleartext never loads in the Theater")
        expectEqual(TheaterPolicy.decide(url("mailto:help@example.com"), mainFrame: true, clicked: true, opened: opened), .openOutside)
    },
    test("app links, data:, javascript: and other files never open") {
        let opened = url("https://www.netflix.com/")
        for raw in ["shortcuts://run-shortcut?name=x", "vscode://ext/install", "data:text/html,hi",
                    "javascript:alert(1)", "file:///etc/passwd"] {
            expectEqual(TheaterPolicy.decide(URL(string: raw), mainFrame: true, clicked: true, opened: opened), .block, raw)
        }
        expectEqual(TheaterPolicy.decide(nil, mainFrame: true, clicked: true, opened: opened), .block)
    },
    test("frames always load (players, DRM, ads)") {
        expectEqual(TheaterPolicy.decide(url("https://ads.example/frame"), mainFrame: false, clicked: false, opened: nil), .allow)
    },
    test("the page Hoverbird opened is allowed, a local file included") {
        let file = URL(fileURLWithPath: "/Users/someone/Movies/clip.mp4")
        expectEqual(TheaterPolicy.decide(file, mainFrame: true, clicked: false, opened: file), .allow)
        expectEqual(TheaterPolicy.decide(URL(fileURLWithPath: "/etc/hosts"), mainFrame: true, clicked: false, opened: file), .block)
        expectEqual(TheaterPolicy.decide(url("https://video.example/watch"), mainFrame: true, clicked: false,
                                         opened: url("https://video.example/")), .allow)
    },
    test("the sign-in note shows the page's address") {
        let secure = TheaterPolicy.signInNote(for: url("https://www.netflix.com/login"))
        expect(secure.title.contains("www.netflix.com"), secure.title)
        let plain = TheaterPolicy.signInNote(for: url("http://login.example/"))
        expect(plain.title.contains("Not a secure page"), plain.title)
    },
    test("a crashing page is reloaded at most 3 times a minute") {
        var reloads = TheaterPolicy.CrashReloads()
        let start = Date(timeIntervalSince1970: 1_000_000)
        expect(reloads.shouldReload(at: start))
        expect(reloads.shouldReload(at: start + 1))
        expect(reloads.shouldReload(at: start + 2))
        expect(!reloads.shouldReload(at: start + 3), "a 4th within the minute")
        expect(reloads.shouldReload(at: start + 61), "a minute later")
    },
    test("WebKit really sees the Theater's navigation and camera/microphone answers") {
        // A method whose signature only nearly matches the protocol compiles, but WebKit never calls it.
        for selector in ["webView:decidePolicyForNavigationAction:decisionHandler:",
                         "webView:requestMediaCapturePermissionForOrigin:initiatedByFrame:type:decisionHandler:",
                         "webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:",
                         "webViewWebContentProcessDidTerminate:",
                         "_webView:requestGeolocationPermissionForOrigin:initiatedByFrame:decisionHandler:",
                         "_webView:requestGeolocationPermissionForFrame:decisionHandler:"] {
            expect(class_respondsToSelector(CinemaTheater.self, NSSelectorFromString(selector)), selector)
        }
    },
    test("only Amazon's real stores count as Prime Video's sign-in") {
        expect(!TheaterSignIns.isServiceDomain("amazon.xyz"))
        expect(!TheaterSignIns.isServiceDomain("amazon.top"))
        expect(TheaterSignIns.isServiceDomain("www.amazon.de"))
        expect(TheaterSignIns.isServiceDomain(".amazon.com.au"))
    },
])
