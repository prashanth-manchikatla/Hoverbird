//
//  CinemaPiP.swift
//  Hoverbird
//
//  A small floating mini player for the Theater, like the iPhone's — or Apple TV's. When you leave
//  the full-screen Theater (an OTT film — never YouTube, which never uses the Theater), the SAME
//  video keeps playing in a small window that floats over everything and follows you between
//  Spaces. It is an exact mirror of the full screen, not a second copy of the streaming site: the
//  web view keeps rendering at the Theater's full size and is only scaled down to fit, so you see
//  precisely what the full screen showed — the film, with its picture mode — shrunk, never the
//  site's mobile layout or browse rows. Its own light controls float on top — play/pause, 10 s back
//  and forward, a progress line, expand and close — and the page underneath gets no clicks, so the
//  streaming site's own chrome never appears. Drag it anywhere, tuck it off any edge (a sliver
//  stays, to pull it back), or close it — closing only the floating window, while the film carries
//  on where you were watching it.
//
//  The one web view moves between the full Theater and this window, so playback never stops; the
//  overlay runs playback commands on the page's video.
//

import AppKit
import WebKit

/// The mini player's window. It reuses the island's window class for the non-activating floating
/// utility/HUD panel recipe (clear background, level mainMenu+3, hide-from-screen-recording), but it
/// does NOT keep that class's `.canJoinAllSpaces`: that behavior draws the window on EVERY Space, so
/// a three-finger Space swipe slides it along with the Space — the exact bug. Instead CinemaMiniSpace
/// delegates this window to its own SkyLight overlay space (absolute level 50), which pins it to the
/// SCREEN across Spaces like macOS's native Picture-in-Picture while staying below the lock screen
/// (300) and password dialog (200). We also never turn on BoringNotchSkyLightWindow's own SkyLight
/// delegation (its shared space sits at level 400, above the lock screen — a film must never go there).
final class TheaterPiPWindow: BoringNotchSkyLightWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// A movie with a clickable web view must never be delegated onto the lock-screen SkyLight
    /// space. We don't call this, but overriding it to nothing makes that impossible even if some
    /// future code starts delegating every BoringNotchSkyLightWindow.
    override func enableSkyLight() {}

    override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
        // Replace the inherited [.fullScreenAuxiliary, .stationary, .canJoinAllSpaces, .ignoresCycle]
        // with the same set MINUS .canJoinAllSpaces, so AppKit stops drawing the window on every Space
        // (and stops fighting CinemaMiniSpace's own-space delegation). .fullScreenAuxiliary still lets
        // it float over full-screen apps; CinemaMiniSpace does the actual screen-pinning.
        collectionBehavior = [.fullScreenAuxiliary, .stationary, .ignoresCycle]
        // The player's corners are rounded, and macOS passes clicks on fully transparent pixels
        // through to the app underneath — so the corners couldn't be grabbed to resize. A 1 % black
        // background (invisible) keeps the whole rectangle clickable, rounded corners included.
        backgroundColor = NSColor.black.withAlphaComponent(0.01)
    }
}

