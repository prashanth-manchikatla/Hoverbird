//
//  IslandSettingsViews.swift
//  Hoverbird
//
//  Settings pages for everything Hoverbird adds.
//

import AVFoundation
import CoreBluetooth
import Defaults
import EventKit
import KeyboardShortcuts
import SwiftUI

private func footnote(_ text: String) -> some View {
    Text(text)
        .foregroundStyle(.secondary)
        .font(.caption)
        .multilineTextAlignment(.leading)
}

// MARK: - Island (look & feel)

struct IslandAppearanceSettings: View {
    @Default(.islandMotionStyle) private var motion
    @Default(.minimumHoverDuration) private var hoverDelay
    @Default(.islandProximityDistance) private var proximityDistance
    @Default(.islandProximityGrow) private var proximityGrow
    @Default(.liveVideoFrame) private var liveVideoFrame
    @Default(.liveVideoFPS) private var liveVideoFPS

    var body: some View {
        // The glass preview and its Apply bar stay pinned at the top; everything else scrolls under them.
        IslandGlassEditor {
            Section {
                Picker("Motion", selection: $motion) {
                    ForEach(IslandMotionStyle.allCases) { Text($0.rawValue).tag($0) }
                }
                Defaults.Toggle("Open on hover", key: .openNotchOnHover)
                LabeledSlider(title: "Hover delay", value: $hoverDelay, range: 0...0.6, step: 0.02, unit: "s")
                Defaults.Toggle("Grow when the pointer comes near", key: .islandProximityGrow)
                if proximityGrow {
                    LabeledSlider(title: "Reach", value: $proximityDistance, range: 30...160, step: 5, unit: "pt")
                }
                Defaults.Toggle("Open instantly when the pointer hits the top edge at the notch", key: .islandTopEdgeOpen)
                Defaults.Toggle("Haptic feedback", key: .enableHaptics)
            } header: {
                Text("Opening & motion")
            } footer: {
                footnote("Fastest way to open: flick the pointer straight up into the notch. Two-finger swipe down on the notch also opens it; swipe up closes it.")
            }

            Section {
                Defaults.Toggle("Play the video itself in the artwork (YouTube, IINA, VLC, QuickTime…)", key: .liveVideoEnabled)
                Picker("Video frame", selection: $liveVideoFrame) {
                    ForEach(LiveVideoFrame.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Video frame rate", selection: $liveVideoFPS) {
                    Text("15 fps (lighter)").tag(15)
                    Text("30 fps").tag(30)
                    Text("60 fps (smoothest)").tag(60)
                }
            } header: {
                Text("Live video")
            } footer: {
                footnote("When a video is playing, the island finds the moving player area in that app's window and plays it live where the thumbnail is. It runs only while the island is open on Home and needs Screen Recording. DRM-protected streams (Netflix, Prime, Apple TV+) appear black — that's macOS protecting them.")
            }

            Section {
                Defaults.Toggle("Show volume & brightness in the island (replaces macOS HUD)", key: .hudReplacement)
                Defaults.Toggle("Inline HUD (inside the pill, iPhone style)", key: .inlineHUD)
                Defaults.Toggle("Track title peek on song change", key: .enableSneakPeek)
                Defaults.Toggle("Show on lock screen — only what's playing, timers and charging", key: .showOnLockScreen)
                Defaults.Toggle("Hide Hoverbird from screenshots & screen sharing", key: .hideFromScreenRecording)
            } header: {
                Text("Island behaviour")
            }
        }
        .navigationTitle("Island")
    }
}

/// A settings page whose header (a preview and its Apply bar, in a bordered card) stays put while
/// the form under it scrolls, so the preview is always next to the control you're changing.
private struct PinnedHeaderForm<Header: View, Content: View>: View {
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content

    var body: some View {
        let card = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(spacing: 0) {
            VStack(spacing: 8) { header }
                .padding(12)
                // Takes the page's width, whatever is inside, so nothing in the header can widen the page.
                .frame(minWidth: 0, maxWidth: .infinity)
                .background(card.fill(Color.primary.opacity(0.045)))
                .overlay(card.strokeBorder(Color.primary.opacity(0.13), lineWidth: 1))
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("settings.pinned-header")
            Divider()
            Form { content }
                .formStyle(.grouped)
        }
    }
}

// MARK: - Top bar

/// Settings › Top bar: every tab and button in the island's top bar, each with an on/off switch.
/// The switches change the preview here (pinned at the top); the island changes when you press Apply.
/// Default turns everything back on.
struct IslandTopBarSettings: View {
    @Default(.islandHiddenTabs) private var savedTabs
    @Default(.islandHiddenHeaderButtons) private var savedButtons
    @Default(.showMirror) private var mirrorOn
    @Default(.boringShelf) private var shelfOn
    @Default(.aiUsageEnabled) private var aiOn
    @State private var tabsDraft: [String]?
    @State private var buttonsDraft: [String]?
    @State private var applied = false

    private var hiddenTabs: [String] { tabsDraft ?? savedTabs }
    private var hiddenButtons: [String] { buttonsDraft ?? savedButtons }
    private var pending: Bool { Set(hiddenTabs) != Set(savedTabs) || Set(hiddenButtons) != Set(savedButtons) }
    /// The switches show Hoverbird's default top bar: every tab and button on.
    private var showsDefault: Bool {
        Set(hiddenTabs) == Set(Defaults.Keys.islandHiddenTabs.defaultValue)
            && Set(hiddenButtons) == Set(Defaults.Keys.islandHiddenHeaderButtons.defaultValue)
    }

    var body: some View {
        PinnedHeaderForm {
            TopBarPreview(tabs: previewTabs, buttons: IslandHeaderItem.visible(hidden: hiddenButtons, mirrorOn: mirrorOn))
            footnote("Switch things off below. The preview changes right away; the island changes when you press Apply.")
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("topbar.note")
            ApplyBar(pending: pending, applied: applied, showsDefault: showsDefault, id: "topbar",
                     useDefault: useDefault, revert: revert, apply: apply)
        } content: {
            IslandTabsSection(hidden: Binding(get: { hiddenTabs }, set: { tabsDraft = $0; applied = false }))
            IslandHeaderButtonsSection(hidden: Binding(get: { hiddenButtons }, set: { buttonsDraft = $0; applied = false }),
                                       mirrorOn: mirrorOn)
        }
        .navigationTitle("Top bar")
    }

