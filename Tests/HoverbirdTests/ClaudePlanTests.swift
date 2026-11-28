//
//  ClaudePlanTests.swift
//  HoverbirdTests
//
//  AI Usage shows the plan name from Claude Code's account profile (synthetic JSON only).
//

import Foundation
@testable import Hoverbird

let claudePlanTests = TestSuite("ClaudePlan", [
    test("the rate-limit tier decides between Max 5× and 20×") {
        expectEqual(ClaudePlan.name(type: "claude_max", tier: "default_claude_max_5x"), "Max 5×")
        expectEqual(ClaudePlan.name(type: "claude_max", tier: "default_claude_max_20x"), "Max 20×")
        expectEqual(ClaudePlan.name(type: "claude_pro", tier: "default_claude_max_5x"), "Max 5×", "tier wins over a stale type")
    },
    test("plan types without a tier") {
        expectEqual(ClaudePlan.name(type: "claude_pro", tier: nil), "Pro")
        expectEqual(ClaudePlan.name(type: "max", tier: nil), "Max")
        expectEqual(ClaudePlan.name(type: "claude_team", tier: ""), "Team")
        expectEqual(ClaudePlan.name(type: "claude_enterprise", tier: nil), "Enterprise")
        expectEqual(ClaudePlan.name(type: "some_new_plan", tier: nil), "Some New Plan")
    },
    test("nothing known → nil") {
        expectNil(ClaudePlan.name(type: nil, tier: nil))
        expectNil(ClaudePlan.name(type: "", tier: "unrelated"))
    },
    test("reads the plan from the account profile") {
        let profile = #"{"oauthAccount":{"organizationType":"claude_max","userRateLimitTier":"default_claude_max_5x","emailAddress":"someone@example.com"}}"#
        expectEqual(ClaudePlan.fromProfile(Data(profile.utf8)), "Max 5×")
        let orgTier = #"{"oauthAccount":{"organizationType":"claude_max","organizationRateLimitTier":"default_claude_max_20x"}}"#
        expectEqual(ClaudePlan.fromProfile(Data(orgTier.utf8)), "Max 20×", "falls back to the organisation's tier")
    },
    test("missing or broken profile → nil") {
        expectNil(ClaudePlan.fromProfile(nil))
        expectNil(ClaudePlan.fromProfile(Data("not json".utf8)))
        expectNil(ClaudePlan.fromProfile(Data(#"{"projects":{}}"#.utf8)))
    },
])
