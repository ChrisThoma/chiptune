package dev.individuation.chiptune.ui

import android.annotation.SuppressLint
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.graphics.Color as AndroidColor
import android.os.Bundle
import android.view.KeyEvent
import android.view.KeyboardShortcutGroup
import android.view.Menu
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.snapshotFlow
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import androidx.core.net.toUri
import androidx.lifecycle.viewmodel.compose.viewModel
import dev.individuation.chiptune.ChiptuneApp
import dev.individuation.chiptune.platform.IncomingSongIntent
import dev.individuation.chiptune.BuildConfig
import dev.individuation.chiptune.platform.KeyboardShortcutGroups
import dev.individuation.chiptune.ui.editor.HardwareKeyHost
import dev.individuation.chiptune.ui.layout.ScreenshotMode
import dev.individuation.chiptune.ui.layout.SizeClass
import dev.individuation.chiptune.ui.theme.ChipColors
import dev.individuation.chiptune.ui.theme.ChiptuneTheme
import dev.individuation.chiptune.ui.theme.LaunchThemes

class MainActivity : ComponentActivity(), HardwareKeyHost {
    /** Set by the editor while it's on screen (see `HardwareKeyHandling.kt`). */
    override var hardwareKeyHandler: ((KeyEvent) -> Boolean)? = null

    /** Ahead of the view tree, so keys reach the editor whatever has focus;
     * the handler passes on what a focused text field should get. (The
     * RestrictedApi flag is androidx.core marking its own override; this is
     * the platform `Activity.dispatchKeyEvent`.) */
    @SuppressLint("RestrictedApi")
    override fun dispatchKeyEvent(event: KeyEvent): Boolean =
        hardwareKeyHandler?.invoke(event) == true || super.dispatchKeyEvent(event)

    /** The Ctrl chords and the unmodified keys, for the Meta+/ helper. */
    override fun onProvideKeyboardShortcuts(data: MutableList<KeyboardShortcutGroup>?, menu: Menu?, deviceId: Int) {
        super.onProvideKeyboardShortcuts(data, menu, deviceId)
        data?.addAll(KeyboardShortcutGroups.groups())
    }

    @SuppressLint("SourceLockedOrientationActivity")
    override fun onCreate(savedInstanceState: Bundle?) {
        // Phones are portrait, as on iOS; tablets rotate (API 36 ignores the
        // lock at 600 dp and wider anyway). Before super, so the first frame
        // is already upright. A recreated activity (a foldable opening)
        // checks again.
        applyOrientationPolicy()
        // Dark window, so light icons: SystemBarStyle.dark keeps them light.
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(AndroidColor.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(AndroidColor.TRANSPARENT),
        )
        // The chosen theme's window, so the frames before Compose's first one
        // aren't Classic.
        LaunchThemes.apply(this, ChipColors.theme)
        super.onCreate(savedInstanceState)
        // Android 13+ draws its splash from the style named here, next launch.
        lifecycleScope.launch {
            snapshotFlow { ChipColors.theme }.collect { LaunchThemes.rememberForSplash(this@MainActivity, it) }
        }
        // A recreated activity, or one relaunched from Recents, still holds
        // the intent that already imported.
        val fromHistory = intent?.flags?.and(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (IncomingSongIntent.isFreshDelivery(savedInstanceState != null, fromHistory)) handleIncoming(intent)
        val screenshot = if (BuildConfig.DEBUG) screenshotMode(intent) else null
        setContent {
            ChiptuneTheme {
                val model: StudioViewModel = viewModel()
                AppRoot(model, screenshot)
            }
        }
    }

    /** The manifest lists the configuration changes this activity handles in
     * place (font scale, density, dark mode, window size), so open dialogs,
     * sheets and a running render survive them; Compose re-reads the new
     * configuration itself. A foldable opening changes the screen class, so
     * the phone lock is checked again here. */
    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        applyOrientationPolicy()
    }

    @SuppressLint("SourceLockedOrientationActivity")
    private fun applyOrientationPolicy() {
        requestedOrientation =
            if (resources.configuration.smallestScreenWidthDp < SizeClass.REGULAR_MIN_WIDTH_DP) {
                ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            } else {
                ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncoming(intent)
    }

    /** A song file opened with or sent to Chiptune waits in the app until the Studio exists. */
    private fun handleIncoming(intent: Intent?) {
        intent ?: return
        @Suppress("DEPRECATION")
        val stream = intent.getParcelableExtra<android.net.Uri>(Intent.EXTRA_STREAM)
        val parsed = IncomingSongIntent.parse(intent.action, intent.data?.toString(), stream?.toString(), intent.type)
        if (parsed is IncomingSongIntent.Result.Accepted) {
            (application as ChiptuneApp).incoming.offer(parsed.uri.toUri())
        }
    }

    /** Debug launches for screenshots: `--ez shotPlaying true` or `--es shotPlaying YES`. */
    private fun screenshotMode(intent: Intent?): ScreenshotMode? {
        val extras = intent?.extras ?: return null
        val values = ScreenshotMode.entries.associate { mode ->
            @Suppress("DEPRECATION")
            mode.key to extras.get(mode.key)
        }
        return ScreenshotMode.requested(values)
    }
}
