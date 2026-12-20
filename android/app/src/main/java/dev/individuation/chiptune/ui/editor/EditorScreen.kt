package dev.individuation.chiptune.ui.editor

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.view.KeyEvent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.Placeable
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.individuation.chiptune.core.studio.Studio
import dev.individuation.chiptune.ui.arrangement.ArrangementPanel
import dev.individuation.chiptune.ui.arrangement.ArrangementSheet
import dev.individuation.chiptune.ui.export.ExportResultDialog
import dev.individuation.chiptune.ui.export.ExportResultHost
import dev.individuation.chiptune.ui.export.ExportPanel
import dev.individuation.chiptune.ui.export.ExportSheet
import dev.individuation.chiptune.ui.instrument.InstrumentEditorBody
import dev.individuation.chiptune.ui.instrument.InstrumentEditorPanel
import dev.individuation.chiptune.ui.instrument.InstrumentEditorSheet
import dev.individuation.chiptune.ui.layout.ChipLayout
import dev.individuation.chiptune.ui.layout.EditorArrangement
import dev.individuation.chiptune.ui.layout.EditorChrome
import dev.individuation.chiptune.ui.layout.LayoutResolver
import dev.individuation.chiptune.ui.layout.ScreenshotMode
import dev.individuation.chiptune.ui.layout.SizeClass
import dev.individuation.chiptune.ui.layout.SurfaceContainer
import dev.individuation.chiptune.ui.layout.SurfaceContainers
import dev.individuation.chiptune.ui.layout.SurfaceKind
import dev.individuation.chiptune.ui.layout.WindowSize
import dev.individuation.chiptune.ui.songs.SongListPanel
import dev.individuation.chiptune.ui.songs.SongListSheet
import dev.individuation.chiptune.ui.theme.ChipColors
import kotlinx.coroutines.flow.drop

/**
 * The editor (port of `ContentView`): title, transport and pattern rows, the
 * grid, and the keys under it or beside it.
 *
 * Insets: the window is drawn edge to edge. Everything sits inside the status
 * bar, navigation bar and cutout insets, and the layout is measured there --
 * but never through the IME (no `imePadding` above the `BoxWithConstraints`),
 * so raising the keyboard to type a name can't rebuild the editor under the
 * field ([ChipLayout.MEASUREMENT_IGNORES_IME]).
 */
@Composable
fun EditorScreen(
    studio: Studio,
    effects: EditorEffects? = null,
    screenshotMode: ScreenshotMode? = null,
    onScreenshotModeApplied: () -> Unit = {},
) {
    val ui = studio.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val presentation = rememberEditorPresentation(studio, ui)
    val haptics = rememberHaptics()
    val editorEffects = effects ?: remember(context) { AndroidEditorEffects(context) }
    val rename = remember { TitleRename() }
    val editor = remember(studio, presentation, editorEffects, haptics) {
        Editor(studio, ui, presentation, editorEffects, haptics, rename)
    }
    val keys = remember(editor) { EditorKeyHandler(editor) }
    HardwareKeysHook(keys)

    CompositionLocalProvider(LocalEditorKeyHandler provides keys) {
        Box(Modifier.fillMaxSize().background(ChipColors.background).songDropTarget(studio)) {
            BoxWithConstraints(
                Modifier
                    .fillMaxSize()
                    .windowInsetsPadding(WindowInsets.systemBars.union(WindowInsets.displayCutout))
                    .onGloballyPositioned { presentation.anchors.window = it.boundsInWindow() },
            ) {
                val size = WindowSize(maxWidth.value.toDouble(), maxHeight.value.toDouble())
                val fontScale = LocalDensity.current.fontScale
                val scopes by studio.scopes.state.collectAsStateWithLifecycle()
                val resolved = LayoutResolver.resolve(size, SizeClass.forWindowWidth(size.width), scopes.shown)
                val scrolls = EditorChrome.scrollsEditor(resolved, fontScale)
                // The scrolling editor always stacks, so nothing under it may
                // believe the instrument editor is docked (iOS does the same).
                val layout = if (scrolls) resolved.withoutDockedInstrumentEditor else resolved
                CompositionLocalProvider(LocalChipLayout provides layout) {
                    if (scrolls) ScrollingEditor(editor, layout, size) else FixedEditor(editor, layout, size)
                    PresentedSurfaceHost(editor)
                }
            }
            ExportResultHost(editor)
            EditorErrorDialogs(editor)
        }
    }

    // A song file waiting to be shared (Share song file). Phase 7's share
    // sheet clears it when the sheet closes; the placeholder hands it off now.
    LaunchedEffect(editor) {
        snapshotFlow { ui.value.shareFile }.collect { file ->
            if (file != null) {
                editor.effects.shareFile(file, EditorEffects.SONG_MIME)
                studio.shareFile = null
            }
        }
    }

    // Stopping playback made a review request. Dropping the first value leaves a
    // recreated screen from asking again; Play decides whether anything shows.
    LaunchedEffect(editor) {
        snapshotFlow { ui.value.reviewRequestAttempt }.drop(1).collect { editor.effects.requestReview() }
    }

    // Debug screenshot launches open the screen the shoot asked for.
    LaunchedEffect(screenshotMode) {
        when (screenshotMode) {
            ScreenshotMode.ARRANGEMENT -> presentation.open(Presented.Arrangement)
            ScreenshotMode.LIBRARY -> presentation.open(Presented.Songs)
            ScreenshotMode.EXPORT -> presentation.open(Presented.Export)
            ScreenshotMode.PLAYING -> studio.play()
            ScreenshotMode.PATTERN -> studio.selectPattern(1)
            // Docked, the host closes it again: the settings are on screen.
            ScreenshotMode.INSTRUMENT -> presentation.open(Presented.InstrumentEditor(0, showSound = true))
            null -> return@LaunchedEffect
        }
        onScreenshotModeApplied()
    }
}

