import XCTest
@testable import Chiptune

/// Typing notes instead of tapping them out, and the cursor that says where
/// they land.
///
/// The cursor is the part with logic in it. It indexes into two collections
/// that move underneath it — a pattern can be shortened, a track deleted —
/// and every way of writing at it has to survive both, because "wrote a note
/// into a track that no longer exists" is a crash rather than a wrong note.
@MainActor
final class HardwareKeyTests: XCTestCase {

    private var temp: TempStore!
    private var studio: Studio!

    override func setUp() {
        super.setUp()
        temp = makeTempStore()
        studio = Studio(store: temp.store, autosaveEnabled: false)
        studio.open(Song(name: "Blank"))
    }

    override func tearDown() {
        studio.invalidateTimers()
        studio = nil
        temp = nil
        super.tearDown()
    }

    // MARK: The note row

    /// The layout is the one every DAW uses, so the test states it in the same
    /// terms a person would: A is C, and the row climbs a full octave to K.
    func testTheNoteRowIsAPianoStartingAtC() {
        XCTAssertEqual(NoteKeys.note(for: "a", octave: 5), 60, "C4 is MIDI 60")
        XCTAssertEqual(NoteKeys.note(for: "w", octave: 5), 61)
        XCTAssertEqual(NoteKeys.note(for: "s", octave: 5), 62)
        XCTAssertEqual(NoteKeys.note(for: "k", octave: 5), 72, "K is the octave above A")
    }

    func testTheNoteRowIsCaseInsensitive() {
        XCTAssertEqual(NoteKeys.note(for: "A", octave: 5), NoteKeys.note(for: "a", octave: 5))
    }

    func testKeysOutsideTheRowWriteNothing() {
        for character in ["q", "r", "i", "o", "p", "l", "1", " ", "ñ"] {
            XCTAssertNil(NoteKeys.note(for: Character(character), octave: 5),
                         "\(character) is not part of the layout")
        }
    }

    /// The top of the row runs past MIDI 127 in the highest octave. Dropping
    /// the key is right; clamping would write a note the layout didn't mean.
    func testKeysPastTheTopOfMIDIAreDroppedRatherThanClamped() {
        XCTAssertEqual(NoteKeys.note(for: "a", octave: 10), 120)
        XCTAssertNil(NoteKeys.note(for: "k", octave: 10), "120 + 12 is past 127")
    }

    // MARK: What a press means

    private func action(_ usage: KeyUsage = .keyboardErrorUndefined,
                        characters: String = "",
                        modifiers: KeyModifiers = [],
                        octave: Int = 5) -> KeyAction? {
        KeyAction.forKey(usage: usage, characters: characters,
                         modifiers: modifiers, octave: octave)
    }

    func testTheTransportAndCursorKeys() {
        XCTAssertEqual(action(.keyboardSpacebar), .togglePlay)
        XCTAssertEqual(action(.keyboardUpArrow), .move(track: 0, step: -1))
        XCTAssertEqual(action(.keyboardDownArrow), .move(track: 0, step: 1))
        XCTAssertEqual(action(.keyboardLeftArrow), .move(track: -1, step: 0))
        XCTAssertEqual(action(.keyboardRightArrow), .move(track: 1, step: 0))
    }

    /// A keyboard with a full-size delete key sends the forward one, and
    /// nobody pressing it expects to have to know that.
    func testBothDeleteKeysClear() {
        XCTAssertEqual(action(.keyboardDeleteOrBackspace), .clear)
        XCTAssertEqual(action(.keyboardDeleteForward), .clear)
    }

    /// The letter row has no key for a note off, so return writes whatever the
    /// on-screen keyboard is holding — which is where a note off is selected.
    func testReturnWritesTheSelectedNote() {
        XCTAssertEqual(action(.keyboardReturnOrEnter), .typeSelected)
        XCTAssertEqual(action(.keypadEnter), .typeSelected)
    }