/// Holds the Theater's web view at its FULL size and scales the whole thing down to fit — so the
/// streaming site still believes it's full-screen (it renders the film exactly as the Theater did,
/// desktop layout and all) while we show it small. Scaling the layer, not resizing the view, is
/// what makes the mini player a true mirror instead of the site's small-window (browse) layout.
final class ScaledVideoHost: NSView {
    private weak var content: NSView?
    private var fullSize: NSSize = .zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Put the web view in at its full Theater size; `layout` scales it to fit this host.
    func setContent(_ view: NSView, fullSize: NSSize) {
        self.content = view
        self.fullSize = fullSize
        view.autoresizingMask = []
        addSubview(view)
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    override func layout() {
        super.layout()
        // Nothing to place until BOTH sizes are real. The web view is embedded before the mini player's
        // first layout pass, so this runs once while the host is still 0×0: scaling to a 0×0 box divides
        // 0 by 0, and AppKit traps on the NaN frame ("Invalid view geometry: x is NaN") — the crash that
        // took the whole app down when a three-finger swipe minimised the Theater. The real layout
        // follows as soon as the container gives the host its size.
        guard let content, fullSize.width > 1, fullSize.height > 1, bounds.width > 1, bounds.height > 1 else { return }
        // FILL: scale so the picture covers the whole window — no black bars — and let masksToBounds
        // crop whatever spills past the edges. max() fills; min() would letterbox. The sublayerTransform
        // scales about the host layer's ORIGIN, not its centre (verified by off-screen render), so to
        // keep the crop centred we place the full-size view at (offset / scale): after scaling, its
        // rendered rect lands exactly at `offset`, so the overflow is trimmed equally on both sides.
        // When the window matches the film's shape (the default), offset is 0 and nothing is cropped —
        // still an exact mirror.
        let scale = max(bounds.width / fullSize.width, bounds.height / fullSize.height)
        guard scale.isFinite, scale > 0 else { return }
        let offsetX = (bounds.width - scale * fullSize.width) / 2
        let offsetY = (bounds.height - scale * fullSize.height) / 2
        content.frame = NSRect(x: offsetX / scale, y: offsetY / scale, width: fullSize.width, height: fullSize.height)
        layer?.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
    }

    /// The web view never takes the mouse (its own site chrome stays hidden); the container above
    /// handles drag and the overlay buttons.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Lets the mini player show its resize arrows while ANOTHER app is in front. macOS normally shows
/// only the frontmost app's cursor and quietly ignores everyone else's, and the mini usually floats
/// over some other app, so its arrows never appeared. SkyLight's per-connection
/// "SetsCursorInBackground" property lifts that. It's switched on only for the instant of each set
/// and straight back off: the cursor stays as set (verified on macOS 26.6), and nothing else in
/// Hoverbird can ever change your cursor from the background. Leaving the player hands the cursor
/// back to the app underneath by itself. Reached by dlsym like the other SkyLight calls here: if a
/// future macOS drops it, the arrows just show only while Hoverbird is in front, as before.
@MainActor
private enum MiniCursor {
    private typealias F_MainConn = @convention(c) () -> Int32
    private typealias F_SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32

    private static let allowInBackground: ((Bool) -> Void)? = {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW),
              let mainConn = dlsym(lib, "SLSMainConnectionID"),
              let setProperty = dlsym(lib, "SLSSetConnectionProperty") else { return nil }
        let cid = unsafeBitCast(mainConn, to: F_MainConn.self)()
        let set = unsafeBitCast(setProperty, to: F_SetProperty.self)
        return { on in _ = set(cid, cid, "SetsCursorInBackground" as CFString, on ? kCFBooleanTrue : kCFBooleanFalse) }
    }()

    static func show(_ cursor: NSCursor) {
        allowInBackground?(true)
        cursor.set()
        allowInBackground?(false)
    }
}

/// The floating mini player: the scaled web view at the back, a light control overlay on top, and
/// the window gestures (drag to move, shove past an edge to tuck, hover to show the controls).
final class TheaterPiPContainer: NSView {
    var onExpand: (() -> Void)?
    var onClose: (() -> Void)?
    var onPlayPause: (() -> Void)?
    var onSeek: ((Double) -> Void)?
    var onMute: (() -> Void)?
    /// After the player has moved or resized (a drag, a resize, a tuck, a peek): moving a window
    /// makes macOS put it on the current Space, so the Theater pins it back to the screen.
    var onMoved: (() -> Void)?

    enum Edge { case left, right, top, bottom }

