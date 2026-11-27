import XCTest
@testable import Chiptune

/// Turning the Universal MIDI Packet words CoreMIDI hands an input port into
/// the note presses the on-screen piano understands. Only note on and note off
/// matter, on any channel and any group; everything else is skipped by its
/// size so the words after it still parse.
final class MidiNoteInputTests: XCTestCase {

    /// A MIDI 1.0 channel voice message in a UMP word (message type 2).
    private func m1(_ status: UInt8, _ data1: UInt8, _ data2: UInt8, group: UInt8 = 0) -> UInt32 {
        0x2000_0000 | UInt32(group & 0xF) << 24 | UInt32(status) << 16 | UInt32(data1) << 8 | UInt32(data2)
    }

    func testNoteOnAndNoteOff() {
        let words = [m1(0x90, 60, 100), m1(0x80, 60, 64)]
        XCTAssertEqual(MidiNoteInput.events(fromUMP: words), [.on(note: 60), .off(note: 60)])
    }

    func testVelocityZeroNoteOnIsANoteOff() {
        XCTAssertEqual(MidiNoteInput.events(fromUMP: [m1(0x90, 64, 0)]), [.off(note: 64)])
    }

    func testEveryChannelAndGroupCounts() {
        let words = [m1(0x9F, 61, 1), m1(0x83, 61, 0, group: 5), m1(0x95, 62, 127, group: 15)]
        XCTAssertEqual(MidiNoteInput.events(fromUMP: words),
                       [.on(note: 61), .off(note: 61), .on(note: 62)])
    }

    func testOtherChannelMessagesAreIgnored() {
        let words = [
            m1(0xB0, 64, 127),   // sustain pedal
            m1(0xE0, 0, 64),     // pitch bend
            m1(0xC0, 5, 0),      // program change
            m1(0xA0, 60, 30),    // poly aftertouch
            m1(0xD0, 30, 0),     // channel pressure
            m1(0x90, 67, 90),
        ]
        XCTAssertEqual(MidiNoteInput.events(fromUMP: words), [.on(note: 67)])
    }

    /// Clock, sysex and MIDI 2.0 messages are longer than one word. The
    /// parser has to step over the whole message, or its later words would be
    /// read as messages of their own.
    func testLongerMessagesAreSkippedWhole() {
        let words: [UInt32] = [
            0x10F8_0000,                         // system real-time clock, 1 word
            0x3016_F07E, 0x7F06_0100,            // 7-bit sysex, 2 words
            0x5000_0000, 0x2090_3C7F, 0x2090_3C7F, 0x0000_0000, // 128-bit data, 4 words
            m1(0x90, 72, 80),
        ]
        XCTAssertEqual(MidiNoteInput.events(fromUMP: words), [.on(note: 72)])
    }

    func testMidi2NoteOnAndOff() {
        // Type 4: status/channel, note, attribute type; then velocity16 | attribute16.
        let words: [UInt32] = [
            0x4090_3C00, 0x8000_0000,    // note on C4, half velocity
            0x4083_3C00, 0x0000_0000,    // note off C4 on channel 4
            0x4090_3E00, 0x0000_0000,    // note on with velocity 0: treated as off
            0x40B0_4000, 0xFFFF_FFFF,    // control change: ignored
        ]
        XCTAssertEqual(MidiNoteInput.events(fromUMP: words),
                       [.on(note: 60), .off(note: 60), .off(note: 62)])
    }

    func testATruncatedMessageAtTheEndIsDropped() {
        XCTAssertEqual(MidiNoteInput.events(fromUMP: [m1(0x90, 60, 1), 0x4090_3C00]), [.on(note: 60)])
        XCTAssertEqual(MidiNoteInput.events(fromUMP: []), [])
    }

    func testMessageSizes() {
        let sizes = (0...15).map { MidiNoteInput.wordCount(messageType: UInt8($0)) }
        XCTAssertEqual(sizes, [1, 1, 1, 2, 2, 4, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4])
    }

    // MARK: Pitch

    /// The app's pitches are MIDI note numbers already: the on-screen key at
    /// octave 5 is note 60 and labels as "C4", the same note a MIDI keyboard's
    /// middle C sends. So the key pressed and the key lit are the same key.
    func testMidiNoteIsTheAppPitch() {
        XCTAssertEqual(MidiNoteInput.pitch(forNote: 60), 60)
        XCTAssertEqual(NoteName.label(MidiNoteInput.pitch(forNote: 60)!), "C4")
        XCTAssertEqual(NoteName.label(MidiNoteInput.pitch(forNote: 69)!), "A4")
        XCTAssertEqual(MidiNoteInput.pitch(forNote: 0), 0)
        XCTAssertEqual(MidiNoteInput.pitch(forNote: 127), 127)
    }

    /// The on-screen piano reaches 0...120 (octaves 0...8, two at a time);
    /// the grid stores any 0...127, so the top of a MIDI keyboard still plays.
    /// Numbers no MIDI note can have are refused rather than wrapped.
    func testOutOfRangeNotesHaveNoPitch() {
        XCTAssertNil(MidiNoteInput.pitch(forNote: -1))
        XCTAssertNil(MidiNoteInput.pitch(forNote: 128))
        XCTAssertNil(MidiNoteInput.pitch(forNote: 255))
    }
}