    /// The tabs the island would show with the switches as they are now (the same rules as visibleTabs()).
    private var previewTabs: [TabModel] {
        let hidden = Set(hiddenTabs)
        return tabs.filter { tab in
            if tab.view == .shelf && !shelfOn { return false }
            if tab.view == .ai && !aiOn { return false }
            return tab.view == .home || !hidden.contains(tab.id)
        }
    }

    private func apply() {
        Defaults[.islandHiddenTabs] = hiddenTabs
        Defaults[.islandHiddenHeaderButtons] = hiddenButtons
        tabsDraft = nil
        buttonsDraft = nil
        applied = true
        IslandPeek.show()
    }

    private func revert() {
        tabsDraft = nil
        buttonsDraft = nil
        applied = false
    }

    /// Every tab and button back on, in the preview; Apply puts it on the island.
    private func useDefault() {
        tabsDraft = Defaults.Keys.islandHiddenTabs.defaultValue
        buttonsDraft = Defaults.Keys.islandHiddenHeaderButtons.defaultValue
        applied = false
    }
}

/// A small picture of the island's top bar with the switches as they are now: tabs on the left,
/// the notch, then the buttons with Settings last. Drawn wide enough for every icon, then scaled
/// down to fit the page (never up), so it can't push the page wider than its window.
private struct TopBarPreview: View {
    let tabs: [TabModel]
    let buttons: [IslandHeaderItem]

    private static let icon: CGFloat = 16, gap: CGFloat = 7, notchGap: CGFloat = 112, inset: CGFloat = 14, height: CGFloat = 34

    /// Room for the longer side twice over, so the notch stays in the middle like on the island.
    private var canvasWidth: CGFloat {
        func row(_ n: Int) -> CGFloat { n > 0 ? CGFloat(n) * Self.icon + CGFloat(n - 1) * Self.gap : 0 }
        return max(440, 2 * (Self.inset + 8 + max(row(tabs.count), row(buttons.count))) + Self.notchGap)
    }

    var body: some View {
        let width = canvasWidth
        GeometryReader { geo in
            let k = min(1, geo.size.width / width)
            bar(width: width)
                .scaleEffect(k)
                .frame(width: width * k, height: Self.height * k)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Top bar preview: \(tabs.count) tabs, \(buttons.count) buttons")
                .accessibilityIdentifier("topbar.preview")
                .frame(maxWidth: .infinity)
        }
        .aspectRatio(width / Self.height, contentMode: .fit)
        .frame(maxWidth: width)
        .frame(maxWidth: .infinity)
    }

    private func bar(width: CGFloat) -> some View {
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14)
        return ZStack(alignment: .top) {
            shape.fill(Color(white: 0.14))
            HStack(spacing: 0) {
                HStack(spacing: Self.gap) {
                    ForEach(tabs) { tab in Image(systemName: tab.icon).frame(width: Self.icon) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: Self.notchGap)
                HStack(spacing: Self.gap) {
                    ForEach(buttons) { item in Image(systemName: item.icon).frame(width: Self.icon) }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, Self.inset)
            .frame(height: Self.height)
            UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8)
                .fill(Color.black)
                .frame(width: 96, height: 24)
        }
        .frame(width: width, height: Self.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        .font(.system(size: 11.5))
        .foregroundStyle(Color.white.opacity(0.92))
    }
}

/// Default, Revert and Apply for settings that wait for Apply, with a line saying where things stand.
/// Default only fills in Hoverbird's own settings; like any other change, Apply puts them on the island.
private struct ApplyBar: View {
    let pending: Bool
    let applied: Bool
    /// The controls already show Hoverbird's default, so Default has nothing to do.
    let showsDefault: Bool
    let id: String
    let useDefault: () -> Void
    let revert: () -> Void
    let apply: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if pending {
                    Label("Not applied yet", systemImage: "circle.dashed").foregroundStyle(.orange)
                } else if applied {
                    Label("Applied to the island", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Text("Make changes, then press Apply.").foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .truncationMode(.tail)
            // In a narrow page the status line gives way first; the buttons always keep their size.
            .layoutPriority(-1)
            .accessibilityIdentifier("\(id).status")
            Spacer(minLength: 8)
            Button("Default", action: useDefault)
                .disabled(showsDefault)
                .help("Fill in Hoverbird's own settings. Press Apply to put them on the island.")
                .fixedSize()
                .accessibilityIdentifier("\(id).default")
            Button("Revert", action: revert)
                .disabled(!pending)
                .help("Drop the changes you haven't applied.")
                .fixedSize()
                .accessibilityIdentifier("\(id).revert")
            Button("Apply", action: apply)
                .buttonStyle(.borderedProminent)
                .disabled(!pending)
                .fixedSize()
                .accessibilityIdentifier("\(id).apply")
        }
    }
}

/// After Apply: opens the island for a moment so the change shows. It stays open if your pointer
/// is on it or it's pinned.
@MainActor
private enum IslandPeek {
    private static var closeTask: Task<Void, Never>?

    static func show() {
        NotificationCenter.default.post(name: .islandOpenTab, object: BoringViewCoordinator.shared.currentView)
        closeTask?.cancel()
        closeTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, !IslandPinState.shared.pinned, !pointerOnIsland() else { return }
            NotificationCenter.default.post(name: .islandCloseAll, object: nil)
        }
    }

    private static func pointerOnIsland() -> Bool {
        let p = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(p) }) else { return false }
        let island = NSRect(x: screen.frame.midX - openNotchSize.width / 2, y: screen.frame.maxY - openNotchSize.height - 20,
                            width: openNotchSize.width, height: openNotchSize.height + 20)
        return island.contains(p)
    }
}

/// The buttons right of the notch. Settings is always shown, last.
private struct IslandHeaderButtonsSection: View {
    @Binding var hidden: [String]
    let mirrorOn: Bool