    let videoHost = ScaledVideoHost(frame: .zero)
    private let overlay = NSView()
    private let scrim = CAGradientLayer()
    private let expandButton = PiPButton(symbol: "arrow.up.left.and.arrow.down.right", size: 26)
    private let closeButton = PiPButton(symbol: "xmark", size: 26)
    private let muteButton = PiPButton(symbol: "speaker.wave.2.fill", size: 26)
    private let rewindButton = PiPButton(symbol: "gobackward.10", size: 34)
    private let playButton = PiPButton(symbol: "pause.fill", size: 44)
    private let forwardButton = PiPButton(symbol: "goforward.10", size: 34)
    private let progressTrack = NSView()
    private let progressFill = NSView()
    private let elapsedLabel = NSTextField(labelWithString: "")
    private let durationLabel = NSTextField(labelWithString: "")
    private var buttons: [PiPButton] { [expandButton, closeButton, muteButton, rewindButton, playButton, forwardButton] }

    private var dragStartMouse = NSPoint.zero
    private var dragStartOrigin = NSPoint.zero
    private var didDrag = false
    private var tuckedEdge: Edge?
    private var peeking = false
    private var controlsVisible = false
    private var hideWork: DispatchWorkItem?
    private var pointerInside = false
    private var progress: CGFloat = 0
    /// Which edge(s) a resize drag grabbed (empty = a move/drag, not a resize).
    private var resizeEdges: Set<Edge> = []
    private var resizeStartFrame = NSRect.zero
    /// How close to an edge the pointer must be to start a resize instead of a move.
    private let resizeMargin: CGFloat = 12
    /// Corners are grabbed from a bigger square (the rounded corner itself is part of it), so they're
    /// easy to hit; the corner buttons still take their own clicks.
    private let cornerGrab: CGFloat = 20
    /// The mini never shrinks below this (controls still fit).
    private let minSize = NSSize(width: 220, height: 130)
    /// The mute icon shows your tap at once; the page's answer (a second later) takes over after this.
    private var muted = false
    private var muteShownUntil = Date.distantPast

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        // Rounder corners, closer to macOS's own Picture-in-Picture (a continuous "squircle" curve,
        // not a tight radius). The container clips its children (masksToBounds), so the scaled video,
        // the hairline border and the window's shadow all follow this shape.
        layer?.cornerRadius = 24
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor

        // Sized from the start (not only at the first layout pass), so the web view embedded right
        // after this is scaled to the real window at once — never laid out into a 0×0 box.
        videoHost.frame = bounds
        videoHost.autoresizingMask = [.width, .height]
        addSubview(videoHost)

        overlay.wantsLayer = true
        overlay.alphaValue = 0
        scrim.colors = [NSColor.black.withAlphaComponent(0.45).cgColor, NSColor.clear.cgColor,
                        NSColor.clear.cgColor, NSColor.black.withAlphaComponent(0.5).cgColor]
        scrim.locations = [0, 0.28, 0.7, 1]
        overlay.layer?.addSublayer(scrim)
        addSubview(overlay)

        expandButton.onClick = { [weak self] in self?.onExpand?() }
        closeButton.onClick = { [weak self] in self?.onClose?() }
        playButton.onClick = { [weak self] in self?.onPlayPause?(); self?.showControls() }
        rewindButton.onClick = { [weak self] in self?.onSeek?(-10); self?.showControls() }
        forwardButton.onClick = { [weak self] in self?.onSeek?(10); self?.showControls() }
        muteButton.onClick = { [weak self] in
            guard let self else { return }
            self.onMute?()
            // Flip the icon now, not on the next once-a-second page check — otherwise a tap looks like
            // it did nothing and a second tap undoes the first. The page's real state takes over again
            // shortly after (a check already on its way can't flip it back meanwhile).
            self.muted.toggle()
            self.muteShownUntil = Date().addingTimeInterval(1.5)
            self.muteButton.setSymbol(self.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
            self.showControls()
        }
        for button in buttons { overlay.addSubview(button) }

        progressTrack.wantsLayer = true
        progressTrack.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.22).cgColor
        progressTrack.layer?.cornerRadius = 1.5
        progressFill.wantsLayer = true
        progressFill.layer?.backgroundColor = NSColor.white.cgColor
        progressFill.layer?.cornerRadius = 1.5
        progressTrack.addSubview(progressFill)
        overlay.addSubview(progressTrack)

