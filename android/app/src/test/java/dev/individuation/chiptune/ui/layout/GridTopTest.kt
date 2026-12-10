package dev.individuation.chiptune.ui.layout

import java.util.UUID
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

/** Port of `GridTopTests.swift`: the step rows go back to step 01 for another
 * pattern or another song. Songs open on pattern 0, so keying on the pattern
 * alone left a newly opened song scrolled where playback had left the last. */
class GridTopTest {
    private val songA = UUID.randomUUID()
    private val songB = UUID.randomUUID()

    @Test fun anotherSongOnTheSamePatternIndexMovesToTheTop() {
        assertNotEquals(GridTop(songA, 0), GridTop(songB, 0))
    }

    @Test fun anotherPatternInTheSameSongStillMovesToTheTop() {
        assertNotEquals(GridTop(songA, 0), GridTop(songA, 1))
    }

    @Test fun theSameSongAndPatternLeavesTheGridAlone() {
        assertEquals(GridTop(songA, 2), GridTop(songA, 2))
    }
}
