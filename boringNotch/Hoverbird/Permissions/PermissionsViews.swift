//
//  PermissionsViews.swift
//  Hoverbird
//
//  "Allow Hoverbird": every permission on one screen with one "Allow All" button — the first-run
//  setup page, Settings › Permissions, and a window that shows the setup page again any time.
//

import AppKit
import Defaults
import SwiftUI

/// One permission: icon, name, what it's for, and its state (ticks itself off).
struct PermissionChecklistRow: View {
    let permission: HoverbirdPermission
    @ObservedObject var setup: PermissionsSetup

    var body: some View {
        let state = setup.state(permission)
        HStack(spacing: 10) {
            Image(systemName: permission.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(permission.title).font(.callout.weight(.medium))
                Text(subtitle(state)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 6)
            trailing(state)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("permission.\(permission.rawValue)")
    }

    private func subtitle(_ state: PermissionState) -> String {
        if case .later(let why) = state { return why }
        if state == .denied && !permission.usesSystemSettingsSwitch { return "Not allowed — turn it on in System Settings" }
        return permission.detail
    }

    @ViewBuilder
    private func trailing(_ state: PermissionState) -> some View {
        switch state {
        case .granted:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(.green)
                .accessibilityLabel("Allowed")
        case .asking:
            ProgressView().controlSize(.small).accessibilityLabel("Asking")
        case .later:
            Image(systemName: "clock").foregroundStyle(.secondary).accessibilityLabel("Asked later")
        case .denied where !permission.usesSystemSettingsSwitch:
            Button("Open Settings") { setup.openSettings(permission) }
                .controlSize(.small)
        case .denied, .notAsked:
            Button("Allow") { Task { await setup.request(permission) } }
                .controlSize(.small)
                .disabled(setup.isRunning)
        }
    }
}

/// What to do right now while "Allow All" waits on macOS.
struct PermissionWaitingNote: View {
    @ObservedObject var setup: PermissionsSetup

    var body: some View {
        if let current = setup.current {
            VStack(alignment: .leading, spacing: 8) {
                Text(instruction(current))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                if current.usesSystemSettingsSwitch {
                    HStack {
                        Button("Open System Settings") { setup.openSettings(current) }
                        Button("Skip") { setup.skipCurrent() }
                            .accessibilityIdentifier("permission.skip")
                    }
                    .controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func instruction(_ permission: HoverbirdPermission) -> String {
        switch permission {
        case .accessibility:
            "Turn on Hoverbird in System Settings › Privacy & Security › Accessibility — this list ticks it off by itself."
        case .screenRecording:
            "Turn on Hoverbird in System Settings › Privacy & Security › Screen & System Audio Recording. If macOS offers “Quit & Reopen”, choose it."
        case .automation:
            "macOS asks once for each app Hoverbird controls — choose Allow."
        case .downloads:
            "macOS is asking about your Downloads folder — choose Allow."
        case .desktop:
            "macOS is asking about your Desktop folder — choose Allow."
        default:
            "macOS is asking about \(permission.title) — choose Allow."
        }
    }
}

/// The first-run page (also shown by "Open the setup screen" in Settings).
struct PermissionsSetupView: View {
    @ObservedObject private var setup = PermissionsSetup.shared
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 30))
                .foregroundStyle(Color.effectiveAccent)
                .padding(.top, 26)
            Text("Allow Hoverbird")
                .font(.title2.weight(.semibold))
            Text("One click asks for everything Hoverbird uses. macOS shows its own Allow for each — the list ticks itself off, and each feature turns on as soon as it's allowed.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(setup.shown) { permission in
                        PermissionChecklistRow(permission: permission, setup: setup)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 4)
            }

            PermissionWaitingNote(setup: setup)
                .padding(.horizontal, 22)

            buttons
                .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            VisualEffectView(material: .underWindowBackground, blendingMode: .behindWindow)
                .ignoresSafeArea()
        )
        .task { await setup.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard !setup.isRunning else { return }
            Task { await setup.refresh() }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        if setup.isRunning {
            Text("\(setup.grantedCount) of \(setup.shown.count) allowed")
                .font(.callout)
                .foregroundStyle(.secondary)
        } else if setup.didRunAll || setup.allSettled {
            VStack(spacing: 5) {
                Button(action: onContinue) {
                    Text("Continue").padding(.horizontal, 22)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("permission.continue")
                if !setup.allSettled {
                    Text("\(setup.missing.count) not allowed yet — allow them any time in Settings › Permissions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 26)
                }
            }
        } else {
            HStack {
                Button("Not Now", action: onContinue)
                    .controlSize(.large)
                    .accessibilityIdentifier("permission.notNow")
                Button {
                    Task { await setup.allowAll() }
                } label: {
                    Text("Allow All").padding(.horizontal, 22)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("permission.allowAll")
            }
        }
    }
}

/// Settings › Permissions: the same checklist, Allow All, and the setup screen on demand.
struct PermissionsSetupSettings: View {
    @ObservedObject private var setup = PermissionsSetup.shared

    var body: some View {
        Form {
            Section {
                ForEach(setup.shown) { permission in
                    PermissionChecklistRow(permission: permission, setup: setup)
                }
            } header: {
                Text("\(setup.grantedCount) of \(setup.shown.count) allowed")
            } footer: {
                Text("Allow All asks for each one in turn. macOS shows its own Allow (Accessibility and Screen Recording are switches in System Settings). Features turn on by themselves as each is allowed.")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
            Section {
                PermissionWaitingNote(setup: setup)
                HStack {
                    Button("Allow All") { Task { await setup.allowAll() } }
                        .disabled(setup.isRunning || setup.allSettled)
                    Button("Open the setup screen") { PermissionsSetupWindow.show() }
                    Spacer()
                    Button("Refresh") { Task { await setup.refresh() } }
                        .disabled(setup.isRunning)
                }
            }
            Section {
                Defaults.Toggle("Tell me when macOS switches off a permission Hoverbird had", key: .permissionAlerts)
            } footer: {
                Text("After an update or a reinstall signed differently, a reset in System Settings, or a change by macOS, features that need a permission stop. Hoverbird then says which one in the island, with Fix. Permissions you never gave aren't mentioned.")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Permissions")
        .task { await setup.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard !setup.isRunning else { return }
            Task { await setup.refresh() }
        }
    }
}

/// The setup page in its own window — for "Open the setup screen", e.g. after skipping it at first run.
@MainActor
enum PermissionsSetupWindow {
    private static var window: NSWindow?

    static func show() {
        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 600),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Allow Hoverbird"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.identifier = NSUserInterfaceItemIdentifier("PermissionsSetupWindow")
        window.contentView = NSHostingView(rootView: PermissionsSetupView { PermissionsSetupWindow.close() })
        window.center()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    static func close() {
        window?.close()
        window = nil
    }
}
