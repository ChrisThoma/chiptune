package dev.individuation.chiptune.ui

import java.io.File
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * A configuration change (font scale, density, dark mode, a window resize)
 * must not recreate the activity: recreation closes every open dialog and
 * sheet and cancels a running video render. MainActivity lists what it
 * handles in place; this guards the manifest line, which no other JVM test
 * can reach.
 */
class ManifestConfigChangesTest {
    private val manifest = listOf("src/main/AndroidManifest.xml", "app/src/main/AndroidManifest.xml")
        .map(::File).first { it.exists() }.readText()

    private val handled: Set<String> = Regex("""android:configChanges="([^"]*)"""")
        .find(manifest)?.groupValues?.get(1)?.split('|')?.toSet() ?: emptySet()

    @Test
    fun mainActivityHandlesTheChangesThatClosedSurfaces() {
        val needed = listOf(
            "fontScale", "density", "uiMode", "screenSize", "smallestScreenSize",
            "screenLayout", "orientation", "locale", "layoutDirection",
        )
        val missing = needed.filter { it !in handled }
        assertTrue("configChanges is missing $missing", missing.isEmpty())
    }
}