/** Song name, transport and patterns, over the scrolling editor's grid. */
@Composable
private fun Chrome(editor: Editor, layout: ChipLayout, windowWidth: Double) {
    Column(Modifier.fillMaxWidth()) {
        TitleRow(editor, layout)
        ControlRows(editor, layout, windowWidth)
    }
}

@Composable
private fun TitleRow(editor: Editor, layout: ChipLayout, modifier: Modifier = Modifier) {
    ChromeColumn(layout, modifier) { TitleBar(editor) }
}

/** The transport and the patterns. Buttons and steppers take no focus, so the
 * name field would keep the keyboard while you plainly work on something else. */
@Composable
private fun ControlRows(editor: Editor, layout: ChipLayout, width: Double, modifier: Modifier = Modifier) {
    ChromeColumn(layout, modifier) {
        Box(Modifier.endsRenameOnTouch(editor.rename)) { TransportBar(editor, minOf(width, layout.chromeMaxWidth)) }
        Box(Modifier.endsRenameOnTouch(editor.rename)) { PatternBar(editor) }
    }
}

/** Capped at the layout's width and centred. */
@Composable
private fun ChromeColumn(layout: ChipLayout, modifier: Modifier, content: @Composable () -> Unit) {
    Box(modifier.fillMaxWidth(), contentAlignment = Alignment.TopCenter) {
        Column(
            if (layout.chromeMaxWidth.isFinite()) Modifier.widthIn(max = layout.chromeMaxWidth.dpValue()).fillMaxWidth() else Modifier.fillMaxWidth(),
        ) { content() }
    }
}

/** The grid used to run straight into the keys; this is the breathing room. */
@Composable
private fun KeysDivider() {
    Box(
        Modifier.fillMaxWidth().padding(top = 10.dp).padding(horizontal = 14.dp).height(1.dp)
            .background(ChipColors.grid.copy(alpha = 0.5f)),
    )
}

/**
 * Stacked: title, transport and patterns, grid, keys. Beside each other in a
 * landscape tablet or an open foldable: the title and grid on the left; the
 * transport, patterns, sound settings and keys down a column on the right.
 *
 * One tree for both (see [EditorArrangement]), so a rotation moves the
 * controls between columns without rebuilding them or losing what they have
 * open.
 */
@Composable
private fun FixedEditor(editor: Editor, layout: ChipLayout, size: WindowSize) {
    val side = layout.usesSideKeyboard
    var titlePx by remember { mutableIntStateOf(0) }
    var controlsPx by remember { mutableIntStateOf(0) }
    // The scopes start under whichever rows are at the top, so Play stays in
    // reach, and run the window's whole width.
    val top = with(LocalDensity.current) { (if (side) maxOf(titlePx, controlsPx) else titlePx + controlsPx).toDp() }
    ScopesOver(editor, Modifier.fillMaxSize().padding(bottom = if (side) 8.dp else 0.dp), top = top) { covered ->
        EditorPieces(side, layout.sideColumnWidth.dpValue()) {
            TitleRow(editor, layout, Modifier.onSizeChanged { titlePx = it.height })
            ControlRows(
                editor,
                layout,
                if (side) layout.sideColumnWidth else size.width,
                Modifier.onSizeChanged { controlsPx = it.height }
                    .padding(top = if (side) ChipLayout.SIDE_CONTROLS_TOP.dpValue() else 0.dp),
            )
            GridView(editor, Modifier.fillMaxSize().then(covered).endsRenameOnTouch(editor.rename))
            KeyPanel(editor, layout, covered)
            if (side) Box(covered.padding(vertical = 12.dp).background(ChipColors.grid.copy(alpha = 0.5f)))
        }
    }
}

