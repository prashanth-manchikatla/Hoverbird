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
        guard let content, fullSize.width > 1, fullSize.height > 1 else { return }
        // The web view stays its full size and the host's sublayerTransform scales it to fit. That
        // transform pivots at the host layer's ORIGIN, not its centre (verified by off-screen
        // render), so the view must sit at the origin — centring it scales the picture toward a
        // corner and crops it. At the origin, (0,0)…fullSize scales exactly onto (0,0)…bounds.
        content.frame = NSRect(origin: .zero, size: fullSize)
        let scale = min(bounds.width / fullSize.width, bounds.height / fullSize.height)
        layer?.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
    }

    /// The web view never takes the mouse (its own site chrome stays hidden); the container above
    /// handles drag and the overlay buttons.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The floating mini player: the scaled web view at the back, a light control overlay on top, and
/// the window gestures (drag to move, shove past an edge to tuck, hover to show the controls).
final class TheaterPiPContainer: NSView {
    var onExpand: (() -> Void)?
    var onClose: (() -> Void)?
    var onPlayPause: (() -> Void)?
    var onSeek: ((Double) -> Void)?
    var onMute: (() -> Void)?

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
        muteButton.onClick = { [weak self] in self?.onMute?(); self?.showControls() }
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
        muteButton.setSymbol(muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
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
    }

    override func mouseMoved(with event: NSEvent) { showControls() }

    override func mouseExited(with event: NSEvent) {
        pointerInside = false
        scheduleHide(after: 0.1)
        if tuckedEdge != nil { peek(false) }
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

    override func mouseDown(with event: NSEvent) {
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin ?? .zero
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - dragStartMouse.x, dy = now.y - dragStartMouse.y
        if abs(dx) > 3 || abs(dy) > 3 { didDrag = true }
        window.setFrameOrigin(NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        if didDrag {
            settleAfterDrag()
        } else if tuckedEdge != nil {
            untuck()
        } else {
            // A tap on the picture (not a control, not a drag) goes back to full screen, like
            // tapping the iPhone's mini player. Controls appear on hover, so a tap is free to expand.
            onExpand?()
        }
    }

    /// The mini player floats over other apps, so Hoverbird often isn't the active app — take the
    /// first click (drag / controls) instead of spending it on activating Hoverbird.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Dropped past (or near) an edge → tuck there; otherwise keep it fully on screen.
    private func settleAfterDrag() {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let frame = window.frame
        let overflow: [(Edge, CGFloat)] = [
            (.left, visible.minX - frame.minX),
            (.right, frame.maxX - visible.maxX),
            (.bottom, visible.minY - frame.minY),
            (.top, frame.maxY - visible.maxY),
        ]
        if let (edge, amount) = overflow.max(by: { $0.1 < $1.1 }), amount > -24 {
            tuck(to: edge)
        } else {
            tuckedEdge = nil
            move(window, to: clampOnScreen(frame, in: visible), animated: true)
        }
    }

    private func tuck(to edge: Edge) {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        tuckedEdge = edge
        peeking = false
        move(window, to: tuckedFrame(for: edge, visible: screen.visibleFrame, size: window.frame.size), animated: true)
    }

    private func untuck() {
        guard let window, let screen = window.screen ?? NSScreen.main, let edge = tuckedEdge else { return }
        tuckedEdge = nil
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

    private func move(_ window: NSWindow, to frame: NSRect, animated: Bool) {
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().setFrame(frame, display: true)
            }
        } else {
            window.setFrame(frame, display: true)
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