    func testLettersWriteNotesAtTheCurrentOctave() {
        XCTAssertEqual(action(characters: "a", octave: 5), .type(60))
        XCTAssertEqual(action(characters: "a", octave: 6), .type(72))
        XCTAssertEqual(action(characters: "z"), .octave(-1))
        XCTAssertEqual(action(characters: "x"), .octave(1))
    }

    /// Command and control belong to the system and to menu shortcuts. A
    /// letter row that swallowed Cmd-A would break every one of them.
    func testModifiedPressesAreLeftToTheSystem() {
        XCTAssertNil(action(characters: "a", modifiers: .command))
        XCTAssertNil(action(.keyboardSpacebar, modifiers: .control))
        XCTAssertNil(action(characters: "a", modifiers: .alternate))
        // Shift is how a capital arrives, and the row doesn't care about case.
        XCTAssertEqual(action(characters: "A", modifiers: .shift), .type(60))
    }

    // MARK: Selecting and transposing

    /// Shift and an arrow grows the selection the way it does in a
    /// spreadsheet or a tracker; the plain arrow still just moves.
    func testShiftArrowsExtendTheSelection() {
        XCTAssertEqual(action(.keyboardUpArrow, modifiers: .shift), .extendSelection(track: 0, step: -1))
        XCTAssertEqual(action(.keyboardDownArrow, modifiers: .shift), .extendSelection(track: 0, step: 1))
        XCTAssertEqual(action(.keyboardLeftArrow, modifiers: .shift), .extendSelection(track: -1, step: 0))
        XCTAssertEqual(action(.keyboardRightArrow, modifiers: .shift), .extendSelection(track: 1, step: 0))
    }

    /// Option and Up or Down moves notes a semitone, and adding Shift an
    /// octave, as in Logic's and most trackers' editors.
    func testOptionUpAndDownTranspose() {
        XCTAssertEqual(action(.keyboardUpArrow, modifiers: .alternate), .transpose(1))
        XCTAssertEqual(action(.keyboardDownArrow, modifiers: .alternate), .transpose(-1))
        XCTAssertEqual(action(.keyboardUpArrow, modifiers: [.alternate, .shift]), .transpose(12))
        XCTAssertEqual(action(.keyboardDownArrow, modifiers: [.alternate, .shift]), .transpose(-12))
    }

    /// Option with Left or Right means nothing here, and Command or Control
    /// with any arrow stays the system's.
    func testOtherModifiedArrowsArePassedOn() {
        XCTAssertNil(action(.keyboardLeftArrow, modifiers: .alternate))
        XCTAssertNil(action(.keyboardRightArrow, modifiers: [.alternate, .shift]))
        XCTAssertNil(action(.keyboardUpArrow, modifiers: .command))
        XCTAssertNil(action(.keyboardDownArrow, modifiers: [.command, .shift]))
        XCTAssertNil(action(.keyboardLeftArrow, modifiers: .control))
    }

    /// A held Shift+arrow keeps growing the selection, as a held arrow keeps
    /// moving. A held Option+arrow does not keep transposing: each press is
    /// an undo step, and a run of them is never what was meant.
    func testShiftArrowsRepeatButTransposeDoesNot() {
        XCTAssertTrue(KeyRepeat.repeats(.extendSelection(track: 0, step: 1)))
        XCTAssertFalse(KeyRepeat.repeats(.transpose(1)))
    }

    func testApplyingShiftArrowsGrowsTheSelectionFromTheCursor() {
        studio.apply(.move(track: 1, step: 2))
        studio.apply(.extendSelection(track: 1, step: 0))
        studio.apply(.extendSelection(track: 0, step: 1))
        XCTAssertEqual(studio.selection, CellRange(tracks: 1...2, steps: 2...3))
        XCTAssertTrue(studio.hardwareKeyboardInUse)
    }

