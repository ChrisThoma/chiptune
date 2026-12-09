package dev.individuation.chiptune.core.studio

import dev.individuation.chiptune.core.model.Song
import dev.individuation.chiptune.core.text.Graphemes
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test

/** Typing and renaming hold song names to [Song.MAX_NAME_LENGTH], as iOS's
 * `SongNameCapTests` does. */
class StudioSongNameCapTest {

    private lateinit var h: StudioHarness
    private val studio get() = h.studio
    private val temp get() = h.temp

    @Before
    fun setUp() {
        h = StudioHarness()
    }

    @After
    fun tearDown() = h.close()

    @Test fun theTitleFieldStopsTypingAtTheLimit() {
        studio.setSongName("e".repeat(Song.MAX_NAME_LENGTH + 20))
        assertEquals(Song.MAX_NAME_LENGTH, Graphemes.count(studio.song.name))
    }

    @Test fun typingPastTheLimitIsNotAnotherUndoStep() {
        studio.setSongName("e".repeat(Song.MAX_NAME_LENGTH))
        val before = studio.song
        studio.setSongName("e".repeat(Song.MAX_NAME_LENGTH + 1))
        assertEquals(before, studio.song)
    }

    @Test fun renameClipsALongName() {
        val song = Song.create("Old")
        temp.save(song)
        studio.rename(song, "g".repeat(Song.MAX_NAME_LENGTH + 50))
        assertEquals("g".repeat(Song.MAX_NAME_LENGTH), temp.store.load(song.id)!!.name)
    }

    @Test fun renameChecksDuplicatesAgainstTheClippedName() {
        val taken = "h".repeat(Song.MAX_NAME_LENGTH)
        temp.save(Song.create(taken))
        val target = Song.create("Keep me")
        temp.save(target)
        studio.rename(target, taken + "extra")
        assertEquals("Keep me", temp.store.load(target.id)!!.name)
    }

    @Test fun renameTrimsAfterClipping() {
        val song = Song.create("Old")
        temp.save(song)
        studio.rename(song, "i".repeat(Song.MAX_NAME_LENGTH - 1) + " tail")
        assertEquals("i".repeat(Song.MAX_NAME_LENGTH - 1), temp.store.load(song.id)!!.name)
    }
}
