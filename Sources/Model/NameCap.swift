import Foundation

/// The one rule for how much of a typed name a capped text field may show.
/// Characters are grapheme clusters (`String.prefix`), the same unit the saved
/// name uses, so what the field shows is what gets stored.
enum NameCap {
    static func clip(_ text: String, to limit: Int) -> String {
        String(text.prefix(limit))
    }

    /// What a name field shows after an edit that took it from `old` to
    /// `new`, held to `limit` characters by refusing what doesn't fit rather
    /// than cutting the end off later. The changed stretch is found by the
    /// text both share at either end; only as much of the inserted text as
    /// fits goes in, its first characters first, so a long paste keeps its
    /// start and the text around the cursor stays put. Deleting always works.
    static func edit(from old: String, to new: String, limit: Int) -> String {
        let after = Array(new)
        guard after.count > limit else { return new }
        let before = Array(old)
        var head = 0
        while head < before.count, head < after.count, before[head] == after[head] { head += 1 }
        var tail = 0
        while tail < before.count - head, tail < after.count - head,
              before[before.count - 1 - tail] == after[after.count - 1 - tail] { tail += 1 }
        let room = limit - head - tail
        // The old text was already over the cap (an old file, say): the best
        // left is its first `limit` characters.
        guard room >= 0 else { return clip(new, to: limit) }
        let inserted = after[head..<(after.count - tail)]
        return String(after[..<head]) + String(inserted.prefix(room)) + String(after[(after.count - tail)...])
    }

    /// What a field's draft should become when the stored name changes under
    /// it, or nil to leave the draft alone. A whitespace-only draft is stored
    /// as no name, so that pair already agrees.
    static func draftUpdate(draft: String, stored: String?) -> String? {
        let target = stored ?? ""
        if target == draft { return nil }
        if stored == nil && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        return target
    }
}