    /// A plain arrow ends the selection and moves the cursor on from where it was.
    func testAPlainArrowClearsTheSelection() {
        studio.apply(.extendSelection(track: 0, step: 2))
        studio.apply(.move(track: 0, step: 1))
        XCTAssertNil(studio.selection)
        XCTAssertEqual(studio.selectedStep, 3)
    }

    /// Delete empties the whole selection when there is one and leaves the
    /// cursor where it is; without one it clears the step and walks on, as
    /// before.
    func testDeleteClearsTheSelectionWhenThereIsOne() {
        studio.song.patterns[0].rows[0][0] = 60
        studio.song.patterns[0].rows[0][1] = 62
        studio.apply(.extendSelection(track: 0, step: 1))
        studio.apply(.clear)
        XCTAssertEqual(studio.note(track: 0, step: 0), Chip.emptyNote)
        XCTAssertEqual(studio.note(track: 0, step: 1), Chip.emptyNote)
        XCTAssertEqual(studio.selectedStep, 1, "the cursor stays on the selection")
        XCTAssertNotNil(studio.selection)

        studio.apply(.move(track: 0, step: -1))
        studio.song.patterns[0].rows[0][0] = 60
        studio.apply(.clear)
        XCTAssertEqual(studio.note(track: 0, step: 0), Chip.emptyNote)
        XCTAssertEqual(studio.selectedStep, 1, "clearing one step walks on")
    }

    func testApplyingTransposeMovesTheNoteUnderTheCursor() {
        studio.song.patterns[0].rows[0][0] = 60
        // Shown first: a transpose acts only on a cursor in view
        // (`HiddenCursorEditTests`).
        studio.apply(.move(track: 0, step: 0))
        studio.apply(.transpose(12))
        XCTAssertEqual(studio.note(track: 0, step: 0), 72)
        studio.apply(.transpose(-1))
        XCTAssertEqual(studio.note(track: 0, step: 0), 71)
    }

    func testKeysTheEditorDoesntClaimArePassedOn() {
        XCTAssertNil(action(characters: "q"))
        XCTAssertNil(action(.keyboardTab))
    }

    // MARK: Escape, while something is presented

    /// Escape and Cmd+. are UIKit's cancel gesture: they come down the
    /// responder chain rather than through the menu system, so a
    /// `.keyboardShortcut(.cancelAction)` — in a sheet's toolbar or in the
    /// app's commands — is never consulted for them. The catcher is the only
    /// thing on that chain while a sheet is up, so it has to answer them.
    private func presented(_ usage: KeyUsage,
                           modifiers: KeyModifiers = []) -> KeyAction? {
        KeyAction.forPresentedKey(usage: usage, modifiers: modifiers)
    }

    func testEscapeAndCommandPeriodDismissWhateverIsPresented() {
        XCTAssertEqual(presented(.keyboardEscape), .dismiss)
        XCTAssertEqual(presented(.keyboardPeriod, modifiers: .command), .dismiss)
    }

    /// Everything else is passed on, so the Command chords the app registers
    /// as commands still reach the system while a sheet is open.
    func testNothingElseIsClaimedWhileSomethingIsPresented() {
        XCTAssertNil(presented(.keyboardSpacebar))
        XCTAssertNil(presented(.keyboardA))
        XCTAssertNil(presented(.keyboardDownArrow))
        XCTAssertNil(presented(.keyboardDeleteOrBackspace))
        XCTAssertNil(presented(.keyboardE, modifiers: .command),
                     "Cmd+E is the Export command's, not the catcher's")
        // A bare period is a period. Only the Command form is the cancel.
        XCTAssertNil(presented(.keyboardPeriod))
    }

