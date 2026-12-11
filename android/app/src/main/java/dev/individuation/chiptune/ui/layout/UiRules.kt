package dev.individuation.chiptune.ui.layout

import dev.individuation.chiptune.core.audio.ExportOptions
import dev.individuation.chiptune.core.model.GridCellText
import dev.individuation.chiptune.core.model.Chip
import dev.individuation.chiptune.core.model.NameCap
import dev.individuation.chiptune.core.model.NoteEffect
import dev.individuation.chiptune.core.model.NoteName
import dev.individuation.chiptune.core.model.PatternNameCheck
import dev.individuation.chiptune.core.text.Graphemes
import dev.individuation.chiptune.core.text.SwiftText
import java.time.Instant
import java.time.LocalDate
import java.util.Locale
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/*
 * Small pure rules the views read, ported from the SwiftUI files that hold
 * them: `Formatting.swift`, `ScreenshotMode` (ContentView.swift),
 * `PlainStepper`, `BuildStamp.swift`, `PatternChipAccessibility`,
 * `TransportPlayShape` and the accessibility adjustables.
 */

/** Display formatters shared by the export sheet, the library rows and the
 * arrangement summary (port of `Format`). */
object Format {
    /** `1:07`: whole seconds, rounded, at every length, so a short song's
     * `0:02` sits beside a long one's `0:33`. Anything that lasts at all
     * reads at least `0:01`, never `0:00`. */
    fun clock(seconds: Double): String {
        val s = maxOf(seconds, 0.0)
        val whole = if (s > 0) maxOf(swiftRound(s), 1L) else 0L
        return String.format(Locale.ROOT, "%d:%02d", whole / 60, whole % 60)
    }

    /** How many times the arrangement plays: `once`, `2 times`. The export
     * footers and the Repeats stepper all say it this way. */
    fun times(n: Int): String = if (n == 1) "once" else "$n times"

    /** `3 patterns`, `1 pattern`. */
    fun count(n: Int, noun: String): String = "$n $noun${if (n == 1) "" else "s"}"

    /** `57%` for a 0...1 level, rounded rather than truncated. */
    fun percent(fraction: Double): String = "${swiftRound(fraction * 100)}%"

    /** `120 BPM`. */
    fun bpm(tempo: Double): String = "${tempo.toInt()} BPM"

    /** Swift's `.rounded()`: half away from zero (these are never negative). */
    private fun swiftRound(x: Double): Long = if (x >= 0) Math.floor(x + 0.5).toLong() else -Math.floor(-x + 0.5).toLong()
}

/**
 * Which screen a debug launch asked to open, for screenshots. The keys are
 * the shoot's command line (`adb shell am start ... --ez shotPlaying true`, or
 * `--es shotPlaying YES`). Declaration order is precedence, as iOS takes the
 * first case set.
 */
enum class ScreenshotMode(val key: String) {
    ARRANGEMENT("shotArrangement"),
    INSTRUMENT("shotEditor"),
    LIBRARY("shotLibrary"),
    EXPORT("shotExport"),
    PLAYING("shotPlaying"),
    PATTERN("shotPatternB"),
    ;

    companion object {
        /** [extras] holds each present key's raw value (Boolean or String). */
        fun requested(extras: Map<String, Any?>): ScreenshotMode? =
            entries.firstOrNull { truthy(extras[it.key]) }

        /** `NSString.boolValue`, near enough: YES, true or a non-zero number. */
        private fun truthy(value: Any?): Boolean = when (value) {
            is Boolean -> value
            is Number -> value.toLong() != 0L
            is String -> value.trim().lowercase().let { it == "yes" || it == "true" || it == "y" || it == "t" || (it.toLongOrNull() ?: 0L) != 0L }
            else -> false
        }
    }
}

/** The minus/plus pair standing in for a system stepper in sheets. */
object PlainStepperRules {
    const val INCREMENT_ACTION_NAME = Adjustable.INCREMENT_ACTION_NAME
    const val DECREMENT_ACTION_NAME = Adjustable.DECREMENT_ACTION_NAME

