//
//  IslandBackground.swift
//  Hoverbird
//
//  The "black glass" fill behind the island: a behind-window blur of whatever is
//  under the notch, darkened by an adjustable black tint. The compact pill stays
//  solid black by default so it melts into the camera housing like the iPhone.
//

import Defaults
import SwiftUI

struct IslandBackground: View {
    let isOpen: Bool
    /// The closed notch's height, for the Black header blend.
    var notchHeight: CGFloat = 0
    /// The open island's height when this view is taller than the island (the wings canvas),
    /// so gloss and the notch blend line up with the island's own edges.
    var height: CGFloat? = nil

    @Default(.islandGlassStyle) private var style
    @Default(.islandExpandedOpacity) private var expandedOpacity
    @Default(.islandCompactOpacity) private var compactOpacity
    @Default(.islandBlurStrength) private var blurStrength
    @Default(.islandGlassGloss) private var gloss
    @Default(.islandNotchBlend) private var notchBlend
    @Default(.islandFrost) private var frost
    @Default(.islandTint) private var tintHex

    /// Keeps the blur alive for a moment after closing so the tint can fade
    /// back to black without the un-blurred desktop flashing through.
    @State private var blurAlive = false
    @State private var releaseTask: Task<Void, Never>?

    private var tint: Double {
        Self.tintOpacity(style: style, isOpen: isOpen, expanded: expandedOpacity, compact: compactOpacity)
    }

    private var wantsBlur: Bool {
        Self.drawsBlur(style: style, blur: blurStrength, frost: frost, isOpen: isOpen, compact: compactOpacity)
    }

    /// How dark the tint layer is. Liquid Clear's open island adds the clear glass's own shade, so
    /// the island looks like the Settings preview of it.
    static func tintOpacity(style: IslandGlassStyle, isOpen: Bool, expanded: Double, compact: Double) -> Double {
        switch style {
        case .solid: return 1
        case .liquidGlassClear where isOpen: return 1 - (1 - IslandGlassLook.clearGlassShade) * (1 - expanded)
        default: return isOpen ? expanded : compact
        }
    }

    /// Whether a blur or glass view is drawn under the tint. Liquid Glass always has its glass and
    /// Black glass has its blur when Blur is on and some frost shows; the closed pill only when it
    /// isn't solid. Liquid Clear never does: macOS draws its clear glass as a frosted grey over other
    /// windows, so it is tint, edge and gloss only (and nothing extra runs while the island is closed).
    static func drawsBlur(style: IslandGlassStyle, blur: IslandBlurStrength, frost: Double, isOpen: Bool, compact: Double) -> Bool {
        let glass: Bool
        switch style {
        case .solid, .liquidGlassClear: glass = false
        case .liquidGlass: glass = true
        case .blackGlass: glass = blur != .off && frost > 0.001
        }
        return glass && (isOpen || compact < 0.995)
    }

    /// The tint colour applies to the open glass; the closed pill stays black like the notch.
    private var tintColor: Color { isOpen && style != .solid ? IslandTint.color(tintHex) : .black }

    var body: some View {
        ZStack {
            if blurAlive {
                glassLayer
                    .transition(.identity)
            }
            tintColor.opacity(tint)
            // Only while open: the closed pill draws exactly what it did before these options existed.
            if isOpen && style != .solid {
                IslandGlassFinish(gloss: gloss, blend: notchBlend, notchHeight: notchHeight)
                    .frame(height: height, alignment: .top)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.28), value: tint)
        .animation(.easeInOut(duration: 0.28), value: isOpen)
        .onAppear { blurAlive = wantsBlur }
        .onChange(of: wantsBlur) { _, newValue in
            releaseTask?.cancel()
            if newValue {
                blurAlive = true
            } else {
                releaseTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(650))
                    guard !Task.isCancelled, !wantsBlur else { return }
                    blurAlive = false
                }
            }
        }
    }

    @ViewBuilder
    private var glassLayer: some View {
        if style == .liquidGlass, #available(macOS 26.0, *) {
            Color.clear
                .glassEffect(Glass.regular.tint(.black.opacity(0.35)), in: Rectangle())
        } else {
            IslandBlurView(material: blurStrength.material, alpha: style == .liquidGlass ? 1 : frost)
        }
    }
}

