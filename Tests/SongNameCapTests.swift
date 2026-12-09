import XCTest
@testable import Chiptune

final class SongNameCapTests: XCTestCase {
    private func json(name: String) throws -> Data {
        var song = Song(name: "x")
        song.name = name
        return try JSONEncoder().encode(song)
    }

    func testImportingAHugeNameClampsToTheSongNameLimit() throws {
        let huge = String(repeating: "a", count: 2_000_000)
        let song = try SongDocument.decode(try json(name: huge))
        XCTAssertEqual(song.name.count, Song.maxNameLength)
    }

    func testANameExactlyAtTheLimitIsUnchanged() throws {
        let exact = String(repeating: "b", count: Song.maxNameLength)
        let song = try SongDocument.decode(try json(name: exact))
        XCTAssertEqual(song.name, exact)
    }

    func testAGraphemeStraddlingTheLimitIsNotSplit() throws {
        let family = "👨‍👩‍👧‍👦"
        let name = String(repeating: "c", count: Song.maxNameLength - 1) + family + "tail"
        let song = try SongDocument.decode(try json(name: name))
        XCTAssertEqual(song.name, String(repeating: "c", count: Song.maxNameLength - 1) + family)
        XCTAssertEqual(song.name.count, Song.maxNameLength)
    }

    func testLoadingAStoredOversizedSongClampsIt() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let store = SongStore(directory: temp, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        var song = Song(name: "x")
        song.name = String(repeating: "d", count: 5_000)
        try store.save(song, makeCurrent: true)
        XCTAssertEqual(try XCTUnwrap(store.load(id: song.id)).name.count, Song.maxNameLength)
        XCTAssertEqual(try XCTUnwrap(store.loadAll().first).name.count, Song.maxNameLength)
    }

    func testBlankNamesStillBecomeUntitled() throws {
        XCTAssertEqual(try SongDocument.decode(try json(name: " \n ")).name, Song.defaultName)
    }

    func testTheTitleFieldStopsTypingAtTheLimit() {
        let temp = TempStore()
        let studio = Studio(store: temp.store, autosaveEnabled: false)
        studio.setSongName(String(repeating: "e", count: Song.maxNameLength + 20))
        XCTAssertEqual(studio.song.name.count, Song.maxNameLength)
    }

    func testCollisionSuffixSurvivesAReloadOfALongName() {
        let song = Song(name: String(repeating: "f", count: Song.maxNameLength))
        let renamed = SongDocument.resolvingCollision(song, against: [song.id])
        var again = renamed
        again.normalize()
        XCTAssertEqual(again.name, renamed.name)
        XCTAssertTrue(renamed.name.hasSuffix("(imported)"))
    }

    func testDuplicatingAFullLengthNameKeepsTheCopySuffix() throws {
        let temp = TempStore()
        let studio = Studio(store: temp.store, autosaveEnabled: false)
        let full = String(repeating: "j", count: Song.maxNameLength)
        let original = Song(name: full)
        try temp.store.save(original, makeCurrent: false)
        studio.duplicate(original)
        let copy = try XCTUnwrap(temp.store.loadAll().first { $0.id != original.id && $0.name != studio.song.name })
        XCTAssertEqual(copy.name, String(repeating: "j", count: Song.maxNameLength - 5) + " copy")
        XCTAssertEqual(copy.name.count, Song.maxNameLength)
    }

    func testDuplicatingTheOpenFullLengthSongKeepsTheCopySuffix() {
        let temp = TempStore()
        let studio = Studio(store: temp.store, autosaveEnabled: false)
        studio.setSongName(String(repeating: "k", count: Song.maxNameLength))
        studio.duplicateSong()
        XCTAssertEqual(studio.song.name, String(repeating: "k", count: Song.maxNameLength - 5) + " copy")
    }
}
