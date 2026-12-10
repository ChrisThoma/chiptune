import XCTest
@testable import Chiptune

/// A whole-number field written as a fraction (a pattern length of 64.5, 1.5
/// repeats) is rounded half away from zero and then held to its range, as an
/// out-of-range whole number already is, rather than failing the import.
/// Anything that isn't a number still fails.
final class FractionalNumberImportTests: XCTestCase {

    /// A song's JSON as a dictionary, for a test to change one value in.
    private func json(_ song: Song = Song(name: "Fractions")) throws -> [String: Any] {
        let data = try JSONEncoder().encode(song)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func decode(_ object: [String: Any]) throws -> Song {
        try SongDocument.decode(try JSONSerialization.data(withJSONObject: object))
    }

    private func editingPattern(_ root: inout [String: Any], _ edit: (inout [String: Any]) -> Void) {
        var patterns = root["patterns"] as! [[String: Any]]
        edit(&patterns[0])
        root["patterns"] = patterns
    }

    private func editingTrack(_ root: inout [String: Any], _ edit: (inout [String: Any]) -> Void) {
        var tracks = root["tracks"] as! [[String: Any]]
        edit(&tracks[0])
        root["tracks"] = tracks
    }

    private func editingSection(_ root: inout [String: Any], _ edit: (inout [String: Any]) -> Void) {
        var sections = root["arrangement"] as! [[String: Any]]
        edit(&sections[0])
        root["arrangement"] = sections
    }

    func testAFractionalPatternLengthIsRoundedThenClamped() throws {
        for (raw, expected) in [(64.5, 64), (16.5, 17), (15.4, 15), (3.5, 4), (2.2, 4)] {
            var root = try json()
            editingPattern(&root) { $0["length"] = raw }
            XCTAssertEqual(try decode(root).patterns[0].length, expected, "length \(raw)")
        }
    }

    func testFractionalRepeatsAreRoundedThenClamped() throws {
        for (raw, expected) in [(1.5, 2), (2.4, 2), (0.4, 1), (16.5, 16)] {
            var root = try json()
            editingSection(&root) { $0["repeats"] = raw }
            XCTAssertEqual(try decode(root).arrangement[0].repeats, expected, "repeats \(raw)")
        }
    }

    func testFractionalInstrumentNumbersAreRounded() throws {
        var root = try json()
        editingTrack(&root) { track in
            var instrument = track["instrument"] as! [String: Any]
            instrument["duty"] = 0.5
            instrument["arpeggio"] = [2.5, -2.5, 60.2]
            track["instrument"] = instrument
        }
        let instrument = try decode(root).tracks[0].instrument
        XCTAssertEqual(instrument.duty, 1)
        XCTAssertEqual(instrument.arpeggio, [3, -3, Instrument.maxArpeggioSemitones])
    }

    func testAFractionalTrackKindIsRounded() throws {
        var root = try json()
        editingTrack(&root) { $0["kind"] = 2.5 }
        XCTAssertEqual(try decode(root).tracks[0].kind, .noise)
    }

    func testFractionalNotesAndEffectsAreRounded() throws {
        var root = try json()
        editingPattern(&root) { pattern in
            var rows = pattern["rows"] as! [[Any]]
            rows[0][0] = 60.5
            rows[0][1] = 200.5
            pattern["rows"] = rows
            var effects = Array(repeating: Array(repeating: 0 as Any, count: Chip.maxSteps), count: rows.count)
            effects[0][0] = 0.6
            pattern["effects"] = effects
        }
        let pattern = try decode(root).patterns[0]
        XCTAssertEqual(pattern.rows[0][0], 61)
        XCTAssertEqual(pattern.rows[0][1], Chip.emptyNote, "out of range after rounding, like 200")
        XCTAssertEqual(pattern.effect(track: 0, step: 0).rawValue, 1)
    }

    func testAFractionalLegacyLengthIsRounded() throws {
        var root = try json()
        root["patterns"] = nil
        root["arrangement"] = nil
        root["length"] = 8.5
        editingTrack(&root) { $0["notes"] = [60.5, -1] }
        let song = try decode(root)
        XCTAssertEqual(song.patterns[0].length, 9)
        XCTAssertEqual(song.patterns[0].rows[0][0], 61)
    }

    func testAFractionalKeyRootIsRounded() throws {
        var song = Song(name: "Keyed")
        song.key = MusicalKey(root: 0, scale: .major)
        var root = try json(song)
        root["key"] = ["root": 1.5, "scale": "major"]
        XCTAssertEqual(try decode(root).key?.root, 2)
    }

    func testANonNumberStillFailsTheImport() throws {
        var root = try json()
        editingPattern(&root) { $0["length"] = "64.5" }
        XCTAssertThrowsError(try decode(root))
    }

    func testAWholeNumberPastInt64StillFailsTheImport() throws {
        var root = try json()
        editingSection(&root) { $0["repeats"] = 1e20 }
        XCTAssertThrowsError(try decode(root))
    }
}
