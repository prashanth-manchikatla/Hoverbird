//
//  IslandTuningTests.swift
//  HoverbirdTests
//
//  tuning.json (optional debug/tuning knobs) decoding. Only decoding is tested: reading the
//  real file would touch Application Support.
//

import Foundation
@testable import Hoverbird

private func decode(_ json: String) throws -> IslandTuning {
    try JSONDecoder().decode(IslandTuning.self, from: Data(json.utf8))
}

let islandTuningTests = TestSuite("IslandTuning", [
    test("an empty file turns nothing on") {
        let tuning = try decode("{}")
        expectNil(tuning.cinemaDebug)
        expectNil(tuning.liveVideoDebug)
        expectNil(tuning.liveVideoMotionThreshold)
    },
    test("reads the knobs it knows") {
        let tuning = try decode(#"{"cinemaDebug": true, "liveVideoMotionThreshold": 12, "liveVideoFlipY": false}"#)
        expectEqual(tuning.cinemaDebug, true)
        expectEqual(tuning.liveVideoMotionThreshold, 12)
        expectEqual(tuning.liveVideoFlipY, false)
    },
    test("unknown keys are ignored") {
        let tuning = try decode(#"{"somethingNew": 1, "liveVideoDebug": false}"#)
        expectEqual(tuning.liveVideoDebug, false)
    },
    test("a wrong type fails to decode (the app then uses the defaults)") {
        expectThrows { _ = try decode(#"{"cinemaDebug": "yes"}"#) }
    },
])
