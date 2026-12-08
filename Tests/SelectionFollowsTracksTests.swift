import XCTest
@testable import Chiptune

/// The selected cells stay on the tracks the person selected when tracks are
/// moved, duplicated, added, removed or the change is undone.
@MainActor
final class SelectionFollowsTracksTests: XCTestCase {

    private var temp: TempStore!
    private var studio: Studio!

    override func setUp() {
        super.setUp()
        temp = makeTempStore()
        studio = Studio(store: temp.store, autosaveEnabled: false)
        studio.open(Song(name: "Follow"))
        studio.undoCoalescingWindow = 0
        // Four tracks: ids tell them apart.
        while studio.song.tracks.count < 4 { studio.addTrack(kind: .pulse1) }
        studio.clearSelection()
    }

    override func tearDown() {
        studio.invalidateTimers()
        studio = nil
        temp = nil
        super.tearDown()
    }

    private func select(tracks: ClosedRange<Int>, steps: ClosedRange<Int> = 5...7) {
        studio.select(from: CellPosition(track: tracks.lowerBound, step: steps.lowerBound),
                      to: CellPosition(track: tracks.upperBound, step: steps.upperBound))
    }

    private func selectedIDs() throws -> [UUID]? {
        guard let range = studio.selection else { return nil }
        return range.tracks.map { studio.song.tracks[$0].id }
    }

    func testMovingAnOutsideTrackAcrossTheSelectionKeepsItOnItsTracks() throws {
        let ids = studio.song.tracks.map(\.id)
        select(tracks: 1...2)                       // tracks B, C
        studio.moveTrack(from: 3, to: 0)            // D jumps to the front
        XCTAssertEqual(try selectedIDs(), [ids[1], ids[2]])
        XCTAssertEqual(studio.selection?.steps, 5...7)
    }

    func testMovingASelectedPairTogetherFollowsWhenTheMoveKeepsThemAdjacent() throws {
        let ids = studio.song.tracks.map(\.id)
        select(tracks: 0...1)
        studio.moveTrack(from: 2, to: 0)            // C before A: C, A, B
        XCTAssertEqual(try selectedIDs(), [ids[0], ids[1]])
    }

    func testMovingATrackIntoTheMiddleOfTheSelectionClearsIt() {
        select(tracks: 0...1)
        studio.moveTrack(from: 3, to: 1)            // A, D, B: A and B split
        XCTAssertNil(studio.selection)
    }

    func testUndoAndRedoOfAReorderKeepTheSelectionOnItsTracks() throws {
        let ids = studio.song.tracks.map(\.id)
        select(tracks: 1...2)
        studio.moveTrack(from: 3, to: 0)
        studio.undo()
        XCTAssertEqual(try selectedIDs(), [ids[1], ids[2]])
        studio.redo()
        XCTAssertEqual(try selectedIDs(), [ids[1], ids[2]])
    }

    func testDuplicatingATrackBeforeTheSelectionKeepsIt() throws {
        let ids = studio.song.tracks.map(\.id)
        select(tracks: 1...2)
        studio.duplicateTrack(at: 0)
        XCTAssertEqual(try selectedIDs(), [ids[1], ids[2]])
    }

    func testDuplicatingATrackInsideTheSelectionClearsIt() {
        select(tracks: 1...2)
        studio.duplicateTrack(at: 1)                // copy lands between B and C
        XCTAssertNil(studio.selection)
    }

    func testRemovingATrackBeforeTheSelectionKeepsIt() throws {
        let ids = studio.song.tracks.map(\.id)
        select(tracks: 2...3)
        studio.removeTrack(at: 0)
        XCTAssertEqual(try selectedIDs(), [ids[2], ids[3]])
    }

    func testRemovingATrackAtTheEdgeOfTheSelectionShrinksIt() throws {
        let ids = studio.song.tracks.map(\.id)
        select(tracks: 1...2)
        studio.removeTrack(at: 1)
        XCTAssertEqual(try selectedIDs(), [ids[2]])
    }

    func testRemovingTheOnlySelectedTrackClearsIt() {
        select(tracks: 1...1)
        studio.removeTrack(at: 1)
        XCTAssertNil(studio.selection)
    }

    func testAddingATrackKeepsTheSelection() throws {
        let ids = studio.song.tracks.map(\.id)
        select(tracks: 1...2)
        studio.addTrack(kind: .triangle)
        XCTAssertEqual(try selectedIDs(), [ids[1], ids[2]])
    }

    func testTransposeAfterAReorderChangesTheSelectedTracksNotes() throws {
        for t in 0..<4 { studio.song.patterns[0].rows[t][5] = Int8(60 + t) }
        let ids = studio.song.tracks.map(\.id)
        select(tracks: 1...2, steps: 5...5)
        studio.moveTrack(from: 3, to: 0)
        studio.transposeSelection(by: 1)
        for (i, id) in ids.enumerated() {
            let col = try XCTUnwrap(studio.song.tracks.firstIndex { $0.id == id })
            let expected = Int8(60 + i + ((i == 1 || i == 2) ? 1 : 0))
            XCTAssertEqual(studio.song.patterns[0].rows[col][5], expected, "track \(i)")
        }
    }
}
