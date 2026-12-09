package dev.individuation.chiptune.core.theme

import dev.individuation.chiptune.core.model.ChannelKind
import dev.individuation.chiptune.core.store.InMemoryKeyValueStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/** The editor's colour themes: the table, the saved choice, and that every
 * channel colour stays readable on its theme's background. */
class EditorThemeTest {

    @Test fun elevenThemesInTheSpecOrder() {
        assertEquals(
            listOf("classic", "daybreak", "candy", "fairy", "peach", "prism", "arcade", "lava", "cosmos", "lagoon", "dusk"),
            EditorThemes.all.map { it.id },
        )
        assertEquals(
            listOf("Classic", "Daybreak", "Candy", "Fairy", "Peach", "Prism", "Arcade", "Lava", "Cosmos", "Lagoon", "Dusk"),
            EditorThemes.all.map { it.name },
        )
    }

    @Test fun idsAreUnique() {
        val ids = EditorThemes.all.map { it.id }
        assertEquals(ids.size, ids.toSet().size)
    }

    @Test fun classicIsTheFirstThemeAndTheDefault() {
        assertSame(EditorThemes.classic, EditorThemes.all.first())
        assertSame(EditorThemes.classic, EditorThemes.default)
    }

    /** The colours the app drew before themes (ui/theme/Theme.kt), so nothing
     * shifts for existing users. */
    @Test fun classicKeepsTodaysColours() {
        val c = EditorThemes.classic
        assertEquals(0xFF0D0D17, c.background)
        assertEquals(0xFF1A1A29, c.panel)
        assertEquals(0xFF26263B, c.panelHigh)
        assertEquals(0xFF33334D, c.grid)
        assertEquals(0xFFFF5973, c.channel(ChannelKind.PULSE1))
        assertEquals(0xFFFFC740, c.channel(ChannelKind.PULSE2))
        assertEquals(0xFF4DD9FF, c.channel(ChannelKind.TRIANGLE))
        assertEquals(0xFFB38CFF, c.channel(ChannelKind.NOISE))
    }

    @Test fun aThemeReadsItsRowFromTheTable() {
        val lava = EditorThemes.byId("lava")
        assertEquals("Lava", lava.name)
        assertEquals(0xFF110D0C, lava.background)
        assertEquals(0xFF1C1715, lava.panel)
        assertEquals(0xFF28231F, lava.panelHigh)
        assertEquals(0xFF39322D, lava.grid)
        assertEquals(0xFF8682CE, lava.channel(ChannelKind.PULSE1))
        assertEquals(0xFFEE5A3C, lava.channel(ChannelKind.PULSE2))
        assertEquals(0xFFFFA040, lava.channel(ChannelKind.TRIANGLE))
        assertEquals(0xFFFFE38F, lava.channel(ChannelKind.NOISE))
    }

    @Test fun candyHasOnePink() {
        val candy = EditorThemes.byId("candy")
        assertEquals(0xFF7FDCC0, candy.channel(ChannelKind.PULSE1))
        assertEquals(0xFFF6B86F, candy.channel(ChannelKind.PULSE2))
        assertEquals(0xFFEA587F, candy.channel(ChannelKind.TRIANGLE))
        assertEquals(0xFF957EF3, candy.channel(ChannelKind.NOISE))
    }

    @Test fun everyColourIsOpaque() {
        for (theme in EditorThemes.all) {
            val colours = listOf(theme.background, theme.panel, theme.panelHigh, theme.grid) +
                ChannelKind.entries.map(theme::channel)
            for (colour in colours) assertEquals("${theme.id} ${colour.toString(16)}", 0xFFL, colour ushr 24)
        }
    }

    @Test fun everyChannelColourHasFourToOneContrastOnItsBackground() {
        for (theme in EditorThemes.all) {
            for (kind in ChannelKind.entries) {
                val ratio = EditorThemes.contrastRatio(theme.channel(kind), theme.background)
                assertTrue("${theme.id} ${kind.shortName}: $ratio", ratio >= 4.0)
            }
        }
    }

    /** Note names are drawn in ChipColors.onLight at 85% over the channel colour. */
    @Test fun noteNamesHaveFourAndAHalfToOneContrastOnEveryChannelColour() {
        val ink = 0xFF0F0F1AL
        fun mix(shift: Int, fill: Long): Long {
            val a = (ink shr shift) and 0xFF
            val b = (fill shr shift) and 0xFF
            return Math.round(a * 0.85 + b * 0.15).toLong()
        }
        for (theme in EditorThemes.all) {
            for (kind in ChannelKind.entries) {
                val fill = theme.channel(kind)
                val text = 0xFF000000L or (mix(16, fill) shl 16) or (mix(8, fill) shl 8) or mix(0, fill)
                val ratio = EditorThemes.contrastRatio(text, fill)
                assertTrue("${theme.id} ${kind.shortName}: $ratio", ratio >= 4.5)
            }
        }
    }

    @Test fun contrastRatioMatchesWcag() {
        assertEquals(21.0, EditorThemes.contrastRatio(0xFFFFFFFF, 0xFF000000), 1e-9)
        assertEquals(1.0, EditorThemes.contrastRatio(0xFF777777, 0xFF777777), 1e-9)
    }

    @Test fun unknownIdIsClassic() {
        assertSame(EditorThemes.classic, EditorThemes.byId("neon"))
        assertSame(EditorThemes.classic, EditorThemes.byId(null))
        assertSame(EditorThemes.classic, EditorThemes.byId(""))
    }

    @Test fun missingStoredChoiceIsClassic() {
        assertSame(EditorThemes.classic, EditorThemeSetting(InMemoryKeyValueStore()).load())
    }

    @Test fun unknownStoredChoiceIsClassic() {
        val store = InMemoryKeyValueStore()
        store.putString(EditorThemeSetting.KEY, "gone")
        assertSame(EditorThemes.classic, EditorThemeSetting(store).load())
    }

    @Test fun theStoredChoiceRoundTrips() {
        val store = InMemoryKeyValueStore()
        for (theme in EditorThemes.all) {
            EditorThemeSetting(store).save(theme)
            assertSame(theme, EditorThemeSetting(store).load())
        }
    }

    @Test fun theChoiceIsStoredByItsId() {
        val store = InMemoryKeyValueStore()
        EditorThemeSetting(store).save(EditorThemes.byId("cosmos"))
        assertEquals("cosmos", store.getString(EditorThemeSetting.KEY))
    }
}
