package dev.individuation.chiptune.core.model

import dev.individuation.chiptune.core.TestSongs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Port of `SongRenameRefusalTests.swift`: why Rename is greyed out. */
class SongRenameRefusalTest {
    private val mine = TestSongs.empty(name = "Mine")
    private val other = TestSongs.empty(name = "Tower Climb")
    private val songs = listOf(mine, other)

    @Test fun aFreeNameHasNoRefusal() = assertNull(SongRename.refusal("Fresh", mine.id, songs))

    @Test fun aBlankNameIsRefusedAsBlank() =
        assertEquals(SongRenameRefusal.BLANK, SongRename.refusal("   ", mine.id, songs))

    @Test fun anotherSongsNameInAnotherCaseIsTaken() =
        assertEquals(SongRenameRefusal.TAKEN, SongRename.refusal("tower climb", mine.id, songs))

    @Test fun aNameThatClipsToAnotherSongsIsTaken() {
        val taken = "a".repeat(Song.MAX_NAME_LENGTH)
        val long = TestSongs.empty(name = taken)
        assertEquals(SongRenameRefusal.TAKEN, SongRename.refusal(taken + "extra", mine.id, listOf(mine, long)))
    }

    @Test fun aSongsOwnNameInAnotherCaseIsFine() = assertNull(SongRename.refusal("MINE", mine.id, songs))

    @Test fun refusalMatchesIsAllowed() {
        for (typed in listOf("", "  ", "Tower Climb", "TOWER CLIMB", "Mine", "mine", "Fresh")) {
            assertEquals(typed, SongRename.refusal(typed, mine.id, songs) == null, SongRename.isAllowed(typed, mine.id, songs))
        }
    }

    @Test fun onlyATakenNameIsExplained() {
        assertEquals("Another song already has this name.", SongRenameRefusal.TAKEN.message)
        assertNull(SongRenameRefusal.BLANK.message)
    }
}
