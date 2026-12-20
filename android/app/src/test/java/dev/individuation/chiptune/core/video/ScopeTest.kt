package dev.individuation.chiptune.core.video

import dev.individuation.chiptune.core.TestSongs
import dev.individuation.chiptune.core.audio.ExportOptions
import dev.individuation.chiptune.core.audio.ExportRequest
import dev.individuation.chiptune.core.audio.ExportResult
import dev.individuation.chiptune.core.audio.WavExport
import dev.individuation.chiptune.core.audio.WavFile
import dev.individuation.chiptune.core.model.Song
import dev.individuation.chiptune.core.audio.setNote
import dev.individuation.chiptune.ui.layout.ExportCopy
import java.io.File
import kotlin.math.abs
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Port of `ScopeTests.swift`, the oscilloscopes in an exported video: which
 * options draw them, the audio they read, how each trace is picked, and where
 * they go. */
class ScopeTest {

    @get:Rule val temp = TemporaryFolder()

    private val grid = ExportOptions.VideoStyle.GRID
    private val cover = ExportOptions.VideoStyle.COVER
    private val lanes = ExportOptions.VideoStyle.SCOPES

    private fun options(style: ExportOptions.VideoStyle, scopes: Boolean = false) =
        ExportOptions(format = ExportOptions.Format.VIDEO, videoStyle = style, showsScopes = scopes)

    // MARK: Options

    @Test fun scopesAreOffUntilAskedFor() {
        assertFalse(ExportOptions().showsScopes)
        assertFalse(options(grid).drawsScopes)
        assertFalse(options(cover).drawsScopes)
    }

    @Test fun theSwitchAddsThemToGridAndCartridge() {
        assertTrue(options(grid, scopes = true).drawsScopes)
        assertTrue(options(cover, scopes = true).drawsScopes)
    }

    /** The Scopes style is nothing but scopes, so it ignores the switch and
     * the sheet doesn't offer it. */
    @Test fun theScopesStyleAlwaysDrawsThem() {
        assertTrue(options(lanes).drawsScopes)
        assertFalse(ExportCopy.hasScopesSwitch(options(lanes)))
        assertTrue(ExportCopy.hasScopesSwitch(options(grid)))
        assertTrue(ExportCopy.hasScopesSwitch(options(cover)))
    }

    @Test fun onlyAVideoHasScopes() {
        for (format in listOf(ExportOptions.Format.WAV, ExportOptions.Format.MIDI)) {
            val options = options(lanes, scopes = true).copy(format = format)
            assertFalse("$format", options.drawsScopes)
            assertFalse("$format", ExportCopy.hasScopesSwitch(options))
        }
    }

    // MARK: Audio

    private fun mixedSong(): Song {
        var song = TestSongs.empty(tempo = 240.0)
        for (track in song.tracks.indices) song = song.setNote(track, track, 48 + track * 5).setNote(track, 8 + track, 60)
        return song.copy(tracks = song.tracks.mapIndexed { i, t -> if (i == 1) t.copy(muted = true) else t })
    }

    /** The soundtrack is the same file with and without scopes, and the parts
     * handed to them add up to it, sample for sample. */
    @Test fun thePartsAddUpToAnUnchangedSoundtrack() {
        val song = mixedSong()
        assertTrue(song.tracks.size > 2)
        val request = ExportRequest(song, options(grid, scopes = true))
        val plain = File(temp.root, "plain.wav")
        val scoped = File(temp.root, "scoped.wav")
        assertTrue(WavExport.render(request, temp.root, plain) is ExportResult.Success)
        ScopeAudio(song).use { scopes ->
            assertTrue(WavExport.render(request, temp.root, scoped, scopes) is ExportResult.Success)
            assertArrayEquals(plain.readBytes(), scoped.readBytes())

            assertEquals(song.tracks.size, scopes.trackCount)
            assertEquals("a muted track has no wave", 0f, scopes.reach(1), 0f)
            assertTrue(scopes.reach(0) > 0)
            val pcm = WavFile.pcm16(plain)
            val parts = song.tracks.indices.map { scopes.samples(it, 0, pcm.size) }
            val sums = FloatArray(pcm.size) { i -> parts.fold(0f) { sum, part -> sum + part[i] } }
            val peak = sums.maxOf { abs(it) }
            val scale = if (peak > 1) 1 / peak else 1f
            for (i in pcm.indices step 97) assertEquals("sample $i", pcm[i] / 32767f, sums[i] * scale, 0.001f)
        }
    }