    fun delta(forIncrement: Boolean): Int = if (forIncrement) 1 else -1

    /** One step from [value], held at the ends of [range]; a locked stepper stays put. */
    fun stepped(value: Int, delta: Int, range: IntRange, isEnabled: Boolean): Int {
        if (!isEnabled) return value
        return minOf(maxOf(value + delta, range.first), range.last)
    }

    fun canDecrease(value: Int, range: IntRange, isEnabled: Boolean): Boolean = isEnabled && value > range.first

    fun canIncrease(value: Int, range: IntRange, isEnabled: Boolean): Boolean = isEnabled && value < range.last

    /** The custom actions TalkBack may offer: none that cannot move the value. */
    fun actions(value: Int, range: IntRange, isEnabled: Boolean): List<String> = buildList {
        if (canIncrease(value, range, isEnabled)) add(INCREMENT_ACTION_NAME)
        if (canDecrease(value, range, isEnabled)) add(DECREMENT_ACTION_NAME)
    }
}

/** TalkBack's increment/decrement, as iOS's `AccessibilityAdjustmentDirection`. */
enum class AdjustmentDirection { INCREMENT, DECREMENT }

/** An adjustable control's two custom actions, forwarded to one closure.
 * The Compose side exposes these as semantics custom actions. */
class Adjustable(private val adjust: (AdjustmentDirection) -> Unit) {
    fun increment() = adjust(AdjustmentDirection.INCREMENT)

    fun decrement() = adjust(AdjustmentDirection.DECREMENT)

    companion object {
        /** Worded as the system stepper words its actions. */
        const val INCREMENT_ACTION_NAME = "Increment"
        const val DECREMENT_ACTION_NAME = "Decrement"
    }
}

/** Increment moves toward "Ring out", decrement toward "Seamless loop";
 * neither wraps. */
fun ExportOptions.TailMode.adjusted(direction: AdjustmentDirection): ExportOptions.TailMode = when {
    this == ExportOptions.TailMode.SEAMLESS_LOOP && direction == AdjustmentDirection.INCREMENT -> ExportOptions.TailMode.RING_OUT
    this == ExportOptions.TailMode.RING_OUT && direction == AdjustmentDirection.DECREMENT -> ExportOptions.TailMode.SEAMLESS_LOOP
    else -> this
}

/** The arrangement's 128-play warning is announced on crossing, not on every change. */
object ArrangementCapacityAnnouncement {
    fun shouldAnnounce(previouslyExceeded: Boolean, nowExceeds: Boolean): Boolean = !previouslyExceeded && nowExceeds
}

/** What a pattern chip tells TalkBack beyond its name. */
object PatternChipAccessibility {
    fun value(playing: Boolean, isEmpty: Boolean): String? = when {
        playing && isEmpty -> "Playing, Empty"
        playing -> "Playing"
        isEmpty -> "Empty"
        else -> null
    }
}

/** The chip's long-press menu and its TalkBack actions share these rules:
 * Duplicate needs room for another pattern, Delete needs a pattern left over. */
object PatternChipActions {
    const val RENAME = "Rename"
    const val DUPLICATE = "Duplicate"
    const val CLEAR = "Clear"
    const val DELETE = "Delete"

    fun canDuplicate(canAddPattern: Boolean): Boolean = canAddPattern

    fun canDelete(patternCount: Int): Boolean = patternCount > 1

    /** Why a row is off, for the line under the menu; null when none is. */
    fun reason(canAddPattern: Boolean, patternCount: Int): String? = when {
        !canDuplicate(canAddPattern) -> "A song can hold up to ${Chip.MAX_PATTERNS} patterns."
        !canDelete(patternCount) -> "A song needs at least one pattern."
        else -> null
    }

