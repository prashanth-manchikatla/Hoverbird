//
//  NetflixPosterTests.swift
//  HoverbirdTests
//
//  The Netflix poster: Hoverbird reads the start of the title's public page and takes its og:image.
//  It must stop reading only once that tag is whole — on 2026-12-09 a title whose og:image tag ran
//  across byte 2048 (bytes 1949–2192) lost its poster: reading stopped at 2048 because the words
//  "og:image" and "og:title" were already there, the picture address was cut off, and the island
//  showed the Netflix tile. Pure values only; nothing here goes on the network.
//

import Foundation
@testable import Hoverbird

private let image = "https://occ-0-4857-3662.1.nflxso.net/dnm/api/v6/6AYY37jfdO6hpXcMjf9Yu5cnmO0/AAAABExample.jpg?r=a1b"
private let titleTag = #"<meta property="og:title" content="Watch Example Show | Netflix Official Site">"#
private let imageTag = #"<meta property="og:image" content="\#(image)">"#

/// A page head laid out like Netflix's: og:title first, og:image starting `imageAt` bytes in.
private func page(imageAt: Int) -> String {
    let start = "<!DOCTYPE html><html><head>" + titleTag
    let padding = String(repeating: " ", count: max(0, imageAt - start.utf8.count))
    return start + padding + imageTag + "<link rel=\"icon\" href=\"/favicon.ico\"></head><body>"
}

let netflixPosterTests = TestSuite("NetflixPoster", [
    test("an og:image tag cut off mid-address is not enough to stop reading") {
        let head = titleTag + #"<meta property="og:image" content="https://occ-0-4857-3662.1.nflxso.net/dnm/api/v6/6"#
        expect(!NetflixTitlePage.hasCompleteHead(head))
    },

    test("both tags whole → stop reading") {
        expect(NetflixTitlePage.hasCompleteHead(titleTag + imageTag))
        expect(NetflixTitlePage.hasCompleteHead(imageTag + titleTag), "order doesn't matter")
        let contentFirst = #"<meta content="\#(image)" property="og:image">"#
        expect(NetflixTitlePage.hasCompleteHead(titleTag + contentFirst), "content before property")
    },

    test("a missing title or picture keeps reading") {
        expect(!NetflixTitlePage.hasCompleteHead(imageTag))
        expect(!NetflixTitlePage.hasCompleteHead(titleTag))
        expect(!NetflixTitlePage.hasCompleteHead(""))
    },

    test("regression 2026-12-09: og:image straddling byte 2048 is read to its end") {
        let html = page(imageAt: 1949)
        let bytes = Array(html.utf8)
        let at2048 = String(decoding: bytes.prefix(2048), as: UTF8.self)
        expect(at2048.contains("og:image") && at2048.contains("og:title"), "the case that used to stop reading")
        expect(!NetflixTitlePage.hasCompleteHead(at2048), "…must not stop at 2048 any more")
        let at4096 = String(decoding: bytes.prefix(4096), as: UTF8.self)
        expect(NetflixTitlePage.hasCompleteHead(at4096), "stops at the next check, tag whole")
    },

    test("titles whose tag ends before 2048 still stop at the first check") {
        let html = page(imageAt: 600)
        let at2048 = String(decoding: Array(html.utf8).prefix(2048), as: UTF8.self)
        expect(NetflixTitlePage.hasCompleteHead(at2048))
    },
])
