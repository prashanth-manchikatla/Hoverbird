//
//  OTTDetectorTests.swift
//  HoverbirdTests
//
//  Streaming-service recognition: page titles, service names, domains.
//

import Foundation
import SwiftUI
@testable import Hoverbird

let ottDetectorTests = TestSuite("OTTDetector", [
    test("recognises a bare service name") {
        expect(OTTDetector.isServiceName("Netflix"))
        expect(OTTDetector.isServiceName("  prime video "))
        expect(OTTDetector.isServiceName("netflix.com"), "a domain counts as the name")
        expect(!OTTDetector.isServiceName("The Crown"))
        expect(!OTTDetector.isServiceName(""))
    },
    test("strips the service name from a title") {
        expectEqual(OTTDetector.withoutServiceName("Prime Video: Jumanji"), "Jumanji")
        expectEqual(OTTDetector.withoutServiceName("Jumanji | Prime Video"), "Jumanji")
        expectEqual(OTTDetector.withoutServiceName("Watch Jumanji | Netflix"), "Jumanji")
        expectEqual(OTTDetector.withoutServiceName("The Boys"), "The Boys")
    },
    test("everyday-word services only count at the end") {
        expectEqual(OTTDetector.withoutServiceName("Max: The Movie"), "Max: The Movie", "'Max' at the start is part of the title")
        expectEqual(OTTDetector.platform(pageTitle: "Dune | Max")?.name, "HBO Max")
        expectNil(OTTDetector.platform(pageTitle: "Max: The Movie"))
    },
    test("page titles") {
        expectEqual(OTTDetector.platform(pageTitle: "Stranger Things | Netflix")?.name, "Netflix")
        expectEqual(OTTDetector.platform(pageTitle: "Prime Video: The Boys")?.name, "Prime Video")
        expectNil(OTTDetector.platform(pageTitle: "Funny cats - YouTube"), "YouTube is never a streaming service here")
        expectNil(OTTDetector.platform(pageTitle: ""))
    },
    test("a domain must start at a word boundary") {
        expectEqual(OTTDetector.platform(inText: "now on netflix.com")?.name, "Netflix")
        expectNil(OTTDetector.platform(inText: "watching on mynetflix.com"), "look-alike domain")
        expectNil(OTTDetector.platform(inText: "no domain here"))
    },
    test("domains and home pages") {
        expectEqual(OTTDetector.domains(forPlatformNamed: "Netflix"), ["netflix.com"])
        expect(OTTDetector.domains(forPlatformNamed: "Prime Video").contains("primevideo.com"))
        expectEqual(OTTDetector.domains(forPlatformNamed: nil), [])
        expectEqual(OTTDetector.domains(forPlatformNamed: "Not A Service"), [])
        expectEqual(OTTDetector.homeURL(forPlatformNamed: "Netflix")?.absoluteString, "https://www.netflix.com")
    },
    test("service domains: streaming sites, never education sites") {
        let domains = OTTDetector.serviceDomains
        expect(domains.contains("netflix.com"))
        expect(domains.contains("hotstar.com"))
        expect(!domains.contains("nptel.ac.in"), "education platforms keep no Theater sign-ins")
        expect(domains.allSatisfy { !$0.contains("/") }, "hosts only, no paths")
    },
    test("native apps") {
        expectEqual(OTTDetector.platform(forApp: "com.apple.TV", appName: nil)?.name, "Apple TV")
        expectEqual(OTTDetector.platform(forApp: "com.amazon.aiv.AIVApp", appName: "Prime Video")?.name, "Prime Video")
        expectNil(OTTDetector.platform(forApp: "com.apple.Safari", appName: "Safari"))
    },
    test("info line") {
        let netflix = OTTPlatform(name: "Netflix", tint: .red)
        expectEqual(OTTDetector.infoLine(platform: netflix, artist: "S1: E3", duration: 3125), "S1: E3 · Netflix · 52 min")
        expectEqual(OTTDetector.infoLine(platform: netflix, artist: "Netflix", duration: 7380), "Netflix · 2h 03m")
    },
])
