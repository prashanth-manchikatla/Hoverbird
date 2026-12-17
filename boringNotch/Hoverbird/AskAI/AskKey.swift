//
//  AskKey.swift
//  Hoverbird · Ask Hoverbird
//
//  Right Option, pressed on its own, talks to Hoverbird (like Wispr Flow's fn key):
//  - hold it: Hoverbird listens while you hold; let go and it runs what you said
//  - press it twice quickly: it keeps listening (hands-free); press it once more when you're done
//  - tap it once: the caret goes in the Ask field at the bottom of Home, to type (Settings › AI & Voice can turn this off)
//  Right Option with any other key, modifier or click (⌥E for é, ⌥-click…) is left alone: the
//  press is dropped as soon as Hoverbird sees the other key, so typing works as before.
//
//  It watches modifier changes only (.flagsChanged), never what you type: other keys are noticed
//  by comparing the system's key-press counter before and after, while Right Option is down.
//

import AppKit
import CoreGraphics

@MainActor
final class AskKey {
    enum Event: Equatable {
        /// Held ~0.1 s on its own: start the microphone quietly (so the first word isn't lost).
        case armed
        /// Held 0.3 s: it's push-to-talk, show the listening island.
        case holding
        /// Let go after holding: run what was said.
        case released
        /// Another key, modifier or click joined in (or it was only a tap): drop any listening it began.
        case cancelled
        /// The second of two quick presses: hands-free listening.
        case doubleTap
        /// One quick tap and no second one.
        case singleTap
        /// A press while hands-free listening: done talking.
        case finish
    }

    static let keyCode: UInt16 = 61                  // Right Option
    static let rightOptionMask: UInt = 0x0000_0040   // NX_DEVICERALTKEYMASK
    static let leftOptionMask: UInt = 0x0000_0020    // NX_DEVICELALTKEYMASK
    static let armDelay: Double = 0.1
    static let holdDelay: Double = 0.3
    static let doubleTapWindow: Double = 0.35

    var onEvent: (Event) -> Void = { _ in }
    /// Whether Hoverbird is listening hands-free (then any press finishes).
    var isHandsFree: () -> Bool = { false }

    private var monitors: [Any] = []
    private var downAt: Date?
    private var counts: [UInt32] = []
    private var dropped = false
    private var armed = false
    private var holding = false
    private var pressFinishes = false
    private var secondPress = false
    private var lastTapUp: Date?
    private var pressTask: Task<Void, Never>?
    private var singleTapTask: Task<Void, Never>?

    var isRunning: Bool { !monitors.isEmpty }

    func start() {
        guard monitors.isEmpty else { return }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.flagsChanged(event) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.flagsChanged(event) }
            return event
        }) {
            monitors.append(local)
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        reset()
    }

    private func reset() {
        pressTask?.cancel()
        singleTapTask?.cancel()
        downAt = nil
        dropped = false
        armed = false
        holding = false
        pressFinishes = false
        secondPress = false
        lastTapUp = nil
    }

    // MARK: Events

    private func flagsChanged(_ event: NSEvent) {
        let raw = event.modifierFlags.rawValue
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .function, .numericPad])
        let rightDown = raw & Self.rightOptionMask != 0
        if event.keyCode == Self.keyCode {
            if rightDown {
                let alone = flags == [.option] && raw & Self.leftOptionMask == 0
                if alone { pressBegan() } else { drop() }
            } else {
                pressEnded()
            }
        } else if downAt != nil {
            // Another modifier went down or up while Right Option is held: a shortcut, not Ask.
            drop()
        }
    }

    private func pressBegan() {
        guard downAt == nil else { return }
        downAt = Date()
        counts = Self.counters()
        dropped = false
        armed = false
        holding = false
        if isHandsFree() {
            pressFinishes = true
            return
        }
        pressFinishes = false
        if let lastTapUp, Date().timeIntervalSince(lastTapUp) <= Self.doubleTapWindow {
            singleTapTask?.cancel()
            self.lastTapUp = nil
            secondPress = true
            onEvent(.doubleTap)
            watchWhileHeld()
            return
        }
        secondPress = false
        pressTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.armDelay))
            guard let self, !Task.isCancelled, self.stillAlone() else { return }
            self.armed = true
            self.onEvent(.armed)
            try? await Task.sleep(for: .seconds(Self.holdDelay - Self.armDelay))
            guard !Task.isCancelled, self.stillAlone() else { return }
            self.holding = true
            self.onEvent(.holding)
            // While held: drop it within ~0.1 s if a key or click joins in.
            while !Task.isCancelled, self.downAt != nil {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled || !self.stillAlone() { return }
            }
        }
    }

    /// The second press of a double tap can still turn into a chord: keep watching while it's held.
    private func watchWhileHeld() {
        pressTask?.cancel()
        pressTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.downAt != nil {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled || !self.stillAlone() { return }
            }
        }
    }

    private func pressEnded() {
        guard downAt != nil else { return }
        downAt = nil
        pressTask?.cancel()
        let wasArmed = armed, wasHolding = holding
        armed = false
        holding = false
        if dropped || Self.counters() != counts {
            if !dropped, wasArmed || secondPress { onEvent(.cancelled) }
            dropped = false
            secondPress = false
            pressFinishes = false
            return
        }
        if pressFinishes {
            pressFinishes = false
            onEvent(.finish)
            return
        }
        if secondPress {
            // Hands-free carries on after the second press is let go.
            secondPress = false
            return
        }
        if wasHolding {
            onEvent(.released)
            return
        }
        // A tap: stop the microphone if it had started, then wait to see if a second tap comes.
        if wasArmed { onEvent(.cancelled) }
        lastTapUp = Date()
        singleTapTask?.cancel()
        singleTapTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.doubleTapWindow))
            guard let self, !Task.isCancelled, self.lastTapUp != nil else { return }
            self.lastTapUp = nil
            self.onEvent(.singleTap)
        }
    }

    /// Still Right Option alone? If a key or click joined in, the press is dropped (once).
    private func stillAlone() -> Bool {
        guard downAt != nil, !dropped else { return false }
        if Self.counters() != counts {
            drop()
            return false
        }
        return true
    }

    private func drop() {
        guard downAt != nil, !dropped else { return }
        dropped = true
        pressTask?.cancel()
        lastTapUp = nil
        singleTapTask?.cancel()
        // Only listening this press began is dropped: a chord during hands-free listening leaves it running.
        if armed || holding || secondPress { onEvent(.cancelled) }
        armed = false
        holding = false
        secondPress = false
        pressFinishes = false
    }

    /// How many key presses and clicks the system has seen (it only grows). Comparing two readings
    /// tells whether anything was pressed in between, without reading what.
    private static func counters() -> [UInt32] {
        let kinds: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        return kinds.map { CGEventSource.counterForEventType(.combinedSessionState, eventType: $0) }
    }
}
