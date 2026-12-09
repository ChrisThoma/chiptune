package dev.individuation.chiptune.ui.editor

import org.junit.Assert.assertEquals
import org.junit.Test

class ThemeMenuBackRowTest {
    /** The Theme submenu's first row shows "Theme" as its heading, but it
     * goes back to the song menu, so TalkBack has to say "Back". */
    @Test fun theBackRowReadsBack() {
        assertEquals("Theme", ThemeMenuBackRow.TITLE)
        assertEquals("Back", ThemeMenuBackRow.DESCRIPTION)
    }
}
