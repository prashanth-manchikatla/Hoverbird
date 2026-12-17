//
//  AskReport.swift
//  Hoverbird · Ask Hoverbird
//
//  Requests Hoverbird couldn't do, so it can learn them. Each one is kept in a small file on this Mac
//  (owner-only, the last 200): the time, the exact words, voice or typed, what Hoverbird understood and
//  why it couldn't, Hoverbird's version and build, and the macOS version. Never notification text, the
//  clipboard or anything on the screen.
//
//  The island offers Report with such a request. Only that click sends anything: the request and its
//  entry go to the developer through a small relay the developer runs (a Google Apps Script web app
//  that mails its own owner, so no address is written anywhere: not in the app, not in the repo).
//  The relay's URL is set when the app is built (HBReportEndpoint in Info.plist, from an untracked
//  file); a build without one doesn't offer Report at all.
//

import Defaults
import Foundation
import SwiftUI

/// One request Hoverbird couldn't do.
struct AskCantDoEntry: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var date = Date()
    /// The words as said or typed.
    var request: String
    /// "voice" or "typed".
    var input: String
    /// What Hoverbird made of it ("Nothing it knows", "Open app “Fooo”").
    var understood: String
    /// Why it couldn't ("No app called Fooo on this Mac").
    var reason: String
    var appVersion: String
    var appBuild: String
    var macOS: String
    var reported = false
}

/// Why a request counts as "can't do", carried by its AskOutcome until the island shows it.
struct AskCantDo: Equatable, Sendable {
    var understood: String
    var reason: String
}

@MainActor
final class AskReport: ObservableObject {
    static let shared = AskReport()
    /// Entries kept (the oldest go).
    static let keep = 200
    /// Longest request kept or sent, in characters.
    nonisolated static let longestRequest = 500
    static let fileName = "ask-cant-do.json"

    @Published private(set) var entries: [AskCantDoEntry] = []
    @Published private(set) var sending: Set<UUID> = []
    @Published private(set) var failed: Set<UUID> = []

    /// Sends one request and gives the answer (tests use their own).
    typealias Transport = @MainActor (URLRequest) async throws -> (Data, URLResponse)

    /// Where reports go (nil: this build doesn't offer Report).
    let endpoint: URL?
    private let fileURL: URL
    private let transport: Transport

    init(fileURL: URL? = nil, endpoint: URL? = AskReport.validEndpoint(Bundle.main.object(forInfoDictionaryKey: "HBReportEndpoint") as? String),
         transport: Transport? = nil) {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Hoverbird", isDirectory: true)
        self.fileURL = fileURL ?? folder.appendingPathComponent(Self.fileName)
        self.endpoint = endpoint
        // No cookies, no cache: a report carries only what it says.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        self.transport = transport ?? { try await session.data(for: $0) }
        entries = Self.load(self.fileURL)
    }

    var canReport: Bool { endpoint != nil }

    /// Only the relay's own address shape (https://script.google.com/macros/s/<id>/exec) is accepted.
    nonisolated static func validEndpoint(_ raw: String?) -> URL? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
              raw.range(of: #"^https://script\.google\.com/macros/s/[A-Za-z0-9_-]{20,}/exec$"#, options: .regularExpression) != nil
        else { return nil }
        return URL(string: raw)
    }

    // MARK: The log

    private static func load(_ url: URL) -> [AskCantDoEntry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return Array(((try? decoder.decode([AskCantDoEntry].self, from: data)) ?? []).suffix(keep))
    }

    var count: Int { entries.count }

    func entry(_ id: UUID) -> AskCantDoEntry? {
        return entries.first { $0.id == id }
    }

    /// Keeps a request Hoverbird couldn't do; returns its id for Report.
    @discardableResult
    func log(request: String, spoken: Bool, cantDo: AskCantDo, now: Date = Date()) -> UUID {
        let info = Bundle.main.infoDictionary ?? [:]
        let release = info["HBReleaseVersion"] as? String
        let version = (release?.isEmpty == false && release != "dev") ? release! : (info["CFBundleShortVersionString"] as? String ?? "?") + (release == "dev" ? " (dev)" : "")
        let entry = AskCantDoEntry(date: now, request: AskBrain.clip(request.trimmingCharacters(in: .whitespacesAndNewlines), Self.longestRequest),
                                   input: spoken ? "voice" : "typed",
                                   understood: AskBrain.clip(cantDo.understood, 200), reason: AskBrain.clip(cantDo.reason, 300),
                                   appVersion: version, appBuild: info["CFBundleVersion"] as? String ?? "?",
                                   macOS: Self.macOSVersion)
        entries = Array((entries + [entry]).suffix(Self.keep))
        save()
        return entry.id
    }

