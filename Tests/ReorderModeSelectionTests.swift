import XCTest
@testable import Chiptune

/// The selection through a whole reorder session, driven through the same
/// Studio calls the grid makes: the header long-press calls
/// `beginReorderingTracks`, each header arrow (and each drag drop) one
/// `moveTrack`, Done (or a tap on the dimmed cells) `endReorderingTracks`.
///
/// Moving a track several slots with the arrows passes through orders where
/// the selected tracks are split by it; that in-between order must not lose
/// the selection when the session ends with them side by side again.
@MainActor
final class ReorderModeSelectionTests: XCTestCase {

    private var temp: TempStore!
    private var studio: Studio!
    private var ids: [UUID] = []

    override func setUp() {
        super.setUp()
        temp = makeTempStore()
        studio = Studio(store: temp.store, autosaveEnabled: false)
        studio.open(Song(name: "Reorder selection"))
        studio.undoCoalescingWindow = 0
        // PU1, PU2, TRI, NOI as in the starter layout.
        while studio.song.tracks.count < 4 { studio.addTrack(kind: .pulse1) }
        ids = studio.song.tracks.map(\.id)
        studio.hardwareKeyboardInUse = true
        // A note on PU1 and PU2 inside the selection, for the transpose check.
        studio.selectedTrack = 0; studio.selectedStep = 5; studio.typeNote(60)
        studio.selectedTrack = 1; studio.selectedStep = 5; studio.typeNote(64)
        // PU1-PU2, steps 5-7, made with the keys: cursor then Shift+arrows.
        studio.selectedTrack = 0; studio.selectedStep = 5
        studio.clearSelection()
        studio.extendSelection(track: 1, step: 0)
        studio.extendSelection(track: 0, step: 2)
    }

    override func tearDown() {
        studio.invalidateTimers()
        studio = nil
        temp = nil
        super.tearDown()
    }

    private func selectedIDs() -> [UUID]? {
        guard let range = studio.selection else { return nil }
        return range.tracks.compactMap { studio.song.tracks[safe: $0]?.id }
    }

    private func note(_ id: UUID, step: Int) throws -> Int8 {
        let track = try XCTUnwrap(studio.song.tracks.firstIndex { $0.id == id })
        return studio.note(track: track, step: step)
    }

    func testFixtureSelectsPU1AndPU2() {
        XCTAssertEqual(selectedIDs(), [ids[0], ids[1]])
        XCTAssertEqual(studio.selection?.steps, 5...7)
    }

    /// The verifier's case: NOI to the front with its left arrow three
    /// times. The middle step (PU1 NOI PU2 TRI) splits the pair.
    func testArrowMovesPassingThroughTheSelectionKeepItWhenItEndsAdjacent() throws {
        studio.beginReorderingTracks()
        studio.moveTrack(from: 3, to: 2)
        studio.moveTrack(from: 2, to: 1)
        studio.moveTrack(from: 1, to: 0)
        studio.endReorderingTracks()

        XCTAssertEqual(studio.song.tracks.map(\.id), [ids[3], ids[0], ids[1], ids[2]])
        XCTAssertEqual(selectedIDs(), [ids[0], ids[1]])
        XCTAssertEqual(studio.selection?.steps, 5...7)

        // Option+Up acts on PU1 and PU2, not the cursor cell alone.
        studio.transposeSelection(by: 1)
        XCTAssertEqual(try note(ids[0], step: 5), 61)
        XCTAssertEqual(try note(ids[1], step: 5), 65)
    }

    func testUndoAndRedoOfTheArrowMovesKeepTheSelectionOnItsTracks() throws {
        studio.beginReorderingTracks()
        studio.moveTrack(from: 3, to: 2)
        studio.moveTrack(from: 2, to: 1)
        studio.moveTrack(from: 1, to: 0)
        studio.endReorderingTracks()

        studio.undo(); studio.undo(); studio.undo()
        XCTAssertEqual(studio.song.tracks.map(\.id), ids)
        XCTAssertEqual(selectedIDs(), [ids[0], ids[1]])
        XCTAssertEqual(studio.selection?.steps, 5...7)

        studio.redo(); studio.redo(); studio.redo()
        XCTAssertEqual(studio.song.tracks.map(\.id), [ids[3], ids[0], ids[1], ids[2]])
        XCTAssertEqual(selectedIDs(), [ids[0], ids[1]])
    }

    /// One drag drop is one `moveTrack` straight to the final slot.
    func testDragDropToTheFrontKeepsTheSelection() {
        studio.beginReorderingTracks()
        studio.moveTrack(from: 3, to: 0)
        studio.endReorderingTracks()
        XCTAssertEqual(selectedIDs(), [ids[0], ids[1]])
        XCTAssertEqual(studio.selection?.steps, 5...7)
    }

    /// Moving TRI between the pair and back within one session ends adjacent.
    func testSplitThenRejoinedWithinTheSessionKeepsTheSelection() {
        studio.beginReorderingTracks()
        studio.moveTrack(from: 2, to: 1)
        studio.moveTrack(from: 1, to: 2)
        studio.endReorderingTracks()
        XCTAssertEqual(selectedIDs(), [ids[0], ids[1]])
    }

    /// The original repro: TRI dragged between PU1 and PU2, then Done. The
    /// pair is split when the mode ends, so the selection goes, and Undo of
    /// that move does not bring it back.
    func testSelectionSplitWhenTheModeEndsIsCleared() {
        studio.beginReorderingTracks()
        studio.moveTrack(from: 2, to: 1)
        studio.endReorderingTracks()
        XCTAssertNil(studio.selection)
        XCTAssertNil(studio.selectionState)
        studio.undo()
        XCTAssertNil(studio.selection)
    }
}