        // Elapsed (left) and total duration (right), flanking the progress line. Monospaced digits so
        // the numbers don't jiggle as they tick; a soft shadow keeps them legible over a bright frame.
        for label in [elapsedLabel, durationLabel] {
            label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
            label.textColor = .white
            label.shadow = {
                let s = NSShadow(); s.shadowColor = NSColor.black.withAlphaComponent(0.6)
                s.shadowBlurRadius = 2; s.shadowOffset = NSSize(width: 0, height: -1); return s
            }()
            overlay.addSubview(label)
        }
        elapsedLabel.alignment = .left
        durationLabel.alignment = .right
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Puts the live web view in at its full Theater size (it is scaled to fit, never re-laid-out),
    /// behind the controls.
    func embed(_ webView: NSView, fullSize: NSSize) {
        videoHost.setContent(webView, fullSize: fullSize)
    }

    override func layout() {
        super.layout()
        videoHost.frame = bounds
        overlay.frame = bounds
        scrim.frame = bounds
        let cx = bounds.midX, cy = bounds.midY
        playButton.frame = NSRect(x: cx - 22, y: cy - 22, width: 44, height: 44)
        rewindButton.frame = NSRect(x: cx - 22 - 16 - 34, y: cy - 17, width: 34, height: 34)
        forwardButton.frame = NSRect(x: cx + 22 + 16, y: cy - 17, width: 34, height: 34)
        closeButton.frame = NSRect(x: bounds.maxX - 26 - 8, y: bounds.maxY - 26 - 8, width: 26, height: 26)
        muteButton.frame = NSRect(x: bounds.maxX - 26 - 8 - 26 - 8, y: bounds.maxY - 26 - 8, width: 26, height: 26)
        expandButton.frame = NSRect(x: 8, y: bounds.maxY - 26 - 8, width: 26, height: 26)
        let inset: CGFloat = 10
        // Times sit just above the progress line, one at each end.
        let labelW: CGFloat = 96, labelH: CGFloat = 14
        elapsedLabel.frame = NSRect(x: inset, y: 16, width: labelW, height: labelH)
        durationLabel.frame = NSRect(x: bounds.maxX - inset - labelW, y: 16, width: labelW, height: labelH)
        progressTrack.frame = NSRect(x: inset, y: 9, width: bounds.width - inset * 2, height: 3)
        layoutProgress()
    }

    private func layoutProgress() {
        progressFill.frame = NSRect(x: 0, y: 0, width: max(0, min(1, progress)) * progressTrack.bounds.width, height: progressTrack.bounds.height)
    }

    /// Called about once a second by the Theater with the page's playback state.
    func update(playing: Bool, muted: Bool, position: Double, duration: Double) {
        playButton.setSymbol(playing ? "pause.fill" : "play.fill")
        if Date() >= muteShownUntil {
            self.muted = muted
            muteButton.setSymbol(muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
        }
        progress = duration > 0 ? CGFloat(position / duration) : 0
        layoutProgress()
        elapsedLabel.stringValue = Self.clock(position)
        durationLabel.stringValue = duration > 0 ? Self.clock(duration) : ""
    }

    /// m:ss, or h:mm:ss once past an hour.
    private static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "" }
        let s = Int(seconds.rounded())
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    // MARK: Showing the controls

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        pointerInside = true
        showControls()
        if tuckedEdge != nil { peek(true) }
        updateCursor(at: convert(event.locationInWindow, from: nil))
        // When the pointer crosses into a window of an app that isn't in front, macOS puts up its own
        // plain arrow a moment AFTER telling us, so coming straight onto an edge ended on that arrow
        // (a late cursor from the app you came from can land the same way). Set ours again just after.
        cursorAgainSoon()
    }