    /** The TalkBack actions, in menu order; the menu shows all four and dims these. */
    fun available(canAddPattern: Boolean, patternCount: Int): List<String> = buildList {
        add(RENAME)
        if (canDuplicate(canAddPattern)) add(DUPLICATE)
        add(CLEAR)
        if (canDelete(patternCount)) add(DELETE)
    }
}

/** Play's shape: the fixed width in a row, the whole row when stacked. */
object TransportPlayShape {
    fun width(fillsRow: Boolean): Double? = if (fillsRow) null else ChipLayout.PLAY_BUTTON_WIDTH

    fun glyphSize(scale: Double): Double = 18 * scale
}

/** A grid cell's spoken label and value. */
object CellAccessibility {
    fun label(fullTrackLabel: String, step: Int): String = "$fullTrackLabel step ${step + 1}"

    fun value(note: Int): String = if (note == -1) "Empty" else NoteName.label(note)

    /** The value with the note's effect: "E5, Vibrato". */
    fun value(note: Int, effect: NoteEffect): String = GridCellText.accessibilityValue(note, effect)

    /** With ", muted" after a pitch on a muted track: "E5, Vibrato, muted". */
    fun value(note: Int, effect: NoteEffect, muted: Boolean): String = GridCellText.accessibilityValue(note, effect, muted)

    const val PREVIEW_ACTION = "Preview"

    /** The cell's custom actions in order: Preview, then on a pitch "No effect"
     * and one "Effect: …" per effect. */
    fun actions(note: Int): List<String> =
        listOf(PREVIEW_ACTION) + if (GridCellText.offersEffects(note)) GridCellText.menuEffects.map(GridCellText::actionName) else emptyList()
}

/** The rename sheet's live state: the cap as you type, the footer, and
 * whether Rename is offered. */
object PatternRenameForm {
    fun capped(text: String): String = NameCap.clip(text, PatternNameCheck.MAX_LENGTH)

    fun footer(text: String, names: List<String>, index: Int?): String {
        if (index == null) {
            val max = PatternNameCheck.MAX_LENGTH
            return "Up to $max characters \u2014 ${Graphemes.count(text)} of $max used."
        }
        return PatternNameCheck.footer(text, names, index)
    }

    fun canRename(text: String, names: List<String>, index: Int?): Boolean =
        index != null && PatternNameCheck.evaluate(text, names, index).acceptedName != null
}

/** The tempo dialog's field, read as Swift's `Double(String)` reads it:
 * plain decimal digits, an optional sign, point and exponent, nothing else,
 * after [ascii] turns the device's own way of writing numbers into that. */
object TempoInput {
    private val NUMBER = Regex("[+-]?([0-9]+(\\.[0-9]*)?|\\.[0-9]+)([eE][+-]?[0-9]+)?")

    fun parse(text: String, locale: Locale = Locale.getDefault()): Double? {
        val plain = ascii(text, locale)
        if (!NUMBER.matches(plain)) return null
        return plain.toDoubleOrNull()
    }

    /** The field takes numbers as the device's locale writes them (iOS's
     * `TempoEntry.ascii`): Arabic-Indic or Persian digits, a comma or Arabic
     * decimal separator. Latin digits and a point still work, so the
     * prefilled current tempo always parses. */
    fun ascii(text: String, locale: Locale): String {
        val separator = java.text.DecimalFormatSymbols.getInstance(locale).decimalSeparator.code
        val trimmed = SwiftText.trimWhitespaceAndNewlines(text)
        val out = StringBuilder()
        var i = 0
        while (i < trimmed.length) {
            val cp = trimmed.codePointAt(i)
            when {
                Character.getType(cp) == Character.DECIMAL_DIGIT_NUMBER.toInt() -> out.append(Character.digit(cp, 10))
                cp == 0x066B || cp == separator -> out.append('.')
                else -> out.appendCodePoint(cp)
            }
            i += Character.charCount(cp)
        }
        return out.toString()
    }
}

