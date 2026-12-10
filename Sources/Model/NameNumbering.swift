import Foundation

/// The names the app makes up for copies: a duplicated song ("X copy",
/// "X copy 2"), an import whose id is already in the library ("X (imported)",
/// "X (imported 2)"), and a duplicated track ("Lead 2", "Lead 3"). Each takes
/// the first number not already in use, so no two songs, or two tracks of a
/// song, end up sharing a name.
enum NameNumbering {
    /// Whether two names count as the same one. Case is ignored: "tower Climb"
    /// next to "Tower Climb" reads as the same song in the library.
    static func same(_ a: String, _ b: String) -> Bool {
        a.lowercased() == b.lowercased()
    }

    /// `base` with the first `tail(n)` (n counting up from `start`) whose
    /// result isn't in `taken`. The base is shortened, and trimmed, so the
    /// whole name fits in `limit` characters with the suffix intact;
    /// otherwise a full-length name's copy would be clipped back to the
    /// original's name on load.
    static func firstFree(_ base: String, limit: Int, taken: [String],
                          from start: Int = 1, tail: (Int) -> String) -> String {
        let used = Set(taken.map { $0.lowercased() })
        var n = start
        while true {
            let suffix = tail(n)
            let room = max(limit - suffix.count, 0)
            let name = NameCap.clip(base, to: room).trimmingCharacters(in: .whitespacesAndNewlines) + suffix
            if !used.contains(name.lowercased()) { return name }
            n += 1
        }
    }

    /// "X copy", then "X copy 2", "X copy 3"…
    static func songCopy(of name: String, taken: [String]) -> String {
        firstFree(name, limit: Song.maxNameLength, taken: taken) { $0 == 1 ? " copy" : " copy \($0)" }
    }

    /// "X (imported)", then "X (imported 2)", "X (imported 3)"…
    static func imported(_ name: String, taken: [String]) -> String {
        firstFree(name, limit: Song.maxNameLength, taken: taken) {
            $0 == 1 ? " (imported)" : " (imported \($0))"
        }
    }

    /// "Lead 2", then "Lead 3"…
    static func trackCopy(of name: String, taken: [String]) -> String {
        firstFree(name, limit: Track.maxNameLength, taken: taken, from: 2) { " \($0)" }
    }

    /// A name held to one line: each run of whitespace that holds a line
    /// break (LF, CR, CRLF, VT, FF, NEL, U+2028, U+2029) becomes one space.
    /// Whitespace without a break is left as it is; the ends are the
    /// caller's to trim.
    static func singleLine(_ text: String) -> String {
        let breaks = CharacterSet.newlines
        guard text.unicodeScalars.contains(where: breaks.contains) else { return text }
        let space = CharacterSet.whitespacesAndNewlines
        var out = String.UnicodeScalarView()
        var run = String.UnicodeScalarView()
        var runHasBreak = false
        func flush() {
            if runHasBreak { out.append(" ") } else { out.append(contentsOf: run) }
            run.removeAll()
            runHasBreak = false
        }
        for scalar in text.unicodeScalars {
            if space.contains(scalar) {
                run.append(scalar)
                if breaks.contains(scalar) { runHasBreak = true }
            } else {
                flush()
                out.append(scalar)
            }
        }
        flush()
        return String(out)
    }
}
