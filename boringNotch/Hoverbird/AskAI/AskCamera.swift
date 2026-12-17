//
//  AskCamera.swift
//  Hoverbird · Ask Hoverbird
//
//  "Take a picture", "take a selfie", "record a 10 second video", "record video for 2 minutes": the
//  Mac's camera through Hoverbird's own camera (WebcamManager), saved where the Camera tab saves, with
//  the mirror showing in the island the whole time. Rules:
//  - nothing is captured unless the mirror shows in the island (AskHoverbird checks just before);
//  - a photo comes after a 3-second countdown, a video shows the time left and stops by itself (at
//    most 10 minutes); "stop", Esc, the Stop button or talking to Hoverbird again ends it early, and
//    what was recorded is kept (it was recorded with the mirror showing);
//  - if the island closes, a photo countdown is cancelled (nothing is taken);
//  - the camera goes off afterwards, unless the island's mirror had it on already.
//

import AVFoundation
import AppKit
import Combine
import SwiftUI

@MainActor
final class AskCamera: ObservableObject {
    static let shared = AskCamera()
    /// Seconds counted down before a photo.
    static let countdownSeconds = 3
    /// The longest camera video Ask records (the user's choice: 10 minutes).
    nonisolated static let longestVideo = 600

    /// How long a video records: what was asked, at least a second, at most longestVideo (true when it
    /// was cut to that); nothing asked: until stopped, at most longestVideo.
    nonisolated static func videoLength(_ asked: Int?) -> (seconds: Int, cut: Bool) {
        guard let asked else { return (longestVideo, false) }
        return (min(max(asked, 1), longestVideo), asked > longestVideo)
    }
    /// How long the camera may take to start.
    static let startTimeout: TimeInterval = 5

    enum Stage: Equatable {
        case idle
        /// Turning the camera on (macOS may ask once to allow it).
        case starting(AskCameraShot)
        /// Photo in n…
        case countdown(Int)
        /// A video is being recorded; `length` = when it stops by itself.
        case recording(length: Int)
        /// Writing the file.
        case saving(isVideo: Bool)
        case saved(URL, isVideo: Bool)
        case failed(String)
    }

    @Published private(set) var stage: Stage = .idle
    /// When the video started (for the time left).
    @Published private(set) var recordingStarted: Date?
    /// The video was shortened to the longest Ask records.
    @Published private(set) var clamped = false

    /// AskHoverbird: the mirror shows in the island right now (the camera view is on screen).
    var previewShowing: () -> Bool = { false }
    /// AskHoverbird: something changed that the island should know (saved, failed).
    var onFinish: ((Stage) -> Void)?

    private var work: Task<Void, Never>?
    /// Hoverbird turned the camera on for this; it goes off again afterwards.
    private var startedSession = false
    private var generation = 0

    private var webcam: WebcamManager { WebcamManager.shared }

    private init() {}

    /// Taking a photo or recording (or about to): the island has to stay open with the mirror.
    var isBusy: Bool {
        switch stage {
        case .starting, .countdown, .recording, .saving: return true
        default: return false
        }
    }

    var isRecording: Bool {
        if case .recording = stage { return true }
        return false
    }

    /// Why the camera can't be used now, or nil.
    static func problem() -> AskOutcome? {
        if WebcamManager.shared.isRecording && !AskCamera.shared.isRecording {
            return .problem("The camera is already recording", "Stop that video first (the red button on the mirror).")
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted:
            var outcome = AskOutcome.problem("Hoverbird isn't allowed to use the camera", "Allow it in System Settings › Privacy & Security › Camera.")
            outcome.buttons = [AskButton(title: "Permissions", symbol: "lock.shield", action: .openSettings("Permissions"))]
            outcome.closeAfter = nil
            return outcome
        default:
            break
        }
        if AVCaptureDevice.default(for: .video) == nil {
            return .problem("No camera found", "Connect a camera, or open the lid.")
        }
        return nil
    }

