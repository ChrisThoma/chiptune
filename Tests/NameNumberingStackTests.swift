import XCTest
@testable import Chiptune

/// Numbers the app adds to a name continue rather than stack: a copy of
/// "X copy" is "X copy 2", not "X copy copy"; a copy of track "Lead 2" is
/// "Lead 3", not "Lead 2 2"; a re-import of "X (imported)" is
/// "X (imported 2)". Imports whose name (not only id) matches a library
/// song are numbered too, and the title box numbers a name another song
/// already has when editing ends. Names stay on one line on every entry
/// path, and the case-insensitive comparison folds case and normalizes the
/// same way Android's `NameNumbering.key` does.
@MainActor
final class NameNumberingStackTests: XCTestCase {

    private var temp: TempStore!
    private var studio: Studio!

    override func setUp() {
        super.setUp()
        temp = makeTempStore()
        studio = Studio(store: temp.store, autosaveEnabled: false, samples: .none)
    }

    override func tearDown() {
        studio.invalidateTimers()
        studio = nil
        temp = nil
        super.tearDown()
    }

    private var libraryNames: [String] { temp.store.loadAll().map(\.name) }

    // MARK: Song copies

    func testACopyOfACopyIsNumberedNotStacked() {
        XCTAssertEqual(NameNumbering.songCopy(of: "X copy", taken: ["X", "X copy"]), "X copy 2")
    }

    func testACopyOfANumberedCopyTakesTheNextFreeNumber() {
        XCTAssertEqual(NameNumbering.songCopy(of: "X copy 2", taken: ["X copy", "X copy 2", "X copy 3"]),
                       "X copy 4")
    }

    func testDuplicatingACopyInTheLibraryGivesCopy2() throws {
        let original = Song(name: "Tower Climb")
        temp.save(original)
        studio.duplicate(original)
        let copy = try XCTUnwrap(temp.store.loadAll().first { $0.name == "Tower Climb copy" })
        studio.duplicate(copy)
        XCTAssertTrue(libraryNames.contains("Tower Climb copy 2"), "got \(libraryNames)")
        XCTAssertFalse(libraryNames.contains { $0.contains("copy copy") }, "got \(libraryNames)")
    }

    func testACopyOfAFullLengthCopyKeepsItsSuffixAtTheCap() {
        let full = String(repeating: "j", count: Song.maxNameLength - 5) + " copy"
        let name = NameNumbering.songCopy(of: full, taken: [full])
        XCTAssertEqual(name, String(repeating: "j", count: Song.maxNameLength - 7) + " copy 2")
        XCTAssertEqual(name.count, Song.maxNameLength)
    }

    // MARK: Track copies

    func testACopyOfANumberedTrackTakesTheNextNumber() {
        XCTAssertEqual(NameNumbering.trackCopy(of: "Lead 2", taken: ["Lead", "Lead 2"]), "Lead 3")
    }

    func testACopyOfANumberedTrackSkipsTakenNumbers() {
        XCTAssertEqual(NameNumbering.trackCopy(of: "Lead 2", taken: ["Lead 2", "lead 3"]), "Lead 4")
    }

    func testDuplicatingTrackLead2GivesLead3() {
        studio.setTrackName("Lead 2", at: 0)
        studio.duplicateTrack(at: 0)
        XCTAssertEqual(studio.song.tracks[1].name, "Lead 3")
    }

    // MARK: Imports

    func testAReimportOfAnImportIsNumberedNotStacked() {
        XCTAssertEqual(NameNumbering.imported("X (imported)", taken: ["X", "X (imported)"]),
                       "X (imported 2)")
    }

    func testAnImportWhoseNameMatchesALibrarySongIsNumbered() {
        temp.save(Song(name: "Tower Climb"))
        XCTAssertTrue(studio.importSong(decoded: Song(name: "tower climb")))
        XCTAssertEqual(studio.song.name, "tower climb (imported)")
        XCTAssertEqual(libraryNames.filter { $0.lowercased().hasPrefix("tower climb") }.sorted(),
                       ["Tower Climb", "tower climb (imported)"])
    }

    func testANameCollisionKeepsTheImportsID() {
        let incoming = Song(name: "Tower Climb")
        let resolved = SongDocument.resolvingCollision(incoming, against: [UUID()],
                                                       takenNames: ["TOWER CLIMB"])
        XCTAssertEqual(resolved.id, incoming.id)
        XCTAssertEqual(resolved.name, "Tower Climb (imported)")
    }

    func testAnImportWithAFreshNameAndIDIsLeftAlone() {
        let incoming = Song(name: "Fresh")
        let resolved = SongDocument.resolvingCollision(incoming, against: [UUID()], takenNames: ["Other"])
        XCTAssertEqual(resolved.name, "Fresh")
        XCTAssertEqual(resolved.id, incoming.id)
    }

    // MARK: Title box (item 7)

    func testTitleBoxNumbersAnotherSongsName() {
        temp.save(Song(name: "Tower Climb"))
        studio.setSongName("Tower Climb")
        studio.normalizeSongName()
        XCTAssertEqual(studio.song.name, "Tower Climb 2")
        XCTAssertEqual(temp.store.load(id: studio.song.id)?.name, "Tower Climb 2")
    }

