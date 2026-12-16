//
//  VoiceInput.swift
//  Hoverbird · Assistant
//
//  Talk to Hoverbird: push-to-talk speech → text, on this Mac (Speech framework's SpeechAnalyzer +
//  SpeechTranscriber, macOS 26+). Every voice feature uses this one listener; one feature (the
//  "owner") listens at a time.
//
//  Privacy: audio goes from the microphone straight into Apple's on-device recognizer and is never
//  written anywhere. Nothing runs, and nothing is held in memory, unless a feature is listening:
//  the audio engine, the recognizer and its model are made on start and released on stop.
//

import AVFoundation
import Defaults
import Foundation
import Speech

enum VoiceState: Equatable, Sendable {
    case idle
    case starting
    case listening
    case finishing
    case failed(String)
}

/// Whether listening can start, and if not, what to tell the user.
enum VoiceReadiness: Equatable, Sendable {
    case ready
    case turnedOff
    case needsMacOS26
    case micDenied
    case micMuted
    /// The language is supported but not on this Mac yet; Hoverbird downloads it when you start.
    case needsDownload(String)
    case unsupported(String)

    var canStart: Bool {
        switch self {
        case .ready, .needsDownload: return true
        default: return false
        }
    }

    var message: String {
        switch self {
        case .ready: return "Ready"
        case .turnedOff: return "Voice is off in Settings › AI & Voice."
        case .needsMacOS26: return "Talking to Hoverbird needs macOS 26 Tahoe."
        case .micDenied: return "Hoverbird isn't allowed to use the microphone. Allow it in System Settings › Privacy & Security › Microphone."
        case .micMuted: return "The microphone is muted (⌃⌥M). Unmute it to talk."
        case .needsDownload(let name): return "\(name) speech will download the first time you talk (once)."
        case .unsupported(let name): return "\(name) isn't supported for on-device speech yet."
        }
    }
}

@MainActor
final class VoiceInput: ObservableObject {
    static let shared = VoiceInput()

    @Published private(set) var state: VoiceState = .idle
    /// Everything heard so far: final words plus the words still being worked out.
    @Published private(set) var transcript = ""
    /// Microphone level 0…1 while listening, for animation.
    @Published private(set) var level: Float = 0
    /// Which feature is listening ("smartActions", "rubberBird", "settingsTest").
    private(set) var owner: String?

    var isListening: Bool { state == .starting || state == .listening }

    /// A SpeechEngine on macOS 26 while listening, else nil.
    private var engine: AnyObject?
    private var generation = 0
    private var lastWords = Date()
    private var pauseWatch: Task<Void, Never>?
    private var safetyStop: Task<Void, Never>?

    /// Listening stops by itself after this long, in case a feature forgets to stop it.
    static let maxListen: TimeInterval = 120

    private init() {}

    /// The language speech is heard in: the one picked in Settings, else this Mac's English, else US English.
    static func preferredLocale() -> Locale {
        let saved = Defaults[.voiceLocale]
        if !saved.isEmpty { return Locale(identifier: saved) }
        let current = Locale.current
        if current.language.languageCode?.identifier == "en" { return current }
        return Locale(identifier: "en_US")
    }

    nonisolated static func displayName(of locale: Locale) -> String {
        Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }

