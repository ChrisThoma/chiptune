package dev.individuation.chiptune.core.audio

import dev.individuation.chiptune.core.model.Chip

/**
 * The last moments of each track's own sound, for the editor's oscilloscopes.
 * Port of `Sources/Audio/ScopeRing.swift`.
 *
 * Written by the render thread and read by the main one, with no lock and
 * nothing allocated after construction. [written] is volatile and advanced
 * after the samples are in, so a reader sees everything before it. A read
 * that races a write gets a sample or two from a buffer later, which a trace
 * redrawn 60 times a second can't show.
 */
class ScopeRing(
    /** What the core renders at: the device's own rate, not the exports'. */
    val sampleRate: Double = 44100.0,
    private val sliceLength: Int = RenderSlicer.SCRATCH_LENGTH,
) {
    /** Frames kept per track, a power of two: at least 0.3 s, several times
     * what one trace reads, so the writer never laps a reader mid-copy. */
    val capacity: Int = Integer.highestOneBit((sampleRate * 0.3).toInt()) * 2
    private val mask = capacity - 1

    /** [capacity] samples per track, tracks one after another. */
    private val samples = FloatArray(Chip.MAX_TRACKS * capacity)

    /** Where the core renders the parts before they're copied in. */
    private val stems = FloatArray(Chip.MAX_TRACKS * sliceLength)

    /** Where the next frame goes, wrapped. Only the render thread advances it. */
    @Volatile private var written = 0

    /** Off, the core renders exactly as it does without scopes and nothing
     * is written here. */
    @Volatile var isOn = false

    /** Renders [frames] of the mix into [out], keeping each track's part.
     * Runs on the render thread. */
    fun render(core: ChipCore, frames: Int, out: FloatArray) {
        if (!isOn || frames > sliceLength) {
            core.render(frames, out)
            return
        }
        // The core writes only the song's own tracks; the rest stay silent,
        // so a track added later doesn't start on a deleted one's sound.
        stems.fill(0f, 0, Chip.MAX_TRACKS * frames)
        core.render(frames, out, stems = stems)
        val start = written
        for (track in 0 until Chip.MAX_TRACKS) {
            val part = track * frames
            val lane = track * capacity
            for (i in 0 until frames) samples[lane + ((start + i) and mask)] = stems[part + i]
        }
        written = (start + frames) and mask
    }

    /** Fills [into] with a track's newest samples, oldest first. Silence for
     * a track that doesn't exist. */
    fun latest(track: Int, into: FloatArray) {
        require(into.size <= capacity / 2) { "asked for ${into.size} samples" }
        if (track !in 0 until Chip.MAX_TRACKS) {
            into.fill(0f)
            return
        }
        val lane = track * capacity
        val start = written - into.size
        for (i in into.indices) into[i] = samples[lane + ((start + i) and mask)]
    }

    /** Flattens every trace. Only while the output is stopped. */
    fun clear() {
        samples.fill(0f)
        // Publishes the zeros to the reading thread.
        written = written
    }
}
