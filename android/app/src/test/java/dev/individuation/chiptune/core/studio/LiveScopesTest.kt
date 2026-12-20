package dev.individuation.chiptune.core.studio

import dev.individuation.chiptune.core.TestSongs
import dev.individuation.chiptune.core.audio.ChipCore
import dev.individuation.chiptune.core.audio.RenderSlicer
import dev.individuation.chiptune.core.audio.ScopeRing
import dev.individuation.chiptune.core.audio.setNote
import dev.individuation.chiptune.core.model.Chip
import dev.individuation.chiptune.core.store.InMemoryKeyValueStore
import dev.individuation.chiptune.core.studio.KeyRouting.Outcome
import dev.individuation.chiptune.core.video.ScopeTrace
import java.util.UUID
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The editor's oscilloscopes: the sound they read, when they're on, and what
 * the keyboard may do while they cover the grid. Port of `LiveScopesTests.swift`. */
class LiveScopesTest {
    private val song = TestSongs.empty(name = "Scopes", tempo = 240.0)
        .setNote(0, 0, 60).setNote(1, 0, 64).setNote(2, 0, 48).setNote(3, 0, 60).normalized()

    private fun startedCore(rate: Double = 44100.0) = ChipCore(rate).also {
        it.load(song)
        it.start()
    }

    private fun latest(ring: ScopeRing, track: Int, count: Int) = FloatArray(count).also { ring.latest(track, it) }

    // MARK: Sound

    /** The speaker gets the same samples whether or not the scopes listen,
     * including when they're switched on partway. */
    @Test fun theSoundIsTheSameWithScopesOn() {
        val ring = ScopeRing()
        val plain = RenderSlicer(startedCore(), 1024)
        val scoped = RenderSlicer(startedCore(), 1024, ring)
        val a = FloatArray(1024)
        val b = FloatArray(1024)
        for (slice in 0 until 60) {
            ring.isOn = slice % 20 >= 5
            plain.fill(a, 1024)
            scoped.fill(b, 1024)
            assertArrayEquals("slice $slice", a, b, 0f)
        }
    }

    /** Past the ring's end too, the newest samples are the tracks' own parts. */
    @Test fun theRingHoldsTheNewestPartsAfterItWraps() {
        val reference = startedCore()
        val core = startedCore()
        val ring = ScopeRing().also { it.isOn = true }
        val out = FloatArray(1000)
        val stems = FloatArray(Chip.MAX_TRACKS * 1000)
        repeat(40) {
            reference.render(1000, out, stems = stems)
            ring.render(core, 1000, out)
        }
        assertTrue(40 * 1000 > ring.capacity)
        for (track in song.tracks.indices) {
            assertArrayEquals("track $track", stems.copyOfRange(track * 1000, (track + 1) * 1000), latest(ring, track, 1000), 0f)
        }
        assertTrue(song.tracks.indices.any { track -> latest(ring, track, 1000).any { it != 0f } })
    }

    @Test fun offNothingIsKeptAndClearFlattens() {
        val core = startedCore()
        val ring = ScopeRing()
        val out = FloatArray(1024)
        ring.render(core, 1024, out)
        assertTrue(latest(ring, 0, 1024).all { it == 0f })
        ring.isOn = true
        repeat(4) { ring.render(core, 1024, out) }
        assertTrue(latest(ring, 0, 4096).any { it != 0f })
        ring.clear()
        for (track in 0 until Chip.MAX_TRACKS) assertTrue(latest(ring, track, 4096).all { it == 0f })
        assertTrue(latest(ring, 99, 3).all { it == 0f })
    }