    func readiness() async -> VoiceReadiness {
        guard Defaults[.voiceEnabled] else { return .turnedOff }
        guard #available(macOS 26.0, *) else { return .needsMacOS26 }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .denied, .restricted: return .micDenied
        default: break
        }
        if MicCameraMonitor.shared.isMuted { return .micMuted }
        return await SpeechEngine.readiness(for: Self.preferredLocale())
    }

    /// Starts listening for `owner`; another owner's listening is cancelled first.
    /// `onPause` fires once, `pauseAfter` seconds after the last new words (only after some were heard).
    @discardableResult
    func start(owner: String, pauseAfter: TimeInterval? = nil, onPause: (() -> Void)? = nil) async -> Bool {
        if engine != nil || isListening || state == .finishing { cancel() }
        generation += 1
        let mine = generation
        self.owner = owner
        transcript = ""
        level = 0
        state = .starting

        let ready = await readiness()
        guard mine == generation else { return false }
        guard ready.canStart else { return fail(ready.message) }
        // The first time, macOS asks for the microphone (the user just pressed talk, so it's expected).
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            guard mine == generation else { return false }
            guard allowed else { return fail(VoiceReadiness.micDenied.message) }
        }
        guard #available(macOS 26.0, *) else { return fail(VoiceReadiness.needsMacOS26.message) }

        let speech = SpeechEngine(
            locale: Self.preferredLocale(),
            onText: { [weak self] text in self?.heard(text, generation: mine) },
            onLevel: { [weak self] value in
                guard let self, self.generation == mine else { return }
                self.level = value
            })
        engine = speech
        MicCameraMonitor.shared.hoverbirdListening = true
        do {
            try await speech.start()
        } catch {
            await speech.cancel()
            guard mine == generation else { return false }
            engine = nil
            MicCameraMonitor.shared.hoverbirdListening = false
            return fail("Couldn't start listening: \(error.localizedDescription)")
        }
        guard mine == generation else {
            await speech.cancel()
            return false
        }
        state = .listening
        lastWords = Date()
        if let pauseAfter, let onPause {
            pauseWatch = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard let self, self.generation == mine, self.state == .listening else { return }
                    let heardSomething = !self.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    if heardSomething && Date().timeIntervalSince(self.lastWords) >= pauseAfter {
                        onPause()
                        return
                    }
                }
            }
        }
        safetyStop = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.maxListen))
            guard let self, self.generation == mine, self.isListening else { return }
            _ = await self.stop()
        }
        return true
    }

    /// Stops listening and returns the final text. The microphone and recognizer are released.
    @discardableResult
    func stop() async -> String {
        pauseWatch?.cancel()
        safetyStop?.cancel()
        if state == .starting {
            // Not listening yet: nothing was heard, so stop means cancel (start() sees it and gives up).
            cancel()
            return ""
        }
        let mine = generation
        guard #available(macOS 26.0, *), let speech = engine as? SpeechEngine else {
            if isListening || state == .finishing { state = .idle }
            return transcript
        }
        state = .finishing
        let finalText = await speech.finish()
        guard mine == generation else { return finalText }
        engine = nil
        MicCameraMonitor.shared.hoverbirdListening = false
        if !finalText.isEmpty { transcript = finalText }
        transcript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        level = 0
        state = .idle
        owner = nil
        return transcript
    }

    /// Drops everything now (no final text).
    func cancel() {
        generation += 1
        pauseWatch?.cancel()
        safetyStop?.cancel()
        if #available(macOS 26.0, *), let speech = engine as? SpeechEngine {
            Task { await speech.cancel() }
        }
        engine = nil
        MicCameraMonitor.shared.hoverbirdListening = false
        level = 0
        owner = nil
        if state != .idle { state = .idle }
    }

    private func heard(_ text: String, generation mine: Int) {
        guard mine == generation, text != transcript else { return }
        transcript = text
        lastWords = Date()
    }

    private func fail(_ message: String) -> Bool {
        state = .failed(message)
        owner = nil
        level = 0
        return false
    }
}

// MARK: - The recognizer (macOS 26)

@available(macOS 26.0, *)
final class SpeechEngine {
    private let locale: Locale
    private let onText: @MainActor (String) -> Void
    private let onLevel: @MainActor (Float) -> Void
    private var analyzer: SpeechAnalyzer?
    private var audioEngine: AVAudioEngine?
    private var deviceMicrophone: DeviceMicrophone?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<String, Never>?

    init(locale: Locale, onText: @escaping @MainActor (String) -> Void, onLevel: @escaping @MainActor (Float) -> Void) {
        self.locale = locale
        self.onText = onText
        self.onLevel = onLevel
    }

    static func readiness(for locale: Locale) async -> VoiceReadiness {
        let name = VoiceInput.displayName(of: locale)
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { return .unsupported(name) }
        let installed = await SpeechTranscriber.installedLocales
        let id = supported.identifier(.bcp47)
        return installed.contains { $0.identifier(.bcp47) == id } ? .ready : .needsDownload(name)
    }