    /// Starts a photo or a video. The island shows AskCameraView meanwhile (AskHoverbird presents it).
    func begin(_ shot: AskCameraShot) {
        cancelWork()
        generation += 1
        let mine = generation
        clamped = false
        recordingStarted = nil
        stage = .starting(shot)
        work = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.run(shot, generation: mine)
        }
    }

    private func run(_ shot: AskCameraShot, generation mine: Int) async {
        guard await cameraAllowed() else {
            finish(.failed("Hoverbird isn't allowed to use the camera"), generation: mine)
            return
        }
        guard mine == generation else { return }
        if !webcam.isSessionRunning {
            startedSession = true
            webcam.authorizationStatus = .authorized
            webcam.checkCameraAvailability()
            webcam.startSession()
        }
        // The camera is on and its picture is coming in.
        let deadline = Date().addingTimeInterval(Self.startTimeout)
        while !(webcam.isSessionRunning && webcam.canCapture) && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(100))
            guard mine == generation else { return }
        }
        guard webcam.isSessionRunning, webcam.canCapture else {
            finish(.failed("The camera didn't start"), generation: mine)
            return
        }
        switch shot {
        case .photo:
            for n in stride(from: Self.countdownSeconds, through: 1, by: -1) {
                stage = .countdown(n)
                try? await Task.sleep(for: .seconds(1))
                guard mine == generation else { return }
            }
            guard previewShowing() else {
                finish(.failed("The mirror wasn't showing, so no photo was taken"), generation: mine)
                return
            }
            let before = webcam.lastCameraCapture
            stage = .saving(isVideo: false)
            webcam.capturePhoto()
            await waitForSave(after: before, timeout: 6, isVideo: false, generation: mine)
        case .video(let asked):
            let (length, cut) = Self.videoLength(asked)
            clamped = cut
            // A moment to see yourself before it starts.
            try? await Task.sleep(for: .milliseconds(500))
            guard mine == generation else { return }
            guard previewShowing() else {
                finish(.failed("The mirror wasn't showing, so nothing was recorded"), generation: mine)
                return
            }
            let before = webcam.lastCameraCapture
            webcam.startRecording()
            // macOS may ask once to allow the microphone first; recording starts after that answer.
            let started = Date()
            while !webcam.isRecording && Date().timeIntervalSince(started) < 30 {
                try? await Task.sleep(for: .milliseconds(100))
                guard mine == generation else { return }
            }
            guard webcam.isRecording else {
                finish(.failed("The video didn't start"), generation: mine)
                return
            }
            recordingStarted = webcam.recordingStart ?? Date()
            stage = .recording(length: length)
            while webcam.isRecording, let start = recordingStarted, Date().timeIntervalSince(start) < Double(length) {
                try? await Task.sleep(for: .milliseconds(200))
                guard mine == generation, isRecording else { return }
                // Hoverbird never keeps recording without the mirror in view.
                if !previewShowing() { break }
            }
            stage = .saving(isVideo: true)
            webcam.stopRecording()
            await waitForSave(after: before, timeout: 10, isVideo: true, generation: mine)
        }
    }

    /// Camera permission: asks macOS once if it never asked (its own prompt, said so in the island).
    private func cameraAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    private func waitForSave(after before: URL?, timeout: TimeInterval, isVideo: Bool, generation mine: Int) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let url = webcam.lastCameraCapture, url != before {
                finish(.saved(url, isVideo: isVideo), generation: mine)
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
            guard mine == generation else { return }
        }
        finish(.failed(isVideo ? "The video couldn't be saved" : "The photo couldn't be saved"), generation: mine)
    }

    /// The Stop button, a spoken "stop", Esc: a video stops and is kept; a countdown is cancelled.
    func stop() {
        switch stage {
        case .recording:
            // run() sees the stage change and saves.
            stage = .saving(isVideo: true)
            let before = webcam.lastCameraCapture
            let mine = generation
            cancelWork()
            webcam.stopRecording()
            work = Task { @MainActor [weak self] in
                await self?.waitForSave(after: before, timeout: 10, isVideo: true, generation: mine)
            }
        case .starting, .countdown:
            cancel()
        default:
            break
        }
    }

    /// The mirror is going away (the island closed, another section, talking again): a video is kept,
    /// a photo that wasn't taken yet isn't.
    func endEarly() {
        if isRecording { stop() } else if isBusy, stage != .saving(isVideo: true), stage != .saving(isVideo: false) { cancel() }
    }

    /// Nothing more is taken; the camera goes off if Hoverbird turned it on.
    func cancel() {
        cancelWork()
        generation += 1
        if webcam.isRecording, isRecording { webcam.stopRecording() }
        stage = .idle
        recordingStarted = nil
        releaseCamera()
    }

    /// Forgets a finished photo or video (the island moved on).
    func reset() {
        guard !isBusy else { return }
        stage = .idle
        recordingStarted = nil
    }

    private func finish(_ stage: Stage, generation mine: Int) {
        guard mine == generation else { return }
        self.stage = stage
        recordingStarted = nil
        releaseCamera()
        onFinish?(stage)
    }

    private func releaseCamera() {
        guard startedSession else { return }
        startedSession = false
        webcam.stopSession() // waits for a video still being written (WebcamManager)
    }

    private func cancelWork() {
        work?.cancel()
        work = nil
    }

    /// Seconds of video left.
    func secondsLeft(now: Date = Date()) -> Int? {
        guard case .recording(let length) = stage, let start = recordingStarted else { return nil }
        return max(0, length - Int(now.timeIntervalSince(start)))
    }
}