    /** The output runs at the device's own rate, up to 192 kHz on a USB
     * interface; every trace has to fit in half the ring at all of them. */
    @Test fun everyTraceFitsTheRingAtEveryDeviceRate() {
        for (rate in listOf(8000.0, 44100.0, 48000.0, 96000.0, 192000.0)) {
            val ring = ScopeRing(rate).also { it.isOn = true }
            val scopes = LiveScopes(ring)
            ring.render(startedCore(rate), 1024, FloatArray(1024))
            for (window in listOf(ScopeWindow.STRIP, ScopeWindow.LANE)) {
                assertTrue("$rate", ScopeTrace.length(window, rate) <= ring.capacity / 2)
                val points = scopes.points(0, UUID.randomUUID(), window, pitched = false)
                assertEquals("$rate", (rate * window.longest).toInt(), points.size)
            }
        }
    }

    /** A held note is drawn from the same point in its cycle however far the
     * sound has moved on, and from its newest whole window. */
    @Test fun aLiveTraceStandsStillOnTheNewestSound() {
        for (rate in listOf(44100.0, 48000.0)) {
            val window = ScopeWindow.STRIP
            val length = ScopeTrace.length(window, rate)
            fun square(start: Int) = FloatArray(length) { if ((start + it) % 100 < 50) 0.5f else -0.5f }
            fun points(near: FloatArray) = ScopeTrace.points(near, 0.5f, window, pitched = true, rate = rate, newest = true)
            val first = points(square(0))
            assertEquals(300, first.size)
            for (start in listOf(7, 133, 1024, 2500)) assertArrayEquals("$start", first, points(square(start)), 0f)
            // Silent until the last 500 samples: only the newest end has a wave.
            val late = square(0).also { it.fill(0f, 0, length - 500) }
            assertEquals(1f, points(late).max(), 0.001f)
        }
    }

    /** A track's place in the ring still holds the last one's sound for a
     * moment after a reorder or a delete. Taking its scale from that would
     * leave a quiet track small for good. */
    @Test fun aMovedTrackKeepsItsOwnScale() {
        var time = 0.0
        val ring = ScopeRing()
        val scopes = LiveScopes(ring, now = { time })
        scopes.setShown(true)
        ring.render(startedCore(), 4096, FloatArray(4096))
        fun peak(index: Int, id: UUID) = scopes.points(index, id, ScopeWindow.LANE, pitched = true).maxOf { kotlin.math.abs(it) }
        val loud = UUID.randomUUID()
        val quiet = UUID.randomUUID()
        assertTrue(peak(0, loud) > 0.9f)
        peak(5, quiet) // an empty place
        // The quiet one takes the loud one's place; the ring hasn't caught up.
        peak(0, quiet)
        time = 1.0
        val soft = startedCore().also {
            it.load(song.copy(tracks = song.tracks.map { t -> t.copy(instrument = t.instrument.copy(volume = 0.05)) }).normalized())
            it.start()
        }
        repeat(3) { ring.render(soft, 4096, FloatArray(4096)) }
        assertTrue("the moved track fills its lane", peak(0, quiet) > 0.9f)
    }

    @Test fun aSilentTrackIsAFlatLine() {
        val points = LiveScopes().points(0, UUID.randomUUID(), ScopeWindow.LANE, pitched = true)
        assertTrue(points.size > 1 && points.all { it == 0f })
    }

    // MARK: Showing them

    @Test fun offAtFirstAndRememberedAfter() {
        val store = InMemoryKeyValueStore()
        val ring = ScopeRing()
        val scopes = LiveScopes(ring, store)
        assertFalse(scopes.shown)
        assertFalse(ring.isOn)
        scopes.setShown(true)
        assertTrue(ring.isOn)
        val relaunched = ScopeRing()
        assertTrue(LiveScopes(relaunched, store).shown)
        assertTrue(relaunched.isOn)
        scopes.setShown(false)
        assertFalse(ring.isOn)
        assertFalse(LiveScopes(ScopeRing(), store).shown)
    }

    @Test fun fullScreenNeedsThemShownAndGoesWithThem() {
        val scopes = LiveScopes()
        scopes.setFillsScreen(true)
        assertFalse(scopes.fillsScreen)
        scopes.setShown(true)
        scopes.setFillsScreen(true)
        assertTrue(scopes.fillsScreen)
        scopes.setShown(false)
        assertFalse(scopes.fillsScreen)
    }

