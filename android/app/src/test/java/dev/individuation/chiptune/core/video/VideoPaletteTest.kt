package dev.individuation.chiptune.core.video

import dev.individuation.chiptune.core.model.ChannelKind
import dev.individuation.chiptune.core.theme.EditorThemes
import org.junit.Assert.assertEquals
import org.junit.Test

/** The video frame's themeable colours come from the theme current when the
 * export starts, not from colours read once per process. */
class VideoPaletteTest {

    @Test fun aNonClassicThemeGivesThatThemesBackground() {
        val cosmos = EditorThemes.byId("cosmos")
        val palette = VideoPalette.of(cosmos)
        assertEquals(0xFF080C14, palette.background)
        assertEquals(cosmos.panel, palette.panel)
        assertEquals(cosmos.panelHigh, palette.panelHigh)
        assertEquals(cosmos.grid, palette.grid)
    }

    @Test fun channelsFollowTheTheme() {
        val arcade = EditorThemes.byId("arcade")
        val palette = VideoPalette.of(arcade)
        for (kind in ChannelKind.entries) assertEquals(arcade.channel(kind), palette.channel(kind))
        assertEquals(0xFFDF0FFF, palette.channel(ChannelKind.PULSE2))
    }

    @Test fun classicGivesTodaysFrame() {
        val palette = VideoPalette.of(EditorThemes.classic)
        assertEquals(0xFF0D0D17, palette.background)
        assertEquals(0xFF1A1A29, palette.panel)
        assertEquals(0xFF26263B, palette.panelHigh)
        assertEquals(0xFF33334D, palette.grid)
    }
}
