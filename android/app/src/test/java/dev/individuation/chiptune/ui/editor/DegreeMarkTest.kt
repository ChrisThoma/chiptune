package dev.individuation.chiptune.ui.editor

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** How a scale-degree number is drawn on a piano key. On a white key (0.88
 * grey) every track colour is too faint to read (amber 1.18:1, cyan 1.26:1,
 * violet 1.97:1, red 2.30:1), so the root's 1 is dark like the other
 * degrees and is marked by a dark bar beneath it instead. */
class DegreeMarkTest {
    @Test fun rootOnWhiteKeyIsDarkWithADarkBar() {
        val mark = DegreeMark.style(degree = 1, black = false, selected = false)
        assertEquals(DegreeMark.Ink.DARK, mark.ink)
        assertEquals(DegreeMark.Ink.DARK, mark.rootBar)
    }

    @Test fun rootOnBlackKeyKeepsTheTrackColourAndHasNoBar() {
        val mark = DegreeMark.style(degree = 1, black = true, selected = false)
        assertEquals(DegreeMark.Ink.ACCENT, mark.ink)
        assertNull(mark.rootBar)
    }

    @Test fun otherDegreesAreUnchanged() {
        for (degree in 2..7) {
            assertEquals(DegreeMark(DegreeMark.Ink.DARK, null), DegreeMark.style(degree, black = false, selected = false))
            assertEquals(DegreeMark(DegreeMark.Ink.LIGHT, null), DegreeMark.style(degree, black = true, selected = false))
        }
    }

    @Test fun selectedKeyIsDarkOnTheAccentFill() {
        assertEquals(DegreeMark.Ink.DARK, DegreeMark.style(3, black = true, selected = true).ink)
        assertEquals(DegreeMark.Ink.DARK, DegreeMark.style(1, black = true, selected = true).ink)
        assertEquals(DegreeMark(DegreeMark.Ink.DARK, DegreeMark.Ink.DARK), DegreeMark.style(1, black = false, selected = true))
    }
}
