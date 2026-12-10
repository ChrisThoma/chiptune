package dev.individuation.chiptune.core.video

import kotlin.math.floor

/**
 * The times a Cartridge video draws (port of `Sources/Video/VideoClock.swift`).
 * The total is the Export sheet's own text (`ui/layout/Format.clock`, the
 * same rule kept here so core needn't reach into the UI), so the file says
 * what the sheet promised: `1:07`, `0:04`, whole seconds at every length.
 *
 * The running clock counts whole seconds too, so the two read alike side by
 * side. It is truncated, so it never runs ahead of the audio, never passes
 * the total, and the last frame shows the total so the bar ends on it.
 */
object VideoClock {
    fun total(seconds: Double): String {
        val s = maxOf(seconds, 0.0)
        val whole = if (s > 0) maxOf(rounded(s), 1L) else 0L
        return "${whole / 60}:${twoDigits(whole % 60)}"
    }

    fun elapsed(seconds: Double, total: Double, isFinalFrame: Boolean): String {
        if (isFinalFrame) return total(total)
        val s = seconds.coerceIn(0.0, maxOf(total, 0.0))
        val whole = floor(s + 1e-9).toLong()
        return "${whole / 60}:${twoDigits(whole % 60)}"
    }

    /** Swift's `.rounded()` for the non-negative values here: half up. */
    private fun rounded(x: Double): Long = floor(x + 0.5).toLong()

    /** ASCII digits whatever the locale, as the iOS frame shows. */
    private fun twoDigits(n: Long): String = n.toString().padStart(2, '0')
}
