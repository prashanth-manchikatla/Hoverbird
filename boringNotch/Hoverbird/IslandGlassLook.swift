//
//  IslandGlassLook.swift
//  Hoverbird
//
//  The island's glass as one "look": six glass types, a tint colour, and presets, with the same
//  names and values as the Glass Lab page. A look is stored across the existing Defaults keys,
//  so older settings keep working.
//

import AppKit
import Defaults
import SwiftUI

/// The six glass types. Stored as `islandGlassStyle` + `islandBlurStrength`: Tinted, Smoked and
/// Frosted are Black glass with Blur Off, Soft and Strong.
enum IslandGlassType: String, CaseIterable, Identifiable {
    case solid = "Solid black"
    case tinted = "Tinted"
    case smoked = "Smoked"
    case frosted = "Frosted"
    case liquid = "Liquid Glass"
    case liquidClear = "Liquid Clear"

    var id: String { rawValue }

    var detail: String {
        switch self {
        case .solid: return "Solid black hides whatever is behind the island."
        case .tinted: return "Tinted darkens what's behind but keeps it sharp, like sunglasses. No blur, so it costs the least to draw."
        case .smoked: return "Smoked softly blurs what's behind under the tint."
        case .frosted: return "Frosted strongly blurs what's behind into soft colour."
        case .liquid: return "Liquid Glass is macOS 26's own glass. Over other windows macOS draws it as a frosted grey."
        case .liquidClear: return "Liquid Clear is clear glass: what's behind stays sharp under a light tint, with the glass's edge and gloss. It's the most see-through, so bright pages need more opacity or text shadow."
        }
    }

    /// Frost (how much of the blur shows) applies to the two blurred black-glass types.
    var usesFrost: Bool { self == .smoked || self == .frosted }

    init(style: IslandGlassStyle, blur: IslandBlurStrength) {
        switch style {
        case .solid: self = .solid
        case .liquidGlass: self = .liquid
        case .liquidGlassClear: self = .liquidClear
        case .blackGlass:
            switch blur {
            case .off: self = .tinted
            case .soft: self = .smoked
            case .strong: self = .frosted
            }
        }
    }

    /// The stored style and blur. Types that don't use the blur setting keep the current one.
    func stored(keepingBlur blur: IslandBlurStrength) -> (style: IslandGlassStyle, blur: IslandBlurStrength) {
        switch self {
        case .solid: return (.solid, blur)
        case .tinted: return (.blackGlass, .off)
        case .smoked: return (.blackGlass, .soft)
        case .frosted: return (.blackGlass, .strong)
        case .liquid: return (.liquidGlass, blur)
        case .liquidClear: return (.liquidGlassClear, blur)
        }
    }
}

/// The tint colour, stored as "#RRGGBB".
enum IslandTint {
    static let black = "#000000"
    static let graphite = "#1C1C1E"
    static let midnight = "#0E1124"
    struct Named: Hashable {
        let name: String
        let hex: String
    }

    static let named: [Named] = [Named(name: "Black", hex: black), Named(name: "Graphite", hex: graphite), Named(name: "Midnight", hex: midnight)]