    /// UIKit reports the non-printing keys as constant names, not one
    /// character: Escape arrives as "UIKeyInputEscape". Read as characters,
    /// the "U" at the front is the note row's U (A sharp), so Escape wrote a
    /// note and moved the cursor.
    func testNamedSpecialKeysAreNotReadAsLetters() {
        XCTAssertNil(action(.keyboardHome, characters: "UIKeyInputHome"))
        XCTAssertNil(action(.keyboardPageUp, characters: "UIKeyInputPageUp"))
        XCTAssertNil(action(.keyboardF1, characters: "UIKeyInputF1"))
        XCTAssertEqual(action(.keyboardReturnOrEnter, characters: "\r"), .typeSelected)
        XCTAssertNil(action(.keyboardTab, characters: "\t"))
        XCTAssertEqual(action(.keyboardU, characters: "u"), .type(70))
    }

    /// With nothing presented Escape clears a selection of cells, as it does
    /// in a spreadsheet. Cmd+. stays the cancel gesture only.
    func testEscapeClearsTheSelectionWithNothingPresented() {
        XCTAssertEqual(action(.keyboardEscape), .clearSelection)
        XCTAssertEqual(action(.keyboardEscape, characters: "UIKeyInputEscape"), .clearSelection)
        XCTAssertNil(action(.keyboardEscape, modifiers: .shift))
        XCTAssertNil(action(.keyboardPeriod, modifiers: .command))
    }

    /// Escape is claimed only while there is a selection to clear, so with
    /// none it carries on up the chain as it always has.
    func testEscapeIsClaimedOnlyWithASelection() {
        XCTAssertFalse(studio.claims(.clearSelection))
        studio.select(from: CellPosition(track: 0, step: 0), to: CellPosition(track: 0, step: 3))
        XCTAssertTrue(studio.claims(.clearSelection))
        XCTAssertTrue(studio.claims(.move(track: 0, step: 1)))
        studio.apply(.clearSelection)
        XCTAssertNil(studio.selection)
    }

    /// The press and the dismissal are deliberately separated: the catcher is
    /// a UIKit view with no idea which SwiftUI screen is up, so it raises a
    /// request and `ContentView` decides what that closes.
    func testDismissRaisesARequestForTheEditorToAnswer() {
        let before = studio.dismissRequests
        studio.apply(.dismiss)
        XCTAssertEqual(studio.dismissRequests, before + 1)
        studio.apply(.dismiss)
        XCTAssertEqual(studio.dismissRequests, before + 2,
                       "Two presses are two requests; closing twice isn't a no-op")
    }

    // MARK: Holding a key

    /// UIKit sends a hardware press once, however long it's held, so holding
    /// Down moved one step. The arrows repeat; nothing that writes does, since
    /// a held letter filling the track with one note is never what was meant,
    /// and a held Space would start and stop playback over and over.
    func testOnlyTheArrowsRepeat() {
        XCTAssertTrue(KeyRepeat.repeats(.move(track: 0, step: 1)))
        XCTAssertTrue(KeyRepeat.repeats(.move(track: -1, step: 0)))
        for action: KeyAction in [.togglePlay, .type(60), .typeSelected, .toggleNoteOff,
                                  .clear, .octave(1), .dismiss] {
            XCTAssertFalse(KeyRepeat.repeats(action), "\(action) must not repeat")
        }
    }

    /// The system's own text-field repeat is about this: a pause long enough
    /// that a tap never repeats, then a steady walk.
    func testTheRepeatWaitsThenWalks() {
        XCTAssertEqual(KeyRepeat.initialDelay, 0.4)
        XCTAssertEqual(KeyRepeat.interval, 0.08)
    }

