package dev.individuation.chiptune.core.studio

import dev.individuation.chiptune.core.model.Song
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** Port of the Android half of `HiddenCursorEditTests.swift`. Opening another
 * pattern or song hides the cursor: the grid jumps to the top of the new
 * block, and the row it remembers may be off screen. Android has no keys
 * that edit at the cursor besides the note row, Return and Delete, which
 * still write as the first key and show the cursor where they wrote. */
class HiddenCursorTest {

    private lateinit var h: StudioHarness
    private val studio get() = h.studio

    @Before
    fun setUp() {
        h = StudioHarness()
        studio.open(Song.create("Hidden"))
    }

    @After
    fun tearDown() = h.close()

    private fun cursorOnStep15() {
        repeat(15) { studio.apply(KeyAction.Move(0, 1)) }
        assertEquals("precondition", 15, studio.selectedStep)
        assertTrue("precondition", studio.cursorShown)
    }

    @Test fun theCursorIsHiddenUntilAKeyShowsIt() {
        assertFalse(studio.cursorShown)
        studio.apply(KeyAction.Type(64))
        assertTrue(studio.cursorShown)
    }

    @Test fun switchingPatternHidesTheCursor() {
        cursorOnStep15()
        val b = studio.addPattern()!!
        studio.selectPattern(0)
        studio.selectPattern(b)
        assertFalse(studio.cursorShown)
        assertTrue("the keyboard is still in use, for the menu", studio.hardwareKeyboardInUse)
    }

    @Test fun aNoteKeyAfterASwitchWritesAtTheCursorAndShowsIt() {
        cursorOnStep15()
        val b = studio.addPattern()!!
        studio.selectPattern(0)
        studio.selectPattern(b)
        studio.apply(KeyAction.Type(64))
        assertEquals(64, studio.note(0, 15))
        assertTrue(studio.cursorShown)
    }

    @Test fun aTapAfterASwitchShowsTheCursorWhereItLanded() {
        cursorOnStep15()
        val b = studio.addPattern()!!
        studio.selectPattern(0)
        studio.selectPattern(b)
        studio.placeCursor(1, 2)
        assertTrue(studio.cursorShown)
        assertEquals(1, studio.selectedTrack)
        assertEquals(2, studio.selectedStep)
    }

    @Test fun openingAnotherSongHidesTheCursor() {
        cursorOnStep15()
        studio.open(Song.create("Other"))
        assertFalse(studio.cursorShown)
    }

    @Test fun aNewSongHidesTheCursor() {
        cursorOnStep15()
        studio.newSong()
        assertFalse(studio.cursorShown)
    }

    /** Playback moving the grid to the next section is not the person
     * changing pattern: the cursor a key brought up stays up. */
    @Test fun songModeFollowKeepsTheCursorShown() {
        cursorOnStep15()
        studio.addPattern()!!
        studio.selectPattern(0)
        studio.apply(KeyAction.Move(0, -1))
        assertTrue("precondition", studio.cursorShown)
        studio.songMode = true
        studio.isPlaying = true

        studio.applyPlayhead(0, 1)

        assertEquals("precondition: the grid followed", 1, studio.selectedPattern)
        assertTrue("following playback must not hide the cursor", studio.cursorShown)
    }

    /** The person picking a pattern mid-playback still hides it. */
    @Test fun selectingAPatternWhilePlayingStillHidesTheCursor() {
        cursorOnStep15()
        val b = studio.addPattern()!!
        studio.selectPattern(0)
        studio.apply(KeyAction.Move(0, -1))
        studio.songMode = true
        studio.isPlaying = true

        studio.selectPattern(b)

        assertFalse(studio.cursorShown)
    }
}
