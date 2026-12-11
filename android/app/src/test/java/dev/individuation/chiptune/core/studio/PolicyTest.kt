package dev.individuation.chiptune.core.studio

import dev.individuation.chiptune.core.model.ChannelKind
import dev.individuation.chiptune.core.model.Song
import dev.individuation.chiptune.core.store.InMemoryKeyValueStore
import java.io.File
import java.util.UUID
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** The pure policies the views lean on: `ScenePhasePolicyTests`,
 * `ConfirmationCopyTests`, `EditorPresentationTests`, `ExportFlowTests`,
 * `KeyboardShortcutsMenuVisibilityTests` and the review-prompt cases of
 * `LayoutTests`. */
class PolicyTest {

    // MARK: App phases (scene phases on iOS, lifecycle events here)

    @Test fun inactiveSavesButKeepsPlaying() {
        assertTrue(ScenePhasePolicy.savesNow(AppPhase.INACTIVE))
        assertFalse(ScenePhasePolicy.stopsEngine(AppPhase.INACTIVE))
    }

    @Test fun backgroundSavesAndStops() {
        assertTrue(ScenePhasePolicy.savesNow(AppPhase.BACKGROUND))
        assertTrue(ScenePhasePolicy.stopsEngine(AppPhase.BACKGROUND))
    }

    @Test fun activeDoesNeither() {
        assertFalse(ScenePhasePolicy.savesNow(AppPhase.ACTIVE))
        assertFalse(ScenePhasePolicy.stopsEngine(AppPhase.ACTIVE))
    }

    @Test fun lifecycleEventsMapToPhases() {
        assertEquals(AppPhase.ACTIVE, AppPhase.fromLifecycleEvent("ON_RESUME"))
        assertEquals(AppPhase.INACTIVE, AppPhase.fromLifecycleEvent("ON_PAUSE"))
        assertEquals(AppPhase.BACKGROUND, AppPhase.fromLifecycleEvent("ON_STOP"))
        assertEquals(null, AppPhase.fromLifecycleEvent("ON_CREATE"))
    }

    // MARK: Review prompt

    @Test fun reviewRequestIsDueOnEveryThirdNewSong() {
        assertEquals(listOf(3, 6, 9), (0..9).filter { ReviewPromptPolicy.isDue(it) })
    }

    @Test fun theTrackerKeepsItsCountAcrossLaunches() {
        val prefs = InMemoryKeyValueStore()
        val tracker = ReviewPromptTracker(prefs)
        val songs = List(3) { UUID.randomUUID() }
        songs.forEach(tracker::newSongStarted)
        tracker.newSongHasNotes(songs[0])
        tracker.newSongHasNotes(songs[1])
        assertFalse(tracker.takeOwedRequest())
        ReviewPromptTracker(prefs).newSongHasNotes(songs[2])
        assertEquals("a relaunch carries on from two", 3, prefs.getInt(ReviewPromptTracker.NEW_SONGS_KEY))
        assertTrue(ReviewPromptTracker(prefs).takeOwedRequest())
        assertFalse("taken once", tracker.takeOwedRequest())
    }

    @Test fun theTrackerCountsOnlyStartedSongsAndOnlyOnce() {
        val prefs = InMemoryKeyValueStore()
        val tracker = ReviewPromptTracker(prefs)
        val song = UUID.randomUUID()
        tracker.newSongHasNotes(song)
        assertEquals(0, prefs.getInt(ReviewPromptTracker.NEW_SONGS_KEY))
        tracker.newSongStarted(song)
        repeat(3) { tracker.newSongHasNotes(song) }
        assertEquals(1, prefs.getInt(ReviewPromptTracker.NEW_SONGS_KEY))
    }

    // MARK: Editor presentation

    @Test fun nothingPresentedAllowsSongCommands() {
        val p = SongBoundPresenters()
        assertFalse(p.isPresented)
        assertTrue(EditorPresentation.canChangeSong(p.isPresented))
    }