    func testAHeldKeyRepeatsAfterTheDelayAndStopsWhenReleased() {
        let repeater = KeyRepeater()
        var fires = 0
        repeater.start(usage: .keyboardDownArrow) { fires += 1 }

        let early = expectation(description: "before the delay")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { early.fulfill() }
        wait(for: [early], timeout: 2)
        XCTAssertEqual(fires, 0, "A tap shorter than the delay doesn't repeat")

        let held = expectation(description: "held")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { held.fulfill() }
        wait(for: [held], timeout: 2)
        XCTAssertGreaterThanOrEqual(fires, 2, "Held past the delay, it walks")

        // Letting go of a different key leaves this one repeating.
        repeater.stop(usage: .keyboardUpArrow)
        XCTAssertTrue(repeater.isRepeating)
        repeater.stop(usage: .keyboardDownArrow)
        XCTAssertFalse(repeater.isRepeating)
        let stopped = fires
        let after = expectation(description: "released")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { after.fulfill() }
        wait(for: [after], timeout: 2)
        XCTAssertEqual(fires, stopped, "Released, it stops")
    }

    // MARK: The cursor

    func testArrowsStopAtTheEdgesRatherThanWrapping() {
        studio.selectedTrack = 0
        studio.selectedStep = 0
        studio.moveCursor(track: -1, step: -1)
        XCTAssertEqual(studio.selectedTrack, 0)
        XCTAssertEqual(studio.selectedStep, 0)

        studio.selectedTrack = studio.song.tracks.count - 1
        studio.selectedStep = studio.patternLength - 1
        studio.moveCursor(track: 1, step: 1)
        XCTAssertEqual(studio.selectedTrack, studio.song.tracks.count - 1)
        XCTAssertEqual(studio.selectedStep, studio.patternLength - 1)
    }

    /// Typing wraps where the arrows don't: filling a pattern in runs off the
    /// end of it, and stopping dead on the last step means reaching for the
    /// mouse to carry on.
    func testTypingAdvancesTheCursorAndWrapsAtTheEndOfThePattern() {
        studio.selectedStep = 0
        studio.typeNote(60)
        XCTAssertEqual(studio.selectedStep, 1)

        studio.selectedStep = studio.patternLength - 1
        studio.typeNote(62)
        XCTAssertEqual(studio.selectedStep, 0, "The next note goes at the top again")
    }

    func testTypingWritesTheNoteAndPointsTheOnScreenKeyboardAtIt() {
        studio.selectedTrack = 1
        studio.selectedStep = 4
        studio.typeNote(67)
        XCTAssertEqual(studio.note(track: 1, step: 4), 67)
        XCTAssertEqual(studio.selectedNote, 67,
                       "The note row and the on-screen keys are one selection")
    }

    func testDeleteEmptiesTheCellAndCarriesOnDownTheTrack() {
        studio.selectedStep = 2
        studio.typeNote(60)
        studio.selectedStep = 2
        studio.clearAtCursor()
        XCTAssertEqual(studio.note(track: 0, step: 2), Chip.emptyNote)
        XCTAssertEqual(studio.selectedStep, 3)
    }

    func testTypingIsUndoable() {
        studio.selectedStep = 0
        studio.typeNote(60)
        XCTAssertTrue(studio.canUndo)
        studio.undo()
        XCTAssertEqual(studio.note(track: 0, step: 0), Chip.emptyNote)
    }

    /// The pattern the cursor is in can be shortened out from under it, from
    /// the STEPS stepper or by opening another song. Writing at a cursor past
    /// the end would be a note nobody can see, or an index nobody can hold.
    func testAShortenedPatternPullsTheCursorBackInside() {
        studio.setPatternLength(64)
        studio.selectedStep = 60
        studio.setPatternLength(16)
        studio.typeNote(60)
        XCTAssertLessThan(studio.selectedStep, studio.patternLength)
        XCTAssertEqual(studio.note(track: 0, step: 15), 60,
                       "The note lands on the last step that still exists")
    }

    /// The correction above must not wait for the next keystroke: otherwise
    /// the cursor ring vanishes off the shortened grid the instant the STEPS
    /// stepper is used, and only reappears (somewhere the user didn't ask for)
    /// on the next key.
    func testShorteningThePatternPullsTheCursorBackInsideImmediately() {
        studio.setPatternLength(64)
        studio.selectedStep = 60
        studio.setPatternLength(16)
        XCTAssertLessThan(studio.selectedStep, studio.patternLength)
    }

