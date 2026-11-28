//
//  DiagnosticsRedactor.swift
//  Hoverbird
//
//  The diagnostics file is made to be shared (the bug form asks for it), so personal details are
//  masked before it's written: your name and account name, this Mac's name, your Wi-Fi network,
//  your Bluetooth devices, e-mail addresses, phone numbers and long numbers (one-time codes, order
//  and account numbers). Notification Center's tree keeps only its structure — never the text of
//  a notification — and of the playing app's menus only the playback ones are listed (never
//  History or Bookmarks).
//

import Foundation

enum DiagnosticsRedactor {
    static let masked = "‹redacted›"
    static let number = "‹number›"
    static let email = "‹email›"

    /// The playing app's menus worth listing (the ones Hoverbird's media controls use). Not Window:
    /// it lists the open windows' titles, which for a browser are the pages you have open.
    static let playbackMenus: Set<String> = ["Controls", "Playback", "Play", "Video", "View", "Go"]

    /// Masks `secrets` (exact strings, case-insensitive, longest first) and personal patterns.
    /// Element frames — `frame=(x,y wxh)` — are geometry and stay readable.
    static func redact(_ text: String, secrets: [String]) -> String {
        // Park the frames (a marker without digits) so the number rules don't touch them.
        let marker = "\u{1}\u{2}"
        var parked: [String] = []
        var out = replacing(#"frame=\(-?\d+,-?\d+ \d+x\d+\)"#, in: text.replacingOccurrences(of: marker, with: "")) { match in
            parked.append(match)
            return marker
        }
        let unique = Set(secrets.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }).filter { $0.count >= 3 }
        for secret in unique.sorted(by: { $0.count > $1.count }) {
            out = out.replacingOccurrences(of: secret, with: masked, options: .caseInsensitive)
        }
        out = out.replacingOccurrences(of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, with: email,
                                       options: .regularExpression)
        // IP addresses (VPN and network menu extras), phone numbers (+91 98765 43210, (555) 123-4567)
        // and any run of 4 or more digits.
        out = out.replacingOccurrences(of: #"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, with: number, options: .regularExpression)
        out = out.replacingOccurrences(of: #"\b(?:[0-9A-Fa-f]{1,4}:){2,7}[0-9A-Fa-f]{1,4}\b"#, with: number,
                                       options: .regularExpression)
        out = out.replacingOccurrences(of: #"\+?\(?\d[\d ()-]{6,}\d"#, with: number, options: .regularExpression)
        out = out.replacingOccurrences(of: #"\d{4,}"#, with: number, options: .regularExpression)
        // Put the frames back, in order (the replacements above never add or drop a marker).
        let pieces = out.components(separatedBy: marker)
        var restored = pieces.first ?? ""
        for (index, piece) in pieces.dropFirst().enumerated() {
            restored += (parked.indices.contains(index) ? parked[index] : "") + piece
        }
        return restored
    }

    /// An accessibility dump (AX.dump) with only its structure: each element's role, subrole,
    /// identifier, frame and attribute names. Titles, descriptions, values and help text — where a
    /// notification's words are — are left out.
    static func structureOnly(_ dump: String) -> String {
        dump.split(separator: "\n", omittingEmptySubsequences: false).compactMap { raw -> String? in
            let line = String(raw)
            // Only element lines (they start with a role: AXButton, AXGroup, "?"). A text value with a
            // line break in it continues on the next lines — those are text, and are dropped.
            let first = line.drop(while: { $0 == " " }).prefix(while: { $0 != " " })
            if line.trimmingCharacters(in: .whitespaces).isEmpty { return line }
            guard first.hasPrefix("AX") || first == "?" || first == "[window]" else { return nil }
            let indent = String(line.prefix(while: { $0 == " " }))
            var rest = Substring(line.dropFirst(indent.count))
            let role = rest.prefix(while: { $0 != " " })
            rest = rest.dropFirst(role.count)
            var kept = indent + role
            // AX.dump writes subrole= and id= first, before any text.
            while let token = rest.firstToken(prefixes: [" subrole=", " id="]) {
                kept += token
                rest = rest.dropFirst(token.count)
            }
            let hadText = [" title=\"", " desc=\"", " value=\"", " help=\""].contains { line.contains($0) }
            if hadText { kept += " ‹text hidden›" }
            // …and frame= and attrs= last, after any text.
            if let frame = line.lastBracketed(open: " frame=(", close: ")") { kept += frame }
            if let attrs = line.lastBracketed(open: " attrs=[", close: "]") { kept += attrs }
            return kept
        }.joined(separator: "\n")
    }

    private static func replacing(_ pattern: String, in text: String, with transform: (String) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        var out = ""
        var last = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            out += text[last..<range.lowerBound]
            out += transform(String(text[range]))
            last = range.upperBound
        }
        out += text[last...]
        return out
    }
}

private extension Substring {
    /// The leading token (" subrole=AXFoo") if it starts with one of `prefixes`.
    func firstToken(prefixes: [String]) -> Substring? {
        guard prefixes.contains(where: { hasPrefix($0) }) else { return nil }
        let body = dropFirst()
        let end = body.firstIndex(of: " ") ?? body.endIndex
        return self[startIndex..<end]
    }
}

private extension String {
    /// The last " open…close" span in the line (the real one comes after any text in it).
    func lastBracketed(open: String, close: Character) -> Substring? {
        guard let start = range(of: open, options: .backwards),
              let end = self[start.upperBound...].firstIndex(of: close) else { return nil }
        return self[start.lowerBound...end]
    }
}