    /// Takes some requests out of the log.
    func remove(_ ids: Set<UUID>) {
        guard entries.contains(where: { ids.contains($0.id) }) else { return }
        entries.removeAll { ids.contains($0.id) }
        sending.subtract(ids)
        failed.subtract(ids)
        save()
    }

    func clear() {
        entries = []
        sending = []
        failed = []
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(entries) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try data.write(to: fileURL, options: [.atomic])
            // Only you can read it.
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            // A log that can't be written isn't worth a message; Report still sends from memory.
        }
    }

    nonisolated static var macOSVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    // MARK: Report

    /// What a report sends: the request and its entry, nothing else (no address, no name, no device id).
    nonisolated static func payload(for entry: AskCantDoEntry) -> [String: String] {
        let formatter = ISO8601DateFormatter()
        return [
            "kind": "hoverbird-ask-cant-do",
            "v": "1",
            "request": AskBrain.clip(entry.request, longestRequest),
            "input": entry.input,
            "understood": entry.understood,
            "reason": entry.reason,
            "version": entry.appVersion,
            "build": entry.appBuild,
            "macos": entry.macOS,
            "date": formatter.string(from: entry.date),
        ]
    }

    /// The latest request that wasn't reported yet, from the last 10 minutes ("report that").
    func latestUnreported(now: Date = Date()) -> AskCantDoEntry? {
        return entries.last { !$0.reported && now.timeIntervalSince($0.date) < 600 }
    }

    func isSent(_ id: UUID) -> Bool { entry(id)?.reported == true }

    /// Sends one entry (only ever from Report, or "report that"). True when the relay took it.
    @discardableResult
    func send(_ id: UUID) async -> Bool {
        guard let endpoint, let entry = entries.first(where: { $0.id == id }), !sending.contains(id) else { return false }
        if entry.reported { return true }
        sending.insert(id)
        failed.remove(id)
        defer { sending.remove(id) }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: Self.payload(for: entry), options: [.sortedKeys])
        do {
            // The relay answers through one redirect (Apps Script), which URLSession follows.
            let (data, response) = try await transport(request)
            let ok = (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } == true && Self.relayAccepted(data)
            if ok {
                if let index = entries.firstIndex(where: { $0.id == id }) {
                    entries[index].reported = true
                    save()
                }
            } else {
                failed.insert(id)
            }
            return ok
        } catch {
            failed.insert(id)
            return false
        }
    }

    /// The relay says {"ok": true}.
    nonisolated static func relayAccepted(_ data: Data) -> Bool {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return (json["ok"] as? Bool) == true
    }
}

// MARK: - In the island

/// Report, a line saying what's sent, then "Sent — thanks".
struct AskReportRow: View {
    let id: UUID
    @ObservedObject private var report = AskReport.shared

    var body: some View {
        HStack(spacing: 8) {
            if report.isSent(id) {
                Label("Sent — thanks", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.green)
            } else if report.sending.contains(id) {
                ProgressView().controlSize(.small)
                Text("Sending…").font(.system(size: 11)).foregroundStyle(.secondary)
            } else {
                Button {
                    Task { await AskReport.shared.send(id) }
                } label: {
                    Label(report.failed.contains(id) ? "Try again" : "Report", systemImage: "paperplane.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .help("Send this request to Hoverbird's developer, so a later version can do it")
                Text(report.failed.contains(id) ? "Couldn't send. Check the internet and try again." : "Sends what you asked and Hoverbird's version")
                    .font(.system(size: 10.5))
                    .foregroundStyle(report.failed.contains(id) ? Color.orange : Color.secondary)
                    .lineLimit(1)
            }
        }
    }
}