    func testADeletedTrackPullsTheCursorBackInside() {
        studio.selectedTrack = studio.song.tracks.count - 1
        studio.removeTrack(at: studio.song.tracks.count - 1)
        studio.typeNote(60)
        XCTAssertLessThan(studio.selectedTrack, studio.song.tracks.count)
    }

    // MARK: The cursor's visibility

    /// The grid draws no cursor until a key has moved it: on a touch-only iPad
    /// nothing does, and a ringed cell would read as a selection nobody made.
    func testTheCursorStaysHiddenUntilAKeyIsPressed() {
        XCTAssertFalse(studio.hardwareKeyboardInUse)
        studio.placeCursor(track: 2, step: 5)
        XCTAssertEqual(studio.selectedStep, 0, "A tap alone doesn't move a hidden cursor")

        studio.moveCursor(step: 1)
        XCTAssertTrue(studio.hardwareKeyboardInUse)
        studio.placeCursor(track: 2, step: 5)
        XCTAssertEqual(studio.selectedTrack, 2)
        XCTAssertEqual(studio.selectedStep, 5,
                       "Once it's visible, taps and arrows agree on where it is")
    }

    /// Left and Right ask the grid to follow the cursor sideways, each press
    /// its own request: on an iPhone with eight tracks the cursor otherwise
    /// walks off screen and Return writes into a column nobody can see.
    func testLeftAndRightAskTheGridToShowTheCursorColumn() {
        let start = studio.revealRequest.generation

        studio.apply(.move(track: 1, step: 0))
        XCTAssertEqual(studio.revealRequest, .init(generation: start + 1, reason: .cursor))
        studio.apply(.move(track: -1, step: 0))
        XCTAssertEqual(studio.revealRequest, .init(generation: start + 2, reason: .cursor))
    }

    /// Up and Down scroll the rows, not the columns, and a tap selects
    /// whatever it lands on without the grid sliding out from under it.
    func testUpDownAndTapsRequestNoReveal() {
        let start = studio.revealRequest

        studio.apply(.move(track: 0, step: 1))
        studio.apply(.move(track: 0, step: -1))
        studio.placeCursor(track: 2, step: 3)
        studio.selectedTrack = 1

        XCTAssertEqual(studio.revealRequest, start)
    }

    // MARK: Octave

    func testTheOctaveIsSharedAndStaysInTheKeyboardsRange() {
        studio.octave = 5
        studio.shiftOctave(1)
        XCTAssertEqual(studio.octave, 6)

        studio.octave = 8
        studio.shiftOctave(1)
        XCTAssertEqual(studio.octave, 8, "Same ceiling the on-screen buttons have")

        studio.octave = 0
        studio.shiftOctave(-1)
        XCTAssertEqual(studio.octave, 0)
    }

    // MARK: Note off

    /// Return types whatever the on-screen keyboard holds, so it can only
    /// enter a note off once one is already armed. Backslash arms it — the key
    /// trackers have used for a cut for as long as there have been trackers.
    func testBackslashArmsAndDisarmsNoteOff() {
        let action = KeyAction.forKey(usage: .keyboardBackslash,
                                      characters: "\\",
                                      modifiers: [],
                                      octave: 5)
        XCTAssertEqual(action, .toggleNoteOff)

        studio.selectedNote = 62
        studio.apply(.toggleNoteOff)
        XCTAssertEqual(studio.selectedNote, Chip.noteOff)
        studio.apply(.toggleNoteOff)
        XCTAssertEqual(studio.selectedNote, 62)
    }

    /// Backslash is a printing character, so the letter-row lookup must not
    /// get a chance to claim it first.
    func testBackslashIsNotReadAsANote() {
        XCTAssertNil(NoteKeys.note(for: "\\", octave: 5))
    }
}
