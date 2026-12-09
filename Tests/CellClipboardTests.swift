import XCTest
@testable import Chiptune

/// A copied block of cells, as it travels on the pasteboard.
///
/// The JSON form is what another song, another window or another device
/// reads back, so it has to carry everything a paste writes (notes, note-offs
/// and effects) and refuse anything malformed rather than paste garbage. The
/// plain-text form is what lands in a text editor or a message, so it has to
/// read the way the grid does.
final class CellClipboardTests: XCTestCase {

    /// Two tracks by three steps: a note with an effect, a note-off, a rest,
    /// and the noise channel's kind of note.
    private func sample() -> CellBlock {
        CellBlock(notes: [[60, Chip.noteOff, Chip.emptyNote],
                          [64, 67, 0]],
                  effects: [[NoteEffect.vibrato.rawValue, 0, 0],
                            [0, NoteEffect.slideUp.rawValue, 0]])!
    }

    func testTextWithAnOctaveTooBigForArithmeticPastesNothing() {
        for text in ["C1000000000000000000", "C9223372036854775807",
                     "C-9223372036854775808", "C-1000000000000000000", "C#999999999999999999"] {
            XCTAssertNil(CellBlock(plainText: text), text)
        }
        XCTAssertNotNil(CellBlock(plainText: "C5"))
    }

    func testPasteboardJSONWithExtremeIntegersNeverTraps() {
        let big = "9223372036854775807", small = "-9223372036854775808"
        for json in ["{\"version\":1,\"notes\":[[\(big),\(small),60]]}",
                     "{\"version\":1,\"notes\":[[60]],\"effects\":[[\(big)]]}",
                     "{\"version\":1,\"notes\":[[1e400]]}"] {
            let block = CellClipboard.decode(Data(json.utf8))
            if let block { XCTAssertEqual(block.width, 1) }
        }
    }

    func testSongFileWithExtremeIntegersDecodesWithoutTrapping() throws {
        let big = "9223372036854775807", small = "-9223372036854775808"
        let json = """
        {"tempo":1e999,"length":\(big),"tracks":[{"kind":\(small),"instrument":{"duty":\(big),"arpeggio":[\(big),\(small)]}}],
         "patterns":[{"length":\(small),"rows":[[\(big),\(small)]],"effects":[[\(big)]]}],
         "arrangement":[{"repeats":\(big)}],"key":{"root":\(big),"scale":"major"}}
        """
        _ = try? JSONDecoder().decode(Song.self, from: Data(json.utf8))
    }

    func testABlockKnowsItsShape() {
        let block = sample()
        XCTAssertEqual(block.width, 2)
        XCTAssertEqual(block.height, 3)
        XCTAssertEqual(block.note(track: 0, step: 1), Chip.noteOff)
        XCTAssertEqual(block.effect(track: 1, step: 1), .slideUp)
        XCTAssertEqual(block.note(track: 5, step: 0), Chip.emptyNote, "outside the block is empty")
    }

    /// Notes, note-offs and effects all survive the trip through the
    /// pasteboard's JSON.
    func testJSONRoundTripKeepsNotesNoteOffsAndEffects() throws {
        let data = try CellClipboard.encode(sample())
        XCTAssertEqual(CellClipboard.decode(data), sample())
    }

    /// An effect means nothing on a rest or a note-off, as in a pattern.
    func testAnEffectOnARestIsDropped() {
        let block = CellBlock(notes: [[Chip.emptyNote, Chip.noteOff]],
                              effects: [[NoteEffect.glide.rawValue, NoteEffect.bendIn.rawValue]])
        XCTAssertEqual(block?.effect(track: 0, step: 0), NoteEffect.none)
        XCTAssertEqual(block?.effect(track: 0, step: 1), NoteEffect.none)
    }

    func testRaggedOrEmptyBlocksAreRefused() {
        XCTAssertNil(CellBlock(notes: [], effects: []))
        XCTAssertNil(CellBlock(notes: [[]], effects: [[]]))
        XCTAssertNil(CellBlock(notes: [[60, 61], [62]], effects: nil), "tracks of different lengths")
        XCTAssertNil(CellBlock(notes: Array(repeating: [60], count: Chip.maxTracks + 1), effects: nil),
                     "wider than any song")
    }

    func testMissingEffectsMeansNone() {
        let block = CellBlock(notes: [[60, 62]], effects: nil)
        XCTAssertEqual(block?.effect(track: 0, step: 1), NoteEffect.none)
    }

    /// Whatever another build, or another app, put on the pasteboard under
    /// this type: values out of range fold the way a song file's do, and
    /// anything that isn't a block at all is nil.
    func testDecodingIsForgiving() throws {
        let json = #"{"version":1,"notes":[[200,61],[-7,62]],"effects":[[0,99],[0,0]]}"#
        let block = try XCTUnwrap(CellClipboard.decode(Data(json.utf8)))
        XCTAssertEqual(block.note(track: 0, step: 0), Chip.emptyNote)
        XCTAssertEqual(block.note(track: 1, step: 0), Chip.emptyNote)
        XCTAssertEqual(block.effect(track: 0, step: 1), NoteEffect.none, "unknown effect")
        XCTAssertNil(CellClipboard.decode(Data("not json".utf8)))
        XCTAssertNil(CellClipboard.decode(Data(#"{"notes":[[60],[61,62]]}"#.utf8)))
    }

    /// Steps go down and tracks across, as in the grid; OFF and "." for the
    /// cells with no pitch; the effect mark the grid draws after the name.
    func testPlainTextReadsLikeTheGrid() {
        XCTAssertEqual(sample().plainText, "C4~\tE4\nOFF\tG4↗\n.\tC-1")
    }

    func testPlainTextParsesBack() {
        XCTAssertEqual(CellBlock(plainText: sample().plainText), sample())
        XCTAssertEqual(CellBlock(plainText: "c#5\t.\n.\tOFF\n"),
                       CellBlock(notes: [[73, Chip.emptyNote], [Chip.emptyNote, Chip.noteOff]],
                                 effects: nil),
                       "lower case, and a trailing newline")
    }

    /// Ordinary text copied from somewhere else is not a block of notes.
    func testPlainTextThatIsNotNotesIsRefused() {
        XCTAssertNil(CellBlock(plainText: "hello"))
        XCTAssertNil(CellBlock(plainText: ""))
        XCTAssertNil(CellBlock(plainText: "C4\tH4"))
        XCTAssertEqual(CellBlock(plainText: "G9")?.note(track: 0, step: 0), 127, "the top of MIDI")
        XCTAssertNil(CellBlock(plainText: "G#9"), "past MIDI 127")
    }

    func testAFakePasteboardHandsBackWhatWasWritten() {
        let pasteboard = FakeCellPasteboard()
        XCTAssertFalse(pasteboard.hasCells)
        pasteboard.write(sample())
        XCTAssertTrue(pasteboard.hasCells)
        XCTAssertEqual(pasteboard.read(), sample())
        XCTAssertEqual(pasteboard.text, sample().plainText)
    }

    /// Text alone (copied from a message, say) still pastes if it reads as notes.
    func testAFakePasteboardFallsBackToText() {
        let pasteboard = FakeCellPasteboard()
        pasteboard.text = "C4\nD4"
        XCTAssertEqual(pasteboard.read(), CellBlock(notes: [[60, 62]], effects: nil))
    }
}