    /// "#RRGGBB" in capitals, or nil if `hex` isn't a six-digit colour (with or without "#").
    static func normalized(_ hex: String) -> String? {
        var digits = Substring(hex.trimmingCharacters(in: .whitespaces))
        if digits.hasPrefix("#") { digits = digits.dropFirst() }
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit) else { return nil }
        return "#" + digits.uppercased()
    }

    static func components(_ hex: String) -> (red: Double, green: Double, blue: Double)? {
        guard let n = normalized(hex), let v = UInt32(n.dropFirst(), radix: 16) else { return nil }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    /// The colour for `hex`; black when it isn't valid.
    static func color(_ hex: String) -> Color {
        guard let c = components(hex) else { return .black }
        return Color(.sRGB, red: c.red, green: c.green, blue: c.blue)
    }

    static func hex(red: Double, green: Double, blue: Double) -> String {
        func byte(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    /// "#RRGGBB" for a colour from the colour panel.
    static func hex(from color: Color) -> String? {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        return hex(red: Double(c.redComponent), green: Double(c.greenComponent), blue: Double(c.blueComponent))
    }

    static func name(_ hex: String) -> String {
        let n = normalized(hex)
        return named.first { $0.hex == n }?.name ?? "Custom"
    }
}

/// Everything about the glass in one value: what a preset sets and what Settings shows.
struct IslandGlassLook: Equatable {
    var type: IslandGlassType
    /// Tint opacity while the island is open: 0 is clear, 1 is solid.
    var opacity: Double
    /// How much of the blur shows (Smoked and Frosted).
    var frost: Double
    /// "#RRGGBB".
    var tint: String
    /// Edge highlight; 0 turns the rim off.
    var rim: Double
    var gloss: Double
    /// Drop shadow darkness; 0 turns the shadow off.
    var shadow: Double
    var notch: IslandNotchBlend
    var textShadow: Double
    /// Tint opacity of the closed pill (1 blends with the camera housing).
    var compact: Double

    /// Same look to within half a percent. Only what the type uses counts: Solid black compares
    /// the shadow alone, and Frost only matters for Smoked and Frosted.
    func matches(_ other: IslandGlassLook) -> Bool {
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.005 }
        guard type == other.type else { return false }
        if type == .solid { return near(shadow, other.shadow) }
        return IslandTint.normalized(tint) == IslandTint.normalized(other.tint) && notch == other.notch
            && near(opacity, other.opacity) && (!type.usesFrost || near(frost, other.frost))
            && near(rim, other.rim) && near(gloss, other.gloss) && near(shadow, other.shadow)
            && near(textShadow, other.textShadow) && near(compact, other.compact)
    }

    /// Liquid Clear's own shade: the open island is this much darker than its Opacity alone, like the
    /// clear glass it stands in for. (macOS's real clear glass comes out a frosted grey over other
    /// windows, so Liquid Clear is drawn as tint, edge and gloss instead.)
    static let clearGlassShade = 0.12

    /// Hoverbird's look out of the box (the Liquid Clear preset: see-through glass), built from the settings' defaults.
    /// Settings' Default button brings it back.
    static var appDefault: IslandGlassLook {
        let k = Defaults.Keys.self
        return IslandGlassLook(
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
    }

    /// The look stored now.
    static var current: IslandGlassLook {
        IslandGlassLook(
            type: IslandGlassType(style: Defaults[.islandGlassStyle], blur: Defaults[.islandBlurStrength]),
            opacity: Defaults[.islandExpandedOpacity],
            frost: Defaults[.islandFrost],
            tint: Defaults[.islandTint],
            rim: Defaults[.islandGlassRim] ? Defaults[.islandGlassRimStrength] : 0,
            gloss: Defaults[.islandGlassGloss],
            shadow: Defaults[.enableShadow] ? Defaults[.islandShadowOpacity] : 0,
            notch: Defaults[.islandNotchBlend],
            textShadow: Defaults[.islandTextShadow],
            compact: Defaults[.islandCompactOpacity]
        )
    }

    /// Stores the look. Solid black only sets the type and shadow, so switching back to a glass
    /// type later brings back the glass settings you had.
    func save() {
        let stored = type.stored(keepingBlur: Defaults[.islandBlurStrength])
        Defaults[.islandGlassStyle] = stored.style
        Defaults[.islandBlurStrength] = stored.blur
        Defaults[.enableShadow] = shadow > 0.004
        if shadow > 0.004 { Defaults[.islandShadowOpacity] = shadow }
        guard type != .solid else { return }
        Defaults[.islandExpandedOpacity] = opacity
        Defaults[.islandFrost] = frost
        Defaults[.islandTint] = IslandTint.normalized(tint) ?? IslandTint.black
        Defaults[.islandGlassRim] = rim > 0.004
        if rim > 0.004 { Defaults[.islandGlassRimStrength] = rim }
        Defaults[.islandGlassGloss] = gloss
        Defaults[.islandNotchBlend] = notch
        Defaults[.islandTextShadow] = textShadow
        Defaults[.islandCompactOpacity] = compact
    }
}

/// A named look to start from. Same names and values as the Glass Lab page.
struct IslandGlassPreset: Identifiable {
    let name: String
    let note: String
    let look: IslandGlassLook
    var id: String { name }

    static let all: [IslandGlassPreset] = [
        IslandGlassPreset(name: "Solid black", note: "Hides what's behind", look: IslandGlassLook(
            type: .solid, opacity: 1, frost: 1, tint: IslandTint.black, rim: 0, gloss: 0, shadow: 0.7,
            notch: .band, textShadow: 0, compact: 1)),
        IslandGlassPreset(name: "Black glass", note: "Dark, blurred glass", look: IslandGlassLook(
            type: .frosted, opacity: 0.74, frost: 1, tint: IslandTint.black, rim: 0.22, gloss: 0, shadow: 0.7,
            notch: .none, textShadow: 0, compact: 1)),
        IslandGlassPreset(name: "Smoked", note: "Soft blur, half tint", look: IslandGlassLook(
            type: .smoked, opacity: 0.55, frost: 1, tint: IslandTint.black, rim: 0.22, gloss: 0.06, shadow: 0.6,
            notch: .band, textShadow: 0.2, compact: 1)),
        IslandGlassPreset(name: "Frosted", note: "Heavy blur, light tint", look: IslandGlassLook(
            type: .frosted, opacity: 0.40, frost: 1, tint: IslandTint.black, rim: 0.26, gloss: 0.08, shadow: 0.55,
            notch: .band, textShadow: 0.25, compact: 1)),
        IslandGlassPreset(name: "Tinted window", note: "Sharp, like sunglasses", look: IslandGlassLook(
            type: .tinted, opacity: 0.62, frost: 1, tint: IslandTint.black, rim: 0.18, gloss: 0.04, shadow: 0.6,
            notch: .band, textShadow: 0.3, compact: 1)),
        IslandGlassPreset(name: "Liquid Glass", note: "macOS 26 system glass", look: IslandGlassLook(
            type: .liquid, opacity: 0.30, frost: 1, tint: IslandTint.black, rim: 0.30, gloss: 0.10, shadow: 0.5,
            notch: .fade, textShadow: 0.25, compact: 1)),
        IslandGlassPreset(name: "Liquid Clear", note: "Hoverbird's default", look: IslandGlassLook(
            type: .liquidClear, opacity: 0.30, frost: 1, tint: IslandTint.black, rim: 0.36, gloss: 0.12, shadow: 0.45,
            notch: .fade, textShadow: 0.45, compact: 1)),
        IslandGlassPreset(name: "Midnight", note: "Hoverbird blue-black", look: IslandGlassLook(
            type: .frosted, opacity: 0.58, frost: 1, tint: IslandTint.midnight, rim: 0.30, gloss: 0.08, shadow: 0.6,
            notch: .band, textShadow: 0.2, compact: 1)),
    ]
}
