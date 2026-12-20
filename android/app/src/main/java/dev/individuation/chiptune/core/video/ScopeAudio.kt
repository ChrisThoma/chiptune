package dev.individuation.chiptune.core.video

import dev.individuation.chiptune.core.audio.MidiExport
import dev.individuation.chiptune.core.audio.WavExport
import dev.individuation.chiptune.core.model.Song
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import java.util.UUID
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Each track's own part of a video's soundtrack, for its oscilloscope to
 * read. Sample `s` here is sample `s` of the soundtrack, so a frame's trace
 * is the sound it plays over. Port of `Sources/Video/ScopeAudio.swift`.
 *
 * [WavExport.render] fills one as it renders ([open], then [append]), and the
 * drawer reads it back a few milliseconds at a time: eight tracks of a
 * ten-minute video are about 850 MB of floats. They are kept in files that
 * are unlinked as soon as they are open, so the space comes back when this is
 * closed or the process dies, whichever is first. Not a file mapping as on
 * iOS, where the mapping goes with its owner: the JVM only unmaps at some
 * later garbage collection.
 */
class ScopeAudio(
    /** Whether each track is in the soundtrack; one that isn't has no file. */
    private val sounding: List<Boolean>,
) : Closeable {

    constructor(song: Song) : this(sounding(song))

    private class Part(val channel: FileChannel) {
        var count = 0
        var reach = 0f
        /** The lowest and highest sample of the frame's length under way. */
        var low = 0f
        var high = 0f
    }

    private var parts: List<Part?> = sounding.map { null }
    private var writeBytes = ByteBuffer.allocate(0)

    val trackCount: Int get() = sounding.size

    /** Creates the files in [directory], which must exist. */
    @Throws(IOException::class)
    fun open(directory: File) {
        close()
        val opened = ArrayList<Part?>()
        // Assigned first, so a file that won't open leaves the rest to close().
        parts = opened
        for (plays in sounding) {
            if (!plays) {
                opened.add(null)
                continue
            }
            val file = File(directory, UUID.randomUUID().toString().uppercase() + ".raw")
            opened.add(Part(RandomAccessFile(file, "rw").channel))
            file.delete()
        }
    }

    /** Adds [frames] samples to every track: track `c`'s sample `i` is at
     * `stems[c * frames + i]`, as [dev.individuation.chiptune.core.audio.ChipCore.render] writes them. */
    @Throws(IOException::class)
    fun append(stems: FloatArray, frames: Int) {
        if (writeBytes.capacity() < frames * 4) {
            writeBytes = ByteBuffer.allocate(frames * 4).order(ByteOrder.LITTLE_ENDIAN)
        }
        parts.forEachIndexed { track, part ->
            if (part == null) return@forEachIndexed
            writeBytes.clear()
            for (i in 0 until frames) {
                val sample = stems[track * frames + i]
                writeBytes.putFloat(sample)
                // Half the tallest swing, low to high, within any one frame's
                // length. Not the loudest sample: a note's attack starts off
                // centre, which would set the scale nearly twice too large
                // for the wave itself.
                if (part.count % VideoTimeline.SAMPLES_PER_FRAME == 0) {
                    part.low = sample
                    part.high = sample
                }
                part.low = min(part.low, sample)
                part.high = max(part.high, sample)
                part.reach = max(part.reach, (part.high - part.low) / 2)
                part.count += 1
            }
            writeBytes.flip()
            while (writeBytes.hasRemaining()) part.channel.write(writeBytes)
        }
    }

    /** How far the track's wave swings either side of its middle at the
     * loudest point of the song; 0 for one that never sounds. */
    fun reach(track: Int): Float = parts.getOrNull(track)?.reach ?: 0f

    /** [count] samples from [start], silent before the song and after it. */
    @Throws(IOException::class)
    fun samples(track: Int, start: Int, count: Int): FloatArray {
        val out = FloatArray(max(count, 0))
        val part = parts.getOrNull(track) ?: return out
        val lower = max(start, 0)
        val upper = min(start + out.size, part.count)
        if (lower >= upper) return out
        val bytes = ByteBuffer.allocate((upper - lower) * 4).order(ByteOrder.LITTLE_ENDIAN)
        while (bytes.hasRemaining()) {
            if (part.channel.read(bytes, lower * 4L + bytes.position()) < 0) {
                throw IOException("the rendered audio was cut short")
            }
        }
        bytes.flip()
        bytes.asFloatBuffer().get(out, lower - start, upper - lower)
        return out
    }

    override fun close() {
        for (part in parts) runCatching { part?.channel?.close() }
        parts = sounding.map { null }
    }

    companion object {
        /** Whether each track has a wave to draw. A muted one, or one with no
         * note in the arrangement, has a flat line without a file of zeros
         * behind it. */
        fun sounding(song: Song): List<Boolean> = song.tracks.indices.map {
            !MidiExport.isSilent(song.tracks[it]) && MidiExport.reaches(it, song, song.chain)
        }
    }
}