    func testTitleBoxNumbersAnotherSongsNameInAnyCase() {
        temp.save(Song(name: "Tower Climb"))
        temp.save(Song(name: "Tower Climb 2"))
        studio.setSongName("tower CLIMB")
        studio.normalizeSongName()
        XCTAssertEqual(studio.song.name, "tower CLIMB 3")
    }

    func testTitleBoxDoesNotNumberWhileTyping() {
        temp.save(Song(name: "Tower Climb"))
        studio.setSongName("Tower Climb")
        XCTAssertEqual(studio.song.name, "Tower Climb", "numbered on commit, not per keystroke")
    }

    func testTitleBoxMayChangeTheCaseOfItsOwnName() {
        studio.setSongName("Tower Climb")
        studio.normalizeSongName()
        XCTAssertEqual(temp.store.load(id: studio.song.id)?.name, "Tower Climb", "precondition: saved")
        studio.setSongName("tower climb")
        studio.normalizeSongName()
        XCTAssertEqual(studio.song.name, "tower climb")
    }

    /// Older builds could leave two songs sharing a name. Tapping into the
    /// title and out again changes nothing, so it must not rename either.
    func testEndingAnEditWithNoChangeLeavesAPreexistingDuplicateNameAlone() {
        studio.setSongName("Tower Climb")
        studio.normalizeSongName()
        temp.save(Song(name: "Tower Climb"))

        studio.normalizeSongName()
        XCTAssertEqual(studio.song.name, "Tower Climb", "focus in and out, nothing typed")

        studio.setSongName("Tower Clim")
        studio.setSongName("Tower Climb")
        studio.normalizeSongName()
        XCTAssertEqual(studio.song.name, "Tower Climb", "typed back to the name it started with")
        XCTAssertEqual(temp.store.load(id: studio.song.id)?.name, "Tower Climb")
    }

    func testTitleBoxNumberingKeepsTheCap() {
        let full = String(repeating: "k", count: Song.maxNameLength)
        temp.save(Song(name: full))
        studio.setSongName(full)
        studio.normalizeSongName()
        XCTAssertEqual(studio.song.name, String(repeating: "k", count: Song.maxNameLength - 2) + " 2")
    }

    func testOneUndoRestoresTheNameBeforeANumberedTitleEdit() {
        temp.save(Song(name: "Tower Climb"))
        studio.setSongName("Mine")
        studio.normalizeSongName()
        studio.setSongName("Tower Climb")
        studio.normalizeSongName()
        XCTAssertEqual(studio.song.name, "Tower Climb 2")
        studio.undo()
        XCTAssertEqual(studio.song.name, "Mine")
    }

    // MARK: One line on every entry path

    func testRenameFinalNameJoinsLinesWithASpace() {
        XCTAssertEqual(SongRename.finalName("Boss\nDoor"), "Boss Door")
        XCTAssertEqual(SongRename.finalName("  Boss \r\n Door\n"), "Boss Door")
    }

    func testRenameFromTheLibraryStoresOneLine() throws {
        let song = Song(name: "Old")
        temp.save(song)
        studio.rename(song, to: "Boss\nDoor")
        XCTAssertEqual(try XCTUnwrap(temp.store.load(id: song.id)).name, "Boss Door")
    }

    func testTitleBoxPasteWithANewlineBecomesASpaceAtOnce() {
        studio.setSongName("Boss\nDoor")
        XCTAssertEqual(studio.song.name, "Boss Door")
    }

    // MARK: One comparison on both platforms

    func testFinalSigmaMatchesMedialSigma() {
        XCTAssertTrue(NameNumbering.same("ΟΔΟΣ", "οδος"))
        XCTAssertEqual(NameNumbering.key("ΟΔΟΣ"), "οδοσ")
        XCTAssertEqual(NameNumbering.key("οδος"), "οδοσ")
    }

    func testDecomposedAndPrecomposedAccentsMatch() {
        XCTAssertTrue(NameNumbering.same("Cafe\u{301}", "CAF\u{C9}"))
        XCTAssertEqual(NameNumbering.key("Cafe\u{301}"), "caf\u{E9}")
    }

    func testSharpSFoldsToSS() {
        XCTAssertEqual(NameNumbering.key("Straße"), "strasse")
        XCTAssertTrue(NameNumbering.same("STRASSE", "straße"))
    }

    func testNumberingSkipsANameThatDiffersOnlyByNormalization() {
        XCTAssertEqual(NameNumbering.songCopy(of: "Cafe\u{301}", taken: ["CAF\u{C9} COPY"]),
                       "Cafe\u{301} copy 2")
    }

    func testRenameRefusesAnotherSongsNameInAnotherNormalization() {
        let other = Song(name: "Caf\u{E9}")
        XCTAssertFalse(SongRename.isAllowed("cafe\u{301}", renaming: UUID(),
                                            existing: [(other.id, other.name)]))
    }
}
