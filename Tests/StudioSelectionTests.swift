import XCTest
@testable import Chiptune

/// Selecting a rectangle of cells and acting on it: copy, cut, paste,
/// delete and transpose.
///
/// Each of those is either one undo step or, when it changes nothing, none
/// at all (a no-op that wiped Redo would cost the person the step they were
/// about to take back). And a selection is a rectangle in one pattern, so
/// whatever moves the grid to another pattern or song has to drop it rather
/// than leave it pointing at cells nobody chose.
@MainActor
final class StudioSelectionTests: XCTestCase {

    private var temp: TempStore!
    private var studio: Studio!
    private var pasteboard: FakeCellPasteboard!

    override func setUp() {
        super.setUp()
        temp = makeTempStore()
        studio = Studio(store: temp.store, autosaveEnabled: false)
        studio.open(Song(name: "Select"))
        studio.undoCoalescingWindow = 0
        pasteboard = FakeCellPasteboard()
        studio.pasteboard = pasteboard
    }

    override func tearDown() {
        studio.invalidateTimers()
        studio = nil
        pasteboard = nil
        temp = nil
        super.tearDown()
    }

    // MARK: Helpers

    private func at(_ track: Int, _ step: Int) -> CellPosition { CellPosition(track: track, step: step) }

    /// Puts the cursor on a cell the way a tap does once a keyboard is in use.
    private func cursor(track: Int, step: Int) {
        studio.hardwareKeyboardInUse = true
        studio.placeCursor(track: track, step: step)
    }

    /// Writes a few cells straight into the song, outside undo, so each test
    /// starts from content without a step to take back.
    private func seed() {
        studio.song.patterns[0].rows[0][0] = 60
        studio.song.patterns[0].rows[0][1] = Chip.noteOff
        studio.song.patterns[0].rows[1][0] = 64
        studio.song.patterns[0].rows[1][1] = 67
        studio.song.patterns[0].setEffect(.vibrato, track: 1, step: 1)
        studio.song.patterns[0].rows[3][1] = 40
    }

    private func notes(_ track: Int, _ steps: Range<Int>) -> [Int8] {
        steps.map { studio.note(track: track, step: $0) }
    }

    private func undoDepth() -> Int {
        var count = 0
        while studio.canUndo { studio.undo(); count += 1 }
        for _ in 0..<count { studio.redo() }
        return count
    }

    // MARK: Making a selection

    func testThereIsNoSelectionToStartWith() {
        XCTAssertNil(studio.selection)
    }

    func testSelectingFromAnchorToHead() {
        studio.select(from: at(2, 5), to: at(0, 3))
        XCTAssertEqual(studio.selection, CellRange(tracks: 0...2, steps: 3...5))
    }

    /// Shift+arrows start at the cursor and grow from there, and the cursor
    /// rides the moving corner so the grid can follow it.
    func testExtendingStartsAtTheCursor() {
        cursor(track: 1, step: 2)
        studio.extendSelection(track: 0, step: 1)
        XCTAssertEqual(studio.selection, CellRange(tracks: 1...1, steps: 2...3))
        studio.extendSelection(track: 1, step: 1)
        XCTAssertEqual(studio.selection, CellRange(tracks: 1...2, steps: 2...4))
        XCTAssertEqual(studio.selectedTrack, 2)
        XCTAssertEqual(studio.selectedStep, 4)
        // Back past the anchor flips the rectangle rather than shrinking to nothing.
        studio.extendSelection(track: -2, step: -3)
        XCTAssertEqual(studio.selection, CellRange(tracks: 0...1, steps: 1...2))
    }

    func testExtendingStopsAtTheEdges() {
        cursor(track: 3, step: 15)
        studio.extendSelection(track: 1, step: 1)
        XCTAssertEqual(studio.selection, CellRange(tracks: 3...3, steps: 15...15))
    }

    /// Shift-click: from the anchor already set, or from the cursor.
    func testExtendingToACell() {
        cursor(track: 0, step: 0)
        studio.extendSelection(to: at(2, 3))
        XCTAssertEqual(studio.selection, CellRange(tracks: 0...2, steps: 0...3))
        studio.extendSelection(to: at(1, 1))
        XCTAssertEqual(studio.selection, CellRange(tracks: 0...1, steps: 0...1))
    }