    /** Ten minutes of one track's part is about 106 MB, so a track the
     * arrangement never plays a note on doesn't get one. */
    @Test fun onlyTracksThatPlayANoteGetAPart() {
        val song = TestSongs.empty(tempo = 240.0).setNote(0, 0, 60)
        assertTrue(song.tracks.size > 1)
        assertEquals(song.tracks.indices.map { it == 0 }, ScopeAudio.sounding(song))
        val muted = song.copy(tracks = song.tracks.map { it.copy(muted = true) })
        assertTrue(ScopeAudio.sounding(muted).none { it })
    }

    /** The parts are unlinked as they are opened, so nothing is left to clean
     * up however the export ends. */
    @Test fun thePartsLeaveNoFiles() {
        val song = mixedSong()
        ScopeAudio(song).use { scopes ->
            WavExport.render(ExportRequest(song, options(lanes)), temp.root, File(temp.root, "a.wav"), scopes)
            assertEquals(emptyList<String>(), File(temp.root, WavExport.SCRATCH_DIRECTORY).list()!!.toList())
        }
    }

    @Test fun theWriterGetsTheTracksOnlyWhenTheyAreDrawn() {
        val song = mixedSong()
        var job: VideoJob? = null
        var reach = 0f
        val writer = VideoWriter {
            job = it
            reach = it.scopes?.reach(0) ?: 0f
            it.output.writeBytes(byteArrayOf(1))
            ExportResult.Success(it.output)
        }
        VideoExport.render(ExportRequest(song, options(grid)), temp.root, writer)
        assertNull(job!!.scopes)
        VideoExport.render(ExportRequest(song, options(grid, scopes = true)), temp.root, writer)
        assertNotNull(job.scopes)
        assertTrue(reach > 0)
        assertEquals("closed once the write ends", 0f, job.scopes!!.reach(0), 0f)
    }

    private fun audio(track: FloatArray): ScopeAudio = ScopeAudio(listOf(true)).apply {
        open(temp.root)
        // In uneven pieces, as the render's last chunk is short.
        var at = 0
        while (at < track.size) {
            val n = minOf(1000, track.size - at)
            append(track.copyOfRange(at, at + n), n)
            at += n
        }
    }

    @Test fun readingPastEitherEndGivesSilence() {
        audio(floatArrayOf(0.5f, 0.25f)).use {
            assertArrayEquals(floatArrayOf(0f, 0.5f, 0.25f, 0f), it.samples(0, -1, 4), 0f)
            assertArrayEquals(FloatArray(2), it.samples(0, 90, 2), 0f)
            assertArrayEquals(FloatArray(2), it.samples(7, 0, 2), 0f)
        }
    }

    // MARK: Trace

    private fun square(hz: Double, seconds: Double = 1.0) =
        FloatArray((44100 * seconds).toInt()) { if ((it * hz / 44100) % 1.0 < 0.5) 0.5f else -0.5f }

    private val window = ScopeTrace.Window(cycles = 4.0, shortest = 0.003, longest = 0.012)

    private fun points(audio: ScopeAudio, sample: Int, pitched: Boolean = true) =
        ScopeTrace.points(audio, 0, sample, window, pitched)

    /** Every frame starts at the same point in the wave, so a held note
     * stands still instead of sliding about. */
    @Test fun aHeldNoteStandsStill() {
        audio(square(441.0)).use {
            val first = points(it, 1470)
            assertTrue(first.isNotEmpty())
            for (frame in 2 until 20) assertArrayEquals("frame $frame", first, points(it, frame * 1470), 0f)
        }
    }

    /** 441 Hz is 100 samples a cycle, so four are 400; a low note's four
     * would run long and stop at the longest window, 12 ms. */
    @Test fun theWindowShowsAFewCyclesWithinItsLimits() {
        audio(square(441.0)).use {
            assertEquals(400, points(it, 0).size)
            // Noise has no cycle to count.
            assertEquals(529, points(it, 0, pitched = false).size)
        }
        audio(square(55.0)).use { assertEquals(529, points(it, 0).size) }
    }

    /** Scaled by the track's own loudest moment: full height there, less as
     * the note fades, never outside. */
    @Test fun aTraceFillsItsHeightAndStaysInside() {
        val loud = square(441.0, seconds = 0.5)
        audio(loud + FloatArray(loud.size) { loud[it] / 4 }).use { audio ->
            assertEquals(1f, points(audio, 0).maxOf { abs(it) }, 0.001f)
            assertEquals("a quarter the level is half the height", 0.5f, points(audio, 30000).maxOf { abs(it) }, 0.001f)
        }
    }

    @Test fun aSilentTrackIsAFlatLine() {
        audio(FloatArray(5000)).use { audio -> assertTrue(points(audio, 0).all { it == 0f }) }
    }