/**
 * Which build this is (port of `BuildStamp.swift`): the date legible at a
 * glance, the commit that names the code, and the release on its own line.
 */
class BuildStamp(commit: String?, val builtAt: Instant?, version: String?) {
    val commit: String? = present(commit)
    val version: String? = present(version)

    /** `Built 11 Aug 2026`, in the reader's own date format. */
    val builtLine: String?
        get() = builtAt?.let {
            val date = it.atZone(ZoneOffset.UTC).toLocalDate()
            "Built ${date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM))}"
        }

    val versionLine: String? get() = version?.let { "Version $it" }

    /** Top to bottom, with anything unavailable left out. */
    val lines: List<String> get() = listOfNotNull(builtLine, commit, versionLine)

    /** What the menu row copies: the release and the commit. */
    val copyText: String get() = listOfNotNull(version, commit).joinToString(" \u00b7 ")

    companion object {
        /** Blank, an unexpanded `$(...)`, or the Gradle stamp's "nogit" is not data. */
        private fun present(value: String?): String? {
            val trimmed = value?.trim() ?: return null
            if (trimmed.isEmpty() || trimmed.contains("\$(") || trimmed == "nogit") return null
            return trimmed
        }

        /** `BuildConfig.BUILD_DATE` is an ISO day (`2026-10-09`), stamped in UTC. */
        fun parseBuildDate(value: String?): Instant? = try {
            value?.trim()?.takeIf { it.isNotEmpty() }?.let { LocalDate.parse(it).atStartOfDay().toInstant(ZoneOffset.UTC) }
        } catch (e: Exception) {
            null
        }
    }
}

/** Where a note's effect menu hangs (all values in the same units, y
 * downward): below the cell if it fits, above if only that fits, otherwise on
 * the roomier side, scrolling. Never over the cell, so you can see which note
 * you're changing. */
object CellMenuPlacement {
    data class Placement(val below: Boolean, val y: Double, val maxHeight: Double)

    fun place(anchorTop: Double, anchorBottom: Double, windowTop: Double, windowBottom: Double, contentHeight: Double, gap: Double): Placement {
        val spaceBelow = maxOf(windowBottom - (anchorBottom + gap), 0.0)
        val spaceAbove = maxOf(anchorTop - gap - windowTop, 0.0)
        val below = contentHeight <= spaceBelow || (contentHeight > spaceAbove && spaceBelow >= spaceAbove)
        return if (below) {
            Placement(true, anchorBottom + gap, spaceBelow)
        } else {
            Placement(false, anchorTop - gap - minOf(contentHeight, spaceAbove), spaceAbove)
        }
    }

    /** Where the menu grows from, as fractions of its width and height
     * (Material3's `calculateTransformOrigin`, so it opens like every other
     * menu): the edge nearest the cell, centred on the overlap. */
    fun transformOrigin(
        anchorLeft: Double, anchorTop: Double, anchorRight: Double, anchorBottom: Double,
        menuLeft: Double, menuTop: Double, menuRight: Double, menuBottom: Double,
    ): Pair<Double, Double> {
        fun pivot(aStart: Double, aEnd: Double, mStart: Double, mEnd: Double): Double = when {
            mStart >= aEnd -> 0.0
            mEnd <= aStart -> 1.0
            mEnd - mStart == 0.0 -> 0.0
            else -> ((maxOf(aStart, mStart) + minOf(aEnd, mEnd)) / 2 - mStart) / (mEnd - mStart)
        }
        return pivot(anchorLeft, anchorRight, menuLeft, menuRight) to pivot(anchorTop, anchorBottom, menuTop, menuBottom)
    }

    /** Lined up with the cell's leading edge, nudged in to stay on screen. */
    fun x(anchorLeft: Double, contentWidth: Double, windowWidth: Double, margin: Double): Double =
        maxOf(margin, minOf(anchorLeft, windowWidth - margin - contentWidth))
}
