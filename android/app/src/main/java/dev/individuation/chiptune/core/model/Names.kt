package dev.individuation.chiptune.core.model

import dev.individuation.chiptune.core.text.Graphemes
import dev.individuation.chiptune.core.text.SwiftText
import java.text.Normalizer
import java.util.Locale

/** The one rule for how much of a typed name a capped field may show
 * (port of `NameCap.swift`). Characters are grapheme clusters. */
object NameCap {
    fun clip(text: String, limit: Int): String = Graphemes.prefix(text, limit)

    /** What a name field shows after an edit that took it from [old] to
     * [new], held to [limit] characters by refusing what doesn't fit rather
     * than cutting the end off later. The changed stretch is found by the
     * text both share at either end; only as much of the inserted text as
     * fits goes in, its first characters first, so a long paste keeps its
     * start and the text around the cursor stays put. Deleting always works. */
    fun edit(old: String, new: String, limit: Int): String {
        val after = Graphemes.split(new)
        if (after.size <= limit) return new
        val before = Graphemes.split(old)
        var head = 0
        while (head < before.size && head < after.size && before[head] == after[head]) head++
        var tail = 0
        while (tail < before.size - head && tail < after.size - head &&
            before[before.size - 1 - tail] == after[after.size - 1 - tail]
        ) tail++
        val room = limit - head - tail
        // The old text was already over the cap (an old file, say): the best
        // left is its first `limit` characters.
        if (room < 0) return clip(new, limit)
        val inserted = after.subList(head, after.size - tail)
        return (after.subList(0, head) + inserted.take(room) + after.subList(after.size - tail, after.size))
            .joinToString("")
    }

    /** What a field's draft should become when the stored name changes under
     * it, or null to leave the draft alone. */
    fun draftUpdate(draft: String, stored: String?): String? {
        val target = stored ?: ""
        if (target == draft) return null
        if (stored == null && SwiftText.trimWhitespaceAndNewlines(draft).isEmpty()) return null
        return target
    }
}

/** The rules for renaming a song from the library (port of `SongRename.swift`),
 * shared by `Studio.rename` and the Rename button's enabled state so the two
 * can't disagree. Both judge the name the song would actually get: trimmed,
 * then held to [Song.MAX_NAME_LENGTH]. */
object SongRename {
    /** The name a rename stores for what was typed, on one line (a pasted
     * line break becomes a space); empty means refused. */
    fun finalName(typed: String): String = SwiftText.trimWhitespaces(
        NameCap.clip(SwiftText.trimWhitespaces(NameNumbering.singleLine(typed)), Song.MAX_NAME_LENGTH),
    )

    /** Whether renaming the song [renaming] to [typed] would take effect:
     * not blank, and not another song's name. */
    fun isAllowed(typed: String, renaming: java.util.UUID?, existing: List<Song>): Boolean {
        val name = finalName(typed)
        if (name.isEmpty()) return false
        return existing.none { it.id != renaming && NameNumbering.same(it.name, name) }
    }
}

/** The names the app makes up for copies (port of `NameNumbering.swift`): a
 * duplicated song ("X copy", "X copy 2"), an import whose id is already in
 * the library ("X (imported)", "X (imported 2)"), and a duplicated track
 * ("Lead 2", "Lead 3"). Each takes the first number not already in use. */
object NameNumbering {
    /** Whether two names count as the same one; case is ignored. */
    fun same(a: String, b: String): Boolean = key(a) == key(b)

    /** What [same] compares, matching iOS's
     * `precomposedStringWithCanonicalMapping` + `folding(.caseInsensitive)`:
     * NFC, then a full case fold. Upper- then lower-casing folds "ß" to "ss"
     * and "ﬁ" to "fi" as Foundation does; Java lower-cases a word-final Σ
     * to ς, which Foundation folds to σ, so ς is mapped to σ last. */
    fun key(name: String): String =
        Normalizer.normalize(name, Normalizer.Form.NFC)
            .uppercase(Locale.ROOT)
            .lowercase(Locale.ROOT)
            .replace('\u03C2', '\u03C3')