    @Test fun everySongBoundSurfaceBlocksSongCommands() {
        for (surface in SongBoundPresenters.Surface.entries) {
            val p = SongBoundPresenters().set(surface, true)
            assertTrue("$surface", p.isPresented)
            assertFalse("$surface", EditorPresentation.canChangeSong(p.isPresented))
        }
    }

    @Test fun oneSurfaceClosingDoesNotClearAnother() {
        var p = SongBoundPresenters()
        p = p.set(SongBoundPresenters.Surface.TEMPO_ALERT, true)
        p = p.set(SongBoundPresenters.Surface.TRACK_SOUND, true)
        p = p.set(SongBoundPresenters.Surface.TEMPO_ALERT, false)
        assertTrue(p.isPresented)
        p = p.set(SongBoundPresenters.Surface.TRACK_SOUND, false)
        assertFalse(p.isPresented)
    }

    @Test fun settingTwiceIsIdempotent() {
        var p = SongBoundPresenters()
        p = p.set(SongBoundPresenters.Surface.PATTERN_CLEAR, true)
        p = p.set(SongBoundPresenters.Surface.PATTERN_CLEAR, true)
        p = p.set(SongBoundPresenters.Surface.PATTERN_CLEAR, false)
        assertFalse(p.isPresented)
    }

    @Test fun commandEnabledNeedsAnEditorAndNothingSongBound() {
        assertTrue(EditorPresentation.commandEnabled(hasEditor = true, canChangeSong = true))
        assertFalse(EditorPresentation.commandEnabled(hasEditor = true, canChangeSong = false))
        assertFalse(EditorPresentation.commandEnabled(hasEditor = false, canChangeSong = true))
    }

    @Test fun canOpenOnlyWithNothingPresented() {
        assertTrue(EditorPresentation.canOpen(anyPresented = false))
        assertFalse(EditorPresentation.canOpen(anyPresented = true))
    }

    /** iOS `testTheSongsListClosesOnlyWhenTheNewSongOpened`: the Songs
     * list's New song closes it once the new song is open, and otherwise
     * stays up to show its own Save failed dialog. */
    @Test fun theSongsListClosesOnlyWhenTheNewSongOpened() {
        val a = UUID.randomUUID()
        val b = UUID.randomUUID()
        assertEquals(NewSongFromLibrary.Outcome.CLOSE, NewSongFromLibrary.after(a, b))
        assertEquals(NewSongFromLibrary.Outcome.SHOW_SAVE_FAILURE, NewSongFromLibrary.after(a, a))
    }

    /** A read-only Songs folder: New song doesn't go ahead, and the Save
     * failed dialog says the open song couldn't be saved. */
    @Test fun aNewSongInAReadOnlyFolderSaysTheSongCantBeSaved() {
        val h = StudioHarness()
        try {
            h.studio.open(Song.create("Kept"))
            val kept = h.studio.song.id
            h.temp.directory.setWritable(false)
            h.studio.newSong()
            assertEquals(kept, h.studio.song.id)
            assertEquals(
                "Couldn't save “Kept”. The app doesn't have permission to write the song file.",
                h.studio.storageError,
            )
        } finally {
            h.temp.directory.setWritable(true)
            h.close()
        }
    }

    @Test fun libraryAndSurfacesCloseOnlyWhenTheSongChanges() {
        val a = UUID.randomUUID()
        val b = UUID.randomUUID()
        assertTrue(SongLibraryPresentation.afterOpeningSong(true, a, a))
        assertFalse(SongLibraryPresentation.afterOpeningSong(true, a, b))
        assertFalse(SongLibraryPresentation.afterOpeningSong(false, a, a))
        val all = PresentedSurfaces(songs = true, arrangement = true, export = true, instrumentEditor = true)
        assertEquals(all, all.afterOpeningSong(a, a))
        assertEquals(PresentedSurfaces(), all.afterOpeningSong(a, b))
    }

    // MARK: Export flow

    private val file = File("/tmp/song.wav")

    @Test fun noFileAsksForNothing() {
        assertEquals(ExportFlow.Step(), ExportFlow.afterRender(null, exportPresented = true))
    }

