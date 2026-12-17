//
//  SmartTranslator.swift
//  Hoverbird · Smart Actions
//
//  Translate uses Apple's on-device translator (Translation framework), not the language model:
//  it knows many more languages (Hindi among them) and works even with Apple Intelligence off.
//  A language that isn't on the Mac yet has to be downloaded once in System Settings: a session an
//  app makes by itself can't download (TranslationSession.canRequestDownloads is false).
//

import AppKit
import Foundation
import NaturalLanguage
import Translation

enum SmartTranslator {
    enum Outcome: Equatable {
        case translated(text: String, from: String)
        case alreadyIn(String)
        /// Language pair supported, not downloaded yet.
        case needsDownload(String)
        case unsupported(String)
        case failed(String)
    }

    static func detectLanguage(of text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(2_000)))
        return recognizer.dominantLanguage?.rawValue
    }

    /// Translates paragraph by paragraph; `progress` gets the text translated so far.
    @MainActor
    static func translate(_ text: String, to targetCode: String, progress: @escaping @MainActor (String) -> Void) async -> Outcome {
        guard #available(macOS 26.0, *) else { return .failed("Translate needs macOS 26 Tahoe.") }
        let targetName = SmartLanguages.name(of: targetCode)
        guard let sourceCode = detectLanguage(of: text) else { return .failed("Couldn't tell which language this is.") }
        let sourceName = SmartLanguages.name(of: sourceCode)
        let source = Locale.Language(identifier: sourceCode)
        let target = Locale.Language(identifier: targetCode)
        if source.languageCode == target.languageCode && (source.script == nil || target.script == nil || source.script == target.script) {
            return .alreadyIn(targetName)
        }
        let status = await LanguageAvailability().status(from: source, to: target)
        switch status {
        case .installed:
            break
        case .supported:
            return .needsDownload("\(sourceName) → \(targetName)")
        case .unsupported:
            return .unsupported("Apple's translator can't translate \(sourceName) to \(targetName) yet.")
        @unknown default:
            return .failed("Apple's translator isn't available.")
        }
        let session = TranslationSession(installedSource: source, target: target)
        var done: [String] = []
        do {
            for paragraph in text.components(separatedBy: "\n") {
                try Task.checkCancellation()
                if paragraph.trimmingCharacters(in: .whitespaces).isEmpty {
                    done.append(paragraph)
                    continue
                }
                let response = try await session.translate(paragraph)
                done.append(response.targetText)
                progress(done.joined(separator: "\n"))
            }
        } catch is CancellationError {
            return .failed("Stopped")
        } catch {
            return .failed("Couldn't translate: \(error.localizedDescription)")
        }
        return .translated(text: done.joined(separator: "\n"), from: sourceName)
    }

    /// Where languages for Apple's translator are downloaded:
    /// System Settings › General › Language & Region › Translation Languages.
    static func openTranslationLanguages() {
        for raw in ["x-apple.systempreferences:com.apple.Localization-Settings.extension", "x-apple.systempreferences:"] {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) { return }
        }
    }
}
