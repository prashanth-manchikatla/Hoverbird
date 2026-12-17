//
//  BoringViewModel.swift
//  boringNotch
//
//  Created by Harsh Vardhan  Goswami  on 04/08/24.
//

import AVFoundation
import Combine
import Defaults
import OSLog
import SwiftUI

let islandLog = Logger(subsystem: "app.hoverbird.mac", category: "island")

class BoringViewModel: NSObject, ObservableObject {
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @ObservedObject var detector = FullscreenMediaDetector.shared

    let animationLibrary: BoringAnimations = .init()
    let animation: Animation?

    @Published var contentType: ContentType = .normal
    @Published private(set) var notchState: NotchState = .closed

    @Published var dragDetectorTargeting: Bool = false
    @Published var generalDropTargeting: Bool = false
    @Published var dropZoneTargeting: Bool = false
    @Published var dropEvent: Bool = false
    @Published var anyDropZoneTargeting: Bool = false
    var cancellables: Set<AnyCancellable> = []
    
    @Published var hideOnClosed: Bool = true

    @Published var edgeAutoOpenActive: Bool = false
    @Published var isHoveringCalendar: Bool = false
    @Published var isBatteryPopoverActive: Bool = false

    @Published var screenUUID: String?

    @Published var notchSize: CGSize = getClosedNotchSize()
    @Published var closedNotchSize: CGSize = getClosedNotchSize()
    
    let webcamManager = WebcamManager.shared
    @Published var isCameraExpanded: Bool = false
    @Published var isRequestingAuthorization: Bool = false
    
    deinit {
        destroy()
    }

    func destroy() {
        cancellables.forEach { $0.cancel() }
        cancellables.removeAll()
    }

    init(screenUUID: String? = nil) {
        animation = animationLibrary.animation

        super.init()
        
        self.screenUUID = screenUUID
        notchSize = getClosedNotchSize(screenUUID: screenUUID)
        closedNotchSize = notchSize

        Publishers.CombineLatest3($dropZoneTargeting, $dragDetectorTargeting, $generalDropTargeting)
            .map { shelf, drag, general in
                shelf || drag || general
            }
            .assign(to: \.anyDropZoneTargeting, on: self)
            .store(in: &cancellables)
        
        setupDetectorObserver()
    }
    
