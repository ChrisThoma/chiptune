package dev.individuation.chiptune.core.model

import java.util.UUID

/** Why a rename would be refused (port of `SongRenameRefusal.swift`), so the
 * Rename dialog can say so instead of only greying its button out. Built
 * from the same rules as [SongRename.isAllowed]. */
enum class SongRenameRefusal {
    /** Nothing left once trimmed. The empty field says it. */
    BLANK,

    /** Another song has this name, in any case, or the clipped name is one. */
    TAKEN,
    ;

    /** The line under the field, or null when the field already shows it. */
    val message: String?
        get() = when (this) {
            BLANK -> null
            TAKEN -> TAKEN_MESSAGE
        }

    companion object {
        const val TAKEN_MESSAGE = "Another song already has this name."
    }
}

/** null when renaming [renaming] to [typed] would take effect. */
fun SongRename.refusal(typed: String, renaming: UUID?, existing: List<Song>): SongRenameRefusal? {
    if (finalName(typed).isEmpty()) return SongRenameRefusal.BLANK
    return if (isAllowed(typed, renaming, existing)) null else SongRenameRefusal.TAKEN
}