/** Draws [content]'s pieces where [EditorArrangement] puts them. */
@Composable
private fun EditorPieces(side: Boolean, columnWidth: Dp, content: @Composable () -> Unit) {
    Layout(content, Modifier.fillMaxSize()) { pieces, constraints ->
        val measured = arrayOfNulls<Placeable>(pieces.size)
        val frames = EditorArrangement.frames(
            constraints.maxWidth, constraints.maxHeight, side, columnWidth.roundToPx(), 1.dp.roundToPx(),
        ) { piece, width ->
            pieces[piece].measure(Constraints.fixedWidth(width)).also { measured[piece] = it }.height
        }
        val placed = pieces.mapIndexed { i, piece ->
            measured[i] ?: piece.measure(Constraints.fixed(frames[i].width, frames[i].height))
        }
        layout(constraints.maxWidth, constraints.maxHeight) {
            placed.forEachIndexed { i, piece -> piece.place(frames[i].x, frames[i].y) }
        }
    }
}

/** The keys, and in the side column the selected track's sound settings over
 * them. The keys are at the bottom, where the thumbs of someone holding the
 * device are. */
@Composable
private fun KeyPanel(editor: Editor, layout: ChipLayout, modifier: Modifier) {
    Column(modifier) {
        if (layout.docksInstrumentEditor) {
            DockedInstrumentEditor(editor, Modifier.weight(1f).fillMaxWidth().padding(top = 8.dp))
        }
        KeysDivider()
        KeyboardView(editor, Modifier.padding(top = 10.dp).endsRenameOnTouch(editor.rename))
    }
}

/** The selected track's sound settings, always on screen in the side column. */
@Composable
private fun DockedInstrumentEditor(editor: Editor, modifier: Modifier) {
    val ui = editor.ui
    val track by remember { derivedStateOf { ui.value.selectedTrack } }
    val exists by remember { derivedStateOf { ui.value.selectedTrack in ui.value.song.tracks.indices } }
    Box(modifier) {
        // A docked panel waits for the selection to land somewhere real.
        if (exists) {
            key(track) { InstrumentEditorBody(editor, track, docked = true) }
        }
    }
}

/** Large text, or a window too short for the fixed editor: the chrome and
 * grid scroll, and the grid gets a floor of its own. The keys stay pinned
 * under the scroll area; at the end of a long scroll they were easy to
 * never find. */
@Composable
private fun ScrollingEditor(editor: Editor, layout: ChipLayout, size: WindowSize) {
    // The chrome scrolls here and can be most of the window, so the scopes
    // take all of it.
    ScopesOver(editor, Modifier.fillMaxSize()) { covered -> ScrollingColumn(editor, layout, size, covered) }
}

@Composable
private fun ScrollingColumn(editor: Editor, layout: ChipLayout, size: WindowSize, covered: Modifier) {
    val scopes by editor.studio.scopes.state.collectAsStateWithLifecycle()
    val scopeStrip = if (scopes.shown) layout.scopeStripSpace else 0.0
    Column(Modifier.fillMaxSize().then(covered)) {
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
            val gridHeight = EditorChrome.scrollingGridHeight(size.height, maxHeight.value.toDouble(), scopeStrip)
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
                Chrome(editor, layout, size.width)
                GridView(
                    editor,
                    Modifier.fillMaxWidth().height(gridHeight.dpValue()).endsRenameOnTouch(editor.rename),
                )
            }
        }
        KeysDivider()
        KeyboardView(editor, Modifier.padding(top = 10.dp).endsRenameOnTouch(editor.rename))
    }
}

/** Hands the activity's key events to [keys] while this editor is on screen. */
@Composable
private fun HardwareKeysHook(keys: EditorKeyHandler) {
    val host = LocalContext.current.findActivity() as? HardwareKeyHost ?: return
    DisposableEffect(host, keys) {
        val handler: (KeyEvent) -> Boolean = { keys.handle(it, presented = false) }
        host.hardwareKeyHandler = handler
        onDispose { if (host.hardwareKeyHandler === handler) host.hardwareKeyHandler = null }
    }
}