/// Gloss and the notch blend, drawn over the tint while the island is open. Draws nothing at the
/// defaults (no gloss, glass to the top).
struct IslandGlassFinish: View {
    let gloss: Double
    let blend: IslandNotchBlend
    let notchHeight: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            switch blend {
            case .none:
                EmptyView()
            case .fade:
                // Solid under the top of the notch, then soft: 55% by 44 pt, clear by 80 pt.
                VStack(spacing: 0) {
                    Color.black.frame(height: 20)
                    LinearGradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black.opacity(0.55), location: 0.4),
                        .init(color: .black.opacity(0), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                        .frame(height: 60)
                    Spacer(minLength: 0)
                }
            case .band:
                VStack(spacing: 0) {
                    Color.black.frame(height: max(notchHeight, 0))
                    LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 7)
                    Spacer(minLength: 0)
                }
            }
            if gloss > 0.001 {
                // A diagonal sheen from the top left (165°, as in the Glass Lab preview)…
                LinearGradient(stops: [
                    .init(color: .white.opacity(gloss), location: 0),
                    .init(color: .white.opacity(gloss * 0.35), location: 0.30),
                    .init(color: .white.opacity(0), location: 0.55),
                ], startPoint: UnitPoint(x: 0.432, y: -0.414), endPoint: UnitPoint(x: 0.568, y: 1.414))
                // …and light caught along the bottom edge.
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    LinearGradient(colors: [.white.opacity(0), .white.opacity(gloss * 0.7)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 24)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The open island's optional text shadow: a faint dark halo behind labels and icons, so they stay
/// readable when a bright window shows through the glass. Radius 0 (nothing drawn) for solid
/// black, 0%, or the closed island.
struct IslandTextShadow: ViewModifier {
    let isOpen: Bool
    @Default(.islandTextShadow) private var amount
    @Default(.islandGlassStyle) private var style

    func body(content: Content) -> some View {
        let on = isOpen && style != .solid && amount > 0.001
        content.shadow(color: .black.opacity(on ? amount : 0), radius: on ? 2.5 : 0)
    }
}

extension LinearGradient {
    /// The glass rim: clear at the top, `strength` white at the bottom edge, ~45% of it at the sides.
    static func islandRim(_ strength: Double) -> LinearGradient {
        LinearGradient(stops: [
            .init(color: .white.opacity(0.0), location: 0.0),
            .init(color: .white.opacity(strength * 0.4545), location: 0.55),
            .init(color: .white.opacity(strength), location: 1.0),
        ], startPoint: .top, endPoint: .bottom)
    }
}

/// Behind-window blur that never dims when the app is inactive (the island never becomes key).
/// `alpha` below 1 lets sharp detail through (Frost).
struct IslandBlurView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    var alpha: Double = 1

    func makeNSView(context _: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = false
        view.appearance = NSAppearance(named: .darkAqua)
        view.alphaValue = CGFloat(alpha)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context _: Context) {
        if view.material != material { view.material = material }
        if abs(Double(view.alphaValue) - alpha) > 0.001 { view.alphaValue = CGFloat(alpha) }
    }
}

/// A faint specular edge that makes the glass read as a solid object on busy wallpapers.
struct IslandRim<S: Shape>: View {
    let shape: S
    let visible: Bool
    @Default(.islandGlassRim) private var rimEnabled
    @Default(.islandGlassRimStrength) private var rimStrength
    @Default(.islandGlassStyle) private var style

    var body: some View {
        if rimEnabled && style != .solid {
            shape
                .stroke(LinearGradient.islandRim(rimStrength), lineWidth: 1)
                .opacity(visible ? 1 : 0)
                .allowsHitTesting(false)
        }
    }
}