    /// ⌘A covers every track and every step of the pattern on screen.
    func testSelectAllCoversThePattern() {
        studio.setPatternLength(24)
        studio.selectAll()
        XCTAssertEqual(studio.selection, CellRange(tracks: 0...3, steps: 0...23))
    }

    func testClearSelection() {
        studio.selectAll()
        studio.clearSelection()
        XCTAssertNil(studio.selection)
    }

    func testShorteningThePatternClipsTheSelection() {
        studio.setPatternLength(24)
        studio.select(from: at(0, 4), to: at(1, 20))
        studio.setPatternLength(16)
        XCTAssertEqual(studio.selection, CellRange(tracks: 0...1, steps: 4...15))
    }

    func testChangingPatternClearsTheSelection() {
        studio.addPattern()
        studio.selectPattern(0)
        studio.selectAll()
        studio.selectPattern(1)
        XCTAssertNil(studio.selection)
        studio.selectPattern(0)
        XCTAssertNil(studio.selection, "not remembered for when you come back")
    }

    func testOpeningAnotherSongClearsTheSelection() {
        studio.selectAll()
        studio.open(Song(name: "Other"))
        XCTAssertNil(studio.selection)
    }

    /// The selection is the editor's, not the song's: nothing about it is
    /// saved, so a song with one selected saves the same as without.
    func testTheSelectionIsNotSaved() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let before = try encoder.encode(studio.song)
        studio.selectAll()
        XCTAssertNotNil(studio.selection)
        XCTAssertEqual(try encoder.encode(studio.song), before)
    }

    // MARK: Copy

    func testCopyPutsTheBlockOnThePasteboardAndLeavesTheSongAlone() {
        seed()
        let song = studio.song
        studio.select(from: at(0, 0), to: at(1, 1))
        studio.copySelection()
        XCTAssertEqual(studio.song, song)
        XCTAssertFalse(studio.canUndo, "copying is not an edit")
        let block = pasteboard.read()
        XCTAssertEqual(block?.width, 2)
        XCTAssertEqual(block?.height, 2)
        XCTAssertEqual(block?.note(track: 0, step: 1), Chip.noteOff)
        XCTAssertEqual(block?.note(track: 1, step: 1), 67)
        XCTAssertEqual(block?.effect(track: 1, step: 1), .vibrato)
        XCTAssertEqual(pasteboard.text, "C4\tE4\nOFF\tG4~")
    }

    /// With nothing selected, the cell under the cursor is the selection, as
    /// in a spreadsheet.
    func testCopyWithNoSelectionTakesTheCursorCell() {
        seed()
        cursor(track: 1, step: 0)
        studio.copySelection()
        XCTAssertEqual(pasteboard.read(), CellBlock(notes: [[64]], effects: nil))
    }

    /// Until a hardware key is pressed the grid draws no cursor, so with
    /// nothing selected there is no cell the person can see to act on. Cut,
    /// Copy and Paste then do nothing, and the Edit menu offers none of them.
    func testWithNoVisibleCursorAndNoSelectionClipboardCommandsDoNothing() {
        seed()
        studio.hardwareKeyboardInUse = false
        pasteboard.write(CellBlock(notes: [[72]], effects: nil)!)
        studio.cutSelection()
        studio.paste()
        XCTAssertEqual(notes(0, 0..<2), [60, Chip.noteOff])
        XCTAssertEqual(undoDepth(), 0)
        XCTAssertEqual(pasteboard.read(), CellBlock(notes: [[72]], effects: nil), "copy didn't overwrite it")
        XCTAssertFalse(CellEditCommand.cut.isAvailable(in: studio))
        XCTAssertFalse(CellEditCommand.copy.isAvailable(in: studio))
        XCTAssertFalse(CellEditCommand.paste.isAvailable(in: studio))
        XCTAssertTrue(CellEditCommand.selectAll.isAvailable(in: studio))
    }

    /// A selection is visible whether or not a key has been pressed.
    func testASelectionIsActedOnWithoutAKeyPress() {
        seed()
        studio.hardwareKeyboardInUse = false
        studio.selectAll()
        XCTAssertTrue(CellEditCommand.copy.isAvailable(in: studio))
        studio.copySelection()
        XCTAssertEqual(pasteboard.read()?.width, studio.song.tracks.count)
    }

    // MARK: Cut and delete

    func testCutCopiesThenEmptiesTheRangeAsOneUndoStep() {
        seed()
        let song = studio.song
        studio.select(from: at(0, 0), to: at(1, 1))
        studio.cutSelection()
        XCTAssertEqual(pasteboard.read()?.note(track: 1, step: 0), 64)
        XCTAssertEqual(notes(0, 0..<2), [Chip.emptyNote, Chip.emptyNote])
        XCTAssertEqual(notes(1, 0..<2), [Chip.emptyNote, Chip.emptyNote])
        XCTAssertEqual(studio.effect(track: 1, step: 1), .none, "the effect goes with its note")
        XCTAssertEqual(studio.note(track: 3, step: 1), 40, "outside the range is untouched")
        XCTAssertEqual(undoDepth(), 1)
        studio.undo()
        XCTAssertEqual(studio.song, song)
    }

    func testDeleteEmptiesTheRangeAsOneUndoStep() {
        seed()
        studio.selectAll()
        studio.deleteSelection()
        XCTAssertFalse(studio.song.patterns[0].hasNotes)
        XCTAssertFalse(studio.song.patterns[0].hasEffects)
        XCTAssertEqual(undoDepth(), 1)
    }

    /// Cutting or deleting cells that are already empty is not an edit. Cut
    /// still copies: the block of rests is what was asked for.
    func testDeletingEmptyCellsKeepsRedo() {
        armRedo()
        studio.select(from: at(0, 4), to: at(2, 8))
        studio.deleteSelection()
        XCTAssertTrue(studio.canRedo)
        studio.cutSelection()
        XCTAssertTrue(studio.canRedo)
        XCTAssertEqual(pasteboard.read()?.width, 3)
    }

    // MARK: Paste

    func testPasteWritesTheBlockAtTheCursor() {
        pasteboard.write(CellBlock(notes: [[60, Chip.noteOff], [64, 67]],
                                   effects: [[0, 0], [0, NoteEffect.glide.rawValue]])!)
        cursor(track: 1, step: 4)
        studio.paste()
        XCTAssertEqual(notes(1, 4..<6), [60, Chip.noteOff])
        XCTAssertEqual(notes(2, 4..<6), [64, 67])
        XCTAssertEqual(studio.effect(track: 2, step: 5), .glide)
        XCTAssertEqual(undoDepth(), 1)
        XCTAssertEqual(studio.selection, CellRange(tracks: 1...2, steps: 4...5),
                       "what was pasted is selected, ready to transpose or copy on")
    }

    /// A selection says where the paste goes: its top-left corner.
    func testPasteGoesToTheSelectionsTopLeft() {
        pasteboard.write(CellBlock(notes: [[72]], effects: nil)!)
        cursor(track: 0, step: 0)
        studio.select(from: at(3, 9), to: at(2, 7))
        studio.paste()
        XCTAssertEqual(studio.note(track: 2, step: 7), 72)
        XCTAssertEqual(studio.note(track: 0, step: 0), Chip.emptyNote)
    }

    /// Whatever hangs past the last track or the last step is dropped.
    func testPasteClipsAtTheEdges() {
        let column = Array(repeating: Int8(50), count: 6)
        pasteboard.write(CellBlock(notes: [column, column, column], effects: nil)!)
        cursor(track: 2, step: 12)
        studio.paste()
        XCTAssertEqual(notes(2, 12..<16), [50, 50, 50, 50])
        XCTAssertEqual(notes(3, 12..<16), [50, 50, 50, 50])
        XCTAssertEqual(studio.song.patterns[0].rows[2][16], Chip.emptyNote,
                       "nothing written past the pattern's length")
        XCTAssertEqual(studio.selection, CellRange(tracks: 2...3, steps: 12...15))
    }

    /// Empty cells in the block are part of it: pasting a rest over a note
    /// clears the note, as a block paste in a tracker does.
    func testPasteOverwritesWithRests() {
        seed()
        pasteboard.write(CellBlock(notes: [[Chip.emptyNote]], effects: nil)!)
        cursor(track: 0, step: 0)
        studio.paste()
        XCTAssertEqual(studio.note(track: 0, step: 0), Chip.emptyNote)
    }

    func testPastingWhatIsAlreadyThereKeepsRedo() {
        armRedo()
        pasteboard.write(CellBlock(notes: [[Chip.emptyNote, Chip.emptyNote]], effects: nil)!)
        studio.paste()
        XCTAssertTrue(studio.canRedo)
    }

    func testPastingNothingDoesNothing() {
        armRedo()
        pasteboard.text = "just words"
        studio.paste()
        XCTAssertTrue(studio.canRedo)
        XCTAssertFalse(studio.song.patterns[0].hasNotes)
    }

    func testCopyThenPasteIntoAnotherPattern() {
        seed()
        studio.select(from: at(0, 0), to: at(1, 1))
        studio.copySelection()
        let b = try! XCTUnwrap(studio.addPattern())
        studio.selectPattern(b)
        cursor(track: 0, step: 8)
        studio.paste()
        XCTAssertEqual(studio.song.patterns[b].rows[1][9], 67)
        XCTAssertEqual(studio.song.patterns[b].effect(track: 1, step: 9), .vibrato)
        XCTAssertEqual(studio.song.patterns[0].rows[1][9], Chip.emptyNote)
    }

    /// Edits reach the audio core as they land, as `setNote`'s do, so a
    /// paste is heard on the next pass without restarting playback. The core
    /// reads back effects, which travel the same path as notes.
    func testPasteAndCutReachTheAudioCore() {
        pasteboard.write(CellBlock(notes: [[60, 62]],
                                   effects: [[0, NoteEffect.glide.rawValue]])!)
        cursor(track: 1, step: 3)
        studio.paste()
        XCTAssertEqual(studio.engine.core.effect(pattern: 0, track: 1, step: 4), .glide)
        studio.cutSelection()
        XCTAssertEqual(studio.engine.core.effect(pattern: 0, track: 1, step: 4), NoteEffect.none)
    }

    // MARK: Transpose

    func testTransposeMovesNotesAndSkipsRestsAndNoteOffs() {
        seed()
        studio.selectAll()
        studio.transposeSelection(by: 2)
        XCTAssertEqual(notes(0, 0..<3), [62, Chip.noteOff, Chip.emptyNote])
        XCTAssertEqual(notes(1, 0..<2), [66, 69])
        XCTAssertEqual(studio.effect(track: 1, step: 1), .vibrato, "effects stay on their notes")
        XCTAssertEqual(undoDepth(), 1)
    }

    /// The noise channel's notes are pitches to the sequencer like any other,
    /// so they move the same way.
    func testTransposeMovesNoiseToo() {
        seed()
        studio.selectAll()
        studio.transposeSelection(by: -12)
        XCTAssertEqual(studio.note(track: 3, step: 1), 28)
    }

    /// A transpose that would push any note past MIDI 0-127 is refused whole:
    /// clipping each note on its own changed the gaps between them, so Up
    /// then Down didn't come back to where it started.
    func testTransposeIsRefusedWhenAnyNoteWouldLeaveMIDI() {
        studio.song.patterns[0].rows[0][0] = 126
        studio.song.patterns[0].rows[0][1] = 1
        studio.select(from: at(0, 0), to: at(0, 1))
        studio.transposeSelection(by: 12)
        XCTAssertEqual(notes(0, 0..<2), [126, 1], "126 + 12 is past the top, so nothing moves")
        studio.transposeSelection(by: -2)
        XCTAssertEqual(notes(0, 0..<2), [126, 1], "1 - 2 is past the bottom, so nothing moves")
        XCTAssertEqual(undoDepth(), 0, "a refused transpose records no undo step")
    }

    /// Right up to the limit is still a move.
    func testTransposeToExactlyTheLimitMoves() {
        studio.song.patterns[0].rows[0][0] = 126
        studio.song.patterns[0].rows[0][1] = 1
        studio.select(from: at(0, 0), to: at(0, 1))
        studio.transposeSelection(by: 1)
        XCTAssertEqual(notes(0, 0..<2), [127, 2])
        studio.transposeSelection(by: -2)
        XCTAssertEqual(notes(0, 0..<2), [125, 0])
    }

    /// A refused transpose keeps Redo, as an edit that changes nothing does.
    func testARefusedTransposeKeepsRedo() {
        armRedo()
        studio.song.patterns[0].rows[0][0] = 127
        studio.song.patterns[0].rows[0][1] = 60
        studio.select(from: at(0, 0), to: at(0, 1))
        studio.transposeSelection(by: 1)
        XCTAssertTrue(studio.canRedo)
        XCTAssertEqual(notes(0, 0..<2), [127, 60], "60 stays put beside the pinned 127")
    }

    /// The cell under the cursor follows the same rule.
    func testASingleCellAtTheLimitIsNotTransposed() {
        studio.song.patterns[0].rows[1][3] = 0
        cursor(track: 1, step: 3)
        studio.transposeSelection(by: -1)
        XCTAssertEqual(studio.note(track: 1, step: 3), 0)
        XCTAssertEqual(undoDepth(), 0)
        studio.transposeSelection(by: 1)
        XCTAssertEqual(studio.note(track: 1, step: 3), 1)
    }

    /// Nothing to move, or everything already pinned at the limit: no step.
    func testTransposeThatChangesNothingKeepsRedo() {
        armRedo()
        studio.selectAll()
        studio.transposeSelection(by: 1)
        XCTAssertTrue(studio.canRedo, "an empty pattern")
        studio.song.patterns[0].rows[0][0] = 127
        studio.transposeSelection(by: 1)
        XCTAssertTrue(studio.canRedo, "already at the top")
    }

    func testEachTransposeIsItsOwnUndoStep() {
        seed()
        studio.selectAll()
        studio.transposeSelection(by: 1)
        studio.transposeSelection(by: 1)
        XCTAssertEqual(undoDepth(), 2)
        studio.undo()
        XCTAssertEqual(studio.note(track: 0, step: 0), 61)
    }

    // MARK: Undo and the selection

    func testUndoKeepsASelectionThatStillFits() {
        seed()
        studio.select(from: at(0, 0), to: at(1, 1))
        studio.transposeSelection(by: 1)
        studio.undo()
        XCTAssertEqual(studio.selection, CellRange(tracks: 0...1, steps: 0...1))
    }

    /// Undoing a new track takes its column away; a selection reaching into
    /// it no longer fits and goes.
    func testUndoClearsASelectionThatNoLongerFits() {
        studio.addTrack(kind: .pulse1)
        studio.select(from: at(2, 0), to: at(4, 3))
        studio.undo()
        XCTAssertNil(studio.selection)
    }

    // MARK: The Edit commands

    /// Paste is dimmed until something is on the pasteboard; once a key has
    /// shown the cursor, the rest have its cell to work on.
    func testEditCommandAvailability() {
        cursor(track: 0, step: 0)
        XCTAssertTrue(CellEditCommand.copy.isAvailable(in: studio))
        XCTAssertTrue(CellEditCommand.cut.isAvailable(in: studio))
        XCTAssertTrue(CellEditCommand.selectAll.isAvailable(in: studio))
        XCTAssertFalse(CellEditCommand.paste.isAvailable(in: studio))
        pasteboard.text = "C4"
        XCTAssertTrue(CellEditCommand.paste.isAvailable(in: studio))
    }

    func testEditCommandsRunTheStudioOperations() {
        seed()
        CellEditCommand.selectAll.perform(on: studio)
        XCTAssertEqual(studio.selection, CellRange(tracks: 0...3, steps: 0...15))
        CellEditCommand.cut.perform(on: studio)
        XCTAssertFalse(studio.song.patterns[0].hasNotes)
        CellEditCommand.paste.perform(on: studio)
        XCTAssertEqual(studio.note(track: 1, step: 1), 67)
        studio.clearSelection()
        cursor(track: 0, step: 0)
        CellEditCommand.copy.perform(on: studio)
        XCTAssertEqual(pasteboard.read(), CellBlock(notes: [[60]], effects: nil))
    }

    /// Arms Redo with an edit that has nothing to do with the grid, so a
    /// test can check an operation leaves it armed.
    private func armRedo() {
        studio.checkpoint()
        studio.song.tempo = 100
        studio.undo()
        XCTAssertTrue(studio.canRedo)
    }
}