    func start() async throws {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw VoiceError("\(VoiceInput.displayName(of: locale)) isn't supported for on-device speech")
        }
        // .fastResults: without it the words only arrive when you stop talking (measured: none during
        // 4 s of speech), so nothing showed while you spoke and "stop when you pause" never fired.
        let transcriber = SpeechTranscriber(locale: supported, transcriptionOptions: [],
                                            reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        // The language model downloads once (no prompt); English is usually already there.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw VoiceError("no audio format for the recognizer")
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        input = continuation

        let onText = self.onText
        results = Task {
            var finished = ""
            do {
                for try await result in transcriber.results {
                    let piece = String(result.text.characters)
                    if result.isFinal {
                        finished = SpeechEngine.join(finished, piece)
                        await onText(finished)
                    } else {
                        await onText(SpeechEngine.join(finished, piece))
                    }
                }
            } catch {}
            return finished.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        try await analyzer.start(inputSequence: stream)

        // Microphone → the recognizer's format → the recognizer. Audio is never stored.
        // The Mac's own microphone when chosen (earbuds stay out of call mode), else the system's input.
        if let device = VoiceMicrophone.chosenDevice(), let microphone = DeviceMicrophone(device: device) {
            let pipe = AudioPipe(from: microphone.format, to: format, into: continuation, onLevel: onLevel)
            do {
                try microphone.start { buffer in pipe.push(buffer) }
                deviceMicrophone = microphone
                return
            } catch {
                // fall through to the system's input rather than not listening
            }
        }
        let engine = AVAudioEngine()
        let node = engine.inputNode
        let micFormat = node.outputFormat(forBus: 0)
        guard micFormat.sampleRate > 0, micFormat.channelCount > 0 else { throw VoiceError("no microphone found") }
        let pipe = AudioPipe(from: micFormat, to: format, into: continuation, onLevel: onLevel)
        node.installTap(onBus: 0, bufferSize: 4096, format: micFormat) { buffer, _ in pipe.push(buffer) }
        engine.prepare()
        try engine.start()
        audioEngine = engine
    }

    /// Stops the microphone, lets the recognizer finish the last words, returns the whole text.
    func finish() async -> String {
        stopMicrophone()
        input?.finish()
        if let analyzer {
            // Stop never waits more than 3 s for the last words, even if the microphone delivered nothing.
            let watchdog = Task {
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                await analyzer.cancelAndFinishNow()
            }
            try? await analyzer.finalizeAndFinishThroughEndOfInput()
            watchdog.cancel()
        }
        let text = await results?.value ?? ""
        release()
        return text
    }

    func cancel() async {
        stopMicrophone()
        input?.finish()
        await analyzer?.cancelAndFinishNow()
        results?.cancel()
        release()
    }

    private func stopMicrophone() {
        deviceMicrophone?.stop()
        deviceMicrophone = nil
        guard let audioEngine else { return }
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.stop()
        self.audioEngine = nil
    }

    private func release() {
        analyzer = nil
        input = nil
        results = nil
    }

    static func join(_ head: String, _ tail: String) -> String {
        guard !head.isEmpty else { return tail }
        guard !tail.isEmpty else { return head }
        if head.last?.isWhitespace == true || tail.first?.isWhitespace == true { return head + tail }
        return head + " " + tail
    }
}

struct VoiceError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Runs on the audio thread: converts each microphone buffer to the recognizer's format, hands it
/// over, and reports the level (about 15 times a second).
@available(macOS 26.0, *)
private final class AudioPipe: @unchecked Sendable {
    private let converter: AVAudioConverter?
    private let outFormat: AVAudioFormat
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let onLevel: @MainActor (Float) -> Void
    private var lastLevel: CFAbsoluteTime = 0

    init(from: AVAudioFormat, to: AVAudioFormat, into continuation: AsyncStream<AnalyzerInput>.Continuation,
         onLevel: @escaping @MainActor (Float) -> Void) {
        converter = from == to ? nil : AVAudioConverter(from: from, to: to)
        outFormat = to
        self.continuation = continuation
        self.onLevel = onLevel
    }

    func push(_ buffer: AVAudioPCMBuffer) {
        reportLevel(buffer)
        guard let out = convert(buffer) else { return }
        continuation.yield(AnalyzerInput(buffer: out))
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let converter else {
            // Same format: hand over a copy (the engine reuses its buffers).
            guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else { return nil }
            copy.frameLength = buffer.frameLength
            let frames = Int(buffer.frameLength)
            let channels = Int(buffer.format.channelCount)
            if let src = buffer.floatChannelData, let dst = copy.floatChannelData {
                for c in 0..<channels { dst[c].update(from: src[c], count: frames) }
            } else if let src = buffer.int16ChannelData, let dst = copy.int16ChannelData {
                for c in 0..<channels { dst[c].update(from: src[c], count: frames) }
            } else {
                return nil
            }
            return copy
        }
        let ratio = outFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return nil }
        var handedOver = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, inputStatus in
            if handedOver {
                inputStatus.pointee = .noDataNow
                return nil
            }
            handedOver = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, error == nil, out.frameLength > 0 else { return nil }
        return out
    }

    private func reportLevel(_ buffer: AVAudioPCMBuffer) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastLevel >= 1.0 / 15.0, let samples = buffer.floatChannelData?[0] else { return }
        lastLevel = now
        let count = Int(buffer.frameLength)
        guard count > 0 else { return }
        var sum: Float = 0
        for i in 0..<count { sum += samples[i] * samples[i] }
        let rms = (sum / Float(count)).squareRoot()
        let decibels = 20 * log10(max(rms, 0.000_01))
        let value = max(0, min(1, (decibels + 50) / 45))
        let onLevel = self.onLevel
        Task { @MainActor in onLevel(value) }
    }
}