/** The activity behind this context, through any wrappers (a sheet's window has its own). */
internal fun Context.findActivity(): Activity? {
    var c: Context? = this
    while (c is ContextWrapper) {
        if (c is Activity) return c
        c = c.baseContext
    }
    return null
}

/** Draws whatever [EditorPresentationState.current] says is up, in the
 * container the window calls for ([SurfaceContainers]). */
@Composable
private fun PresentedSurfaceHost(editor: Editor) {
    val presentation = editor.presentation
    val layout = LocalChipLayout.current
    fun container(kind: SurfaceKind) = SurfaceContainers.container(kind, layout)
    // The base keeps its place in the composition while a guide is over it, so
    // Arrangement's Edit mode and the Sound sheet's scroll survive the trip.
    when (val current = presentation.current.base) {
        Presented.None -> Unit
        Presented.Songs -> {
            val close = { presentation.close(Presented.Songs) }
            if (container(SurfaceKind.SONGS) == SurfaceContainer.DIALOG) {
                ChipCenteredDialog(close) { SongListPanel(editor, close) }
            } else {
                SongListSheet(editor, close)
            }
        }
        Presented.Arrangement -> {
            val close = { presentation.close(Presented.Arrangement) }
            if (container(SurfaceKind.ARRANGEMENT) == SurfaceContainer.POPOVER) {
                ChipPopover(editor, PopoverAnchor.Arrangement, SurfaceKind.ARRANGEMENT, close) { ArrangementPanel(editor, close) }
            } else {
                ArrangementSheet(editor, layout.isRegularWidth, close)
            }
        }
        Presented.Export -> {
            val close = { presentation.close(Presented.Export) }
            if (container(SurfaceKind.EXPORT) == SurfaceContainer.POPOVER) {
                ChipPopover(editor, PopoverAnchor.Menu, SurfaceKind.EXPORT, close) { ExportPanel(editor, close) }
            } else {
                ExportSheet(editor, layout.isRegularWidth, close)
            }
        }
        is Presented.InstrumentEditor -> {
            val close = { presentation.close(current) }
            when (container(SurfaceKind.INSTRUMENT_EDITOR)) {
                // A rotation into the side layout docks the sound settings;
                // leaving the popover up as well would show them twice.
                // Under a guide, close waits: it only takes the top surface.
                SurfaceContainer.DOCKED -> LaunchedEffect(current, presentation.current) { close() }
                SurfaceContainer.POPOVER, SurfaceContainer.DIALOG ->
                    ChipPopover(editor, PopoverAnchor.Track(current.track), SurfaceKind.INSTRUMENT_EDITOR, close) {
                        InstrumentEditorPanel(editor, current.track, close, current.showSound)
                    }
                SurfaceContainer.SHEET -> InstrumentEditorSheet(editor, current.track, current.showSound, close)
            }
        }
        is Presented.ExportResult -> ExportResultDialog(editor, current.file, current.title) { presentation.close(current) }
        Presented.KeyboardHelp -> {
            val close = { presentation.close(Presented.KeyboardHelp) }
            if (container(SurfaceKind.KEYBOARD_HELP) == SurfaceContainer.POPOVER) {
                ChipPopover(editor, PopoverAnchor.Menu, SurfaceKind.KEYBOARD_HELP, close) { KeyboardHelpPanel() }
            } else {
                KeyboardHelpSheet(close)
            }
        }
        is Presented.Guide -> Unit // Drawn below, over its base.
        is Presented.PatternRename -> PatternRenameSheet(editor, current.pattern) { presentation.close(current) }
        is Presented.ClearPattern -> ClearPatternDialog(editor, current.pattern) { presentation.close(current) }
        is Presented.DeletePattern -> DeletePatternDialog(editor, current.pattern) { presentation.close(current) }
        Presented.Tempo -> TempoDialog(editor) { presentation.close(Presented.Tempo) }
    }
    val guide = presentation.current as? Presented.Guide ?: return
    val close = { presentation.close(guide) }
    if (container(SurfaceKind.GUIDE) == SurfaceContainer.DIALOG) {
        ChipCenteredDialog(close) { HelpGuidePanel(guide.start, close) }
    } else {
        HelpGuideSheet(guide.start, close)
    }
}