    private func setupDetectorObserver() {
        // Publisher for the user’s fullscreen detection setting
        let enabledPublisher = Defaults
            .publisher(.hideNotchOption)
            .map(\.newValue)
            .map { $0 != .never }
            .removeDuplicates()

        // Publisher for the current screen UUID (non-nil, distinct)
        let screenPublisher = $screenUUID
            .compactMap { $0 }
            .removeDuplicates()

        // Publisher for fullscreen status dictionary
        let fullscreenStatusPublisher = detector.$fullscreenStatus
            .removeDuplicates()

        // Combine all three: screen UUID, fullscreen status, and enabled setting
        // (Hoverbird: plus the Cinema Theater — the notch stays quiet over its video too)
        Publishers.CombineLatest4(screenPublisher, fullscreenStatusPublisher, enabledPublisher, CinemaTheater.shared.$isOpen)
            .map { screenUUID, fullscreenStatus, enabled, theaterOpen in
                let isFullscreen = fullscreenStatus[screenUUID] ?? false
                return (enabled && isFullscreen) || theaterOpen
            }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] shouldHide in
                withAnimation(.smooth) {
                    self?.hideOnClosed = shouldHide
                }
            }
            .store(in: &cancellables)
    }

    // Computed property for effective notch height
    var effectiveClosedNotchHeight: CGFloat {
        let currentScreen = screenUUID.flatMap { NSScreen.screen(withUUID: $0) }
        let noNotchAndFullscreen = hideOnClosed && (currentScreen?.safeAreaInsets.top ?? 0 <= 0 || currentScreen == nil)
        return noNotchAndFullscreen ? 0 : closedNotchSize.height
    }

    var chinHeight: CGFloat {
        if !Defaults[.hideTitleBar] {
            return 0
        }

        guard let currentScreen = screenUUID.flatMap({ NSScreen.screen(withUUID: $0) }) else {
            return 0
        }

        if notchState == .open { return 0 }

        let menuBarHeight = currentScreen.frame.maxY - currentScreen.visibleFrame.maxY
        let currentHeight = effectiveClosedNotchHeight

        if currentHeight == 0 { return 0 }

        return max(0, menuBarHeight - currentHeight)
    }

    func toggleCameraPreview() {
        // Hoverbird: one click → camera. The view switches immediately (showing a
        // placeholder until frames arrive) instead of waiting for the session.
        if isCameraExpanded {
            if webcamManager.isRecording { webcamManager.stopRecording() } // saves the video, then the camera stops
            webcamManager.stopSession()
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { isCameraExpanded = false }
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            webcamManager.authorizationStatus = .authorized
            webcamManager.checkCameraAvailability()
            webcamManager.startSession()
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { isCameraExpanded = true }

        case .notDetermined:
            guard !isRequestingAuthorization else { return }
            isRequestingAuthorization = true
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isRequestingAuthorization = false
                    self.webcamManager.authorizationStatus = granted ? .authorized : .denied
                    guard granted else { return }
                    self.webcamManager.checkCameraAvailability()
                    self.webcamManager.startSession()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { self.isCameraExpanded = true }
                }
            }

        case .denied, .restricted:
            DispatchQueue.main.async {
                NSApp.setActivationPolicy(.regular)
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.messageText = "Camera Access Required"
                alert.informativeText = "Please allow camera access for Hoverbird in System Settings."
                alert.addButton(withTitle: "Open Settings")
                alert.addButton(withTitle: "Cancel")
                if alert.runModal() == .alertFirstButtonReturn,
                   let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                    NSWorkspace.shared.open(url)
                }
                NSApp.setActivationPolicy(.accessory)
                NSApp.deactivate()
            }

        @unknown default:
            break
        }
    }

    func isMouseHovering(position: NSPoint = NSEvent.mouseLocation) -> Bool {
        let screenFrame = getScreenFrame(screenUUID)
        if let frame = screenFrame {
            
            let baseY = frame.maxY - notchSize.height
            let baseX = frame.midX - notchSize.width / 2
            
            return position.y >= baseY && position.x >= baseX && position.x <= baseX + notchSize.width
        }
        
        return false
    }

    func open() {
        if notchState != .open {
            let p = NSEvent.mouseLocation
            islandLog.notice("open (pointer \(Int(p.x), privacy: .public),\(Int(p.y), privacy: .public))")
            // Hoverbird: an app's open menu would keep the pointer and draw over the island.
            OtherAppMenuCloser.islandOpened(screenUUID: screenUUID)
        }
        // Hoverbird: Home is taller while its Ask field shows (openIslandSize).
        self.notchSize = openIslandSize(for: coordinator.currentView)
        self.notchState = .open
        
        // Force music information update when notch is opened
        MusicManager.shared.forceUpdate()
    }

    /// Hoverbird: the open island follows its section's size (Home is taller with the Ask field), animated.
    func refreshOpenSize() {
        guard notchState == .open else { return }
        let size = openIslandSize(for: coordinator.currentView)
        guard size != notchSize else { return }
        withAnimation(.smooth(duration: 0.3)) { notchSize = size }
    }

    /// `force`: close even while a share picker is open (Hoverbird: when the Mac locks).
    func close(force: Bool = false) {
        // Do not close while a share picker or sharing service is active
        if SharingStateManager.shared.preventNotchClose && !force {
            return
        }
        if notchState != .closed {
            let p = NSEvent.mouseLocation
            islandLog.notice("close (pointer \(Int(p.x), privacy: .public),\(Int(p.y), privacy: .public))")
            IslandMemory.trimSoon()
            OtherAppMenuCloser.islandClosed()
        }
        if isCameraExpanded {
            webcamManager.stopSession()
            isCameraExpanded = false
        }
        self.notchSize = getClosedNotchSize(screenUUID: self.screenUUID)
        self.closedNotchSize = self.notchSize
        self.notchState = .closed
        self.isBatteryPopoverActive = false
        self.coordinator.sneakPeek.show = false
        self.edgeAutoOpenActive = false

        // Set the current view to shelf if it contains files and the user enables openShelfByDefault
        // Otherwise, if the user has not enabled openLastShelfByDefault, set the view to home
    if !ShelfStateViewModel.shared.isEmpty && Defaults[.openShelfByDefault] {
            coordinator.currentView = .shelf
        } else if !coordinator.openLastTabByDefault {
            coordinator.currentView = .home
        }
    }

    func closeHello() {
        Task { @MainActor in
            withAnimation(animationLibrary.animation) {
                coordinator.helloAnimationRunning = false
                close()
            }
        }
    }
}
