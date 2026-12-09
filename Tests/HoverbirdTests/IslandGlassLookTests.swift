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
    test("the Liquid Clear preset is exactly the app's default look") {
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
        let preset = IslandGlassPreset.all.first { $0.name == "Liquid Clear" }
        expectNotNil(preset)
        expect(preset?.look.matches(defaults) == true, "defaults should look like Liquid Clear")
        // Settings' Default button fills in exactly this look.
        expect(IslandGlassLook.appDefault.matches(defaults), "Default should be the app's default look")
        expectEqual(IslandGlassLook.appDefault, defaults)
    },
    test("Default stores the default style, so the island goes back to Liquid Clear") {
        for blur in IslandBlurStrength.allCases {
            let stored = IslandGlassLook.appDefault.type.stored(keepingBlur: blur)
            expectEqual(stored.style, Defaults.Keys.islandGlassStyle.defaultValue)
            // Liquid Clear doesn't use the blur setting, so whatever blur is kept reads back as Liquid Clear.
            expectEqual(IslandGlassType(style: stored.style, blur: stored.blur), .liquidClear, "kept blur \(blur)")
        }
        expectEqual(IslandGlassType(style: Defaults.Keys.islandGlassStyle.defaultValue,
                                    blur: Defaults.Keys.islandBlurStrength.defaultValue), .liquidClear)
        expectClose(IslandGlassLook.appDefault.opacity, 0.30, "you see through the open island")
        expect(IslandGlassLook.appDefault.rim > 0.004, "the default keeps its edge highlight on")
        expect(IslandGlassLook.appDefault.shadow > 0.004, "the default keeps its shadow on")
    },
    test("Liquid Clear never draws a glass or blur view, open or closed") {
        for blur in IslandBlurStrength.allCases {
            for open in [true, false] {
                for compact in [0.5, 0.68, 1.0] {
                    expect(!IslandBackground.drawsBlur(style: .liquidGlassClear, blur: blur, frost: 1, isOpen: open, compact: compact),
                           "Liquid Clear blur \(blur) open \(open) compact \(compact)")
                }
            }
        }
    },
    test("the other glass types keep their blur or glass") {
        expect(IslandBackground.drawsBlur(style: .liquidGlass, blur: .off, frost: 0, isOpen: true, compact: 1))
        expect(IslandBackground.drawsBlur(style: .blackGlass, blur: .strong, frost: 1, isOpen: true, compact: 1))
        expect(!IslandBackground.drawsBlur(style: .blackGlass, blur: .off, frost: 1, isOpen: true, compact: 1), "Tinted has no blur")
        expect(!IslandBackground.drawsBlur(style: .blackGlass, blur: .strong, frost: 0, isOpen: true, compact: 1), "no frost, no blur")
        expect(!IslandBackground.drawsBlur(style: .solid, blur: .strong, frost: 1, isOpen: true, compact: 0.5))
        // Closed: only a see-through pill needs the blur behind it.
        expect(!IslandBackground.drawsBlur(style: .blackGlass, blur: .strong, frost: 1, isOpen: false, compact: 1))
        expect(IslandBackground.drawsBlur(style: .blackGlass, blur: .strong, frost: 1, isOpen: false, compact: 0.7))
    },
    test("Liquid Clear's open tint adds the clear glass's shade; the closed pill uses its own opacity") {
        let open = IslandBackground.tintOpacity(style: .liquidGlassClear, isOpen: true, expanded: 0.22, compact: 0.68)
        expectClose(open, 1 - (1 - IslandGlassLook.clearGlassShade) * (1 - 0.22))
        expectClose(IslandBackground.tintOpacity(style: .liquidGlassClear, isOpen: true, expanded: 1, compact: 1), 1)
        expectClose(IslandBackground.tintOpacity(style: .liquidGlassClear, isOpen: false, expanded: 0.22, compact: 0.68), 0.68)
        expectClose(IslandBackground.tintOpacity(style: .blackGlass, isOpen: true, expanded: 0.74, compact: 1), 0.74)
        expectClose(IslandBackground.tintOpacity(style: .liquidGlass, isOpen: true, expanded: 0.3, compact: 1), 0.3)
        expectClose(IslandBackground.tintOpacity(style: .solid, isOpen: true, expanded: 0.2, compact: 0.5), 1)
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
