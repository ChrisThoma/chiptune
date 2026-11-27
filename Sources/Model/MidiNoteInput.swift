import Foundation

/// A key going down or up on a MIDI keyboard. Velocity isn't kept: the
/// on-screen piano has none, so a MIDI key plays the way a click does.
enum MidiNoteEvent: Equatable {
    case on(note: Int)
    case off(note: Int)
}

/// Reads note presses out of the Universal MIDI Packet words CoreMIDI hands
/// an input port. Pure, so it is tested on both platforms; only the Mac
/// listens to a MIDI keyboard (`MacMIDIKeyboard`).
enum MidiNoteInput {

    /// Note on and note off on any channel and group, in order. A note on
    /// with velocity 0 is a note off, as MIDI 1.0 keyboards send it. Every
    /// other message is stepped over whole, by its type's size, and a
    /// message cut short at the end is dropped.
    static func events<Words: RandomAccessCollection>(fromUMP words: Words) -> [MidiNoteEvent]
    where Words.Element == UInt32, Words.Index == Int {
        var events: [MidiNoteEvent] = []
        var i = words.startIndex
        while i < words.endIndex {
            let word = words[i]
            let type = UInt8(word >> 28)
            let size = wordCount(messageType: type)
            guard words.endIndex - i >= size else { break }
            let status = UInt8((word >> 20) & 0xF)
            let note = Int((word >> 8) & 0x7F)
            let velocity: UInt32?
            switch type {
            case 0x2: velocity = word & 0x7F                    // MIDI 1.0 channel voice
            case 0x4: velocity = words[i + 1] >> 16             // MIDI 2.0 channel voice
            default: velocity = nil
            }
            if let velocity {
                switch status {
                case 0x9: events.append(velocity == 0 ? .off(note: note) : .on(note: note))
                case 0x8: events.append(.off(note: note))
                default: break
                }
            }
            i += size
        }
        return events
    }

    /// Words in one UMP message, from its type (the top four bits of its
    /// first word), per the UMP specification's size table.
    static func wordCount(messageType: UInt8) -> Int {
        switch messageType & 0xF {
        case 0x0, 0x1, 0x2, 0x6, 0x7: return 1
        case 0x3, 0x4, 0x8, 0x9, 0xA: return 2
        case 0xB, 0xC: return 3
        default: return 4
        }
    }

    /// The app's pitches are MIDI note numbers (`NoteName` labels 60 "C4",
    /// and the on-screen key at octave 5 is 60), so a MIDI key maps to itself.
    /// Nil for numbers no MIDI note can have.
    static func pitch(forNote note: Int) -> Int8? {
        (0...127).contains(note) ? Int8(note) : nil
    }
}