// MARK: - In the island

/// The mirror with the countdown, the time left, or the photo or video that was saved.
struct AskCameraView: View {
    @ObservedObject private var camera = AskCamera.shared
    @ObservedObject private var webcam = WebcamManager.shared
    let heard: String

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                mirror
                if case .countdown(let n) = camera.stage {
                    Text("\(n)")
                        .font(.system(size: 46, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 6)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.smooth(duration: 0.25), value: n)
                }
            }
            .frame(width: 104, height: 104)
            VStack(alignment: .leading, spacing: 5) {
                if !heard.isEmpty {
                    Text("“\(heard)”")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if camera.isRecording {
                    // The time left ticks.
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        Text(title(at: context.date))
                            .font(.system(size: 17, weight: .semibold).monospacedDigit())
                            .lineLimit(1)
                    }
                } else {
                    Text(title(at: Date()))
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(2)
                }
                if let detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                Button { AskHoverbird.shared.close() } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(camera.isRecording ? "Stop and close (Esc)" : "Close (Esc)")
                Spacer(minLength: 0)
                buttons
            }
        }
        .padding(.horizontal, 6)
    }

    @ViewBuilder
    private var mirror: some View {
        switch camera.stage {
        case .saved(let url, false):
            if let image = NSImage(contentsOf: url) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 104, height: 104)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                placeholder("photo")
            }
        case .saved(_, true):
            placeholder("video.fill")
        case .failed:
            placeholder("video.slash")
        default:
            CameraPreviewView(webcamManager: webcam)
                .frame(width: 104, height: 104)
        }
    }

    private func placeholder(_ symbol: String) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.white.opacity(0.08))
            .overlay(Image(systemName: symbol).font(.system(size: 30)).foregroundStyle(.secondary))
            .frame(width: 104, height: 104)
    }

    private func title(at date: Date) -> String {
        switch camera.stage {
        case .idle: return "Camera"
        case .starting: return "Getting the camera ready…"
        case .countdown(let n): return "Smile · photo in \(n)"
        case .recording:
            return AskCamera.clock(camera.secondsLeft(now: date)).map { "Recording · \($0) left" } ?? "Recording"
        case .saving(let isVideo): return isVideo ? "Saving the video…" : "Saving the photo…"
        case .saved(_, let isVideo): return isVideo ? "Video saved" : "Photo saved"
        case .failed(let why): return why
        }
    }

    private var detail: String? {
        switch camera.stage {
        case .starting:
            return AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined
                ? "macOS asks once to allow the camera for Hoverbird: click Allow." : nil
        case .countdown: return "Look at the camera."
        case .recording:
            var text = "Say “stop” or press Stop to end it early."
            if camera.clamped { text = "The longest is 10 min. " + text }
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined { text = "macOS may ask to allow the microphone. " + text }
            return text
        case .saved(let url, _): return url.lastPathComponent
        case .failed: return "Nothing was taken."
        default: return nil
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch camera.stage {
        case .recording:
            chip("Stop", "stop.fill") { camera.stop() }
        case .countdown, .starting:
            chip("Cancel", "xmark") { AskHoverbird.shared.close() }
        case .saved(let url, _):
            chip("Open", "arrow.up.forward.app") { NSWorkspace.shared.open(url) }
            chip("Show in Finder", "folder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        default:
            EmptyView()
        }
    }

    private func chip(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
    }
}

extension AskCamera {
    /// 7 → "0:07", 120 → "2:00".
    nonisolated static func clock(_ seconds: Int?) -> String? {
        guard let seconds else { return nil }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