    @Test fun renderFromThePanelQueuesTheShareRatherThanPresentingIt() {
        val step = ExportFlow.afterRender(file, exportPresented = true)
        assertTrue(step.closeExport)
        assertTrue(step.shareWhenExportCloses)
        assertFalse(step.shareNow)
    }

    @Test fun renderWithNoPanelUpSharesImmediately() {
        val step = ExportFlow.afterRender(file, exportPresented = false)
        assertFalse(step.closeExport)
        assertFalse(step.shareWhenExportCloses)
        assertTrue(step.shareNow)
    }

    @Test fun panelClosingSpendsTheQueuedShare() {
        assertTrue(ExportFlow.afterExportClosed(pendingShare = true).shareNow)
    }

    /** Closing the panel by hand, or with Escape, is not a share. */
    @Test fun panelClosingWithNothingQueuedSharesNothing() {
        val step = ExportFlow.afterExportClosed(pendingShare = false)
        assertFalse(step.shareNow)
        assertFalse(step.closeExport)
        assertFalse(step.shareWhenExportCloses)
    }

    // MARK: When the export options go back to the defaults

    /** Closing the panel by hand ends the export, so the next one starts at
     * WAV, 1x, Seamless loop. */
    @Test fun panelClosedByHandEndsTheFlow() {
        assertTrue(ExportFlow.afterExportClosed(pendingShare = false).endsFlow)
    }

    /** Closing for the result dialog doesn't: the export isn't over until
     * the file has been offered. */
    @Test fun panelClosedForTheShareKeepsTheFlowGoing() {
        assertFalse(ExportFlow.afterExportClosed(pendingShare = true).endsFlow)
    }

    /** Nothing brings the panel back once the result dialog has gone, so
     * Share, Save to device and Close all end the export. */
    @Test fun theResultDialogClosingEndsTheFlow() {
        assertTrue(ExportFlow.afterResultClosed().endsFlow)
        assertFalse(ExportFlow.afterResultClosed().shareNow)
    }

    @Test
    fun backingOutOfTheSavePickerOrShareChooserReturnsToTheResultDialog() {
        assertTrue(ExportFlow.afterHandOff(handedOff = false).reopenResult)
    }

    @Test
    fun aCompletedSaveOrShareLeavesTheResultDialogClosed() {
        assertFalse(ExportFlow.afterHandOff(handedOff = true).reopenResult)
    }

    @Test fun panelDisappearingMidRenderAsksForACancel() {
        assertTrue(ExportFlow.afterPanelDisappeared(isExporting = true, stillPresented = false))
        assertFalse(ExportFlow.afterPanelDisappeared(isExporting = false, stillPresented = false))
    }

    @Test
    fun aPanelRebuiltInPlaceKeepsTheRender() {
        // A font size or density change rebuilds the sheet's window while the
        // Export surface is still up; that is not a dismissal.
        assertFalse(ExportFlow.afterPanelDisappeared(isExporting = true, stillPresented = true))
    }

    @Test
    fun aPanelTornDownWithItsActivityCancelsTheRender() {
        // A change the activity doesn't handle in place recreates it, and the
        // Export surface is not restored afterwards (PresentationSnapshot), so
        // a render left going would run with nothing on screen to show or stop it.
        assertTrue(ExportFlow.afterPanelDisappeared(isExporting = true, stillPresented = true, activityGoing = true))
        assertFalse(ExportFlow.afterPanelDisappeared(isExporting = false, stillPresented = true, activityGoing = true))
        assertFalse(ExportFlow.afterPanelDisappeared(isExporting = true, stillPresented = true, activityGoing = false))
    }

    /** The same song in the same format writes the same path, and the
     * file's clear-then-set can fold into no change at all; the attempt
     * counter moves for every finished render. */
    @Test fun theSameFileTwiceInARowIsSharedTwice() {
        assertEquals(file, ExportFlow.finishedExport(previousAttempt = 0, completedAttempt = 1, file = file))
        assertEquals(file, ExportFlow.finishedExport(previousAttempt = 1, completedAttempt = 2, file = file))
    }

