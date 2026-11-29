//
//  IslandGlassLookTests.swift
//  HoverbirdTests
//
//  The glass settings model: the six glass types over the stored style + blur keys, tint colours,
//  the presets, and which differences count when telling looks apart. Pure values only; nothing
//  here reads or writes preferences.
//

import Defaults
import Foundation
@testable import Hoverbird

let islandGlassLookTests = TestSuite("IslandGlassLook", [
    test("every glass type survives a round trip through the stored style and blur") {
        for type in IslandGlassType.allCases {
            for blur in IslandBlurStrength.allCases {
                let stored = type.stored(keepingBlur: blur)
                expectEqual(IslandGlassType(style: stored.style, blur: stored.blur), type, "\(type) from blur \(blur)")
            }
        }
    },
    test("settings saved before the glass types existed map to the right type") {
        expectEqual(IslandGlassType(style: .blackGlass, blur: .off), .tinted)
        expectEqual(IslandGlassType(style: .blackGlass, blur: .soft), .smoked)
        expectEqual(IslandGlassType(style: .blackGlass, blur: .strong), .frosted)
        expectEqual(IslandGlassType(style: .liquidGlass, blur: .off), .liquid)
        expectEqual(IslandGlassType(style: .solid, blur: .soft), .solid)
    },
    test("Liquid and Solid keep the blur setting they don't use") {
        expectEqual(IslandGlassType.liquid.stored(keepingBlur: .soft).blur, .soft)
        expectEqual(IslandGlassType.liquidClear.stored(keepingBlur: .off).blur, .off)
        expectEqual(IslandGlassType.solid.stored(keepingBlur: .strong).blur, .strong)
    },
    test("tint colours normalise, parse and format") {
        expectEqual(IslandTint.normalized("0e1124"), "#0E1124")
        expectEqual(IslandTint.normalized(" #1c1c1e "), "#1C1C1E")
        expectNil(IslandTint.normalized("#abc"))
        expectNil(IslandTint.normalized("#GG0000"))
        expectNil(IslandTint.normalized(""))
        let c = IslandTint.components("#FF8000")
        expectNotNil(c)
        expectClose(c?.red ?? -1, 1)
        expectClose(c?.green ?? -1, 128.0 / 255)
        expectClose(c?.blue ?? -1, 0)
        expectEqual(IslandTint.hex(red: 1, green: 128.0 / 255, blue: 0), "#FF8000")
        expectEqual(IslandTint.hex(red: 2, green: -1, blue: 0.5), "#FF0080")
        expectEqual(IslandTint.name("#0e1124"), "Midnight")
        expectEqual(IslandTint.name("#123456"), "Custom")
    },
    test("presets have unique names and stay inside the Settings slider ranges") {
        let names = IslandGlassPreset.all.map(\.name)
        expectEqual(Set(names).count, names.count)
        expectEqual(names.count, 8)
        for preset in IslandGlassPreset.all {
            let l = preset.look
            expect((0...1).contains(l.opacity), "\(preset.name) opacity")
            expect((0...1).contains(l.frost), "\(preset.name) frost")
            expect((0...0.6).contains(l.rim), "\(preset.name) edge highlight")
            expect((0...0.3).contains(l.gloss), "\(preset.name) gloss")
            expect((0...1).contains(l.shadow), "\(preset.name) shadow")
            expect((0...0.6).contains(l.textShadow), "\(preset.name) text shadow")
            expect((0.4...1).contains(l.compact), "\(preset.name) compact pill")
            expectNotNil(IslandTint.normalized(l.tint), "\(preset.name) tint")
        }
    },
    test("the Black glass preset is exactly the app's default look") {
        let k = Defaults.Keys.self
        let defaults = IslandGlassLook(
            type: IslandGlassType(style: k.islandGlassStyle.defaultValue, blur: k.islandBlurStrength.defaultValue),
            opacity: k.islandExpandedOpacity.defaultValue,
            frost: k.islandFrost.defaultValue,
            tint: k.islandTint.defaultValue,
            rim: k.islandGlassRim.defaultValue ? k.islandGlassRimStrength.defaultValue : 0,
            gloss: k.islandGlassGloss.defaultValue,
            shadow: k.enableShadow.defaultValue ? k.islandShadowOpacity.defaultValue : 0,
            notch: k.islandNotchBlend.defaultValue,
            textShadow: k.islandTextShadow.defaultValue,
            compact: k.islandCompactOpacity.defaultValue)
        let preset = IslandGlassPreset.all.first { $0.name == "Black glass" }
        expectNotNil(preset)
        expect(preset?.look.matches(defaults) == true, "defaults should look like Black glass")
    },
    test("the Liquid Glass preset matches the values the Glass Lab saved") {
        // As read back from preferences written with `defaults write -float` (float noise included).
        let saved = IslandGlassLook(type: .liquid, opacity: 0.30000001192092896, frost: 1, tint: "#000000",
                                    rim: 0.30000001192092896, gloss: 0.10000000149011612, shadow: 0.5,
                                    notch: .fade, textShadow: 0.25, compact: 1)
        let preset = IslandGlassPreset.all.first { $0.name == "Liquid Glass" }
        expect(preset?.look.matches(saved) == true)
    },
    test("matching ignores what a glass type doesn't use") {
        guard let frosted = IslandGlassPreset.all.first(where: { $0.name == "Frosted" })?.look,
              let tinted = IslandGlassPreset.all.first(where: { $0.name == "Tinted window" })?.look,
              let solid = IslandGlassPreset.all.first(where: { $0.name == "Solid black" })?.look else {
            expect(false, "presets missing"); return
        }
        var other = solid
        other.opacity = 0.2
        other.tint = IslandTint.midnight
        expect(solid.matches(other), "Solid black ignores the glass settings")
        other.shadow = 0
        expect(!solid.matches(other), "but not the shadow")
        var lessFrost = frosted
        lessFrost.frost = 0.5
        expect(!frosted.matches(lessFrost), "Frosted uses Frost")
        var tintedFrost = tinted
        tintedFrost.frost = 0.2
        expect(tinted.matches(tintedFrost), "Tinted has no blur, so Frost doesn't count")
        var otherTint = frosted
        otherTint.tint = "#0e1124"
        expect(!frosted.matches(otherTint), "the tint counts")
    },
])
