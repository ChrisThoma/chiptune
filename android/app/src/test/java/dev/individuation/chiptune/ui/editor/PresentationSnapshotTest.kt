package dev.individuation.chiptune.ui.editor

import dev.individuation.chiptune.core.studio.HelpGuide
import java.util.UUID
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Which surface comes back after process death, bound to what it was opened for. */
class PresentationSnapshotTest {
    private val p0 = UUID.randomUUID()
    private val p1 = UUID.randomUUID()
    private val p2 = UUID.randomUUID()
    private val t0 = UUID.randomUUID()
    private val t1 = UUID.randomUUID()
    private val song = UUID.randomUUID()

    private fun roundTrip(
        current: Presented,
        draft: String? = null,
        renamingSong: UUID? = null,
        patterns: List<UUID> = listOf(p0, p1),
        tracks: List<UUID> = listOf(t0, t1),
        afterPatterns: List<UUID> = patterns,
        afterTracks: List<UUID> = tracks,
    ): PresentationSnapshot.Restored {
        val saved = PresentationSnapshot.save(current, draft, renamingSong, patterns, tracks)
        return PresentationSnapshot.restore(saved, afterPatterns, afterTracks)
    }

    @Test fun theTempoDialogComesBackWithItsTypedText() {
        val r = roundTrip(Presented.Tempo, draft = "200")
        assertEquals(Presented.Tempo, r.current)
        assertEquals("200", r.draft)
    }

    @Test fun anEmptiedFieldStaysEmptyRatherThanReturningToTheStoredValue() {
        assertEquals("", roundTrip(Presented.Tempo, draft = "").draft)
    }

    @Test fun anUntouchedFieldHasNoDraft() {
        assertNull(roundTrip(Presented.Tempo, draft = null).draft)
    }

    @Test fun thePatternRenameSheetComesBackOnTheSamePatternEvenIfItMoved() {
        val r = roundTrip(Presented.PatternRename(1), draft = "QA1", afterPatterns = listOf(p2, p0, p1))
        assertEquals(Presented.PatternRename(2), r.current)
        assertEquals("QA1", r.draft)
    }

    @Test fun thePatternRenameSheetClosesWhenItsPatternIsGone() {
        val r = roundTrip(Presented.PatternRename(1), draft = "QA1", afterPatterns = listOf(p0, p2))
        assertEquals(Presented.None, r.current)
        assertNull(r.draft)
    }

    @Test fun theSongsSheetComesBackWithTheRenameOfTheSameSong() {
        val r = roundTrip(Presented.Songs, draft = "QAtyped", renamingSong = song)
        assertEquals(Presented.Songs, r.current)
        assertEquals(song, r.renamingSong)
        assertEquals("QAtyped", r.draft)
    }

    @Test fun theSongsSheetAloneComesBackWithoutARename() {
        val r = roundTrip(Presented.Songs)
        assertEquals(Presented.Songs, r.current)
        assertNull(r.renamingSong)
        assertNull(r.draft)
    }

    @Test fun theArrangementAndTheSoundSheetComeBack() {
        assertEquals(Presented.Arrangement, roundTrip(Presented.Arrangement).current)
        assertEquals(Presented.InstrumentEditor(1), roundTrip(Presented.InstrumentEditor(1)).current)
    }

    @Test fun theSoundSheetFollowsItsTrackAndClosesWhenItIsGone() {
        assertEquals(Presented.InstrumentEditor(0), roundTrip(Presented.InstrumentEditor(1), afterTracks = listOf(t1, t0)).current)
        assertEquals(Presented.None, roundTrip(Presented.InstrumentEditor(1), afterTracks = listOf(t0)).current)
    }

    @Test fun theGuideComesBackOverItsSheet() {
        val guide = Presented.Songs.openingGuide(HelpGuide.SectionId.SONGS)
        assertEquals(guide, roundTrip(guide).current)
        val over = Presented.None.openingGuide(null)
        assertEquals(over, roundTrip(over).current)
    }

    @Test fun surfacesThatMustNotComeBackStayClosed() {
        val file = java.io.File("x.wav")
        listOf(
            Presented.Export,
            Presented.ExportResult(file, "t"),
            Presented.ClearPattern(0),
            Presented.DeletePattern(0),
            Presented.KeyboardHelp,
            Presented.Export.openingGuide(null),
        ).forEach {
            val r = roundTrip(it, draft = "x", renamingSong = song)
            assertEquals(it.toString(), Presented.None, r.current)
            assertNull(r.draft)
            assertNull(r.renamingSong)
        }
    }

    @Test fun anEmptyOrUnreadableSnapshotRestoresToTheEditor() {
        assertEquals(Presented.None, PresentationSnapshot.restore(emptyList(), listOf(p0), listOf(t0)).current)
        assertEquals(Presented.None, PresentationSnapshot.restore(listOf("bogus"), listOf(p0), listOf(t0)).current)
        assertEquals(
            Presented.None,
            PresentationSnapshot.restore(listOf("patternRename", "not-a-uuid", "", "", "n"), listOf(p0), listOf(t0)).current,
        )
    }
}