    /** [base] with the first [tail] (n counting up from [start]) whose result
     * isn't in [taken]. The base is shortened, and trimmed, so the whole name
     * fits in [limit] characters with the suffix intact. */
    fun firstFree(base: String, limit: Int, taken: Collection<String>, start: Int = 1, tail: (Int) -> String): String {
        val used = taken.mapTo(HashSet()) { key(it) }
        var n = start
        while (true) {
            val suffix = tail(n)
            val room = maxOf(limit - Graphemes.count(suffix), 0)
            val name = SwiftText.trimWhitespaceAndNewlines(NameCap.clip(base, room)) + suffix
            if (key(name) !in used) return name
            n += 1
        }
    }

    /** "X copy", then "X copy 2", "X copy 3"… A copy of "X copy" or
     * "X copy 2" continues the count rather than stacking ("X copy copy"). */
    fun songCopy(name: String, taken: Collection<String>): String {
        val (base, start) = continuing(name, COPY, 1)
        return firstFree(base, Song.MAX_NAME_LENGTH, taken, start) { if (it == 1) " copy" else " copy $it" }
    }

    /** "X (imported)", then "X (imported 2)", "X (imported 3)"… An import
     * of "X (imported)" continues the count. */
    fun imported(name: String, taken: Collection<String>): String {
        val (base, start) = continuing(name, IMPORTED, 1)
        return firstFree(base, Song.MAX_NAME_LENGTH, taken, start) { if (it == 1) " (imported)" else " (imported $it)" }
    }

    /** "Lead 2", then "Lead 3"… A copy of "Lead 2" is "Lead 3" (or the next
     * free number after it), not "Lead 2 2". */
    fun trackCopy(name: String, taken: Collection<String>): String = numbered(name, Track.MAX_NAME_LENGTH, taken)

    /** The editor's title when editing ends on another song's name:
     * "Tower Climb 2", or the next free number. */
    fun songTitle(name: String, taken: Collection<String>): String = numbered(name, Song.MAX_NAME_LENGTH, taken)

    /** [name] with " 2" or the next free number; a name already ending in
     * " N" counts on from N + 1. */
    private fun numbered(name: String, limit: Int, taken: Collection<String>): String {
        val (base, start) = continuing(name, NUMBER, 2)
        return firstFree(base, limit, taken, start) { " $it" }
    }

    /** The base to number and the first number to try. A name that already
     * carries the suffix ([pattern]: the base, then an optional number; no
     * number counts as 1) continues from the number after it. */
    private fun continuing(name: String, pattern: Regex, start: Int): Pair<String, Int> {
        val match = pattern.matchEntire(name) ?: return name to start
        val n = match.groups[2]?.value?.toIntOrNull() ?: 1
        return match.groupValues[1] to maxOf(n + 1, start)
    }

    // The base ends on a character that isn't Unicode whitespace, as \S means
    // in Swift's Regex. Written out because the JVM's \S is ASCII-only and
    // Android's regex engine throws on the JVM's (?U) flag.
    // The number pattern's base is lazy, so it gives the trailing digits up to
    // the number.
    private const val NON_SPACE = """[^\s\x0B\x85\p{Z}]"""
    private val COPY = Regex("""(.*$NON_SPACE) copy(?: ([0-9]{1,9}))?""")
    private val IMPORTED = Regex("""(.*$NON_SPACE) \(imported(?: ([0-9]{1,9}))?\)""")
    private val NUMBER = Regex("""(.*?$NON_SPACE)(?: ([0-9]{1,9}))?""")

    /** `CharacterSet.newlines`: U+000A–U+000D, U+0085, U+2028, U+2029. */
    private fun isLineBreak(cp: Int): Boolean = cp in 0x0A..0x0D || cp == 0x85 || cp == 0x2028 || cp == 0x2029

