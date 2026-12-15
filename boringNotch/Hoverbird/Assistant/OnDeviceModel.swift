//
//  OnDeviceModel.swift
//  Hoverbird · Assistant
//
//  Apple's on-device language model (Foundation Models, macOS 26+), behind HoverbirdAI.
//  FoundationModels is weak-linked (Scripts/lib/swiftc-common.sh), so Hoverbird still launches on
//  macOS 14 and 15; everything here is only reached after an `#available(macOS 26.0, *)` check.
//

import Foundation
import FoundationModels

@available(macOS 26.0, *)
enum OnDeviceModel {
    typealias Session = LanguageModelSession

    static func status() -> AIStatus {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .ready
        case .unavailable(.appleIntelligenceNotEnabled):
            return .appleIntelligenceOff
        case .unavailable(.deviceNotEligible):
            return .notEligible
        case .unavailable(.modelNotReady):
            return .modelDownloading
        case .unavailable(let other):
            return .unavailable(String(describing: other))
        }
    }

    static func model(for purpose: AIPurpose) -> SystemLanguageModel {
        switch purpose {
        case .general: return .default
        case .transform: return SystemLanguageModel(guardrails: .permissiveContentTransformations)
        }
    }

    static func session(instructions: String, purpose: AIPurpose) -> LanguageModelSession {
        LanguageModelSession(model: model(for: purpose), instructions: instructions)
    }

    static func options(maxAnswerTokens: Int, steady: Bool = false) -> GenerationOptions {
        steady ? GenerationOptions(sampling: .greedy, maximumResponseTokens: maxAnswerTokens)
               : GenerationOptions(maximumResponseTokens: maxAnswerTokens)
    }

    static func stream(prompt: String, instructions: String, purpose: AIPurpose, maxAnswerTokens: Int,
                       steady: Bool = false) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                let session = session(instructions: instructions, purpose: purpose)
                do {
                    for try await snapshot in session.streamResponse(to: prompt, options: options(maxAnswerTokens: maxAnswerTokens, steady: steady)) {
                        continuation.yield(snapshot.content)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: map(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Apple's errors in words a person can act on.
    static func map(_ error: Error) -> AIError {
        if let already = error as? AIError { return already }
        if error is CancellationError { return .cancelled }
        if let generation = error as? LanguageModelSession.GenerationError {
            switch generation {
            case .exceededContextWindowSize:
                return .tooLong
            case .guardrailViolation:
                return AIError(message: "Apple's on-device model won't work on this text (its safety filter stepped in).")
            case .refusal:
                return AIError(message: "Apple's on-device model declined this one. Try asking another way.")
            case .unsupportedLanguageOrLocale:
                return AIError(message: "Apple's on-device model doesn't read this language yet.")
            case .assetsUnavailable:
                return AIError(message: "Apple's on-device model isn't ready yet (macOS may still be downloading it).")
            case .rateLimited:
                return AIError(message: "Apple's model is busy right now. Try again in a moment.")
            case .concurrentRequests:
                return AIError(message: "Still working on the last request.")
            case .decodingFailure, .unsupportedGuide:
                return AIError(message: "The model's answer came out garbled. Try again.")
            @unknown default:
                return AIError(message: "Apple's on-device model couldn't answer (\(generation.localizedDescription)).")
            }
        }
        return AIError(message: "Apple's on-device model couldn't answer (\(error.localizedDescription)).")
    }
}

@available(macOS 26.0, *)
extension OnDeviceModel {
    /// Structured answers from a schema built at run time (DynamicGenerationSchema). The `@Generable`
    /// macro would be neater, but its plugin ships only with Xcode; Hoverbird builds with the
    /// Command Line Tools.
    static func fill(_ fields: [AIField], prompt: String, instructions: String, purpose: AIPurpose) async throws -> AIFilled {
        let properties = fields.map { field in
            DynamicGenerationSchema.Property(
                name: field.name, description: field.description,
                schema: field.isList ? DynamicGenerationSchema(arrayOf: DynamicGenerationSchema(type: String.self))
                                     : DynamicGenerationSchema(type: String.self))
        }
        do {
            let schema = try GenerationSchema(root: DynamicGenerationSchema(name: "Answer", properties: properties), dependencies: [])
            let content = try await session(instructions: instructions, purpose: purpose)
                .respond(to: prompt, schema: schema, options: options(maxAnswerTokens: 800, steady: true)).content
            var filled = AIFilled()
            for field in fields {
                if field.isList {
                    filled.lists[field.name] = ((try? content.value([String].self, forProperty: field.name)) ?? [])
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                } else {
                    filled.text[field.name] = ((try? content.value(String.self, forProperty: field.name)) ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            return filled
        } catch {
            throw map(error)
        }
    }
}
