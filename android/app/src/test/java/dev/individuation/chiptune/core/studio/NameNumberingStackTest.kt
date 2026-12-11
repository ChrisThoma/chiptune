package dev.individuation.chiptune.core.studio

import dev.individuation.chiptune.core.model.NameNumbering
import dev.individuation.chiptune.core.model.Song
import dev.individuation.chiptune.core.model.SongDocument
import dev.individuation.chiptune.core.model.SongRename
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.util.UUID

/** Port of `NameNumberingStackTests.swift`: numbers continue rather than
 * stack ("X copy 2", "Lead 3", "X (imported 2)"), an import whose name
 * matches a library song is numbered, the title box numbers another song's
 * name when editing ends, names stay on one line on every entry path, and
 * the case-insensitive comparison matches iOS's. */
class NameNumberingStackTest {

    private lateinit var h: StudioHarness
    private val studio get() = h.studio
    private val temp get() = h.temp
    private val libraryNames get() = temp.store.loadAll().map { it.name }

    @Before
    fun setUp() {
        h = StudioHarness()
    }

    @After
    fun tearDown() = h.close()

    // MARK: Song copies

    @Test fun aCopyOfACopyIsNumberedNotStacked() {
        assertEquals("X copy 2", NameNumbering.songCopy("X copy", listOf("X", "X copy")))
    }

    @Test fun aCopyOfANumberedCopyTakesTheNextFreeNumber() {
        assertEquals("X copy 4", NameNumbering.songCopy("X copy 2", listOf("X copy", "X copy 2", "X copy 3")))
    }

    @Test fun duplicatingACopyInTheLibraryGivesCopy2() {
        val original = Song.create("Tower Climb")
        temp.save(original)
        studio.duplicate(original)
        val copy = temp.store.loadAll().first { it.name == "Tower Climb copy" }
        studio.duplicate(copy)
        assertTrue("got $libraryNames", "Tower Climb copy 2" in libraryNames)
        assertFalse("got $libraryNames", libraryNames.any { it.contains("copy copy") })
    }

    @Test fun aCopyOfAFullLengthCopyKeepsItsSuffixAtTheCap() {
        val full = "j".repeat(Song.MAX_NAME_LENGTH - 5) + " copy"
        val name = NameNumbering.songCopy(full, listOf(full))
        assertEquals("j".repeat(Song.MAX_NAME_LENGTH - 7) + " copy 2", name)
        assertEquals(Song.MAX_NAME_LENGTH, name.length)
    }

    // MARK: Track copies

    @Test fun aCopyOfANumberedTrackTakesTheNextNumber() {
        assertEquals("Lead 3", NameNumbering.trackCopy("Lead 2", listOf("Lead", "Lead 2")))
    }

    @Test fun aCopyOfANumberedTrackSkipsTakenNumbers() {
        assertEquals("Lead 4", NameNumbering.trackCopy("Lead 2", listOf("Lead 2", "lead 3")))
    }

    @Test fun duplicatingTrackLead2GivesLead3() {
        studio.setTrackName("Lead 2", 0)
        studio.duplicateTrack(0)
        assertEquals("Lead 3", studio.song.tracks[1].name)
    }

    // MARK: Imports

    @Test fun aReimportOfAnImportIsNumberedNotStacked() {
        assertEquals("X (imported 2)", NameNumbering.imported("X (imported)", listOf("X", "X (imported)")))
    }

    @Test fun anImportWhoseNameMatchesALibrarySongIsNumbered() {
        temp.save(Song.create("Tower Climb"))
        assertTrue(studio.importDecoded(Song.create("tower climb")))
        assertEquals("tower climb (imported)", studio.song.name)
        assertEquals(listOf("Tower Climb", "tower climb (imported)"),
            libraryNames.filter { it.lowercase().startsWith("tower climb") }.sorted())
    }

    @Test fun aNameCollisionKeepsTheImportsId() {
        val incoming = Song.create("Tower Climb")
        val resolved = SongDocument.resolvingCollision(incoming, listOf(UUID.randomUUID()), listOf("TOWER CLIMB"))
        assertEquals(incoming.id, resolved.id)
        assertEquals("Tower Climb (imported)", resolved.name)
    }

    @Test fun anImportWithAFreshNameAndIdIsLeftAlone() {
        val incoming = Song.create("Fresh")
        val resolved = SongDocument.resolvingCollision(incoming, listOf(UUID.randomUUID()), listOf("Other"))
        assertEquals("Fresh", resolved.name)
        assertEquals(incoming.id, resolved.id)
    }

    // MARK: Title box (item 7)

    @Test fun titleBoxNumbersAnotherSongsName() {
        temp.save(Song.create("Tower Climb"))
        studio.setSongName("Tower Climb")
        studio.normalizeSongName()
        assertEquals("Tower Climb 2", studio.song.name)
        assertEquals("Tower Climb 2", temp.store.load(studio.song.id)?.name)
    }

    @Test fun titleBoxNumbersAnotherSongsNameInAnyCase() {
        temp.save(Song.create("Tower Climb"))
        temp.save(Song.create("Tower Climb 2"))
        studio.setSongName("tower CLIMB")
        studio.normalizeSongName()
        assertEquals("tower CLIMB 3", studio.song.name)
    }