    /** Nothing redraws in silence, but not before a note has had time to come
     * out, and never while the song plays. */
    @Test fun theyRestOnceItIsQuiet() {
        var time = 0.0
        val ring = ScopeRing()
        val scopes = LiveScopes(ring, now = { time })
        scopes.setShown(true)
        time = 0.5
        scopes.settle(isPlaying = false)
        assertFalse(scopes.resting)
        time = 5.0
        scopes.settle(isPlaying = true)
        assertFalse(scopes.resting)
        ring.render(startedCore(), 1024, FloatArray(1024))
        scopes.settle(isPlaying = false)
        assertFalse("a note is still sounding", scopes.resting)
        ring.clear()
        scopes.settle(isPlaying = false)
        assertTrue(scopes.resting)
        scopes.wake()
        assertFalse(scopes.resting)
    }

    /** A trace starts up to a tenth of a second back, so a note that has only
     * just ended is still in it, and resting then would leave it on screen. */
    @Test fun theyDoNotRestWhileATraceStillShowsANote() {
        var time = 0.0
        val ring = ScopeRing()
        val scopes = LiveScopes(ring, now = { time })
        scopes.setShown(true)
        time = 5.0
        val out = FloatArray(4096)
        ring.render(startedCore(), 4096, out)
        val id = UUID.randomUUID()
        fun drawn() = scopes.points(0, id, ScopeWindow.LANE, pitched = true)
        drawn() // sets the track's scale
        val silent = ChipCore(44100.0)
        ring.render(silent, 2000, out)
        assertTrue("the note is still drawn", drawn().any { it != 0f })
        scopes.settle(isPlaying = false)
        assertFalse(scopes.resting)
        ring.render(silent, 4096, out)
        scopes.settle(isPlaying = false)
        assertTrue(scopes.resting)
        assertTrue(drawn().all { it == 0f })
    }

    @Test fun playAndPreviewsWakeThem() {
        for (sound in listOf<(Studio) -> Unit>({ it.play() }, { it.audition(60) })) {
            val h = StudioHarness()
            try {
                assertTrue(h.studio.scopes.resting)
                sound(h.studio)
                assertFalse(h.studio.scopes.resting)
            } finally {
                h.close()
            }
        }
    }

    // MARK: Keys

    private fun route(key: Key, characters: String = "", modifiers: KeyModifiers = KeyModifiers(), repeat: Boolean = false, textFocused: Boolean = false, presented: Boolean = false) =
        KeyRouting.route(key, characters, modifiers, repeat, textFocused, presented, octave = 5, scopesFill = true)

    @Test fun noKeyEditsCellsTheScopesCover() {
        for (key in listOf(Key.UP, Key.DOWN, Key.LEFT, Key.RIGHT, Key.BACKSPACE, Key.FORWARD_DELETE, Key.ENTER, Key.BACKSLASH)) {
            assertEquals("$key", Outcome.Swallow, route(key))
        }
        for (letter in listOf("a", "z", "x")) assertEquals(letter, Outcome.Swallow, route(Key.OTHER, letter))
        assertEquals(Outcome.Act(KeyAction.TogglePlay), route(Key.SPACE))
        // The title above them can still be typed in.
        assertEquals(Outcome.Pass, route(Key.OTHER, "a", textFocused = true))
    }

    @Test fun escapeClosesFullScreen() {
        assertEquals(Outcome.Act(KeyAction.CloseScopes), route(Key.ESCAPE))
        assertEquals(Outcome.Swallow, route(Key.ESCAPE, repeat = true))
        assertEquals("a sheet over them goes first", Outcome.Act(KeyAction.Dismiss), route(Key.ESCAPE, presented = true))
        val h = StudioHarness()
        try {
            h.studio.scopes.setShown(true)
            h.studio.scopes.setFillsScreen(true)
            h.studio.apply(KeyAction.CloseScopes)
            assertFalse(h.studio.scopes.fillsScreen)
            assertTrue(h.studio.scopes.shown)
        } finally {
            h.close()
        }
    }
}
