package dev.individuation.chiptune.core.model

import dev.individuation.chiptune.core.text.Graphemes
import org.junit.Assert.assertEquals
import org.junit.Test

/** Port of `NameCapEditTests.swift`: a name field at its cap refuses further
 * characters rather than accepting them and cutting the name later. */
class NameCapEditTest {
    private val limit = Song.MAX_NAME_LENGTH
    private fun a(n: Int) = "a".repeat(n)

    @Test fun typingUnderTheCapIsAccepted() {
        assertEquals("Song", NameCap.edit("Son", "Song", limit))
    }

    @Test fun typingAtTheCapIsRefused() {
        assertEquals(a(limit), NameCap.edit(a(limit), a(limit) + "b", limit))
    }

    @Test fun typingInTheMiddleAtTheCapKeepsTheTail() {
        val full = "x" + a(limit - 2) + "z"
        val typed = "x" + "b" + a(limit - 2) + "z"
        assertEquals(full, NameCap.edit(full, typed, limit))
    }

    @Test fun pastingALongStringKeepsItsFirstCharactersThatFit() {
        assertEquals("b" + a(limit - 1), NameCap.edit("", "b" + a(200), limit))
    }

    @Test fun pastingAfterExistingTextFillsOnlyTheRoomLeft() {
        val result = NameCap.edit("Hi ", "Hi " + "b" + a(200), limit)
        assertEquals("Hi " + "b" + a(limit - 4), result)
        assertEquals(limit, Graphemes.count(result))
    }

    @Test fun replacingASelectionWithALongPasteKeepsBothEnds() {
        val result = NameCap.edit("start MIDDLE end", "start " + a(300) + " end", limit)
        assertEquals("start " + a(limit - 10) + " end", result)
    }

    @Test fun deletingIsAlwaysAccepted() {
        assertEquals(a(limit - 1), NameCap.edit(a(limit), a(limit - 1), limit))
    }

    @Test fun aGraphemeIsNotSplit() {
        val family = "👨‍👩‍👧‍👦"
        val result = NameCap.edit(a(limit - 1), a(limit - 1) + family + family, limit)
        assertEquals(a(limit - 1) + family, result)
    }

    @Test fun anOldOverlongNameKeepsItsFirstCharacters() {
        assertEquals(a(limit), NameCap.edit(a(limit + 10), a(limit + 11), limit))
    }
}