    var body: some View {
        Section {
            ForEach(IslandHeaderItem.allCases.filter(\.canHide)) { item in
                Toggle(isOn: Binding(
                    get: { !hidden.contains(item.id) },
                    set: { on in
                        if on { hidden.removeAll { $0 == item.id } } else if !hidden.contains(item.id) { hidden.append(item.id) }
                    })) {
                    Label(item.label, systemImage: item.icon)
                }
                .accessibilityIdentifier("topbar.button.\(item.id)")
            }
        } header: {
            Text("Buttons right of the notch")
        } footer: {
            footnote("Settings is always there, last on the right. Turn off the buttons you don't use and the rest close up with no gaps." + (mirrorOn ? "" : " The camera button also needs the mirror turned on."))
        }
    }
}

/// Settings › Top bar › Tabs: turn off tabs you don't use (the others get more room beside the notch).
private struct IslandTabsSection: View {
    @Binding var hidden: [String]

    var body: some View {
        Section {
            ForEach(tabs.filter { $0.view != .home }) { tab in
                Toggle(isOn: Binding(
                    get: { !hidden.contains(tab.id) },
                    set: { on in
                        if on { hidden.removeAll { $0 == tab.id } } else if !hidden.contains(tab.id) { hidden.append(tab.id) }
                    })) {
                    Label(tab.label, systemImage: tab.icon)
                }
                .accessibilityIdentifier("topbar.tab.\(tab.id)")
            }
        } header: {
            Text("Tabs left of the notch")
        } footer: {
            footnote("Home is always there. Tabs share the space left of the notch, so hiding the ones you don't use gives the rest more room. The Shelf tab also needs the shelf turned on.")
        }
    }
}

// MARK: - Glass (Settings › Island)

/// Every part of the island's glass, with the Glass Lab's names: presets, glass type, opacity,
/// frost, tint, edge highlight, gloss, under the notch, text shadow, compact pill and shadow.
/// The preview and the Apply bar are pinned at the top of the page; `more` (the page's other
/// sections) scrolls under them with the glass controls. Changes show in the preview right away
/// and reach the island when you press Apply; Default fills in Hoverbird's own look.
private struct IslandGlassEditor<More: View>: View {
    @ViewBuilder let more: More

    @Default(.islandGlassStyle) private var style
    @Default(.islandBlurStrength) private var blur
    @Default(.islandExpandedOpacity) private var opacity
    @Default(.islandCompactOpacity) private var compactOpacity
    @Default(.islandFrost) private var frost
    @Default(.islandTint) private var tint
    @Default(.islandGlassRim) private var rimOn
    @Default(.islandGlassRimStrength) private var rimStrength
    @Default(.islandGlassGloss) private var gloss
    @Default(.islandNotchBlend) private var notchBlend
    @Default(.islandTextShadow) private var textShadow
    @Default(.enableShadow) private var shadowOn
    @Default(.islandShadowOpacity) private var shadowOpacity
    @State private var backdrop: GlassPreviewBackdrop = .page
    /// Changes not applied yet; nil when the controls show what the island has.
    @State private var draft: IslandGlassLook?
    @State private var applied = false

    /// What the island shows now.
    private var saved: IslandGlassLook {
        IslandGlassLook(type: IslandGlassType(style: style, blur: blur), opacity: opacity, frost: frost, tint: tint,
                        rim: rimOn ? rimStrength : 0, gloss: gloss, shadow: shadowOn ? shadowOpacity : 0,
                        notch: notchBlend, textShadow: textShadow, compact: compactOpacity)
    }
    /// What the controls and the preview show.
    private var look: IslandGlassLook { draft ?? saved }
    private var pending: Bool { draft.map { !$0.matches(saved) } ?? false }

