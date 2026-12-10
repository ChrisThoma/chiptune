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
        key(a) == key(b)
    }

    /// What `same` compares: the name in NFC with its case fully folded
    /// ("ΟΔΟΣ" and "οδος" both give "οδοσ", "Straße" gives "strasse").
    /// Android's `NameNumbering.key` gives the same strings.
    static func key(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: nil)
    }

    /// `base` with the first `tail(n)` (n counting up from `start`) whose
    /// result isn't in `taken`. The base is shortened, and trimmed, so the
    /// whole name fits in `limit` characters with the suffix intact;
    /// otherwise a full-length name's copy would be clipped back to the
    /// original's name on load.
    static func firstFree(_ base: String, limit: Int, taken: [String],
                          from start: Int = 1, tail: (Int) -> String) -> String {
        let used = Set(taken.map(key))
        var n = start
        while true {
            let suffix = tail(n)
            let room = max(limit - suffix.count, 0)
            let name = NameCap.clip(base, to: room).trimmingCharacters(in: .whitespacesAndNewlines) + suffix
            if !used.contains(key(name)) { return name }
            n += 1
        }
    }

    /// "X copy", then "X copy 2", "X copy 3"… A copy of "X copy" or
    /// "X copy 2" continues the count rather than stacking ("X copy copy").
    static func songCopy(of name: String, taken: [String]) -> String {
        let (base, start) = continuing(name, after: #/^(.*\S) copy(?: ([0-9]{1,9}))?$/#, from: 1)
        return firstFree(base, limit: Song.maxNameLength, taken: taken, from: start) {
            $0 == 1 ? " copy" : " copy \($0)"
        }
    }

    /// "X (imported)", then "X (imported 2)", "X (imported 3)"… An import
    /// of "X (imported)" continues the count.
    static func imported(_ name: String, taken: [String]) -> String {
        let (base, start) = continuing(name, after: #/^(.*\S) \(imported(?: ([0-9]{1,9}))?\)$/#, from: 1)
        return firstFree(base, limit: Song.maxNameLength, taken: taken, from: start) {
            $0 == 1 ? " (imported)" : " (imported \($0))"
        }
    }

    /// "Lead 2", then "Lead 3"… A copy of "Lead 2" is "Lead 3" (or the next
    /// free number after it), not "Lead 2 2".
    static func trackCopy(of name: String, taken: [String]) -> String {
        numbered(name, limit: Track.maxNameLength, taken: taken)
    }

    /// The editor's title when editing ends on another song's name:
    /// "Tower Climb 2", or the next free number.
    static func songTitle(_ name: String, taken: [String]) -> String {
        numbered(name, limit: Song.maxNameLength, taken: taken)
    }

    /// `name` with " 2" or the next free number; a name already ending in
    /// " N" counts on from N + 1.
    private static func numbered(_ name: String, limit: Int, taken: [String]) -> String {
        // Lazy, so the base gives the trailing digits up to the number.
        let (base, start) = continuing(name, after: #/^(.*?\S)(?: ([0-9]{1,9}))?$/#, from: 2)
        return firstFree(base, limit: limit, taken: taken, from: start) { " \($0)" }
    }

    /// The base to number and the first number to try. A name that already
    /// carries the suffix (`pattern`: the base, then an optional number;
    /// no number counts as 1) continues from the number after it.
    private static func continuing(_ name: String,
                                   after pattern: Regex<(Substring, Substring, Substring?)>,
                                   from start: Int) -> (base: String, start: Int) {
        guard let match = name.wholeMatch(of: pattern) else { return (name, start) }
        let n = match.output.2.flatMap { Int($0) } ?? 1
        return (String(match.output.1), max(n + 1, start))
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