    /** The search for the wave's rise runs past the frame, and used to find
     * the next note while this frame was still silent. */
    @Test fun aNoteIsNotDrawnBeforeTheFrameItSoundsIn() {
        audio(FloatArray(2205) + square(441.0)).use { audio ->
            for (pitched in listOf(true, false)) {
                val before = points(audio, 0, pitched)
                assertTrue(before.size > 1)
                assertTrue("pitched $pitched", before.all { it == 0f })
                assertEquals("pitched $pitched", 1f, points(audio, 1470, pitched).maxOf { abs(it) }, 0.001f)
            }
        }
    }

    // MARK: Layout

    private fun assertStacked(rects: List<FrameRect>, area: FrameRect, what: String) {
        rects.forEachIndexed { index, rect ->
            assertTrue("$what / $index inside", area.contains(rect))
            assertTrue("$what / $index", rect.height > 24)
            if (index > 0) assertTrue("$what / $index", rects[index - 1].maxY <= rect.minY)
        }
    }

    @Test fun scopesFitForOneToEightTracks() {
        val safe = VideoLayout.safeRect
        for (count in 1..8) {
            val layout = VideoLayout(count, showsScopes = true)
            for (track in 0 until count) {
                val scope = layout.gridScopeRect(track)
                val cell = layout.cellRect(track, 0.0)
                assertEquals(cell.midX, scope.midX, 0.0)
                assertTrue(scope.width < cell.width)
                assertTrue(scope.minY >= layout.columnHeaderRect(track).maxY)
                assertTrue(scope.maxY < layout.gridRect.minY)
            }
            val content = FrameRect(safe.minX, layout.headerRect.maxY, safe.width, VideoLayout.contentBottom - layout.headerRect.maxY)
            assertStacked((0 until count).map { layout.laneRect(it) }, content, "lanes $count")
            val label = FrameRect(
                layout.labelRect.minX, layout.coverMetaRect.maxY, layout.labelRect.width,
                layout.coverProgressRect.minY - layout.coverMetaRect.maxY,
            )
            assertStacked((0 until count).map { layout.coverLaneRect(it) }, label, "cartridge $count")
        }
    }

    /** Off, the Grid is exactly where it has always been. */
    @Test fun withoutScopesTheGridIsUnmoved() {
        assertEquals(FrameRect(120.0, 470.0, 840.0, 906.0), VideoLayout(4).gridRect)
        assertTrue(VideoLayout(4, showsScopes = true).gridRect.height < 906)
    }

    // MARK: Words

    @Test fun theFootersSayWhatTheScopesShow() {
        assertEquals("Oscilloscopes", ExportCopy.SCOPES_SWITCH)
        assertEquals("A moving line for each track that draws the shape of its sound.", ExportCopy.styleFooter(lanes))
        assertEquals(
            "A game cartridge with the song's title and a moving line for each track that draws the shape of its sound.",
            ExportCopy.styleFooter(cover, scopes = true),
        )
        assertEquals("Adds a moving line above each track that draws the shape of its sound.", ExportCopy.scopesFooter(grid))
        assertEquals("Swaps the bars for moving lines that draw the shape of each track's sound.", ExportCopy.scopesFooter(cover))
    }

    // MARK: Lane names

    private val nameLane = FrameRect(100.0, 0.0, 840.0, 100.0)

    /** Default names keep the slot they were designed with. */
    @Test fun shortNamesKeepTheirSlot() {
        assertEquals(112.0, VideoLayout.laneParts(nameLane, 28.0, widestName = 87.0).name.width, 0.0)
    }

    /** Sixteen characters, the longest a name can be, fit, clear of the trace. */
    @Test fun aLongNameGetsTheRoomItNeeds() {
        for ((width, size) in listOf(VideoLayout.safeRect.width to 28.0, VideoLayout(4).coverTitleRect.width to 24.0)) {
            val widest = 16 * 0.62 * size
            val parts = VideoLayout.laneParts(FrameRect(0.0, 0.0, width, 100.0), size, widest)
            assertTrue(parts.name.width > widest)
            assertEquals(parts.name.maxX, parts.scope.minX, 0.0)
            assertTrue(parts.scope.width >= width / 2)
        }
    }

    /** Wider than that, as in Japanese, a name is cut short before the trace is. */
    @Test fun aNameNeverTakesMoreThanNearlyHalfItsLane() {
        assertEquals(378.0, VideoLayout.laneParts(nameLane, 28.0, widestName = 900.0).name.width, 0.0)
    }
}
