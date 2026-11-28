//
//  AIPricingTests.swift
//  HoverbirdTests
//
//  AI Usage's "≈ $" figures: model-id normalising, prefix matching, cache and long-context rates.
//  (Built-in prices only: ai-pricing.json overrides are never loaded here.)
//

@testable import Hoverbird

let aiPricingTests = TestSuite("AIPricing", [
    test("normalises cloud and vendor prefixes") {
        expectEqual(AIPricing.normalize("us.anthropic.claude-opus-4-5-20251101-v1:0"), "claude-opus-4-5-20251101-v1:0")
        expectEqual(AIPricing.normalize("anthropic/claude-sonnet-4.5"), "claude-sonnet-4-5")
        expectEqual(AIPricing.normalize("openai/gpt-4.1-mini"), "gpt-4.1-mini")
    },
    test("the longest matching prefix wins") {
        expectEqual(AIPricing.price(for: "claude-opus-4-5-20251101")?.input, 5, "Opus 4.5, not Opus 4")
        expectEqual(AIPricing.price(for: "claude-opus-4-1-20250805")?.input, 15, "Opus 4.1 uses the Opus 4 price")
        expectEqual(AIPricing.price(for: "gemini-2.5-flash-lite")?.input, 0.10)
        expectNil(AIPricing.price(for: "mystery-model-9000"), "unknown models get no price, not a guess")
    },
    test("cost adds input, output and both cache rates") {
        var tokens = AITokens()
        tokens.input = 100
        tokens.output = 50
        tokens.cacheRead = 1000
        tokens.cacheWrite5m = 200
        // Opus 5.5: $4 in, $20 out, $0.20 cache read, 1.25 × input for 5-minute cache writes.
        let cost = AIPricing.cost(model: "claude-opus-5-5", tokens: tokens) ?? -1
        expectClose(cost, (100 * 4 + 50 * 20 + 1000 * 0.20 + 200 * 5) / 1_000_000)
    },
    test("web searches are billed on top") {
        let cost = AIPricing.cost(model: "claude-opus-5-5", tokens: AITokens(), webSearches: 3) ?? -1
        expectClose(cost, 0.03)
    },
    test("long-context rates above the threshold") {
        var small = AITokens(); small.input = 1000
        var large = AITokens(); large.input = 150_000
        expectClose(AIPricing.cost(model: "claude-haiku-5-5", tokens: small) ?? -1, 1000 * 0.10 / 1_000_000)
        expectClose(AIPricing.cost(model: "claude-haiku-5-5", tokens: large) ?? -1, 150_000 * 0.50 / 1_000_000)
    },
])