    override func mouseMoved(with event: NSEvent) {
        showControls()
        updateCursor(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        pointerInside = false
        cursorAgain.forEach { $0.cancel() }
        scheduleHide(after: 0.1)
        if tuckedEdge != nil { peek(false) }
        // Only matters while Hoverbird is in front: otherwise the app underneath already has its own
        // cursor back.
        if let shown = shownCursor, shown !== NSCursor.arrow { NSCursor.arrow.set() }
        shownCursor = nil
    }

    /// The mini player's cursor, whichever app is in front: resize arrows on its edges and corners, a
    /// pointing hand over its buttons, the plain arrow over the picture (and anywhere while tucked,
    /// when the sliver only moves). Cursor rects only work while the mini is the key window, and macOS
    /// normally shows only the FRONTMOST app's cursor, so while you were in another app (the usual
    /// case: the mini floats over it) the arrows never appeared and a click meant to resize looked like
    /// a tap on the picture. MiniCursor sets it from the background too. Once the pointer leaves the
    /// player, the app underneath shows its own cursor again by itself.
    private var shownCursor: NSCursor?
    private func updateCursor(at point: NSPoint) {
        guard bounds.contains(point) else { return }
        let cursor: NSCursor
        if overButton(point) {
            cursor = .pointingHand
        } else {
            cursor = Self.cursor(for: tuckedEdge == nil ? resizeZone(for: point) : []) ?? .arrow
        }
        MiniCursor.show(cursor)
        shownCursor = cursor
    }

    private var cursorAgain: [DispatchWorkItem] = []
    /// Sets the cursor again for where the pointer is now, a beat later: after the pointer came in,
    /// or after the player moved under a pointer that stayed still.
    private func cursorAgainSoon() {
        cursorAgain.forEach { $0.cancel() }
        cursorAgain = [0.08, 0.3].map { delay in
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.pointerInside, let window = self.window else { return }
                self.updateCursor(at: self.convert(window.mouseLocationOutsideOfEventStream, from: nil))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return work
        }
    }

    private func overButton(_ point: NSPoint) -> Bool {
        let inOverlay = convert(point, to: overlay)
        return buttons.contains { $0.frame.contains(inOverlay) }
    }

    /// Controls stay up the whole time the pointer is over the mini player (so Close and Expand are
    /// always there to click); they fade only once the pointer leaves.
    private func showControls() {
        hideWork?.cancel()
        guard !controlsVisible else { return }
        controlsVisible = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            overlay.animator().alphaValue = 1
        }
    }

    private func scheduleHide(after delay: Double) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.pointerInside else { return }
            self.controlsVisible = false
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.3
                self.overlay.animator().alphaValue = 0
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: Drag to move, shove to tuck, click a control

