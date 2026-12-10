import XCTest
@testable import Chiptune

/// No two songs share a name, and no two tracks in a song do, when the app
/// makes the name itself. Duplicating or importing the same song again counts
/// up ("X copy", "X copy 2"; "X (imported)", "X (imported 2)"), skipping
/// numbers already taken, comparing names without regard to case, and holding
/// to the length caps so the number survives a reload.
@MainActor
final class SongNameNumberingTests: XCTestCase {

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

    // MARK: Duplicating a song (#3)

    func testDuplicatingTheSameSongTwiceNumbersTheSecondCopy() {
        let original = Song(name: "Tower Climb")
        temp.save(original)

        studio.duplicate(original)
        studio.duplicate(original)

        let copies = libraryNames.filter { $0.hasPrefix("Tower Climb copy") }.sorted()
        XCTAssertEqual(copies, ["Tower Climb copy", "Tower Climb copy 2"])
    }

    func testDuplicateSkipsNumbersAlreadyTakenWhateverTheirCase() {
        let original = Song(name: "Tower Climb")
        temp.save(original)
        temp.save(Song(name: "tower climb COPY"))
        temp.save(Song(name: "Tower Climb copy 2"))

        studio.duplicate(original)

        XCTAssertTrue(libraryNames.contains("Tower Climb copy 3"), "got \(libraryNames)")
    }

    func testDuplicatingTheOpenSongTwiceNumbersTheSecondCopy() throws {
        studio.setSongName("Boss Door")
        studio.normalizeSongName()
        studio.duplicateSong()
        XCTAssertEqual(studio.song.name, "Boss Door copy")

        studio.open(try XCTUnwrap(temp.store.loadAll().first { $0.name == "Boss Door" }))
        studio.duplicateSong()
        XCTAssertEqual(studio.song.name, "Boss Door copy 2")
    }

    func testANumberedCopyOfAFullLengthNameStaysWithinTheCap() throws {
        let full = String(repeating: "j", count: Song.maxNameLength)
        let original = Song(name: full)
        temp.save(original)

        studio.duplicate(original)
        studio.duplicate(original)

        let expected = String(repeating: "j", count: Song.maxNameLength - 7) + " copy 2"
        XCTAssertTrue(libraryNames.contains(expected), "got \(libraryNames)")
        var reloaded = Song(name: expected)
        reloaded.normalize()
        XCTAssertEqual(reloaded.name, expected, "the number must survive a reload")
    }

    // MARK: Importing (#4)

    func testImportingTheSameSongThreeTimesNumbersTheLaterCopies() {
        let incoming = Song(name: "Shared")

        XCTAssertTrue(studio.importSong(decoded: incoming))
        XCTAssertTrue(studio.importSong(decoded: incoming))
        XCTAssertTrue(studio.importSong(decoded: incoming))

        XCTAssertEqual(libraryNames.filter { $0.hasPrefix("Shared") }.sorted(),
                       ["Shared", "Shared (imported 2)", "Shared (imported)"])
    }

    func testImportNumberingIgnoresCase() {
        let incoming = Song(name: "Shared")
        temp.save(incoming)
        temp.save(Song(name: "SHARED (IMPORTED)"))

        XCTAssertTrue(studio.importSong(decoded: incoming))

        XCTAssertEqual(studio.song.name, "Shared (imported 2)")
    }

    func testANumberedImportOfAFullLengthNameStaysWithinTheCap() {
        let full = String(repeating: "f", count: Song.maxNameLength)
        let incoming = Song(name: full)
        temp.save(incoming)
        XCTAssertTrue(studio.importSong(decoded: incoming))
        XCTAssertTrue(studio.importSong(decoded: incoming))

        let expected = String(repeating: "f", count: Song.maxNameLength - 13) + " (imported 2)"
        XCTAssertEqual(studio.song.name, expected)
        XCTAssertEqual(studio.song.name.count, Song.maxNameLength)
    }

    // MARK: Rename ignores case (#5)

    func testRenameRefusesAnotherSongsNameInADifferentCase() throws {
        temp.save(Song(name: "Tower Climb"))
        var target = Song(name: "Keep me")
        temp.save(target)

        studio.rename(target, to: "tower Climb")

        target = try XCTUnwrap(temp.store.load(id: target.id))
        XCTAssertEqual(target.name, "Keep me")
        XCTAssertFalse(SongRename.isAllowed("tower Climb", renaming: target.id,
                                            existing: temp.store.loadAll().map { ($0.id, $0.name) }))
    }

    func testRenamingASongToADifferentCaseOfItsOwnNameIsAllowed() throws {
        var song = Song(name: "Tower Climb")
        temp.save(song)

        XCTAssertTrue(SongRename.isAllowed("tower climb", renaming: song.id,
                                           existing: [(song.id, song.name)]))
        studio.rename(song, to: "tower climb")

        song = try XCTUnwrap(temp.store.load(id: song.id))
        XCTAssertEqual(song.name, "tower climb")
    }

    // MARK: Duplicating a track (#7)

    func testADuplicatedTrackIsNumbered() {
        studio.setTrackName("Lead", at: 0)
        studio.duplicateTrack(at: 0)
        XCTAssertEqual(studio.song.tracks[1].name, "Lead 2")

        studio.duplicateTrack(at: 0)
        XCTAssertEqual(studio.song.tracks[1].name, "Lead 3", "2 is taken, so the next copy is 3")
        XCTAssertEqual(studio.song.tracks[0].name, "Lead", "the original keeps its name")
    }

    func testTrackNumberingIgnoresCase() {
        studio.setTrackName("Lead", at: 0)
        studio.setTrackName("LEAD 2", at: 1)
        studio.duplicateTrack(at: 0)
        XCTAssertEqual(studio.song.tracks[1].name, "Lead 3")
    }

    func testAnUnnamedTrackCopyStaysUnnamed() {
        studio.duplicateTrack(at: 0)
        XCTAssertNil(studio.song.tracks[1].name, "unnamed tracks already read as PU1 A / PU1 B")
    }

    func testAFullLengthTrackNameIsShortenedSoTheNumberFits() {
        let full = String(repeating: "t", count: Track.maxNameLength)
        studio.setTrackName(full, at: 0)
        studio.duplicateTrack(at: 0)
        XCTAssertEqual(studio.song.tracks[1].name,
                       String(repeating: "t", count: Track.maxNameLength - 2) + " 2")
    }
}
