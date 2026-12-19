//
//  AwakeManager.swift
//  Hoverbird
//
//  "Keep Awake" (a.k.a. Caffeine): stops the Mac from idle-sleeping, either
//  indefinitely, for a duration, or until a time. Optional "lid closed" mode
//  disables sleep entirely via `pmset disablesleep` (needs an admin password),
//  with safety nets: automatic restore when Awake ends, a low-battery cutoff,
//  and crash recovery on next launch.
//

import AppKit
import Combine
import Defaults
import IOKit.pwr_mgt
import SwiftUI

@MainActor
final class AwakeManager: ObservableObject {
    static let shared = AwakeManager()

    enum Event: Equatable {
        case started(String)
        case ended(String)
    }

    @Published private(set) var isActive = false
    /// nil while active = indefinitely.
    @Published private(set) var endDate: Date?
    @Published private(set) var lidClosedMode = false
    @Published private(set) var isChangingLidMode = false
    /// Last on/off transition; drives the brief pill in the closed island.
    @Published private(set) var lastEvent: Event?
    @Published private(set) var lastEventDate: Date = .distantPast
    /// The island is asking about lid-close sleep that an earlier run left off (Restore Sleep / Keep It Off).
    @Published private(set) var lidSleepQuestion = false

    private var assertionID: IOPMAssertionID = 0
    private var hasAssertion = false
    private var endTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var questionHideTask: Task<Void, Never>?
    /// Awake is on only because Hoverbird started with lid-close sleep still off (not by default, not
    /// by you): Restore Sleep turns it off again.
    private var onlyForLidSleep = false

    /// How long the lid-sleep question stays in the island (the pointer on it keeps it).
    nonisolated static let lidSleepQuestionShownFor: TimeInterval = 60

    static let presets: [(label: String, minutes: Int)] = [
        ("15 minutes", 15), ("30 minutes", 30), ("1 hour", 60),
        ("2 hours", 120), ("4 hours", 240), ("8 hours", 480),
    ]

