package dev.individuation.chiptune.platform

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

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
        assertEquals("content://x/2", second)
        assertTrue(incoming.consume(second))
        assertNull(incoming.peek())
    }

    @Test fun theSameFileSentAgainAfterImportingImportsAgain() {
        val incoming = IncomingImports<String>()
        incoming.offer("content://x/1")
        assertTrue(incoming.consume("content://x/1"))
        incoming.offer("content://x/1")
        assertTrue(incoming.consume("content://x/1"))
        assertFalse(incoming.consume("content://x/1"))
    }

    @Test fun aRelaunchFromRecentsIsNotAFreshDelivery() {
        assertFalse(IncomingSongIntent.isFreshDelivery(savedState = false, launchedFromHistory = true))
        assertFalse(IncomingSongIntent.isFreshDelivery(savedState = true, launchedFromHistory = false))
        assertTrue(IncomingSongIntent.isFreshDelivery(savedState = false, launchedFromHistory = false))
    }
}
