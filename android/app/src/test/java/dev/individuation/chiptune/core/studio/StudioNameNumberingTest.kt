package dev.individuation.chiptune.core.studio

import dev.individuation.chiptune.core.model.Song
import dev.individuation.chiptune.core.model.SongRename
import dev.individuation.chiptune.core.model.Track
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** Port of `SongNameNumberingTests.swift`: copies and imports count up
 * ("X copy", "X copy 2"; "X (imported)", "X (imported 2)"), skipping names
 * already taken in any case and holding to the length caps; rename ignores
 * case; a duplicated track is "<name> 2". */
class StudioNameNumberingTest {

    private lateinit var h: StudioHarness
    private val studio get() = h.studio
    private val temp get() = h.temp
    private val libraryNames get() = temp.store.loadAll().map { it.name }

    @Before
    fun setUp() {
        h = StudioHarness()
    }

    @After
    fun tearDown() = h.close()

    // MARK: Duplicating a song (#3)

    @Test fun duplicatingTheSameSongTwiceNumbersTheSecondCopy() {
        val original = Song.create("Tower Climb")
        temp.save(original)
        studio.duplicate(original)
        studio.duplicate(original)
        assertEquals(listOf("Tower Climb copy", "Tower Climb copy 2"),
            libraryNames.filter { it.startsWith("Tower Climb copy") }.sorted())
    }

    @Test fun duplicateSkipsNumbersAlreadyTakenWhateverTheirCase() {
        val original = Song.create("Tower Climb")
        temp.save(original)
        temp.save(Song.create("tower climb COPY"))
        temp.save(Song.create("Tower Climb copy 2"))
        studio.duplicate(original)
        assertTrue("got $libraryNames", "Tower Climb copy 3" in libraryNames)
    }

    @Test fun duplicatingTheOpenSongTwiceNumbersTheSecondCopy() {
        studio.setSongName("Boss Door")
        studio.normalizeSongName()
        studio.duplicateSong()
        assertEquals("Boss Door copy", studio.song.name)
        studio.open(temp.store.loadAll().first { it.name == "Boss Door" })
        studio.duplicateSong()
        assertEquals("Boss Door copy 2", studio.song.name)
    }

    @Test fun aNumberedCopyOfAFullLengthNameStaysWithinTheCap() {
        val original = Song.create("j".repeat(Song.MAX_NAME_LENGTH))
        temp.save(original)
        studio.duplicate(original)
        studio.duplicate(original)
        val expected = "j".repeat(Song.MAX_NAME_LENGTH - 7) + " copy 2"
        assertTrue("got $libraryNames", expected in libraryNames)
        assertEquals("the number survives a reload", expected, Song.create(expected).normalized().name)
    }

    // MARK: Importing (#4)

    @Test fun importingTheSameSongThreeTimesNumbersTheLaterCopies() {
        val incoming = Song.create("Shared")
        assertTrue(studio.importDecoded(incoming))
        assertTrue(studio.importDecoded(incoming))
        assertTrue(studio.importDecoded(incoming))
        assertEquals(listOf("Shared", "Shared (imported 2)", "Shared (imported)"),
            libraryNames.filter { it.startsWith("Shared") }.sorted())
    }

    @Test fun importNumberingIgnoresCase() {
        val incoming = Song.create("Shared")
        temp.save(incoming)
        temp.save(Song.create("SHARED (IMPORTED)"))
        assertTrue(studio.importDecoded(incoming))
        assertEquals("Shared (imported 2)", studio.song.name)
    }

    @Test fun aNumberedImportOfAFullLengthNameStaysWithinTheCap() {
        val incoming = Song.create("f".repeat(Song.MAX_NAME_LENGTH))
        temp.save(incoming)
        assertTrue(studio.importDecoded(incoming))
        assertTrue(studio.importDecoded(incoming))
        assertEquals("f".repeat(Song.MAX_NAME_LENGTH - 13) + " (imported 2)", studio.song.name)
    }

    // MARK: Rename ignores case (#5)

    @Test fun renameRefusesAnotherSongsNameInADifferentCase() {
        temp.save(Song.create("Tower Climb"))
        val target = Song.create("Keep me")
        temp.save(target)
        studio.rename(target, "tower Climb")
        assertEquals("Keep me", temp.store.load(target.id)!!.name)
        assertFalse(SongRename.isAllowed("tower Climb", target.id, temp.store.loadAll()))
    }

    @Test fun renamingASongToADifferentCaseOfItsOwnNameIsAllowed() {
        val song = Song.create("Tower Climb")
        temp.save(song)
        assertTrue(SongRename.isAllowed("tower climb", song.id, listOf(song)))
        studio.rename(song, "tower climb")
        assertEquals("tower climb", temp.store.load(song.id)!!.name)
    }

    // MARK: Duplicating a track (#7)

    @Test fun aDuplicatedTrackIsNumbered() {
        studio.setTrackName("Lead", 0)
        studio.duplicateTrack(0)
        assertEquals("Lead 2", studio.song.tracks[1].name)
        studio.duplicateTrack(0)
        assertEquals("2 is taken, so the next copy is 3", "Lead 3", studio.song.tracks[1].name)
        assertEquals("Lead", studio.song.tracks[0].name)
    }

    @Test fun trackNumberingIgnoresCase() {
        studio.setTrackName("Lead", 0)
        studio.setTrackName("LEAD 2", 1)
        studio.duplicateTrack(0)
        assertEquals("Lead 3", studio.song.tracks[1].name)
    }

    @Test fun anUnnamedTrackCopyStaysUnnamed() {
        studio.duplicateTrack(0)
        assertNull(studio.song.tracks[1].name)
    }

    @Test fun aFullLengthTrackNameIsShortenedSoTheNumberFits() {
        studio.setTrackName("t".repeat(Track.MAX_NAME_LENGTH), 0)
        studio.duplicateTrack(0)
        assertEquals("t".repeat(Track.MAX_NAME_LENGTH - 2) + " 2", studio.song.tracks[1].name)
    }
}