    /** A name held to one line: each run of whitespace that holds a line
     * break becomes one space. Whitespace without a break is left as it is;
     * the ends are the caller's to trim. */
    fun singleLine(text: String): String {
        if (text.codePoints().noneMatch(::isLineBreak)) return text
        val out = StringBuilder()
        val run = StringBuilder()
        var runHasBreak = false
        fun flush() {
            if (runHasBreak) out.append(' ') else out.append(run)
            run.setLength(0)
            runHasBreak = false
        }
        var i = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            if (SwiftText.isWhitespaceOrNewline(cp)) {
                run.appendCodePoint(cp)
                if (isLineBreak(cp)) runHasBreak = true
            } else {
                flush()
                out.appendCodePoint(cp)
            }
            i += Character.charCount(cp)
        }
        flush()
        return out.toString()
    }
}

/** Renaming a pattern (port of `PatternNameCheck` in `PatternBar.swift`). */
sealed class PatternNameCheck {
    data class Accepted(val name: String) : PatternNameCheck()
    data object Blank : PatternNameCheck()
    data object Duplicate : PatternNameCheck()

    val acceptedName: String? get() = (this as? Accepted)?.name

    companion object {
        const val MAX_LENGTH = 6

        /** Trimmed, truncated, case-sensitive; another pattern's name is a duplicate. */
        fun evaluate(name: String, among: List<String>, renaming: Int): PatternNameCheck {
            val trimmed = Graphemes.prefix(SwiftText.trimWhitespaces(name), MAX_LENGTH)
            if (trimmed.isEmpty()) return Blank
            val taken = among.withIndex().any { (i, n) -> i != renaming && n == trimmed }
            return if (taken) Duplicate else Accepted(trimmed)
        }

        fun footer(text: String, among: List<String>, renaming: Int): String {
            if (evaluate(text, among, renaming) == Duplicate) return "Another pattern already uses this name."
            return "Up to $MAX_LENGTH characters — ${Graphemes.count(text)} of $MAX_LENGTH used."
        }
    }
}

/** Geometry for dragging a track header sideways (port of `TrackReorder.swift`). */
object TrackReorder {
    /** The column a header dragged [translation] from [source] has reached.
     * Rounds half away from zero, and clamps. */
    fun destination(source: Int, translation: Double, columnStep: Double, count: Int): Int {
        if (!(columnStep > 0) || count <= 0) return source
        val columns = swiftRounded(translation / columnStep).toInt()
        return minOf(maxOf(source + columns, 0), count - 1)
    }

    /** How far column [index] slides while [dragging] hovers over [to]. */
    fun offset(index: Int, dragging: Int, to: Int, columnStep: Double): Double {
        if (dragging < to && index > dragging && index <= to) return -columnStep
        if (dragging > to && index >= to && index < dragging) return columnStep
        return 0.0
    }
}

/** Index math for an arrangement drag-to-reorder drop (port of `ArrangementReorder.swift`):
 * the destination is in terms of the list before the dragged row is removed. */
object ArrangementReorder {
    fun destination(draggedIndex: Int, overIndex: Int): Int {
        if (draggedIndex == overIndex) return draggedIndex
        return if (draggedIndex < overIndex) overIndex + 1 else overIndex
    }
}

/** What an arrangement row shows in its leading slot. */
sealed class ArrangementRowLeading {
    data class Number(val text: String) : ArrangementRowLeading()
    data object PlayingMarker : ArrangementRowLeading()

    companion object {
        fun content(position: Int, playing: Boolean): ArrangementRowLeading =
            if (playing) PlayingMarker else Number("${position + 1}")
    }
}

/** Screen-reader words for an arrangement row's repeats stepper. */
object RepeatsAccessibility {
    fun label(position: Int): String = "Section ${position + 1} plays"

    fun value(repeats: Int): String = if (repeats == 1) "1 time" else "$repeats times"
}