    var body: some View {
        PinnedHeaderForm {
            GlassPreview(look: look, backdrop: backdrop)
                .frame(height: 150)
            Picker("Behind the island", selection: $backdrop) {
                ForEach(GlassPreviewBackdrop.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 320)
            ApplyBar(pending: pending, applied: applied, showsDefault: look.matches(.appDefault), id: "glass",
                     useDefault: useDefault, revert: revert, apply: apply)
        } content: {
            controls
            more
        }
    }

    private var controls: some View {
        Section {
            GlassPresetGrid(current: look, choose: choose)
            Picker("Glass type", selection: Binding(get: { look.type }, set: { new in
                edit {
                    $0.type = new
                    if new.usesFrost && $0.frost < 0.01 { $0.frost = 1 }
                }
            })) {
                ForEach(IslandGlassType.allCases) { Text($0.rawValue).tag($0) }
            }
            if look.type != .solid {
                LabeledSlider(title: "Opacity", value: binding(\.opacity), range: 0...1, percent: true)
                if look.type.usesFrost {
                    LabeledSlider(title: "Frost", value: binding(\.frost), range: 0...1, percent: true)
                }
                GlassTintPicker(hex: binding(\.tint))
                LabeledSlider(title: "Edge highlight", value: binding(\.rim), range: 0...0.6, percent: true)
                LabeledSlider(title: "Gloss", value: binding(\.gloss), range: 0...0.3, percent: true)
                Picker("Under the notch", selection: binding(\.notch)) {
                    ForEach(IslandNotchBlend.allCases) { Text($0.rawValue).tag($0) }
                }
                LabeledSlider(title: "Text shadow", value: binding(\.textShadow), range: 0...0.6, percent: true)
                LabeledSlider(title: "Compact pill opacity", value: binding(\.compact), range: 0.4...1, percent: true)
            }
            LabeledSlider(title: "Shadow", value: binding(\.shadow), range: 0...1, percent: true)
        } header: {
            Text("Glass")
        } footer: {
            footnote(look.type.detail + " Changes show in the preview right away and reach the island when you press Apply; Default fills in Hoverbird's own look. Opacity is how dark the glass is: 0% is clear, 100% is solid. The compact pill is the closed island; it shows beside the camera while something is playing. Keep it at 100% so it melts into the camera housing, like iPhone.")
        }
    }

    private func edit(_ change: (inout IslandGlassLook) -> Void) {
        var next = look
        change(&next)
        draft = next
        applied = false
    }

    private func binding<Value>(_ path: WritableKeyPath<IslandGlassLook, Value>) -> Binding<Value> {
        Binding(get: { look[keyPath: path] }, set: { value in edit { $0[keyPath: path] = value } })
    }

    /// A preset fills in every setting. Solid black only changes the type and shadow, so your
    /// glass settings come back if you switch to glass again.
    private func choose(_ preset: IslandGlassPreset) {
        if preset.look.type == .solid {
            edit {
                $0.type = .solid
                $0.shadow = preset.look.shadow
            }
        } else {
            draft = preset.look
            applied = false
        }
    }

    private func apply() {
        guard let next = draft else { return }
        next.save()
        draft = nil
        applied = true
        IslandPeek.show()
    }

    private func revert() {
        draft = nil
        applied = false
    }

    /// Hoverbird's own look (the Black glass preset) in the preview; Apply puts it on the island.
    private func useDefault() {
        draft = .appDefault
        applied = false
    }
}

/// The Glass Lab's looks; one click fills in every setting (Apply puts it on the island). The look
/// the controls show is outlined.
private struct GlassPresetGrid: View {
    let current: IslandGlassLook
    let choose: (IslandGlassPreset) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Start from a look")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                ForEach(IslandGlassPreset.all) { preset in
                    let on = preset.look.matches(current)
                    Button { choose(preset) } label: {
                        VStack(spacing: 3) {
                            GlassSwatch(look: preset.look).frame(height: 28)
                            Text(preset.name).font(.caption.weight(.semibold)).lineLimit(1)
                            Text(preset.note).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 9).fill(on ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04)))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(on ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: on ? 1.5 : 1))
                        .contentShape(RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                    .help("\(preset.name): \(preset.note)")
                    .accessibilityIdentifier("glass.preset." + preset.name.lowercased().replacingOccurrences(of: " ", with: "-"))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// A tiny picture of a look: colour stripes behind its blur and tint.
private struct GlassSwatch: View {
    let look: IslandGlassLook

    private var blurRadius: CGFloat {
        switch look.type {
        case .solid, .tinted, .liquidClear: return 0
        case .smoked: return 2.5 * look.frost
        case .frosted: return 4 * look.frost
        case .liquid: return 1.7
        }
    }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                Color(red: 1, green: 0.48, blue: 0.66)
                Color.white
                Color(red: 0.36, green: 0.42, blue: 1)
                Color(red: 1, green: 0.82, blue: 0.48)
                Color(red: 0.09, green: 0.78, blue: 0.75)
            }
            .blur(radius: blurRadius)
            if look.type == .solid {
                Color.black
            } else {
                IslandTint.color(look.tint).opacity(IslandBackground.tintOpacity(
                    style: look.type.stored(keepingBlur: .strong).style, isOpen: true, expanded: look.opacity, compact: look.compact))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(alignment: .bottom) {
            if look.type != .solid && look.rim > 0.004 {
                Rectangle().fill(.white.opacity(min(0.6, look.rim * 1.6))).frame(height: 1).padding(.horizontal, 4)
            }
        }
    }
}

/// Tint: Black, Graphite, Midnight, or any colour from the colour panel.
private struct GlassTintPicker: View {
    @Binding var hex: String

    var body: some View {
        HStack(spacing: 8) {
            Text("Tint")
            Spacer()
            ForEach(IslandTint.named, id: \.hex) { tint in
                let on = IslandTint.normalized(hex) == tint.hex
                Button { hex = tint.hex } label: {
                    Circle().fill(IslandTint.color(tint.hex))
                        .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 1))
                        .frame(width: 18, height: 18)
                        .padding(3)
                        .overlay(Circle().stroke(Color.accentColor, lineWidth: 2).opacity(on ? 1 : 0))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(tint.name)
                .accessibilityLabel(tint.name)
                .accessibilityIdentifier("glass.tint." + tint.name.lowercased())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            ColorPicker("Custom tint", selection: Binding(
                get: { IslandTint.color(hex) },
                set: { if let new = IslandTint.hex(from: $0) { hex = new } }), supportsOpacity: false)
                .labelsHidden()
                .help("Pick any tint colour")
            Text(IslandTint.name(hex) == "Custom" ? (IslandTint.normalized(hex) ?? hex) : IslandTint.name(hex))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(minWidth: 70, alignment: .trailing)
        }
    }
}

private enum GlassPreviewBackdrop: String, CaseIterable, Identifiable {
    case page = "Web page"
    case code = "Code"
    case wallpaper = "Wallpaper"
    var id: String { rawValue }
}

/// The open island at its real proportions over a window, drawn with the current look so every
/// glass setting shows at once. Uses in-window blur and glass; the real island blurs the screen.
/// Liquid Clear is drawn exactly like the island draws it: tint (with its shade), edge and gloss.
private struct GlassPreview: View {
    let look: IslandGlassLook
    let backdrop: GlassPreviewBackdrop
    private static let canvas = CGSize(width: 760, height: 290)

    var body: some View {
        GeometryReader { geo in
            let k = min(geo.size.width / Self.canvas.width, geo.size.height / Self.canvas.height)
            ZStack(alignment: .top) {
                behind
                island
                UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9)
                    .fill(.black)
                    .frame(width: 205, height: 38)
            }
            .frame(width: Self.canvas.width, height: Self.canvas.height, alignment: .top)
            .clipped()
            .scaleEffect(k)
            .frame(width: Self.canvas.width * k, height: Self.canvas.height * k)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement()
        .accessibilityLabel("Preview of the island's glass")
        .accessibilityIdentifier("glass.preview")
    }

    @ViewBuilder private var behind: some View {
        switch backdrop {
        case .page: page
        case .code: code
        case .wallpaper: wallpaper
        }
    }