    @Test fun titleBoxDoesNotNumberWhileTyping() {
        temp.save(Song.create("Tower Climb"))
        studio.setSongName("Tower Climb")
        assertEquals("numbered on commit, not per keystroke", "Tower Climb", studio.song.name)
    }

    @Test fun titleBoxMayChangeTheCaseOfItsOwnName() {
        studio.setSongName("Tower Climb")
        studio.normalizeSongName()
        assertEquals("precondition: saved", "Tower Climb", temp.store.load(studio.song.id)?.name)
        studio.setSongName("tower climb")
        studio.normalizeSongName()
        assertEquals("tower climb", studio.song.name)
    }

    /** Older builds could leave two songs sharing a name. Tapping into the
     * title and out again changes nothing, so it must not rename either. */
    @Test fun endingAnEditWithNoChangeLeavesAPreexistingDuplicateNameAlone() {
        studio.setSongName("Tower Climb")
        studio.normalizeSongName()
        temp.save(Song.create("Tower Climb"))

        studio.normalizeSongName()
        assertEquals("focus in and out, nothing typed", "Tower Climb", studio.song.name)

        studio.setSongName("Tower Clim")
        studio.setSongName("Tower Climb")
        studio.normalizeSongName()
        assertEquals("typed back to the name it started with", "Tower Climb", studio.song.name)
        assertEquals("Tower Climb", temp.store.load(studio.song.id)?.name)
    }

    @Test fun titleBoxNumberingKeepsTheCap() {
        val full = "k".repeat(Song.MAX_NAME_LENGTH)
        temp.save(Song.create(full))
        studio.setSongName(full)
        studio.normalizeSongName()
        assertEquals("k".repeat(Song.MAX_NAME_LENGTH - 2) + " 2", studio.song.name)
    }

    @Test fun oneUndoRestoresTheNameBeforeANumberedTitleEdit() {
        temp.save(Song.create("Tower Climb"))
        studio.setSongName("Mine")
        studio.normalizeSongName()
        studio.setSongName("Tower Climb")
        studio.normalizeSongName()
        assertEquals("Tower Climb 2", studio.song.name)
        studio.undo()
        assertEquals("Mine", studio.song.name)
    }

    // MARK: One line on every entry path

    @Test fun renameFinalNameJoinsLinesWithASpace() {
        assertEquals("Boss Door", SongRename.finalName("Boss\nDoor"))
        assertEquals("Boss Door", SongRename.finalName("  Boss \r\n Door\n"))
    }

    @Test fun renameFromTheLibraryStoresOneLine() {
        val song = Song.create("Old")
        temp.save(song)
        studio.rename(song, "Boss\nDoor")
        assertEquals("Boss Door", temp.store.load(song.id)!!.name)
    }

    @Test fun titleBoxPasteWithANewlineBecomesASpaceAtOnce() {
        studio.setSongName("Boss\nDoor")
        assertEquals("Boss Door", studio.song.name)
    }

    // MARK: One comparison on both platforms

    @Test fun finalSigmaMatchesMedialSigma() {
        assertTrue(NameNumbering.same("ΟΔΟΣ", "οδος"))
        assertEquals("οδοσ", NameNumbering.key("ΟΔΟΣ"))
        assertEquals("οδοσ", NameNumbering.key("οδος"))
    }

    @Test fun decomposedAndPrecomposedAccentsMatch() {
        assertTrue(NameNumbering.same("Café", "CAFÉ"))
        assertEquals("café", NameNumbering.key("Café"))
    }

    @Test fun sharpSFoldsToSS() {
        assertEquals("strasse", NameNumbering.key("Straße"))
        assertTrue(NameNumbering.same("STRASSE", "straße"))
    }

    @Test fun numberingSkipsANameThatDiffersOnlyByNormalization() {
        assertEquals("Café copy 2", NameNumbering.songCopy("Café", listOf("CAFÉ COPY")))
    }

    @Test fun renameRefusesAnotherSongsNameInAnotherNormalization() {
        val other = Song.create("Café")
        assertFalse(SongRename.isAllowed("café", UUID.randomUUID(), listOf(other)))
    }

    /** Android's regex engine (ICU) throws on the JVM-only flags `(?U)` and
     * `(?d)`, so a pattern using one passes every test here and crashes on a
     * phone. Opening any saved song did, on 2026-12-10. */
    @Test fun noRegexUsesAFlagAndroidRejects() {
        val main = java.io.File("src/main/java").takeIf { it.isDirectory } ?: java.io.File("app/src/main/java")
        val sources = main.walk().filter { it.extension == "kt" }.toList()
        assertTrue("no sources under ${main.absolutePath}", sources.isNotEmpty())
        val flag = Regex("""\(\?[a-zA-Z-]*[Ud]""")
        val bad = sources.filter { f -> f.readLines().any { !it.trim().startsWith("//") && flag.containsMatchIn(it) } }
        assertEquals(emptyList<String>(), bad.map { it.name })
    }

    /** The base ends on a character that isn't Unicode whitespace: a
     * no-break space, a next-line and an ideographic space all count. */
    @Test fun aBaseEndingInUnicodeSpaceIsNotContinued() {
        for (space in listOf("\u00A0", "\u0085", "\u3000", "\u2003")) {
            assertEquals("X$space copy copy", NameNumbering.songCopy("X$space copy", listOf("X$space copy")))
        }
        assertEquals("\u66F2 copy 2", NameNumbering.songCopy("\u66F2 copy", listOf("\u66F2 copy")))
    }
}
