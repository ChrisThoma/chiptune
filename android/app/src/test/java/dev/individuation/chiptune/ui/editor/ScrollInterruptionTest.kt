package dev.individuation.chiptune.ui.editor

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class ScrollInterruptionTest {
    /** A finger on the grid cancels the scroll under way, not the following. */
    @Test fun aDragDuringOneScrollLeavesTheNextOnesRunning() = runBlocking {
        val scrolled = mutableListOf<Int>()
        val follower = launch {
            flowOf(1, 2, 3).collect { step ->
                untilInterrupted {
                    if (step == 2) throw CancellationException("Mutation interrupted")
                    scrolled += step
                }
            }
        }
        follower.join()
        assertEquals(listOf(1, 3), scrolled)
    }

    /** Leaving the editor still ends it. */
    @Test fun cancellingTheFollowerStopsIt() = runBlocking {
        var carriedOn = false
        val follower = launch {
            untilInterrupted { awaitCancellation() }
            carriedOn = true
        }
        yield()
        follower.cancel()
        follower.join()
        assertFalse(carriedOn)
    }
}