    private var island: some View {
        let shape = NotchShape(topCornerRadius: cornerRadiusInsets.opened.top, bottomCornerRadius: cornerRadiusInsets.opened.bottom)
        let solid = look.type == .solid
        // The same tint the island draws (Liquid Clear adds its shade).
        let tint = IslandBackground.tintOpacity(style: look.type.stored(keepingBlur: .strong).style, isOpen: true,
                                                expanded: look.opacity, compact: look.compact)
        return ZStack {
            glass
            if solid {
                Color.black
            } else {
                IslandTint.color(look.tint).opacity(tint)
                IslandGlassFinish(gloss: look.gloss, blend: look.notch, notchHeight: 38)
            }
            sampleContent
                .shadow(color: .black.opacity(solid ? 0 : look.textShadow), radius: !solid && look.textShadow > 0.001 ? 2.5 : 0)
        }
        .frame(width: openNotchSize.width, height: openNotchSize.height)
        .clipShape(shape)
        .overlay {
            if !solid && look.rim > 0.004 {
                shape.stroke(LinearGradient.islandRim(look.rim), lineWidth: 1)
            }
        }
        .shadow(color: .black.opacity(look.shadow), radius: look.shadow > 0.004 ? 6 : 0)
    }

    @ViewBuilder private var glass: some View {
        switch look.type {
        case .solid, .tinted, .liquidClear:
            EmptyView()
        case .smoked:
            Rectangle().fill(.thinMaterial).environment(\.colorScheme, .dark).opacity(look.frost)
        case .frosted:
            Rectangle().fill(.regularMaterial).environment(\.colorScheme, .dark).opacity(look.frost)
        case .liquid:
            if #available(macOS 26.0, *) {
                Color.clear.glassEffect(Glass.regular.tint(.black.opacity(0.35)), in: Rectangle())
            } else {
                Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
            }
        }
    }

    private var sampleContent: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 10) {
                    ForEach(["house.fill", "tray", "doc.on.clipboard", "camera.viewfinder", "bell", "timer"], id: \.self) { Image(systemName: $0) }
                }
                Spacer()
                HStack(spacing: 10) {
                    ForEach(["rectangle.split.2x1", "pin.fill", "lock", "cup.and.saucer", "calendar", "wifi"], id: \.self) { name in
                        Image(systemName: name).foregroundStyle(name == "pin.fill" ? Color.orange : Color.white)
                    }
                }
            }
            .font(.system(size: 13))
            .frame(height: 38)
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 13)
                    .fill(LinearGradient(colors: [Color(red: 1, green: 0.42, blue: 0.42), Color(red: 0.71, green: 0.36, blue: 0.96), Color(red: 0.18, green: 0.55, blue: 1)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 90, height: 90)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Glass Horizons").font(.system(size: 15, weight: .semibold))
                    Text("Aurora Fields · Night Drive").font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.62))
                    Capsule().fill(.white.opacity(0.22)).frame(height: 4)
                        .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 120, height: 4) }
                    HStack { Text("1:24"); Spacer(); Text("3:52") }
                        .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
                    HStack(spacing: 30) {
                        Image(systemName: "backward.fill")
                        Image(systemName: "pause.fill").font(.system(size: 20))
                        Image(systemName: "forward.fill")
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 10)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 31)
        .foregroundStyle(.white)
    }

    private var page: some View {
        ZStack(alignment: .topLeading) {
            Color.white
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    ForEach(["Twelve hours on the slowest train", "Inbox (3)", "Adopting Liquid Glass", "Weekend weather"], id: \.self) { title in
                        Text(title).font(.system(size: 12.5)).lineLimit(1)
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.07)))
                    }
                }
                Text("RAIL JOURNEYS · 9 MIN READ").font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Color(red: 0.76, green: 0.25, blue: 0.05))
                Text("Twelve hours on the slowest train in the Alps").font(.custom("Georgia", size: 32).bold())
                Text("The line climbs more than 1,800 metres on steel wheels alone.").font(.custom("Georgia", size: 16))
                HStack(spacing: 0) { Color.pink; Color.blue; Color.yellow; Color.teal; Color.orange }.frame(height: 36)
            }
            .foregroundStyle(.black)
            .padding(.top, 46)
            .padding(.horizontal, 50)
        }
    }

    private static let codeLines = [
        "struct IslandBackground: View {",
        "    let isOpen: Bool",
        "    @Default(.islandGlassStyle) private var style",
        "    @Default(.islandExpandedOpacity) private var opacity",
        "    var body: some View {",
        "        ZStack {",
        "            glassLayer",
        "            tintColor.opacity(tint)",
        "        }",
        "    }",
        "}",
    ]

    private var code: some View {
        ZStack(alignment: .topLeading) {
            Color(red: 0.12, green: 0.12, blue: 0.15)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(Self.codeLines.enumerated()), id: \.offset) { i, line in
                    HStack(spacing: 18) {
                        Text("\(i + 1)").foregroundStyle(Color(white: 0.4)).frame(width: 22, alignment: .trailing)
                        Text(line).foregroundStyle(i % 3 == 0 ? Color(red: 1, green: 0.48, blue: 0.71)
                            : i % 3 == 1 ? Color(red: 0.5, green: 0.82, blue: 1) : Color(white: 0.85))
                    }
                }
            }
            .font(.system(size: 13, design: .monospaced))
            .padding(.top, 44)
            .padding(.leading, 40)
        }
    }

    private var wallpaper: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.11, green: 0.12, blue: 0.29), Color(red: 0.05, green: 0.07, blue: 0.14), Color(red: 0.17, green: 0.07, blue: 0.25)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color(red: 0.36, green: 0.42, blue: 1)).frame(width: 360).blur(radius: 60).offset(x: -220, y: -90)
            Circle().fill(Color(red: 1, green: 0.48, blue: 0.66)).frame(width: 300).blur(radius: 60).offset(x: 240, y: -110)
            Circle().fill(Color(red: 0.09, green: 0.78, blue: 0.75)).frame(width: 340).blur(radius: 70).offset(x: 80, y: 170)
        }
    }
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double? = nil
    var percent = false
    var unit = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(percent ? "\(Int((value * 100).rounded()))%" : String(format: unit == "s" ? "%.2f%@" : "%.0f %@", value, unit))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if let step {
                Slider(value: $value, in: range, step: step)
                    .accessibilityIdentifier("slider.\(title)")
            } else {
                Slider(value: $value, in: range)
                    .accessibilityIdentifier("slider.\(title)")
            }
        }
    }
}

// MARK: - Awake

struct AwakeSettings: View {
    @ObservedObject private var awake = AwakeManager.shared
    @Default(.awakeLowBatteryCutoff) private var cutoff
    @Default(.awakeOnByDefault) private var onByDefault

