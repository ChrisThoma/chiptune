package dev.individuation.chiptune.ui.theme

import android.app.Activity
import android.os.Build
import dev.individuation.chiptune.R
import dev.individuation.chiptune.core.theme.EditorTheme

/**
 * The XML style for each editor theme, so a cold start opens on the chosen
 * theme's background instead of flashing Classic. [apply] before
 * `super.onCreate` sets the activity window; on Android 13+ [rememberForSplash]
 * also tells the system which splash to draw next launch. Android 12's
 * splash always uses the manifest theme (Classic).
 */
object LaunchThemes {
    fun styleName(theme: EditorTheme): String =
        if (theme.id == "classic") "Theme.Chiptune" else "Theme.Chiptune." + theme.name

    fun style(theme: EditorTheme): Int = when (theme.id) {
        "daybreak" -> R.style.Theme_Chiptune_Daybreak
        "candy" -> R.style.Theme_Chiptune_Candy
        "fairy" -> R.style.Theme_Chiptune_Fairy
        "peach" -> R.style.Theme_Chiptune_Peach
        "prism" -> R.style.Theme_Chiptune_Prism
        "arcade" -> R.style.Theme_Chiptune_Arcade
        "lava" -> R.style.Theme_Chiptune_Lava
        "cosmos" -> R.style.Theme_Chiptune_Cosmos
        "lagoon" -> R.style.Theme_Chiptune_Lagoon
        "dusk" -> R.style.Theme_Chiptune_Dusk
        else -> R.style.Theme_Chiptune
    }

    fun apply(activity: Activity, theme: EditorTheme) = activity.setTheme(style(theme))

    fun rememberForSplash(activity: Activity, theme: EditorTheme) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.splashScreen.setSplashScreenTheme(style(theme))
        }
    }
}