    private init() {
        // Re-create the assertion if the "keep display on" preference changes mid-session.
        Defaults.publisher(.awakeKeepDisplayOn, options: [])
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.isActive else { return }
                    self.releaseAssertion()
                    self.createAssertion()
                }
            }
            .store(in: &cancellables)

        // Low-battery safety net.
        BatteryStatusViewModel.shared.$levelBattery
            .combineLatest(BatteryStatusViewModel.shared.$isPluggedIn)
            .receive(on: RunLoop.main)
            .sink { [weak self] level, pluggedIn in
                guard let self, self.isActive, !pluggedIn, level > 0 else { return }
                let cutoff = Float(Defaults[.awakeLowBatteryCutoff])
                if cutoff > 0, level <= cutoff {
                    self.stop(reason: "Battery low — your Mac can sleep again")
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Public API

    /// Click on the cup: toggles indefinitely.
    func toggle() {
        if isActive { stop() } else { start(minutes: nil) }
    }

    /// Start (or retime) Awake. `minutes == nil` keeps the Mac awake until turned off.
    func start(minutes: Int?) {
        let end = minutes.map { Date().addingTimeInterval(TimeInterval($0 * 60)) }
        start(until: end)
    }

    /// `lidClosedDefault: false` leaves lid-closed mode alone even when Settings asks for it on
    /// every start: it needs the administrator password, and a start nobody clicked must never ask.
    func start(until date: Date?, lidClosedDefault: Bool = true, message: String? = nil) {
        if let date, date <= Date() { return }
        onlyForLidSleep = false
        if !hasAssertion { createAssertion() }
        endDate = date
        isActive = true
        scheduleEnd()
        announce(.started(message ?? date.map { "Until \(Self.timeFormatter.string(from: $0))" } ?? "Keeping your Mac awake"))
        if lidClosedDefault && Defaults[.awakeLidClosedDefault] && !lidClosedMode {
            Task { await setLidClosedMode(true) }
        }
    }

    // MARK: - On by default

    /// Called once at launch (right after the lid-sleep check, which never waits for an answer):
    /// Settings › Awake › "On by default" turns Awake on until you turn it off, at every start of
    /// Hoverbird, which includes the first start after installing a new version.
    func startAtLaunchIfWanted() {
        let battery = BatteryStatusViewModel.shared
        guard Self.shouldStartAtLaunch(onByDefault: Defaults[.awakeOnByDefault], alreadyActive: isActive,
                                       pluggedIn: battery.isPluggedIn, batteryLevel: battery.levelBattery,
                                       cutoff: Defaults[.awakeLowBatteryCutoff]) else { return }
        start(until: nil, lidClosedDefault: false, message: "Awake is on by default")
    }

    /// Turning "On by default" on also starts Awake now, so the option visibly does something.
    func onByDefaultChanged(_ on: Bool) {
        if on && !isActive { start(until: nil, lidClosedDefault: false, message: "Awake is on by default") }
    }

    /// Pure rule for the launch start. Not when it's already on, and not on a battery that is
    /// already at or below the "Stop on battery at" cut-off (it would stop again at once).
    nonisolated static func shouldStartAtLaunch(onByDefault: Bool, alreadyActive: Bool, pluggedIn: Bool,
                                                batteryLevel: Float, cutoff: Int) -> Bool {
        guard onByDefault, !alreadyActive else { return false }
        return !batteryTooLow(pluggedIn: pluggedIn, batteryLevel: batteryLevel, cutoff: cutoff)
    }

    /// On a battery at or below the "Stop on battery at" cut-off (0 = never stops; a level of 0 hasn't
    /// been read yet and doesn't count).
    nonisolated static func batteryTooLow(pluggedIn: Bool, batteryLevel: Float, cutoff: Int) -> Bool {
        !pluggedIn && cutoff > 0 && batteryLevel > 0 && batteryLevel <= Float(cutoff)
    }

    func stop(reason: String = "Your Mac can sleep again") {
        guard isActive else { return }
        onlyForLidSleep = false
        endTimer?.invalidate()
        endTimer = nil
        releaseAssertion()
        isActive = false
        endDate = nil
        announce(.ended(reason))
        if lidClosedMode {
            Task { await setLidClosedMode(false) }
        }
    }

    /// Adds time to a running timed session (or converts an indefinite one).
    func extend(minutes: Int) {
        let base = max(endDate ?? Date(), Date())
        start(until: base.addingTimeInterval(TimeInterval(minutes * 60)))
    }

    var remainingText: String {
        guard isActive else { return "Off" }
        guard let endDate else { return "On" }
        return Self.shortRemaining(until: endDate)
    }

    static func shortRemaining(until date: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(date.timeIntervalSince(now)))
        if seconds >= 3600 {
            let h = seconds / 3600, m = (seconds % 3600) / 60
            return m == 0 ? "\(h)h" : "\(h)h \(m)m"
        }
        if seconds >= 60 { return "\((seconds + 59) / 60)m" }
        return "\(seconds)s"
    }

    // MARK: - Lid closed mode (pmset disablesleep)

    /// Keeps the Mac running with the lid shut, even on battery. Requires an admin password.
    func setLidClosedMode(_ enabled: Bool) async {
        guard !isChangingLidMode else { return }
        isChangingLidMode = true
        defer { isChangingLidMode = false }
        let ok = await Self.runPrivileged(enabled ? .keepAwakeWithLidClosed : .sleepWithLidClosed)
        if ok {
            lidClosedMode = enabled
            if enabled { Defaults[.awakeLidSleepDisabledByUs] = true } else { lidSleepIsBack() }
            dismissLidSleepQuestion()
            if enabled && !isActive { start(minutes: nil) }
        }
    }

    // MARK: - Lid-close sleep left off by an earlier run

    /// What a start of Hoverbird does when an earlier run may have left lid-close sleep off (you'd
    /// turned lid-closed mode on, and Hoverbird quit, was updated or crashed before switching it back).
    enum LidSleepAtLaunch: Equatable {
        /// Hoverbird didn't turn lid-close sleep off: nothing to do.
        case nothing
        /// It's back on already (you or macOS restored it): forget about it.
        case forget
        /// Carry on in lid-closed mode without asking: you chose Keep It Off before.
        case carryOn
        /// Carry on in lid-closed mode, and ask in the island: Restore Sleep or Keep It Off.
        case carryOnAndAsk
        /// On a battery at or below the cut-off, where Awake would stop at once: only ask.
        case ask
    }

    nonisolated static func lidSleepAtLaunch(disabledByUs: Bool, sleepDisabledNow: Bool, keepOffChosen: Bool,
                                             batteryTooLow: Bool) -> LidSleepAtLaunch {
        guard disabledByUs else { return .nothing }
        guard sleepDisabledNow else { return .forget }
        if batteryTooLow { return .ask }
        return keepOffChosen ? .carryOn : .carryOnAndAsk
    }

    /// Called at launch, before "On by default". It never waits for an answer and never asks for a
    /// password by itself: Awake carries on with the lid closed (the Mac is staying awake anyway), and
    /// the island asks once — Restore Sleep (your password) or Keep It Off (remembered).
    func recoverLidSleepIfNeeded() {
        guard Defaults[.awakeLidSleepDisabledByUs], !isActive else { return }
        let battery = BatteryStatusViewModel.shared
        let tooLow = Self.batteryTooLow(pluggedIn: battery.isPluggedIn, batteryLevel: battery.levelBattery,
                                        cutoff: Defaults[.awakeLowBatteryCutoff])
        switch Self.lidSleepAtLaunch(disabledByUs: true, sleepDisabledNow: Self.isSleepDisabledBySystem(),
                                     keepOffChosen: Defaults[.awakeLidSleepKeepOff], batteryTooLow: tooLow) {
        case .nothing: return
        case .forget: lidSleepIsBack()
        case .carryOn: carryOnWithLidClosed()
        case .carryOnAndAsk:
            carryOnWithLidClosed()
            askAboutLidSleep()
        case .ask: askAboutLidSleep()
        }
    }

    /// The system already keeps the Mac awake with the lid closed: show it as lid-closed mode, so
    /// turning Awake off (or Settings › Awake) switches it back like any lid-closed session.
    private func carryOnWithLidClosed() {
        lidClosedMode = true
        guard !isActive else { return }
        let byDefault = Defaults[.awakeOnByDefault]
        start(until: nil, lidClosedDefault: false,
              message: byDefault ? "Awake is on by default — lid closed too" : "Awake is on — lid closed too")
        onlyForLidSleep = !byDefault
    }

    private func askAboutLidSleep() {
        questionHideTask?.cancel()
        lidSleepQuestion = true
        hideLidSleepQuestion(after: Self.lidSleepQuestionShownFor)
    }

    /// Restore Sleep: macOS asks for your administrator password once. Awake that was on only because
    /// of this turns off with it; Awake by default stays on (without the lid).
    func restoreLidSleep() {
        dismissLidSleepQuestion()
        if onlyForLidSleep && isActive {
            stop(reason: "Your Mac sleeps with the lid closed again")
        } else {
            Task { await setLidClosedMode(false) }
        }
    }

    /// Keep It Off: remembered, so the next starts carry on without asking until lid-close sleep is back.
    func keepLidSleepOff() {
        Defaults[.awakeLidSleepKeepOff] = true
        lidClosedMode = true
        dismissLidSleepQuestion()
    }

    /// The pointer on the question keeps it.
    func holdLidSleepQuestion(_ hovering: Bool) {
        guard lidSleepQuestion else { return }
        questionHideTask?.cancel()
        if !hovering { hideLidSleepQuestion(after: 4) }
    }

    func dismissLidSleepQuestion() {
        questionHideTask?.cancel()
        if lidSleepQuestion { lidSleepQuestion = false }
    }

    private func hideLidSleepQuestion(after seconds: TimeInterval) {
        questionHideTask?.cancel()
        questionHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.lidSleepQuestion = false
        }
    }

    private func lidSleepIsBack() {
        Defaults[.awakeLidSleepDisabledByUs] = false
        Defaults[.awakeLidSleepKeepOff] = false
    }

    /// Best-effort restore when the app quits.
    func prepareForTermination() {
        releaseAssertion()
        if lidClosedMode || Defaults[.awakeLidSleepDisabledByUs] {
            // Synchronous: we're quitting. The password prompt appears if needed.
            let script = NSAppleScript(source: PrivilegedCommand.sleepWithLidClosed.appleScript)
            var error: NSDictionary?
            if script?.executeAndReturnError(&error) != nil {
                lidSleepIsBack()
            }
        }
    }

    // MARK: - Internals

    private func createAssertion() {
        let type = (Defaults[.awakeKeepDisplayOn]
            ? kIOPMAssertionTypePreventUserIdleDisplaySleep
            : kIOPMAssertionTypePreventUserIdleSystemSleep) as CFString
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            type, IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Hoverbird Awake" as CFString, &id)
        if result == kIOReturnSuccess {
            assertionID = id
            hasAssertion = true
        }
    }

    private func releaseAssertion() {
        guard hasAssertion else { return }
        IOPMAssertionRelease(assertionID)
        hasAssertion = false
        assertionID = 0
    }

    private func scheduleEnd() {
        endTimer?.invalidate()
        endTimer = nil
        guard let endDate else { return }
        let timer = Timer(fire: endDate, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.stop(reason: "Awake ended — your Mac can sleep again") }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        endTimer = timer
    }

    private func announce(_ event: Event) {
        lastEvent = event
        lastEventDate = Date()
    }

    /// The only commands Awake runs as administrator. Fixed strings: nothing from elsewhere can
    /// ever reach a root shell.
    enum PrivilegedCommand: CaseIterable {
        /// pmset disablesleep 1: the Mac keeps running with the lid shut.
        case keepAwakeWithLidClosed
        /// pmset disablesleep 0: macOS's normal lid-close sleep.
        case sleepWithLidClosed

        var appleScript: String {
            switch self {
            case .keepAwakeWithLidClosed:
                return "do shell script \"/usr/bin/pmset -a disablesleep 1\" with administrator privileges"
            case .sleepWithLidClosed:
                return "do shell script \"/usr/bin/pmset -a disablesleep 0\" with administrator privileges"
            }
        }
    }

    private static func runPrivileged(_ command: PrivilegedCommand) async -> Bool {
        do {
            try await AppleScriptHelper.executeVoid(command.appleScript)
            return true
        } catch {
            return false
        }
    }

    static func isSleepDisabledBySystem() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            return output.split(separator: "\n").contains { line in
                line.contains("SleepDisabled") && line.trimmingCharacters(in: .whitespaces).hasSuffix("1")
            }
        } catch {
            return false
        }
    }

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()
}
