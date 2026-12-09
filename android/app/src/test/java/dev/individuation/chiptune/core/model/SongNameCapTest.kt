package dev.individuation.chiptune.core.model

import dev.individuation.chiptune.core.studio.TempStore
import dev.individuation.chiptune.core.text.Graphemes
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Port of `SongNameCapTests.swift`: song names are held to
 * [Song.MAX_NAME_LENGTH] characters on import and load. */
class SongNameCapTest {
    private companion object {
        const val PLACEHOLDER = "NAME-PLACEHOLDER"
    }

    /** The song as a file whose name is [name], unnormalized: encoding
     * normalizes, so the name is swapped into the JSON afterwards. */
    private fun json(name: String, song: Song = Song.create(PLACEHOLDER)): ByteArray {
        val placeholder = PLACEHOLDER
        val text = SongDocument.encode(song.copy(name = placeholder))
        val escaped = org.json.JSONObject.quote(name)
        return text.replace("\"$placeholder\"", escaped).toByteArray(Charsets.UTF_8)
    }

    @Test fun importingAHugeNameClampsToTheSongNameLimit() {
        val huge = "a".repeat(2_000_000)
        val song = SongDocument.decode(json(huge))
        assertEquals(Song.MAX_NAME_LENGTH, Graphemes.count(song.name))
    }

    @Test fun aNameExactlyAtTheLimitIsUnchanged() {
        val exact = "b".repeat(Song.MAX_NAME_LENGTH)
        assertEquals(exact, SongDocument.decode(json(exact)).name)
    }

    @Test fun aGraphemeStraddlingTheLimitIsNotSplit() {
        val family = "👨‍👩‍👧‍👦"
        val name = "c".repeat(Song.MAX_NAME_LENGTH - 1) + family + "tail"
        val song = SongDocument.decode(json(name))
        assertEquals("c".repeat(Song.MAX_NAME_LENGTH - 1) + family, song.name)
        assertEquals(Song.MAX_NAME_LENGTH, Graphemes.count(song.name))
    }

    @Test fun aCutAfterASpaceIsTrimmed() {
        val name = "d".repeat(Song.MAX_NAME_LENGTH - 1) + " tail"
        assertEquals("d".repeat(Song.MAX_NAME_LENGTH - 1), SongDocument.decode(json(name)).name)
    }

    @Test fun loadingAStoredOversizedSongClampsIt() {
        val temp = TempStore()
        try {
            val song = Song.create("x")
            File(temp.directory, "${song.id.toString().uppercase()}.json").writeBytes(json("e".repeat(5_000), song))
            assertEquals(Song.MAX_NAME_LENGTH, Graphemes.count(temp.store.load(song.id)!!.name))
            assertEquals(Song.MAX_NAME_LENGTH, Graphemes.count(temp.store.loadAll().first().name))
        } finally {
            temp.clean()
        }
    }

    @Test fun blankNamesStillBecomeUntitled() {
        assertEquals(Song.DEFAULT_NAME, SongDocument.decode(json(" \n ")).name)
    }

    @Test fun collisionSuffixSurvivesAReloadOfALongName() {
        val song = Song.create("f".repeat(Song.MAX_NAME_LENGTH))
        val renamed = SongDocument.resolvingCollision(song, listOf(song.id))
        assertEquals(renamed.name, renamed.normalized().name)
        assertTrue(renamed.name.endsWith("(imported)"))
        assertEquals(Song.MAX_NAME_LENGTH, Graphemes.count(renamed.name))
    }
}
