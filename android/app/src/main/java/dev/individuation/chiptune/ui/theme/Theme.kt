package dev.individuation.chiptune.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import dev.individuation.chiptune.R
import dev.individuation.chiptune.core.model.ChannelKind
import dev.individuation.chiptune.core.store.KeyValueStore
import dev.individuation.chiptune.core.theme.EditorTheme
import dev.individuation.chiptune.core.theme.EditorThemeSetting
import dev.individuation.chiptune.core.theme.EditorThemes

/**
 * The app's palette; the hex values match the iOS theme. The channel colours
 * and the chrome (background, panel, panelHigh, grid, divider, the beat-row
 * tint) come from the current [EditorTheme], held as snapshot state so every
 * composable that reads them redraws when the theme changes. The rest never
 * changes.
 */
object ChipColors {
    /** The editor theme everything below draws in. [load] sets it from the
     * saved choice at startup; [choose] changes and saves it. */
    var theme: EditorTheme by mutableStateOf(EditorThemes.default)
        private set

    private var setting: EditorThemeSetting? = null

    /** Reads the saved theme (Classic if none or unknown) before the first frame. */
    fun load(store: KeyValueStore) {
        val loaded = EditorThemeSetting(store)
        setting = loaded
        theme = loaded.load()
    }

    /** Recolours the editor at once and remembers the choice. */
    fun choose(choice: EditorTheme) {
        theme = choice
        setting?.save(choice)
    }

    val background: Color get() = Color(theme.background)
    val panel: Color get() = Color(theme.panel)
    val panelHigh: Color get() = Color(theme.panelHigh)
    val grid: Color get() = Color(theme.grid)
    val divider: Color get() = grid.copy(alpha = 0.8f)
    val text = Color(0xFFE0E6F5)
    val dim = Color(0xFF80859E)
    val onLight = Color(0xFF0F0F1A)
    val onLightGreen = Color(0xFF0D7340)
    val accentGreen = Color(0xFF66F299)
    val accentRed = Color(0xFFFF6673)
    val pulse1: Color get() = Color(theme.pulse1)
    val pulse2: Color get() = Color(theme.pulse2)
    val triangle: Color get() = Color(theme.triangle)
    val noise: Color get() = Color(theme.noise)

    /** Piano key caps: `Color(white: 0.88)` and `Color(white: 0.13)`. */
    val whiteKey = Color(0xFFE0E0E0)
    val blackKey = Color(0xFF212121)

    /** One accent per channel kind: tracks are coloured by the sound they make. */
    fun channel(kind: ChannelKind): Color = Color(theme.channel(kind))

    /** Every 4th step is a beat, so it gets a brighter lane. */
    fun rowTint(step: Int): Color = if (step % 4 == 0) panelHigh else panel
}

object ChipRadii {
    val tray = 10.dp
    val inner = 7.dp
    val cell = 5.dp
    val panel = 8.dp
}

/**
 * JetBrains Mono (OFL 1.1, `assets/licenses/JetBrainsMono-OFL.txt`), the
 * stand-in for iOS's SF Mono. The NL cut: SF Mono has no ligatures, so `->`
 * and friends stay two characters here too.
 */
val JetBrainsMono = FontFamily(
    Font(R.font.jetbrains_mono_regular, FontWeight.Normal),
    Font(R.font.jetbrains_mono_medium, FontWeight.Medium),
    Font(R.font.jetbrains_mono_semibold, FontWeight.SemiBold),
    Font(R.font.jetbrains_mono_bold, FontWeight.Bold),
)

/** iOS's `chipFont(size, weight:)`: the monospaced tracker face, semibold by
 * default, scaling with the system font size (sp). Line height is trimmed to
 * the glyphs so fixed-height cells centre the text the way SwiftUI does. */
fun chipFont(size: Float, weight: FontWeight = FontWeight.SemiBold, letterSpacing: TextUnit = TextUnit.Unspecified): TextStyle =
    TextStyle(
        fontFamily = JetBrainsMono,
        fontWeight = weight,
        fontSize = size.sp,
        letterSpacing = letterSpacing,
        lineHeight = 1.2.em,
        lineHeightStyle = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.Both),
    )

/** Material's colours, from the current theme's chrome. */
private fun chipScheme(theme: EditorTheme) = darkColorScheme(
    primary = ChipColors.accentGreen,
    onPrimary = ChipColors.onLight,
    secondary = ChipColors.pulse2,
    onSecondary = ChipColors.onLight,
    tertiary = ChipColors.triangle,
    background = ChipColors.background,
    onBackground = ChipColors.text,
    surface = ChipColors.panel,
    onSurface = ChipColors.text,
    surfaceVariant = ChipColors.panelHigh,
    onSurfaceVariant = ChipColors.dim,
    surfaceContainer = ChipColors.panelHigh,
    surfaceContainerHigh = ChipColors.panelHigh,
    surfaceContainerLow = ChipColors.panel,
    surfaceContainerHighest = ChipColors.grid,
    outline = ChipColors.grid,
    outlineVariant = ChipColors.grid,
    error = ChipColors.accentRed,
    onError = ChipColors.onLight,
)

/** Dark only, like the iOS app. Body text stays the system face (iOS uses
 * SF for sheets and alerts); the tracker chrome asks for [chipFont]. */
@Composable
fun ChiptuneTheme(content: @Composable () -> Unit) {
    val theme = ChipColors.theme
    val scheme = remember(theme) { chipScheme(theme) }
    MaterialTheme(colorScheme = scheme, typography = Typography(), content = content)
}