    @Test fun anAttemptThatLeftNoFileSharesNothing() {
        assertNull(ExportFlow.finishedExport(previousAttempt = 1, completedAttempt = 2, file = null))
    }

    @Test fun anAttemptThatHasNotAdvancedSharesNothing() {
        assertNull(ExportFlow.finishedExport(previousAttempt = 2, completedAttempt = 2, file = file))
        assertNull(ExportFlow.finishedExport(previousAttempt = 3, completedAttempt = 2, file = file))
    }

    // MARK: Keyboard shortcuts menu

    @Test fun keyboardShortcutsRowVisibility() {
        assertFalse(KeyboardShortcutsMenuVisibility.visible(keyboardConnected = false, hardwareKeyboardInUse = false))
        assertTrue(KeyboardShortcutsMenuVisibility.visible(keyboardConnected = true, hardwareKeyboardInUse = false))
        assertTrue(KeyboardShortcutsMenuVisibility.visible(keyboardConnected = false, hardwareKeyboardInUse = true))
        assertTrue(KeyboardShortcutsMenuVisibility.visible(keyboardConnected = true, hardwareKeyboardInUse = true))
    }
}

/** Port of `ConfirmationCopyTests.swift`. */
class ConfirmationCopyTest {

    private lateinit var h: StudioHarness
    private val studio get() = h.studio

    @Before
    fun setUp() {
        h = StudioHarness()
        studio.open(Song.create("Confirm"))
    }

    @After
    fun tearDown() = h.close()

    @Test fun clearPatternCopyPromisesUndoBecauseClearingCheckpoints() {
        studio.setNote(0, 0, 60)
        studio.clearPattern()
        assertTrue(studio.canUndo)
        assertTrue(ConfirmationCopy.CLEAR_PATTERN.endsWith("Undo brings them back."))
    }

    @Test fun clearTrackCopyPromisesUndoBecauseClearingCheckpoints() {
        studio.setNote(0, 0, 60)
        studio.clearTrack(0)
        assertTrue(studio.canUndo)
        assertTrue(ConfirmationCopy.CLEAR_TRACK.endsWith("Undo brings them back."))
    }

    @Test fun deleteTrackCopyPromisesUndoInTheSameWordsAsDeletePattern() {
        studio.addTrack(ChannelKind.PULSE1)
        studio.removeTrack(1)
        assertTrue(studio.canUndo)
        assertTrue(ConfirmationCopy.DELETE_TRACK.endsWith("Undo brings it back."))
        assertTrue(ConfirmationCopy.DELETE_PATTERN.endsWith("Undo brings it back."))
    }

    @Test fun deleteTitlesNameWhatIsDeleted() {
        assertEquals("Delete track Bass?", ConfirmationCopy.deleteTrackTitle("Bass"))
        assertEquals("Delete pattern A?", ConfirmationCopy.deletePatternTitle("A"))
    }

    @Test fun theCopyIsWordForWord() {
        assertEquals("Every track's notes in this pattern are erased. Undo brings them back.", ConfirmationCopy.CLEAR_PATTERN)
        assertEquals("Its notes in the other patterns are left alone. Undo brings them back.", ConfirmationCopy.CLEAR_TRACK)
        assertEquals("Its notes in every pattern go with it. Undo brings it back.", ConfirmationCopy.DELETE_TRACK)
        assertEquals("It's removed from the arrangement too. Undo brings it back.", ConfirmationCopy.DELETE_PATTERN)
    }

    @Test fun songBoundPresentersAreReportedIntoTheStudio() {
        studio.setPresented(SongBoundPresenters.Surface.PATTERN_RENAME, true)
        assertTrue(studio.songBoundPresenters.isPresented)
        assertTrue(studio.state.value.songBoundPresenters.isPresented)
        studio.setPresented(SongBoundPresenters.Surface.PATTERN_RENAME, false)
        assertFalse(studio.songBoundPresenters.isPresented)
    }
}
