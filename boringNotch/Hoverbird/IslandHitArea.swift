//
//  IslandHitArea.swift
//  Hoverbird
//
//  Clicks on the open island always land on the island.
//
//  macOS hands a click on a borderless, non-opaque window to that window only where it drew a pixel
//  that counts: alpha above 0, in a view SwiftUI hit-tests. A view marked `.allowsHitTesting(false)`
//  doesn't count, however opaque it looks (macOS 26; measured with SLSFindWindowAndOwner). The open
//  island's glass is drawn by such views (IslandWingsLayer, IslandGlassFinish), so only its icons,
//  text and cards took clicks; a click on the glass between them — e.g. on the Home tab but off the
//  house glyph — fell through to the window below. Under the top bar that is the active app's menu
//  bar, so VS Code's Help menu (right under Home) opened, drawn over the island. The same happened,
//  for a moment, wherever the glass hadn't spread yet while the island opened.
//
//  While the island is open, an invisible fill (1% black) in the island's own outline makes every
//  point of it the island's, from the first frame of the opening. It is deliberately hit-testable
//  (that's what makes macOS count it); it sits under the island's content, which takes every tap
//  first, so it never steals one. It goes the moment the island closes, so around the closed pill,
//  clicks reach the menu bar and the apps below exactly as before, and nothing outside the island's
//  outline ever takes a click.
//

import SwiftUI

struct IslandHitArea: View {
    /// The open island's height (it is as wide as the island window).
    let height: CGFloat
    /// Settings › "Corner radius scaling": the open island's corners, as ContentView clips them.
    var cornerRadiusScaling: Bool = true

    /// macOS counts any alpha above 0 as "the window is here" (1/255 is enough); 1% stays invisible.
    static let alpha: Double = 0.01

    /// The open island's outline: the shape ContentView clips the open island to.
    static func shape(cornerRadiusScaling: Bool) -> NotchShape {
        NotchShape(
            topCornerRadius: cornerRadiusScaling ? cornerRadiusInsets.opened.top : cornerRadiusInsets.closed.top,
            bottomCornerRadius: cornerRadiusScaling ? cornerRadiusInsets.opened.bottom : cornerRadiusInsets.closed.bottom
        )
    }

    /// The area that takes clicks, in island coordinates (origin = the open island's top left).
    static func path(height: CGFloat, cornerRadiusScaling: Bool) -> Path {
        shape(cornerRadiusScaling: cornerRadiusScaling)
            .path(in: CGRect(x: 0, y: 0, width: openNotchSize.width, height: height))
    }

    var body: some View {
        Self.shape(cornerRadiusScaling: cornerRadiusScaling)
            .fill(Color.black.opacity(Self.alpha))
            .frame(width: openNotchSize.width, height: height)
            // Never add .allowsHitTesting(false) here: macOS would stop counting these pixels and
            // clicks would fall through again. The island's content above it takes the taps.
            .accessibilityHidden(true)
    }
}
