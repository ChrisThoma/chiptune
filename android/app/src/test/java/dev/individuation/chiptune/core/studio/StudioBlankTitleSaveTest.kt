package dev.individuation.chiptune.core.studio

import dev.individuation.chiptune.core.model.Song
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test

/** A title cleared while it's being retyped is not a committed name: saves in
 * that window write the name it had, as iOS's `nameBeforeBlank` does, so a
 * Home press or a kill with the field empty doesn't come back "Untitled". */
class StudioBlankTitleSaveTest {

    private lateinit var h: StudioHarness
    private val studio get() = h.studio
    private val temp get() = h.temp

    @Before
    fun setUp() {
        h = StudioHarness()
    }

    @After
    fun tearDown() = h.close()

    private fun stored(): Song = temp.store.load(studio.song.id)!!

    @Test fun aClearedTitleSavesTheNameItHad() {
        studio.setSongName("Boss Door")
        studio.saveNow()
        studio.setSongName("")
        studio.saveNow()
        assertEquals("Boss Door", stored().name)
        // The field still shows what was typed: blank.
        assertEquals("", studio.song.name)
    }

    @Test fun aWhitespaceTitleSavesTheNameItHad() {
        studio.setSongName("Boss Door")
        studio.setSongName("   ")
        studio.saveNow()
        assertEquals("Boss Door", stored().name)
    }

    @Test fun typingANewNameAfterClearingSavesTheNewName() {
        studio.setSongName("Boss Door")
        studio.setSongName("")
        studio.saveNow()
        studio.setSongName("C")
        studio.setSongName("Cave")
        studio.saveNow()
        assertEquals("Cave", stored().name)
    }

    @Test fun clearingTwiceKeepsTheFirstRealName() {
        studio.setSongName("Boss Door")
        studio.setSongName("")
        studio.setSongName(" ")
        studio.setSongName("")
        studio.saveNow()
        assertEquals("Boss Door", stored().name)
    }

    @Test fun endingTheEditWithABlankFieldKeepsTheOldName() {
        studio.setSongName("Boss Door")
        studio.normalizeSongName()
        studio.setSongName("")
        studio.normalizeSongName()
        assertEquals("Boss Door", studio.song.name)
        assertEquals("Boss Door", stored().name)
    }
}