    /// The overlay buttons always take their own click (a single click, even mid-fade — so Close
    /// never misses); everything else is the drag / show-controls handle, so the web view never
    /// gets the mouse and the streaming site's own chrome stays hidden.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let inOverlay = convert(point, to: overlay)
        for button in buttons where button.frame.contains(inOverlay) { return button }
        return self
    }

    /// Which edges the pointer is close enough to grab for a resize: a corner square (both edges of
    /// the pair), else a thin band along one edge. Empty = move.
    private func resizeZone(for p: NSPoint) -> Set<Edge> {
        let w = bounds.width, h = bounds.height
        let nearLeft = p.x <= cornerGrab, nearRight = p.x >= w - cornerGrab
        let nearBottom = p.y <= cornerGrab, nearTop = p.y >= h - cornerGrab
        if (nearLeft || nearRight) && (nearBottom || nearTop) {
            return [nearLeft ? .left : .right, nearBottom ? .bottom : .top]
        }
        var edges: Set<Edge> = []
        if p.x <= resizeMargin { edges.insert(.left) } else if p.x >= w - resizeMargin { edges.insert(.right) }
        if p.y <= resizeMargin { edges.insert(.bottom) } else if p.y >= h - resizeMargin { edges.insert(.top) }
        return edges
    }

    override func mouseDown(with event: NSEvent) {
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin ?? .zero
        didDrag = false
        // Grabbing near an edge or corner resizes; anywhere else moves. A tucked mini only moves: its
        // visible sliver is nearly all edge, so pull it back out first (click or drag), then resize.
        resizeEdges = tuckedEdge == nil ? resizeZone(for: convert(event.locationInWindow, from: nil)) : []
        resizeStartFrame = window?.frame ?? .zero
        if let cursor = Self.cursor(for: resizeEdges) { MiniCursor.show(cursor) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - dragStartMouse.x, dy = now.y - dragStartMouse.y
        if abs(dx) > 3 || abs(dy) > 3 { didDrag = true }
        if !resizeEdges.isEmpty {
            // Resizing starts only once the pointer really moves (more than 3 pt), so a slightly shaky
            // click never jolts the size. A click in the band that doesn't move does nothing (mouseUp).
            guard didDrag else { return }
            // Keep the arrows on while the edge follows the pointer, even if it runs ahead of the window.
            if let cursor = Self.cursor(for: resizeEdges) { MiniCursor.show(cursor) }
            var f = resizeStartFrame
            // Move the grabbed edge(s); the opposite edge stays put (grow left ⇒ origin moves + width
            // grows). Any corner moves both of its edges, so you can resize to any ratio.
            if resizeEdges.contains(.left) { f.origin.x = resizeStartFrame.origin.x + dx; f.size.width = resizeStartFrame.width - dx }
            if resizeEdges.contains(.right) { f.size.width = resizeStartFrame.width + dx }
            if resizeEdges.contains(.bottom) { f.origin.y = resizeStartFrame.origin.y + dy; f.size.height = resizeStartFrame.height - dy }
            if resizeEdges.contains(.top) { f.size.height = resizeStartFrame.height + dy }
            // Clamp to [minSize, screen], keeping the anchored (opposite) edge fixed at the minimum.
            let vis = (window.screen ?? NSScreen.main)?.visibleFrame ?? f
            let maxW = max(minSize.width, vis.width - edgeMargin * 2), maxH = max(minSize.height, vis.height - edgeMargin * 2)
            let newW = min(max(f.size.width, minSize.width), maxW), newH = min(max(f.size.height, minSize.height), maxH)
            if resizeEdges.contains(.left) { f.origin.x = resizeStartFrame.maxX - newW }
            if resizeEdges.contains(.bottom) { f.origin.y = resizeStartFrame.maxY - newH }
            f.size.width = newW; f.size.height = newH
            window.setFrame(f, display: true)
            return
        }
        window.setFrameOrigin(NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        let grabbedEdge = !resizeEdges.isEmpty
        let resized = didDrag && grabbedEdge
        resizeEdges = []
        if resized {
            // A resize keeps the mini wherever it is, only nudged back inside the screen if it grew
            // past an edge — never tucked.
            if let window, let screen = window.screen ?? NSScreen.main {
                move(window, to: clampOnScreen(window.frame, in: screen.visibleFrame), animated: true)
            }
            window?.invalidateCursorRects(for: self)
        } else if didDrag {
            settleAfterDrag()
        } else if tuckedEdge != nil {
            untuck()
        } else if grabbedEdge {
            // A click on the edge or corner band, where the resize arrows show, is a resize that
            // didn't move. It never opens the full screen: you were reaching for the edge.
        } else {
            // A tap on the picture (not a control, not a drag, not the edge band) goes back to full
            // screen, like tapping the iPhone's mini player. Controls appear on hover, so a tap is
            // free to expand.
            onExpand?()
        }
    }

    /// Resize cursors along the edges, and diagonal ones on the corners where macOS has them (15+).
    /// None while tucked: then the sliver only moves.
    override func resetCursorRects() {
        let m = resizeMargin, c = cornerGrab, w = bounds.width, h = bounds.height
        guard tuckedEdge == nil, w > c * 2, h > c * 2 else { return }
        addCursorRect(NSRect(x: 0, y: c, width: m, height: h - c * 2), cursor: Self.edgeCursor(.left))
        addCursorRect(NSRect(x: w - m, y: c, width: m, height: h - c * 2), cursor: Self.edgeCursor(.right))
        addCursorRect(NSRect(x: c, y: 0, width: w - c * 2, height: m), cursor: Self.edgeCursor(.bottom))
        addCursorRect(NSRect(x: c, y: h - m, width: w - c * 2, height: m), cursor: Self.edgeCursor(.top))
        addCursorRect(NSRect(x: 0, y: 0, width: c, height: c), cursor: Self.cornerCursor([.left, .bottom]))
        addCursorRect(NSRect(x: w - c, y: 0, width: c, height: c), cursor: Self.cornerCursor([.right, .bottom]))
        addCursorRect(NSRect(x: 0, y: h - c, width: c, height: c), cursor: Self.cornerCursor([.left, .top]))
        addCursorRect(NSRect(x: w - c, y: h - c, width: c, height: c), cursor: Self.cornerCursor([.right, .top]))
    }

    /// The resize cursor for a grab zone (nil = not a resize zone).
    private static func cursor(for zone: Set<Edge>) -> NSCursor? {
        switch zone.count {
        case 2: return cornerCursor(zone)
        case 1: return edgeCursor(zone.first!)
        default: return nil
        }
    }

    private static func edgeCursor(_ edge: Edge) -> NSCursor {
        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition
            switch edge {
            case .left: position = .left
            case .right: position = .right
            case .bottom: position = .bottom
            case .top: position = .top
            }
            return .frameResize(position: position, directions: .all)
        }
        return edge == .left || edge == .right ? .resizeLeftRight : .resizeUpDown
    }

    private static func cornerCursor(_ edges: Set<Edge>) -> NSCursor {
        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition
            switch (edges.contains(.left), edges.contains(.top)) {
            case (true, true): position = .topLeft
            case (false, true): position = .topRight
            case (true, false): position = .bottomLeft
            case (false, false): position = .bottomRight
            }
            return .frameResize(position: position, directions: .all)
        }
        return .crosshair
    }

    /// A fresh trip into the mini player starts it untucked (it may have been tucked last time).
    func resetPlacement() {
        tuckedEdge = nil
        peeking = false
        window?.invalidateCursorRects(for: self)
    }

    /// The mini player floats over other apps, so Hoverbird often isn't the active app — take the
    /// first click (drag / controls) instead of spending it on activating Hoverbird.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Dropped past (or near) an edge → tuck there; otherwise keep it fully on screen.
    private func settleAfterDrag() {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let frame = window.frame
        // How far past each screen edge the window has been dragged, and half its size on that axis.
        let overflow: [(Edge, CGFloat, CGFloat)] = [
            (.left, visible.minX - frame.minX, frame.width / 2),
            (.right, frame.maxX - visible.maxX, frame.width / 2),
            (.bottom, visible.minY - frame.minY, frame.height / 2),
            (.top, frame.maxY - visible.maxY, frame.height / 2),
        ]
        // Only tuck (leave it half-hidden off the edge) once MORE THAN HALF the player has crossed
        // that edge; short of that it springs fully back inside the screen border.
        if let (edge, amount, half) = overflow.max(by: { $0.1 < $1.1 }), amount >= half {
            tuck(to: edge)
        } else {
            tuckedEdge = nil
            window.invalidateCursorRects(for: self)
            move(window, to: clampOnScreen(frame, in: visible), animated: true)
        }
    }

    private func tuck(to edge: Edge) {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        tuckedEdge = edge
        peeking = false
        window.invalidateCursorRects(for: self)
        move(window, to: tuckedFrame(for: edge, visible: screen.visibleFrame, size: window.frame.size), animated: true)
    }

    private func untuck() {
        guard let window, let screen = window.screen ?? NSScreen.main, let edge = tuckedEdge else { return }
        tuckedEdge = nil
        window.invalidateCursorRects(for: self)
        move(window, to: restingFrame(for: edge, visible: screen.visibleFrame, size: window.frame.size), animated: true)
    }

    /// While tucked, hovering slides it most of the way out; leaving slides it back.
    private func peek(_ on: Bool) {
        guard let window, let screen = window.screen ?? NSScreen.main, let edge = tuckedEdge, on != peeking else { return }
        peeking = on
        let target = on ? restingFrame(for: edge, visible: screen.visibleFrame, size: window.frame.size)
                        : tuckedFrame(for: edge, visible: screen.visibleFrame, size: window.frame.size)
        move(window, to: target, animated: true)
    }

    // MARK: Frame math

    private let peekAmount: CGFloat = 42
    private let edgeMargin: CGFloat = 16

    private func tuckedFrame(for edge: Edge, visible: NSRect, size: NSSize) -> NSRect {
        var origin = currentClamped(visible: visible, size: size)
        switch edge {
        case .left: origin.x = visible.minX - size.width + peekAmount
        case .right: origin.x = visible.maxX - peekAmount
        case .bottom: origin.y = visible.minY - size.height + peekAmount
        case .top: origin.y = visible.maxY - peekAmount
        }
        return NSRect(origin: origin, size: size)
    }

    private func restingFrame(for edge: Edge, visible: NSRect, size: NSSize) -> NSRect {
        var origin = currentClamped(visible: visible, size: size)
        switch edge {
        case .left: origin.x = visible.minX + edgeMargin
        case .right: origin.x = visible.maxX - size.width - edgeMargin
        case .bottom: origin.y = visible.minY + edgeMargin
        case .top: origin.y = visible.maxY - size.height - edgeMargin
        }
        return NSRect(origin: origin, size: size)
    }

    private func currentClamped(visible: NSRect, size: NSSize) -> NSPoint {
        let frame = window?.frame ?? NSRect(origin: .zero, size: size)
        return clampOnScreen(frame, in: visible).origin
    }

    private func clampOnScreen(_ frame: NSRect, in visible: NSRect) -> NSRect {
        var origin = frame.origin
        origin.x = min(max(origin.x, visible.minX + edgeMargin), visible.maxX - frame.width - edgeMargin)
        origin.y = min(max(origin.y, visible.minY + edgeMargin), visible.maxY - frame.height - edgeMargin)
        return NSRect(origin: origin, size: frame.size)
    }

    /// Every move ends with onMoved, so the Theater can pin the player back to the screen (moving a
    /// window — a drag, a tuck, a peek, a resize — makes macOS put it on the current Space). The
    /// pointer may now sit on a different part of the player (an edge after an untuck), so the
    /// cursor is set again for it.
    private func move(_ window: NSWindow, to frame: NSRect, animated: Bool) {
        if animated {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().setFrame(frame, display: true)
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    self?.onMoved?()
                    self?.cursorAgainSoon()
                }
            })
        } else {
            window.setFrame(frame, display: true)
            onMoved?()
            cursorAgainSoon()
        }
    }
}

/// A round, blurred glass button for the mini player.
final class PiPButton: NSView {
    var onClick: (() -> Void)?
    private let effect = NSVisualEffectView()
    private let icon = NSImageView()
    private var pointSize: CGFloat
    private var hovering = false

    init(symbol: String, size: CGFloat) {
        pointSize = size * 0.4
        super.init(frame: .zero)
        wantsLayer = true
        effect.material = .hudWindow
        effect.blendingMode = .withinWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.masksToBounds = true
        effect.autoresizingMask = [.width, .height]
        addSubview(effect)
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: pointSize, weight: .bold)
        icon.contentTintColor = .white
        icon.imageAlignment = .alignCenter
        icon.autoresizingMask = [.width, .height]
        addSubview(icon)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSymbol(_ symbol: String) {
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: pointSize, weight: .bold)
    }

    override func layout() {
        super.layout()
        effect.frame = bounds
        effect.layer?.cornerRadius = bounds.height / 2
        icon.frame = bounds
    }

    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}
