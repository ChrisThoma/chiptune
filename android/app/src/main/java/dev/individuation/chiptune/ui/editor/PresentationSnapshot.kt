package dev.individuation.chiptune.ui.editor

import dev.individuation.chiptune.core.studio.HelpGuide
import java.util.UUID

/**
 * What the editor puts back after Android killed the process, as saveable
 * strings: ids and typed text only, never a song or a file. A surface comes
 * back bound to the pattern or track it was opened for (found by id, so a
 * moved one is followed), and closes quietly when that target is gone.
 *
 * Only the surfaces that can be rebuilt come back: Songs (with a rename of
 * one song), Arrangement, the sound sheet, the guide, the pattern rename sheet
 * and the tempo dialog. A render, its result, the Clear and Delete
 * confirmations and the hardware-key list stay closed. Fields: kind, target
 * id, guide start, song being renamed, draft ("n" for none, else "v" + text).
 */
object PresentationSnapshot {
    data class Restored(val current: Presented, val draft: String?, val renamingSong: UUID?)

    private val NOTHING = Restored(Presented.None, null, null)

    fun save(
        current: Presented,
        draft: String?,
        renamingSong: UUID?,
        patternIds: List<UUID>,
        trackIds: List<UUID>,
    ): List<String> {
        fun fields(kind: String, target: UUID? = null, start: String = "", song: UUID? = null, text: String? = null) =
            listOf(kind, target?.toString() ?: "", start, song?.toString() ?: "", if (text == null) "n" else "v$text")
        fun base(p: Presented): List<String>? = when (p) {
            Presented.Songs -> fields("songs", song = renamingSong, text = draft.takeIf { renamingSong != null })
            Presented.Arrangement -> fields("arrangement")
            is Presented.InstrumentEditor -> trackIds.getOrNull(p.track)?.let { fields("instrument", it) }
            is Presented.PatternRename -> patternIds.getOrNull(p.pattern)?.let { fields("patternRename", it, text = draft) }
            Presented.Tempo -> fields("tempo", text = draft)
            else -> null
        }
        if (current is Presented.Guide) {
            val under = if (current.returnTo == Presented.None) fields("none") else base(current.returnTo) ?: return emptyList()
            return listOf("guide:" + under[0]) + under.drop(1).mapIndexed { i, v -> if (i == 1) current.start?.name ?: "" else v }
        }
        return base(current) ?: emptyList()
    }

    fun restore(saved: List<String>, patternIds: List<UUID>, trackIds: List<UUID>): Restored {
        if (saved.size != 5) return NOTHING
        val kind = saved[0]
        val target = saved[1].takeIf { it.isNotEmpty() }?.let { runCatching { UUID.fromString(it) }.getOrNull() }
        val song = saved[3].takeIf { it.isNotEmpty() }?.let { runCatching { UUID.fromString(it) }.getOrNull() }
        val draft = saved[4].takeIf { it.startsWith("v") }?.drop(1)
        fun base(k: String): Restored = when (k) {
            "songs" -> Restored(Presented.Songs, draft.takeIf { song != null }, song)
            "arrangement" -> Restored(Presented.Arrangement, null, null)
            "tempo" -> Restored(Presented.Tempo, draft, null)
            "instrument" -> trackIds.indexOf(target).takeIf { target != null && it >= 0 }
                ?.let { Restored(Presented.InstrumentEditor(it), null, null) } ?: NOTHING
            "patternRename" -> patternIds.indexOf(target).takeIf { target != null && it >= 0 }
                ?.let { Restored(Presented.PatternRename(it), draft, null) } ?: NOTHING
            else -> NOTHING
        }
        if (kind.startsWith("guide:")) {
            val underKind = kind.removePrefix("guide:")
            val under = if (underKind == "none") Restored(Presented.None, null, null) else base(underKind)
            if (underKind != "none" && under.current == Presented.None) return NOTHING
            val start = HelpGuide.SectionId.entries.firstOrNull { it.name == saved[2] }
            return Restored(Presented.Guide(start, under.current), null, null)
        }
        return base(kind)
    }
}