/** What one oscilloscope draws on one frame. Port of Swift's `ScopeTrace`. */
object ScopeTrace {
    /** How much sound fits across a scope: about [cycles] of the note, held
     * between two lengths in seconds so a high note isn't a solid block and a
     * low one isn't a single edge. */
    data class Window(val cycles: Double, val shortest: Double, val longest: Double)

    /** A frame that swings less than this much of the track's loudest moment,
     * 60 dB down, is silent. Not zero: the filters trail off after a note. */
    private const val SILENCE = 0.001f

    /** Heights left to right, -1..1, for the frame that starts at [sample].
     *
     * The trace starts where the wave first rises through zero, so a held
     * note is drawn from the same point in its cycle on every frame and
     * stands still. It is centred on its own middle, as the mix's is only on
     * average. [pitched] false (noise has no cycle) always shows the longest
     * window. Scaled by the track's loudest moment, so a quiet track is as
     * easy to see as a loud one and a fading note shrinks. It shrinks by the
     * square root of its level: a plucked note is down to a tenth within five
     * frames, and drawn to scale was a flat line for most of its step. */
    fun points(audio: ScopeAudio, track: Int, sample: Int, window: Window, pitched: Boolean): FloatArray {
        val near = audio.samples(track, sample - 1, length(window))
        val loudest = audio.reach(track)
        // Nothing sounds during this frame: flat, or the search would find
        // the next note and draw it before it plays.
        if (reach(near, 1, 1 + VideoTimeline.SAMPLES_PER_FRAME) <= loudest * SILENCE) {
            return FloatArray((WavExport.SAMPLE_RATE * window.longest).toInt())
        }
        return points(near, loudest, window, pitched)
    }

    /** How much sound a track's loudness is measured over: one video frame. */
    fun reachLength(rate: Double = WavExport.SAMPLE_RATE): Int = rate.toInt() / VideoTimeline.FPS

    /** How far in to look for the wave's rise. Two frames: the lowest notes
     * take longer than one to come round. */
    private fun search(rate: Double): Int = 2 * reachLength(rate)

    /** How many samples a trace is picked from: the search, the longest
     * window, and one before to see the first rise. */
    fun length(window: Window, rate: Double = WavExport.SAMPLE_RATE): Int =
        search(rate) + (rate * window.longest).toInt() + 1

    /** Half the swing from the lowest sample to the highest, from [start] up to [end]. */
    fun reach(samples: FloatArray, start: Int, end: Int): Float {
        if (start >= end) return 0f
        var low = samples[start]
        var high = low
        for (i in start until end) {
            low = min(low, samples[i])
            high = max(high, samples[i])
        }
        return (high - low) / 2
    }

    /** The trace within [near], which is [length] samples long.
     *
     * [newest] takes the last rise with a whole window after it rather than
     * the first. The editor's scopes read sound that has already been
     * rendered, and starting from the far end would run them a tenth of a
     * second behind it. [scratch], at least as long as [near], saves a live
     * trace allocating its own on every redraw. */
    fun points(
        near: FloatArray,
        reach: Float,
        window: Window,
        pitched: Boolean,
        rate: Double = WavExport.SAMPLE_RATE,
        newest: Boolean = false,
        scratch: IntArray? = null,
    ): FloatArray {
        if (reach <= 0) return FloatArray((rate * window.longest).toInt())
        val search = if (newest) near.size - 1 else search(rate)
        val rises = scratch ?: IntArray(search)
        var found = 0
        for (i in 1..search) if (near[i - 1] <= 0 && near[i] > 0) rises[found++] = i

        var count = (rate * window.longest).toInt()
        if (pitched && found > 1) {
            val gaps = IntArray(found - 1) { rises[it + 1] - rises[it] }
            gaps.sort()
            val cycle = gaps[gaps.size / 2].toDouble()
            count = min(max(cycle * window.cycles, rate * window.shortest), rate * window.longest).toInt()
        }
        val points = FloatArray(count)
        if (count == 0) return points
        var start = if (found > 0) rises[0] else 1
        if (newest) {
            val latest = near.size - count
            while (found > 0 && rises[found - 1] > latest) found -= 1
            start = if (found > 0) rises[found - 1] else latest
        }
        var low = near[start]
        var high = low
        for (i in start until start + count) {
            low = min(low, near[i])
            high = max(high, near[i])
        }
        val middle = (low + high) / 2
        val swing = (high - low) / 2
        if (swing <= 0) return points
        val height = sqrt(min(1f, swing / reach))
        for (i in points.indices) points[i] = ((near[start + i] - middle) / swing * height).coerceIn(-1f, 1f)
        return points
    }
}
