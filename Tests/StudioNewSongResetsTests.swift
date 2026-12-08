import XCTest
@testable import Chiptune

/// Every path that replaces the open song leaves the transport on PATT and
/// the per-song editor modes off.
@MainActor
final class StudioNewSongResetsTests: XCTestCase {

    private var temp: TempStore!
    private var studio: Studio!

    override func setUp() {
        super.setUp()
        temp = makeTempStore()
        studio = Studio(store: temp.store, autosaveEnabled: false)
    }

    override func tearDown() {
        studio.invalidateTimers()
        studio = nil
        temp = nil
        super.tearDown()
    }

    private func armModes() {
        studio.songMode = true
        studio.beginReorderingTracks()
        XCTAssertTrue(studio.reorderingTracks, "precondition")
        studio.setEditingArrangement(true)
    }

    private func assertReset(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(studio.songMode, "\(label): songMode", file: file, line: line)
        XCTAssertFalse(studio.reorderingTracks, "\(label): reorderingTracks", file: file, line: line)
        XCTAssertFalse(studio.editingArrangement, "\(label): editingArrangement", file: file, line: line)
        XCTAssertEqual(studio.selectedPattern, 0, "\(label): selectedPattern", file: file, line: line)
    }

    func testNewSongResetsTransportAndEditorModes() {
        armModes()
        studio.selectedPattern = 1
        studio.newSong()
        assertReset("newSong")
    }

    func testDuplicateSongResetsTransportAndEditorModes() {
        armModes()
        studio.duplicateSong()
        assertReset("duplicateSong")
    }

    func testImportResetsTransportAndEditorModes() {
        armModes()
        XCTAssertTrue(studio.importSong(decoded: Song(name: "Imported")))
        assertReset("import")
    }

    func testDeletingTheOpenSongResetsTransportAndEditorModes() {
        armModes()
        studio.delete(studio.song)
        assertReset("delete")
    }
}
