package dev.individuation.chiptune.core.studio

import dev.individuation.chiptune.core.audio.ScopeRing
import dev.individuation.chiptune.core.model.Chip
import dev.individuation.chiptune.core.store.InMemoryKeyValueStore
import dev.individuation.chiptune.core.store.KeyValueStore
import dev.individuation.chiptune.core.video.ScopeTrace
import java.util.UUID
import kotlin.math.max
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** What the UI reads from [LiveScopes]. */
data class ScopesState(
    /** A strip above the grid. Kept between launches. */
    val shown: Boolean = false,
    /** The whole editor under the transport, opened by tapping the strip. */
    val fillsScreen: Boolean = false,
    /** Nothing has sounded for a while, so the traces are flat and needn't
     * be redrawn until [LiveScopes.wake]. */
    val resting: Boolean = true,
)

/**
 * The editor's oscilloscopes: whether they're shown, and what each one draws
 * right now. Port of `Sources/Model/LiveScopes.swift`. Main thread only.
 */
class LiveScopes(
    private val ring: ScopeRing = ScopeRing(),
    private val store: KeyValueStore = InMemoryKeyValueStore(),
    /** Seconds, from any fixed point. */
    private val now: () -> Double = { System.nanoTime() / 1e9 },
) {
    private val sampleRate = ring.sampleRate
    private val mutableState = MutableStateFlow(ScopesState(shown = store.getInt(KEY) != 0))
    val state: StateFlow<ScopesState> = mutableState.asStateFlow()

    val shown: Boolean get() = state.value.shown
    val fillsScreen: Boolean get() = state.value.fillsScreen
    val resting: Boolean get() = state.value.resting

    /** The widest each track has swung since it was first drawn, by the
     * track's own id so a reorder or an undone delete keeps its scale. */
    private val reaches = HashMap<UUID, Float>()

    /** Which track each place in the ring was last drawn for, and when that
     * changed: until the old one's sound has passed, it isn't this track's. */
    private val occupants = arrayOfNulls<UUID>(Chip.MAX_TRACKS)
    private val movedAt = DoubleArray(Chip.MAX_TRACKS) { Double.NEGATIVE_INFINITY }
    private var wokeAt = Double.NEGATIVE_INFINITY

    /** Reused between traces; at 60 a second for each of eight tracks, fresh
     * ones would keep the collector busy beside the render thread. */
    private var near = FloatArray(0)
    private val rises = IntArray(ScopeTrace.length(ScopeWindow.LANE, sampleRate))

    /** As far back as any trace reads. */
    private val drawable = FloatArray(ScopeTrace.length(ScopeWindow.LANE, sampleRate))

    init {
        ring.isOn = shown
    }

    fun setShown(on: Boolean) {
        if (on == shown) return
        ring.isOn = on
        store.putInt(KEY, if (on) 1 else 0)
        mutableState.value = state.value.copy(shown = on, fillsScreen = fillsScreen && on)
        if (on) wake()
    }

    fun setFillsScreen(full: Boolean) {
        mutableState.value = state.value.copy(fillsScreen = full && shown)
    }

    // MARK: Resting

    /** Something is about to sound. */
    fun wake() {
        wokeAt = now()
        mutableState.value = state.value.copy(resting = false)
    }

    /** Rests once playback is over and the last note has died away, out of
     * everything a trace could still draw. Waits a second after waking, since
     * a note takes a buffer or two to arrive. */
    fun settle(isPlaying: Boolean) {
        if (resting || isPlaying || now() - wokeAt <= 1) return
        for (track in 0 until Chip.MAX_TRACKS) {
            ring.latest(track, drawable)
            if (ScopeTrace.reach(drawable, 0, drawable.size) > QUIET) return
        }
        mutableState.value = state.value.copy(resting = true)
    }

    // MARK: Traces

    /** Heights left to right, -1..1, of what the track at [index] is sounding now. */
    fun points(index: Int, id: UUID, window: ScopeTrace.Window, pitched: Boolean): FloatArray {
        val length = ScopeTrace.length(window, sampleRate)
        if (near.size != length) near = FloatArray(length)
        ring.latest(index, near)
        var reach = reaches[id] ?: 0f
        if (settledIn(index, id)) {
            reach = max(reach, ScopeTrace.reach(near, length - ScopeTrace.reachLength(sampleRate), length))
            reaches[id] = reach
        }
        return ScopeTrace.points(near, if (reach > QUIET) reach else 0f, window, pitched, sampleRate, newest = true, scratch = rises)
    }

    private fun settledIn(index: Int, id: UUID): Boolean {
        if (index !in occupants.indices) return true
        val before = occupants[index]
        if (before != id) {
            occupants[index] = id
            if (before != null) movedAt[index] = now()
        }
        return now() - movedAt[index] > MOVED_SECONDS
    }

    companion object {
        /** Long enough for a reorder to reach the render thread and the sound
         * before it to leave the stretch a scale is measured over. */
        private const val MOVED_SECONDS = 0.25

        const val KEY = "showsScopes"

        /** Quieter than this is drawn as flat: 80 dB below full scale. */
        private const val QUIET = 0.0001f
    }
}

/** How much sound fits across the editor's oscilloscopes: the same as the
 * video's, a few cycles over a column and more across the screen. */
object ScopeWindow {
    val STRIP = ScopeTrace.Window(cycles = 3.0, shortest = 0.004, longest = 0.012)
    val LANE = ScopeTrace.Window(cycles = 8.0, shortest = 0.008, longest = 0.030)
}
