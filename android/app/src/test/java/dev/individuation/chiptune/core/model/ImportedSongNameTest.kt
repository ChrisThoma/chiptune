package dev.individuation.chiptune.core.model

import org.junit.Assert.assertEquals
import org.junit.Test

/** Port of `ImportedSongNameTests.swift` (the store case waits for SongStore in Phase 3). */
class ImportedSongNameTest {

    private fun importedName(name: String): String {
        val song = Song.create("Placeholder").copy(name = name)
        return SongDocument.decode(SongDocument.encode(song).toByteArray()).name
    }

    @Test fun whitespaceOnlyNameFallsBackToUntitled() = assertEquals("Untitled", importedName("   "))

    @Test fun emptyNameFallsBackToUntitled() = assertEquals("Untitled", importedName(""))

    @Test fun paddedNameIsTrimmedAndKeepsInternalSpacing() =
        assertEquals("Boss  Door", importedName("  Boss  Door  "))

    @Test fun normalNameIsUnchanged() = assertEquals("Boss Door", importedName("Boss Door"))

    @Test fun nonAsciiAndEscapesSurvive() =
        assertEquals("歌 \"q\" \\ 🎵\tx", importedName("歌 \"q\" \\ 🎵\tx"))

    // MARK: Line breaks (#6)

    /** Decodes a file whose name is the raw JSON string [jsonName], so the
     * break reaches the decoder rather than being fixed by the encoder. */
    private fun decodedName(jsonName: String): String =
        SongCodec.decode(SongCodec.encode(Song.create("PLACEHOLDER")).replace("\"PLACEHOLDER\"", "\"$jsonName\"")).name

    @Test fun aLineBreakInsideANameBecomesASpace() {
        assertEquals("Boss Door", decodedName("Boss\\nDoor"))
        assertEquals("Boss Door", decodedName("Boss\\r\\nDoor"))
        assertEquals("Boss Door", decodedName("Boss\\rDoor"))
    }

    @Test fun everyKindOfLineBreakBecomesASpace() =
        assertEquals("A B C D E F", decodedName("A\\u2028B\\u2029C\\u0085D\\u000BE\\fF"))

    @Test fun aRunOfBreaksAndTheSpacesAroundThemCollapsesToOneSpace() =
        assertEquals("Boss Door", decodedName("Boss \\n\\n  Door"))

    @Test fun breaksAtTheEndsAreTrimmedAndDoubleSpacesWithoutABreakStay() =
        assertEquals("Boss  Door", decodedName("\\nBoss  Door\\n"))

    @Test fun normalizingFixesANameAlreadyHoldingABreak() =
        assertEquals("Tower Climb", Song.create("x").copy(name = "Tower\nClimb").normalized().name)
}
