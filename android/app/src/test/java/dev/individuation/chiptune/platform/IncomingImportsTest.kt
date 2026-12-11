package dev.individuation.chiptune.platform

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking

class IncomingImportsTest {
    /** The finishing activity and the new one both see the same pending file;
     * only the first to take it may import. */
    @Test fun twoWatchersOfOneFileImportItOnce() {
        val incoming = IncomingImports<String>()
        incoming.offer("content://x/1")
        val seenByOld = incoming.peek()!!
        val seenByNew = incoming.peek()!!
        val imported = listOf(seenByOld, seenByNew).count { incoming.consume(it) }
        assertEquals(1, imported)
        assertNull(incoming.peek())
    }

    @Test fun twoFilesArrivingBeforeTheStudioAreBothKept() {
        val incoming = IncomingImports<String>()
        incoming.offer("content://x/1")
        incoming.offer("content://x/2")
        val first = incoming.peek()!!
        assertTrue(incoming.consume(first))
        val second = incoming.peek()!!
        assertEquals("content://x/2", second.value)
        assertTrue(incoming.consume(second))
        assertNull(incoming.peek())
    }

    @Test fun theSameFileSentAgainAfterImportingImportsAgain() {
        val incoming = IncomingImports<String>()
        incoming.offer("content://x/1")
        val first = incoming.peek()!!
        assertTrue(incoming.consume(first))
        incoming.offer("content://x/1")
        val again = incoming.peek()!!
        assertTrue(incoming.consume(again))
        assertFalse(incoming.consume(again))
        assertNull(incoming.peek())
    }

    /** AppRoot's import effect is keyed on [IncomingImports.pending], so the
     * same file queued twice must still change the head when the first copy
     * is taken, or the effect never runs again and every later file stalls. */
    @Test fun theSameFileQueuedTwiceEmitsAFreshHeadForEachCopy() = runBlocking {
        val incoming = IncomingImports<String>()
        val heads = mutableListOf<Any?>()
        val watcher = launch(Dispatchers.Unconfined) { incoming.pending.collect { heads += it } }
        incoming.offer("content://x/1")
        incoming.offer("content://x/1")
        incoming.offer("content://x/2")
        assertTrue(incoming.consume(incoming.peek()!!))
        assertTrue(incoming.consume(incoming.peek()!!))
        assertTrue(incoming.consume(incoming.peek()!!))
        watcher.cancel()
        // Nothing, the first copy, the second copy, the other file, nothing.
        assertEquals(5, heads.size)
        assertNotEquals(heads[1], heads[2])
        assertNull(heads.last())
    }

    @Test fun aRelaunchFromRecentsIsNotAFreshDelivery() {
        assertFalse(IncomingSongIntent.isFreshDelivery(savedState = false, launchedFromHistory = true))
        assertFalse(IncomingSongIntent.isFreshDelivery(savedState = true, launchedFromHistory = false))
        assertTrue(IncomingSongIntent.isFreshDelivery(savedState = false, launchedFromHistory = false))
    }
}
