package dev.individuation.chiptune.ui.theme

import dev.individuation.chiptune.core.theme.EditorThemes
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Test
import org.w3c.dom.Element

/**
 * The window drawn before Compose's first frame (and, on Android 13+, the
 * system splash) has to be the chosen theme's background, or a cold start
 * flashes Classic. Those colours live in XML styles, so this keeps them in
 * step with [EditorThemes].
 */
class LaunchThemesTest {
    private val base = "src/main/res/values/themes.xml"

    /** `@color/` names resolve against values/, where the colours live. */
    private val colors: Map<String, String> by lazy {
        val list = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(File(base)).getElementsByTagName("color")
        (0 until list.length).associate { val e = list.item(it) as Element; e.getAttribute("name") to e.textContent.trim() }
    }

    private fun styles(path: String): Map<String, Map<String, String>> {
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(File(path))
        val out = mutableMapOf<String, Map<String, String>>()
        val list = doc.getElementsByTagName("style")
        for (i in 0 until list.length) {
            val style = list.item(i) as Element
            val items = style.getElementsByTagName("item")
            out[style.getAttribute("name")] = (0 until items.length).associate {
                val item = items.item(it) as Element
                val raw = item.textContent.trim()
                item.getAttribute("name") to (if (raw.startsWith("@color/")) colors[raw.removePrefix("@color/")] ?: raw else raw)
            }
        }
        return out
    }

    private fun hex(argb: Long) = "#%06X".format(argb and 0xFFFFFF)

    @Test
    fun everyThemeHasALaunchStyleWithItsBackground() {
        val base = styles("src/main/res/values/themes.xml")
        for (theme in EditorThemes.all) {
            val style = base[LaunchThemes.styleName(theme)]
            assertNotNull("no style for ${theme.id}", style)
            assertEquals(theme.id, hex(theme.background), style!!["android:windowBackground"]?.uppercase())
        }
    }

    @Test
    fun android12StylesAlsoSetTheSplashBackground() {
        val v31 = styles("src/main/res/values-v31/themes.xml")
        val base = styles("src/main/res/values/themes.xml")
        for (theme in EditorThemes.all) {
            val style = v31[LaunchThemes.styleName(theme)]
            assertNotNull("no v31 style for ${theme.id}", style)
            val window = style!!["android:windowBackground"] ?: base[LaunchThemes.styleName(theme)]!!["android:windowBackground"]
            assertEquals(theme.id, hex(theme.background), window?.uppercase())
            assertEquals(theme.id, hex(theme.background), style["android:windowSplashScreenBackground"]?.uppercase())
        }
    }

    @Test
    fun eachThemeGetsItsOwnStyleResource() {
        val ids = EditorThemes.all.map { LaunchThemes.style(it) }
        assertEquals(ids.size, ids.toSet().size)
    }
}
