package dev.individuation.chiptune.ui.editor

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.LinearOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.LongState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.individuation.chiptune.core.model.ChannelKind
import dev.individuation.chiptune.core.model.Track
import dev.individuation.chiptune.core.studio.LiveScopes
import dev.individuation.chiptune.core.studio.ScopeWindow
import dev.individuation.chiptune.core.studio.Studio
import dev.individuation.chiptune.core.video.ScopeTrace
import dev.individuation.chiptune.ui.theme.ChipColors
import dev.individuation.chiptune.ui.theme.chipFont
import kotlinx.coroutines.delay

/** Just under a 60th of a second, so a 60 Hz display's own jitter doesn't
 * drop every other frame; a 120 Hz one redraws on every second frame. */
private const val MIN_REDRAW_NANOS = 14_000_000L

/**
 * Changes 60 times a second while anything is sounding, and not at all once
 * the traces have gone flat. Read it while drawing, so a redraw doesn't
 * recompose anything.
 */
@Composable
internal fun rememberScopeRedraw(studio: Studio, paused: Boolean = false): LongState {
    val scopes by studio.scopes.state.collectAsStateWithLifecycle()
    val redraw = remember { mutableLongStateOf(0L) }
    val resting = scopes.resting
    LaunchedEffect(studio, resting, paused) {
        // Once more on resting, so the last thing drawn is the flat line.
        if (resting) redraw.longValue += 1
        if (resting || paused) return@LaunchedEffect
        while (true) withFrameNanos { if (it - redraw.longValue >= MIN_REDRAW_NANOS) redraw.longValue = it }
    }
    LaunchedEffect(studio, resting) {
        while (!resting) {
            delay(500)
            studio.scopes.settle(studio.isPlaying)
        }
    }
    return redraw
}

/** One track's wave, centred on the middle of its space. */
@Composable
internal fun ScopeTraceLine(
    scopes: LiveScopes,
    redraw: LongState,
    index: Int,
    track: Track,
    window: ScopeTrace.Window,
    lineWidth: Dp,
    modifier: Modifier,
) {
    val path = remember { Path() }
    val color = if (track.muted) ChipColors.dim else ChipColors.channel(track.kind)
    Canvas(modifier) {
        redraw.longValue
        val points = scopes.points(index, track.id, window, pitched = track.kind != ChannelKind.NOISE)
        if (points.size < 2) return@Canvas
        val width = lineWidth.toPx()
        val reach = (size.height - width) / 2
        val step = size.width / (points.size - 1)
        path.rewind()
        path.moveTo(0f, size.height / 2 - points[0] * reach)
        for (i in 1 until points.size) path.lineTo(i * step, size.height / 2 - points[i] * reach)
        drawPath(path, color, style = Stroke(width, join = StrokeJoin.Round))
    }
}

/**
 * An editor with the full-screen oscilloscopes over it, from [top] down.
 * What they cover takes the modifier it is handed: it stays composed, so
 * nothing in it loses its state, but fully faded out it isn't drawn or read
 * out, and takes no touches or focus: the side grid runs up past [top],
 * where no scopes lie over it, and Tab would reach a name field to type in.
 */
@Composable
internal fun ScopesOver(editor: Editor, modifier: Modifier, top: Dp = 0.dp, content: @Composable (Modifier) -> Unit) {
    val scopes = editor.studio.scopes
    val state by scopes.state.collectAsStateWithLifecycle()
    val shown = animateFloatAsState(if (state.fillsScreen) 1f else 0f, tween(200, easing = LinearOutSlowInEasing), label = "scopes")
    val visible by remember { derivedStateOf { shown.value > 0f } }
    LaunchedEffect(state.fillsScreen) { if (state.fillsScreen) editor.rename.endAnyTextEntry() }
    BackHandler(enabled = state.fillsScreen) { scopes.setFillsScreen(false) }
    Box(modifier) {
        content(Modifier.graphicsLayer { alpha = 1f - shown.value }.then(if (state.fillsScreen) OutOfReach else Modifier))
        if (state.fillsScreen || visible) {
            ScopeLanes(
                editor,
                Modifier.padding(top = top).fillMaxSize().graphicsLayer { alpha = shown.value }.endsRenameOnTouch(editor.rename),
            )
        }
    }
}

/** Takes every touch before anything inside sees it, and turns focus away. */
private val OutOfReach = Modifier
    .pointerInput(Unit) {
        awaitPointerEventScope {
            while (true) awaitPointerEvent(PointerEventPass.Initial).changes.forEach { it.consume() }
        }
    }
    .focusProperties { onEnter = { cancelFocusChange() } }
    .focusGroup()

/** [width] pixels, but never more than half the row: the trace keeps the rest. */
private fun Modifier.laneNameWidth(width: Int) = layout { measurable, constraints ->
    val slot = minOf(width, constraints.maxWidth / 2)
    val name = measurable.measure(constraints.copy(minWidth = slot, maxWidth = slot))
    layout(slot, name.height) { name.place(0, 0) }
}

/** Every track's oscilloscope, stacked, in place of the grid and the keys.
 * Tapping anywhere goes back. */
@Composable
private fun ScopeLanes(editor: Editor, modifier: Modifier) {
    val studio = editor.studio
    val ui = editor.ui
    val song by remember { derivedStateOf { ui.value.song } }
    val redraw = rememberScopeRedraw(studio)
    CappedTextScale {
        val measurer = rememberTextMeasurer()
        val nameStyle = chipFont(13f, FontWeight.Bold)
        val names = song.tracks.indices.map { song.label(it) }
        val density = LocalDensity.current
        // One width for every name, so the traces start together.
        val nameWidth = remember(names, density) {
            maxOf(with(density) { 52.dp.roundToPx() }, names.maxOfOrNull { measurer.measure(it, nameStyle, softWrap = false, maxLines = 1).size.width } ?: 0)
        }
        Column(
            modifier
                .plainClickable(onClickLabel = "Go back to the grid") { studio.scopes.setFillsScreen(false) }
                .semantics { contentDescription = "Oscilloscopes" }
                .background(ChipColors.background)
                .padding(horizontal = 14.dp)
                .padding(bottom = 8.dp),
        ) {
            song.tracks.forEachIndexed { index, track ->
                key(track.id) {
                    if (index > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(ChipColors.grid.copy(alpha = 0.5f)))
                    Row(
                        Modifier.weight(1f).fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Text(
                            song.label(index),
                            style = nameStyle,
                            color = if (track.muted) ChipColors.dim else ChipColors.channel(track.kind),
                            maxLines = 1,
                            softWrap = false,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.laneNameWidth(nameWidth),
                        )
                        ScopeTraceLine(
                            studio.scopes, redraw, index, track, ScopeWindow.LANE, 2.dp,
                            Modifier.weight(1f).fillMaxHeight().padding(vertical = 10.dp),
                        )
                    }
                }
            }
        }
    }
}
