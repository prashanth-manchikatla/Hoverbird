//
//  AssistantSettings.swift
//  Hoverbird · Assistant
//
//  Settings shared by every AI and voice feature (Settings › AI & Voice).
//  Each feature keeps its own keys with its own prefix (smartActions…, rubberBird…).
//

import Defaults
import Foundation

extension Defaults.Keys {
    /// Master switch: Hoverbird's AI features (Smart Actions, Rubber Bird, …) use Apple's on-device model.
    static let assistantEnabled = Key<Bool>("assistantEnabled", default: true)
    /// Talking to Hoverbird (push-to-talk). Speech is turned into text on this Mac; audio is never kept.
    static let voiceEnabled = Key<Bool>("voiceEnabled", default: true)
    /// The speech language, e.g. "en_IN". Empty = automatic (your Mac's English, else US English).
    static let voiceLocale = Key<String>("voiceLocale", default: "")
}
