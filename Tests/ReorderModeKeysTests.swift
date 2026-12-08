import XCTest
@testable import Chiptune

/// In track reorder mode the grid's cells are dimmed and the selection outline
/// is hidden, so no hardware key may edit them: the person cannot see what
/// would change.
@MainActor
final class ReorderModeKeysTests: XCTestCase {

    private var temp: TempStore!
    private var studio: Studio!
    private var pasteboard: FakeCellPasteboard!

    override func setUp() {
        super.setUp()
        temp = makeTempStore()
        studio = Studio(store: temp.store, autosaveEnabled: false)
        studio.open(Song(name: "Reorder"))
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

    private func at(_ track: Int, _ step: Int) -> CellPosition { CellPosition(track: track, step: step) }

    private func selectWithNotes() throws {
        studio.hardwareKeyboardInUse = true
        studio.select(from: at(0, 0), to: at(1, 3))
        studio.typeNote(60)
        studio.select(from: at(0, 0), to: at(1, 3))
        _ = try XCTUnwrap(studio.selection, "fixture needs a selection")
    }

    func testEditingKeysAreNotClaimedInReorderMode() throws {
        try selectWithNotes()
        studio.beginReorderingTracks()
        let blocked: [KeyAction] = [.transpose(1), .transpose(-12), .clear, .type(60), .typeSelected,
                                    .toggleNoteOff, .extendSelection(track: 0, step: 1), .clearSelection]
        for action in blocked {
            XCTAssertFalse(studio.claims(action), "\(action) must not act while reordering")
        }
        for action in [KeyAction.togglePlay, .move(track: 0, step: 1), .octave(1), .dismiss] {
            XCTAssertTrue(studio.claims(action), "\(action) stays available")
        }
    }

    func testKeysClaimedAgainAfterReorderModeEnds() throws {
        try selectWithNotes()
        studio.beginReorderingTracks()
        studio.endReorderingTracks()
        XCTAssertTrue(studio.claims(.transpose(1)))
        XCTAssertTrue(studio.claims(.clear))
    }

    func testBlockEditsDoNothingInReorderMode() throws {
        try selectWithNotes()
        let before = studio.song
        studio.beginReorderingTracks()
        studio.transposeSelection(by: 1)
        studio.deleteSelection()
        studio.cutSelection()
        studio.paste()
        XCTAssertEqual(studio.song, before, "cells unchanged")
        XCTAssertNil(pasteboard.data, "Cut copied nothing")
        for command in CellEditCommand.allCases {
            XCTAssertFalse(command.isAvailable(in: studio), "\(command) menu item is off while reordering")
        }
    }
}
