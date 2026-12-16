//
//  VoiceMicrophone.swift
//  Hoverbird · Assistant
//
//  Which microphone Hoverbird listens with. By default the Mac's own: listening through Bluetooth
//  earbuds switches them to call mode, which takes up to a second (the first word can be lost) and
//  drops whatever is playing to call quality until the microphone is released.
//

import AVFoundation
import CoreAudio
import Defaults
import Foundation

enum VoiceMicrophone: String, CaseIterable {
    /// The Mac's built-in microphone (falls back to the system's when there is none, e.g. lid closed).
    case mac
    /// Whatever macOS uses for input (System Settings › Sound › Input).
    case system

    static var current: VoiceMicrophone { VoiceMicrophone(rawValue: Defaults[.voiceMicrophone]) ?? .mac }

    /// One audio device, as far as choosing a microphone goes.
    struct Device: Equatable {
        let id: AudioDeviceID
        let builtIn: Bool
        let hasInput: Bool
    }

    /// The device to listen with, or nil for the system's input. Pure, for the tests.
    static func choose(_ choice: VoiceMicrophone, from devices: [Device]) -> AudioDeviceID? {
        guard choice == .mac else { return nil }
        return devices.first { $0.builtIn && $0.hasInput }?.id
    }

    /// The device to listen with right now, or nil for the system's input.
    static func chosenDevice() -> AudioDeviceID? {
        choose(current, from: devices())
    }

    /// The name of the system's input device, for Settings ("System default (AirPods Pro)").
    static func systemInputName() -> String? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != 0 else { return nil }
        return name(of: id)
    }

    // MARK: CoreAudio

    static func devices() -> [Device] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.map { Device(id: $0, builtIn: transport(of: $0) == kAudioDeviceTransportTypeBuiltIn, hasInput: hasInput($0)) }
    }

    private static func transport(of id: AudioDeviceID) -> UInt32 {
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : 0
    }

    private static func hasInput(_ id: AudioDeviceID) -> Bool {
        var size: UInt32 = 0
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                 mScope: kAudioObjectPropertyScopeInput,
                                                 mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    static func uid(of id: AudioDeviceID) -> String? {
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }

    static func sampleRate(of id: AudioDeviceID) -> Double? {
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &rate) == noErr && rate > 0 ? rate : nil
    }

    private static func name(of id: AudioDeviceID) -> String? {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &name) == noErr, let name else { return nil }
        return name.takeRetainedValue() as String
    }
}

/// Records from one specific microphone (an input-only audio queue). AVAudioEngine can't do this: its
/// input runs inside one input+output device, and pointed at the Mac's microphone (no output) nothing
/// ran at all. Mono 32-bit float at the device's rate; audio is handed on and never kept.
final class DeviceMicrophone: @unchecked Sendable {
    let format: AVAudioFormat
    private let deviceUID: String
    private var queue: AudioQueueRef?
    private let callbackQueue = DispatchQueue(label: "app.hoverbird.voice.microphone", qos: .userInteractive)

    init?(device: AudioDeviceID) {
        guard let uid = VoiceMicrophone.uid(of: device),
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                         sampleRate: VoiceMicrophone.sampleRate(of: device) ?? 48_000,
                                         channels: 1, interleaved: false) else { return nil }
        self.deviceUID = uid
        self.format = format
    }

    /// Starts recording; `onBuffer` gets about 50 ms of audio at a time, on a background queue.
    func start(_ onBuffer: @escaping (AVAudioPCMBuffer) -> Void) throws {
        var description = AudioStreamBasicDescription(
            mSampleRate: format.sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1,
            mBitsPerChannel: 32, mReserved: 0)
        let format = self.format
        var created: AudioQueueRef?
        var status = AudioQueueNewInputWithDispatchQueue(&created, &description, 0, callbackQueue) { queue, buffer, _, _, _ in
            let frames = AVAudioFrameCount(buffer.pointee.mAudioDataByteSize / 4)
            if frames > 0, let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames), let out = pcm.floatChannelData {
                pcm.frameLength = frames
                out[0].update(from: buffer.pointee.mAudioData.assumingMemoryBound(to: Float.self), count: Int(frames))
                onBuffer(pcm)
            }
            AudioQueueEnqueueBuffer(queue, buffer, 0, nil)
        }
        guard status == noErr, let queue = created else { throw VoiceError("couldn't open the microphone (\(status))") }
        self.queue = queue
        var uid = deviceUID as CFString
        status = withUnsafePointer(to: &uid) {
            AudioQueueSetProperty(queue, kAudioQueueProperty_CurrentDevice, $0, UInt32(MemoryLayout<CFString>.size))
        }
        guard status == noErr else { stop(); throw VoiceError("couldn't use the Mac's microphone (\(status))") }
        let bytes = UInt32(format.sampleRate * 0.05) * 4
        for _ in 0..<3 {
            var buffer: AudioQueueBufferRef?
            if AudioQueueAllocateBuffer(queue, bytes, &buffer) == noErr, let buffer {
                AudioQueueEnqueueBuffer(queue, buffer, 0, nil)
            }
        }
        status = AudioQueueStart(queue, nil)
        guard status == noErr else { stop(); throw VoiceError("couldn't start the microphone (\(status))") }
    }

    func stop() {
        guard let queue else { return }
        self.queue = nil
        AudioQueueStop(queue, true)
        AudioQueueDispose(queue, true)
    }
}