    var body: some View {
        Form {
            Section {
                HStack {
                    Image(systemName: awake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                        .foregroundStyle(awake.isActive ? .orange : .secondary)
                    Text(awake.isActive ? "Keeping your Mac awake · \(awake.remainingText)" : "Off")
                    Spacer()
                    Button(awake.isActive ? "Turn Off" : "Turn On") { awake.toggle() }
                }
                KeyboardShortcuts.Recorder("Toggle shortcut:", name: .toggleAwake)
            } footer: {
                footnote("In the island: click the cup to toggle, click-and-hold (or right-click) for 15 min … 8 h, “until” a time, or indefinitely.")
            }
            Section {
                Toggle("Turn Awake on by default", isOn: Binding(
                    get: { onByDefault },
                    set: { on in
                        onByDefault = on
                        awake.onByDefaultChanged(on)
                    }))
                    .accessibilityIdentifier("awake.on-by-default")
            } header: {
                Text("On by default")
            } footer: {
                footnote("Awake turns on by itself every time Hoverbird starts — after a restart, when you log in, and after you install a new version — and stays on until you turn it off. Turning this on also starts Awake now. Lid-closed mode is never switched on at start (it needs your password), and on battery it waits until you're above the cut-off below.")
            }
            Section {
                Defaults.Toggle("Keep the display on (not just the Mac)", key: .awakeKeepDisplayOn)
                Defaults.Toggle("Show a brief island when Awake turns on or off", key: .awakeShowPill)
                Defaults.Toggle("Show the cup in the island while Awake is on", key: .awakeShowIndicator)
                Defaults.Toggle("Show the stopwatch next to Awake", key: .awakeShowStopwatch)
            } header: { Text("Behaviour") }
            Section {
                Toggle("Stay awake with the lid closed", isOn: Binding(
                    get: { awake.lidClosedMode },
                    set: { on in Task { await awake.setLidClosedMode(on) } }))
                    .disabled(awake.isChangingLidMode)
                Defaults.Toggle("Turn this on whenever Awake starts", key: .awakeLidClosedDefault)
                LabeledSlider(title: "Stop on battery at", value: Binding(
                    get: { Double(cutoff) }, set: { cutoff = Int($0) }), range: 0...50, step: 5, unit: "%")
            } header: {
                Text("Lid closed")
            } footer: {
                footnote("Lid-closed mode runs `pmset disablesleep` and asks for your administrator password. It is switched back automatically when Awake ends, when the battery hits the cut-off, and when Hoverbird quits. If Hoverbird starts while it's still off (after a crash or an update), Awake carries on with the lid closed and the island asks once: Restore Sleep or Keep It Off. Don't put a running MacBook in a bag.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Awake")
    }
}

// MARK: - Clipboard

struct ClipboardSettings: View {
    @Default(.clipboardIgnoredApps) private var ignoredApps
    @ObservedObject private var clipboard = ClipboardManager.shared

    var body: some View {
        Form {
            Section {
                Defaults.Toggle("Keep clipboard history", key: .clipboardEnabled)
                KeyboardShortcuts.Recorder("Open clipboard:", name: .openClipboard)
                Defaults.Toggle("Press ⌘C twice to open the clipboard", key: .clipboardDoubleCopyOpens)
                Defaults.Toggle("Clicking an item pastes it into the front app", key: .clipboardPasteOnSelect)
                Defaults.Toggle("Flash the island when something is copied", key: .clipboardShowCopyPill)
                Defaults.Toggle("Clean links: remove tracking (utm_, fbclid, si…) when you copy a link", key: .clipboardCleanLinks)
                KeyboardShortcuts.Recorder("Paste as plain text:", name: .pastePlainText)
            } footer: {
                footnote("⌘C ⌘C and paste-on-click need Accessibility. History is stored only on this Mac (Application Support/Hoverbird).")
            }
            Section {
                ForEach(ClipBucket.allCases) { bucket in
                    ClipLimitRow(bucket: bucket,
                                 status: clipboard.limitStatuses.first { $0.bucket == bucket })
                }
            } header: {
                Text("History limits")
            } footer: {
                footnote("Each kind keeps at most this many items. When one is full, every new copy of that kind replaces its oldest item, and a small note at the bottom of the Clipboard section says so: yellow when nearly full (70%), orange when full. Lowering a limit removes the oldest items of that kind right away. Pinned items are always kept and don't count.")
            }
            Section {
                Defaults.Toggle("Ignore passwords and concealed items", key: .clipboardIgnoreConcealed)
                ForEach(ignoredApps, id: \.self) { bundleID in
                    HStack {
                        if let icon = AppIconAsNSImage(for: bundleID) {
                            Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                        }
                        Text(bundleID).font(.callout)
                        Spacer()
                        Button(role: .destructive) { ignoredApps.removeAll { $0 == bundleID } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                Button("Ignore an app…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.application]
                    panel.directoryURL = URL(fileURLWithPath: "/Applications")
                    if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier, !ignoredApps.contains(id) {
                        ignoredApps.append(id)
                    }
                }
            } header: { Text("Privacy") }
            Section {
                Button("Clear history (\(clipboard.items.count) items, keeps pinned)", role: .destructive) {
                    clipboard.clear(keepPinned: true)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Clipboard")
    }
}

/// One kind's limit: type a number or step by 5. Shows how many are saved, coloured like the
/// island's warning line.
private struct ClipLimitRow: View {
    let bucket: ClipBucket
    let status: ClipLimitStatus?
    @State private var value: Int

    init(bucket: ClipBucket, status: ClipLimitStatus?) {
        self.bucket = bucket
        self.status = status
        _value = State(initialValue: bucket.limit)
    }

    var body: some View {
        HStack(spacing: 8) {
            Label(bucket.title, systemImage: bucket.symbol)
            Spacer()
            if let status {
                Text("\(status.count) saved")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(color(status.level))
            }
            TextField("", value: Binding(get: { value }, set: { set($0) }), format: .number)
                .multilineTextAlignment(.trailing)
                .frame(width: 52)
                .accessibilityIdentifier("clipboard.limit.\(bucket.rawValue)")
            Stepper("", value: Binding(get: { value }, set: { set($0) }), in: bucket.range, step: 5)
                .labelsHidden()
        }
        .onReceive(Defaults.publisher(bucket.key, options: []).map(\.newValue).receive(on: RunLoop.main)) { stored in
            value = bucket.clamped(stored)
        }
        .help("Keep at most this many \(bucket.title.lowercased()) items (\(bucket.range.lowerBound)–\(bucket.range.upperBound)). When full, a new one replaces the oldest.")
    }

    private func set(_ new: Int) {
        let clamped = bucket.clamped(new)
        value = clamped
        if Defaults[bucket.key] != clamped { Defaults[bucket.key] = clamped }
    }

    private func color(_ level: ClipLimitStatus.Level) -> Color {
        switch level {
        case .ok: return .secondary
        case .nearlyFull: return .yellow
        case .full: return .orange
        }
    }
}

// MARK: - Capture

struct CaptureSettings: View {
    @Default(.captureSaveFolder) private var folder
    @Default(.recordQuality) private var quality

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("Save to")
                    Spacer()
                    Text((folder as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary)
                    Button("Choose…") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url { folder = url.path }
                    }
                }
                Defaults.Toggle("Copy to clipboard", key: .captureCopyToClipboard)
                Defaults.Toggle("Add to the Shelf", key: .captureAddToShelf)
                Defaults.Toggle("Play shutter sound", key: .capturePlaySound)
            } header: { Text("Screenshots & recordings") }
            Section {
                Picker("Frame rate", selection: $quality) {
                    ForEach(RecordingQuality.allCases) { Text($0.rawValue).tag($0) }
                }
                Defaults.Toggle("Record system audio", key: .recordSystemAudio)
                Defaults.Toggle("Record microphone", key: .recordMicrophone)
                Defaults.Toggle("Show clicks", key: .recordShowClicks)
                Defaults.Toggle("3-2-1 countdown", key: .recordCountdown)
            } header: {
                Text("Screen recording")
            } footer: {
                footnote("While recording, the island shows a red dot and timer — click the timer to stop. Recordings are HEVC .mov files; Hoverbird itself is kept out of the video.")
            }
            Section {
                KeyboardShortcuts.Recorder("Screenshot selection:", name: .screenshotSelection)
                KeyboardShortcuts.Recorder("Screenshot full screen:", name: .screenshotFullScreen)
                KeyboardShortcuts.Recorder("Record selection:", name: .recordSelection)
                KeyboardShortcuts.Recorder("Start/stop full-screen recording:", name: .toggleScreenRecording)
                KeyboardShortcuts.Recorder("Copy text from the screen:", name: .copyTextFromScreen)
                KeyboardShortcuts.Recorder("Pick a colour from the screen:", name: .pickColorFromScreen)
            } header: { Text("Shortcuts") }
        }
        .formStyle(.grouped)
        .navigationTitle("Capture")
    }
}

// MARK: - iPhone & notifications

struct IPhoneNotificationSettings: View {
    @ObservedObject private var mirror = NotificationMirror.shared
    @ObservedObject private var live = IPhoneLiveActivityMirror.shared
    @ObservedObject private var orders = OrderTracker.shared
    @Default(.notificationBannerSeconds) private var bannerSeconds
    @Default(.mutedNotificationApps) private var mutedApps
    @Default(.orderTrackingExtraKeywords) private var extraKeywords
    @Default(.orderArrivalAlertEnabled) private var arrivalAlert
    @Default(.orderArrivalAlertMinutes) private var arrivalMinutes
    @Default(.keepAppsOpenForNotifications) private var keepOpen
    @State private var newMuted = ""
    @State private var newKeyword = ""
    @State private var diagnosticsURL: URL?

    var body: some View {
        Form {
            Section {
                PermissionRow(title: "Accessibility", granted: AXIsProcessTrusted(),
                              detail: "Required to read notifications and menu-bar Live Activities.") {
                    XPCHelperClient.shared.requestAccessibilityAuthorization()
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
            } footer: {
                footnote("On your iPhone: keep iPhone Mirroring set up. On this Mac: System Settings › Notifications › “Allow notifications from iPhone”, and Control Center › “Live Activities from iPhone” (menu bar). Hoverbird mirrors both into the island.")
            }
            Section {
                Defaults.Toggle("Show Live Activities from iPhone in the island", key: .iPhoneLiveActivitiesEnabled)
                if !live.activities.isEmpty {
                    ForEach(live.activities) { activity in
                        Label("\(activity.appName ?? "iPhone") — \(activity.title)", systemImage: "iphone.gen3")
                    }
                }
                Defaults.Toggle("Track orders, deliveries & rides from notifications and Live Activities", key: .orderTrackingEnabled)
                Defaults.Toggle("Show each order update (preparing, picked up, out for delivery…)", key: .orderStepAlerts)
                Defaults.Toggle("Alert me before a delivery or ride arrives", key: .orderArrivalAlertEnabled)
                if arrivalAlert {
                    Stepper("Alert \(arrivalMinutes) min before", value: $arrivalMinutes, in: 1...30)
                    Defaults.Toggle("Play a sound with the alert", key: .orderArrivalAlertSound)
                }
                ForEach(orders.orders) { order in
                    Label("\(order.appName): \(order.shownStep.label(kind: order.kind, appName: order.appName))",
                          systemImage: order.shownStep.symbol(kind: order.kind))
                }
                HStack {
                    TextField("Extra keyword or app to treat as an order", text: $newKeyword)
                    Button("Add") {
                        let k = newKeyword.trimmingCharacters(in: .whitespaces)
                        if !k.isEmpty, !extraKeywords.contains(k) { extraKeywords.append(k) }
                        newKeyword = ""
                    }
                }
                if !extraKeywords.isEmpty {
                    Text(extraKeywords.joined(separator: ", ")).foregroundStyle(.secondary).font(.callout)
                    Button("Clear extra keywords") { extraKeywords = [] }
                }
            } header: {
                Text("iPhone Live Activities & orders")
            } footer: {
                footnote("Swiggy, Zomato, Blinkit, Zepto, Instamart, BigBasket, Uber, Ola, Rapido, Amazon, Flipkart, DoorDash, Uber Eats and many more are recognised automatically, with stage and live ETA.")
            }
            Section {
                Defaults.Toggle("Mirror notifications into the island", key: .mirrorNotifications)
                Defaults.Toggle("Only show notifications from iPhone (and orders)", key: .notificationsOnlyFromIPhone)
                LabeledSlider(title: "Banner duration", value: $bannerSeconds, range: 2...12, step: 1, unit: "s")
                HStack {
                    TextField("Mute an app (exact name)", text: $newMuted)
                    Button("Mute") {
                        let k = newMuted.trimmingCharacters(in: .whitespaces)
                        if !k.isEmpty, !mutedApps.contains(k) { mutedApps.append(k) }
                        newMuted = ""
                    }
                }
                ForEach(mutedApps, id: \.self) { app in
                    HStack {
                        Text(app)
                        Spacer()
                        Button { mutedApps.removeAll { $0 == app } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                Text(mirror.isActive ? "Listening for notifications ✓" : "Not listening (Accessibility off or mirroring disabled)")
                    .foregroundStyle(mirror.isActive ? .green : .secondary)
                    .font(.callout)
            } header: { Text("Notifications") }
            Section {
                ForEach(NotificationKeepAlive.installed) { app in
                    Toggle("Keep \(app.name) open for its messages", isOn: Binding(
                        get: { keepOpen.contains(app.bundleID) },
                        set: { NotificationKeepAlive.shared.setKeptOpen(app.bundleID, $0) }))
                }
                if NotificationKeepAlive.installed.isEmpty {
                    Text("No supported chat app (Slack, Teams, WhatsApp, Discord, Telegram, Signal, Messenger) is installed on this Mac.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } header: {
                Text("Chat apps")
            } footer: {
                footnote("When an app is on both your iPhone and this Mac, macOS shows its notifications only from the Mac app — so while Slack for Mac is closed, no Slack message reaches this Mac, not even the ones your iPhone gets. Hoverbird keeps the apps you pick running in the background, hidden, so their messages show in the island like your other notifications.")
            }
            Section {
                Button("Export diagnostics…") {
                    live.refresh()
                    let url = live.exportDiagnostics()
                    diagnosticsURL = url
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                if let diagnosticsURL {
                    Text("Saved to \((diagnosticsURL.path as NSString).abbreviatingWithTildeInPath)").font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Troubleshooting")
            } footer: {
                footnote("Run this while a Live Activity (e.g. an iPhone timer or a food order) is showing in the menu bar. The file lists what macOS exposes so recognition can be tuned. It stays on this Mac.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("iPhone & Notifications")
    }
}

// MARK: - Live activities (timer, calendar, devices)

struct LiveActivitySettings: View {
    @Default(.calendarUpcomingLeadMinutes) private var lead

    var body: some View {
        Form {
            Section {
                KeyboardShortcuts.Recorder("Open Notifications:", name: .openLiveTab)
                Defaults.Toggle("Play a sound when a timer ends", key: .timerPlaySound)
            } header: { Text("Timer & stopwatch") }
            Section {
                Defaults.Toggle("Show the next meeting as a Live Activity", key: .calendarUpcomingActivity)
                Defaults.Toggle("Alert me before a meeting starts and when it starts", key: .calendarMeetingAlerts)
                LabeledSlider(title: "Show it before the start", value: Binding(
                    get: { Double(lead) }, set: { lead = Int($0) }), range: 1...30, step: 1, unit: "min")
            } header: {
                Text("Calendar")
            } footer: {
                footnote("The alert has a one-click Join button for Zoom, Google Meet, Teams, Webex and FaceTime links. Hoverbird shows the calendars of the macOS Calendar app — add Google or Outlook accounts in System Settings › Internet Accounts.")
            }
            Section {
                Defaults.Toggle("AirPods & Bluetooth devices connecting (with battery)", key: .showBluetoothIsland)
                Defaults.Toggle("Audio output changes", key: .showAudioOutputIsland)
                Defaults.Toggle("Charging & battery", key: .showPowerStatusNotifications)
            } header: { Text("Device islands") }
        }
        .formStyle(.grouped)
        .navigationTitle("Live Activities")
    }
}

// MARK: - Permissions overview

struct PermissionsSettings: View {
    @State private var refresh = UUID()

    var body: some View {
        Form {
            Section {
                PermissionRow(title: "Accessibility", granted: AXIsProcessTrusted(),
                              detail: "Notifications, iPhone Live Activities, HUD, ⌘C ⌘C, paste") {
                    XPCHelperClient.shared.requestAccessibilityAuthorization()
                    open("Privacy_Accessibility")
                }
                PermissionRow(title: "Screen Recording", granted: ScreenCapturePermission.isGranted,
                              detail: "Screenshots and screen recordings") {
                    _ = CGRequestScreenCaptureAccess()
                    open("Privacy_ScreenCapture")
                }
                PermissionRow(title: "Calendars", granted: Self.calendarGranted,
                              detail: "Agenda and next-meeting Live Activity") {
                    Task {
                        _ = try? await EKEventStore().requestFullAccessToEvents()
                        refresh = UUID()
                    }
                }
                PermissionRow(title: "Camera", granted: AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
                              detail: "Mirror") {
                    AVCaptureDevice.requestAccess(for: .video) { _ in }
                }
                PermissionRow(title: "Bluetooth", granted: CBManager.authorization == .allowedAlways,
                              detail: "AirPods connect island") {
                    open("Privacy_Bluetooth")
                }
            } footer: {
                footnote("After allowing Accessibility or Screen Recording, macOS may ask you to quit and reopen Hoverbird. Use the menu bar icon › Restart Hoverbird.")
            }
            .id(refresh)
            Section {
                Button("Refresh") { refresh = UUID() }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Permissions")
    }

    private static var calendarGranted: Bool {
        EventKitAccess.hasFullAccessToEvents
    }

    private func open(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct PermissionRow: View {
    let title: String
    let granted: Bool
    let detail: String
    let action: () -> Void

    var body: some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundStyle(granted ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted {
                Button("Allow…", action: action)
            }
        }
    }
}
