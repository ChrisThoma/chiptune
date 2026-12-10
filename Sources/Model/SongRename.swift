import Foundation

/// The rules for renaming a song from the library, shared by the model's
/// `Studio.rename` and the Rename button's enabled state so the two can't
/// disagree. Both judge the name the song would actually get: trimmed, then
/// held to `Song.maxNameLength`. Judging the raw text let an over-long name
/// whose first 100 characters matched another song's keep Rename enabled,
/// then do nothing.
enum SongRename {
    /// The name a rename stores for what was typed, on one line (a pasted
    /// line break becomes a space); empty means refused.
    static func finalName(_ typed: String) -> String {
        NameCap.clip(NameNumbering.singleLine(typed).trimmingCharacters(in: .whitespaces),
                     to: Song.maxNameLength)
            .trimmingCharacters(in: .whitespaces)
    }

    /// Whether renaming the song `renaming` to `typed` would take effect:
    /// not blank, and not another song's name in any case. A song may change
    /// the case of its own name.
    static func isAllowed(_ typed: String, renaming: UUID?,
                          existing: [(id: UUID, name: String)]) -> Bool {
        let name = finalName(typed)
        guard !name.isEmpty else { return false }
        return !existing.contains { $0.id != renaming && NameNumbering.same($0.name, name) }
    }
}
