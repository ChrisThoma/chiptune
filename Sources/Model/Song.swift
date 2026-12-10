import Foundation

/// Fixed limits shared by the DSP core and the UI. The audio thread indexes
/// into flat buffers sized from these, so they must not change at runtime.
///
/// A song uses 1...`maxTracks` tracks and picks a channel kind per track, so
/// the same kind can appear more than once — two triangles, three pulses, and
/// so on. A track index is *not* a `ChannelKind`; the track carries its kind.
///
/// Notes live in patterns rather than on the track, and the arrangement chains
/// patterns into a song. A track is a *voice*: its sound and its mute state.
enum Chip {
    static let maxTracks = 8
    static let maxSteps = 64
    static let maxPatterns = 16
    /// Sections expand into a flat list of pattern slots for the audio thread;
    /// this caps that list, not the number of sections the UI shows.
    static let maxChain = 128
    static let emptyNote: Int8 = -1
    /// Middle C — what a preview plays when nothing better is selected.
    static let defaultPreviewNote: Int8 = 60
    /// Special note value meaning "cut the sustaining note". An encoding
    /// concern like `emptyNote`, so it lives here, not on the audio engine.
    static let noteOff: Int8 = -2

    /// Decodes a raw JSON integer into a valid note value, folding anything
    /// outside the app's note range (`noteOff...127`) — including a value
    /// that doesn't even fit in `Int8`, like a corrupt `200` — into
    /// `emptyNote` rather than failing the whole song's decode. Callers
    /// decode note arrays as `[Int]` (which `200` fits) and map through this
    /// instead of decoding `[Int8]` directly, which would trap the decode on
    /// the raw JSON-number conversion before any app-level check could run.
    static func clampNote(_ raw: Int) -> Int8 {
        guard raw >= Int(noteOff), raw <= 127 else { return emptyNote }
        return Int8(raw)
    }

    /// The tempo every clamp agrees on: model, editor, core, and UI stepper.
    static let tempoRange: ClosedRange<Double> = 40...300
    /// Sequencer resolution — a step is a sixteenth.
    static let stepsPerBeat = 4
    /// Pattern lengths the grid supports.
    static let patternLengthRange: ClosedRange<Int> = 4...maxSteps

    /// Samples in one sequencer step. The one formula the live core and the
    /// offline exporter must share — computed independently they drift, and a
    /// drifted export loops out of time with what the app played.
    static func samplesPerStep(tempo: Double, sampleRate: Double) -> Int {
        let bpm = min(max(tempo, tempoRange.lowerBound), tempoRange.upperBound)
        return Int((sampleRate * 60.0 / (bpm * Double(stepsPerBeat))).rounded())
    }
}

extension Comparable {
    /// The standard clamp. `min`/`max` composition on purpose: NaN passes
    /// through untouched, exactly like the hand-written clamps this replaces —
    /// callers that need a NaN default keep their `isFinite` check.
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

enum ChannelKind: Int, Codable, CaseIterable {
    case pulse1, pulse2, triangle, noise

    var name: String {
        switch self {
        case .pulse1: return "PU1"
        case .pulse2: return "PU2"
        case .triangle: return "TRI"
        case .noise: return "NOI"
        }
    }

    var fullName: String {
        switch self {
        case .pulse1: return "Pulse 1"
        case .pulse2: return "Pulse 2"
        case .triangle: return "Triangle"
        case .noise: return "Noise"
        }
    }

    /// Only the pulse channels have a meaningful duty cycle.
    var hasDuty: Bool { self == .pulse1 || self == .pulse2 }
}

/// Per-channel voice settings. Deliberately small — a chiptune voice does not
/// need much beyond a duty cycle, a level and a decay.
struct Instrument: Codable, Equatable {
    /// Index into `Instrument.dutyCycles`.
    var duty: Int = 2
    /// 0...1 channel level.
    var volume: Double = 0.8
    /// Seconds for the amplitude envelope to fall to silence.
    var decay: Double = 0.35
    /// Holds the note at full level until the next one, or an OFF, instead of
    /// decaying. `decay` is ignored while this is on, and kept so switching
    /// hold back off lands somewhere musical rather than on a default.
    var sustain: Bool = false
    /// Semitone offsets cycled at ~60 Hz. Empty means no arpeggio.
    var arpeggio: [Int] = []

    static let dutyCycles: [Double] = [0.125, 0.25, 0.5, 0.75]
    static let dutyLabels = ["12%", "25%", "50%", "75%"]

    /// Hold used to be the far end of the decay slider rather than a switch of
    /// its own. Files written then say hold by carrying a decay this long.
    static let legacyHoldDecay = 3.99

    /// Widest arpeggio offset a file may declare, in semitones — four octaves
    /// either way, far past anything musical and far short of anything that
    /// overflows the frequency math.
    static let maxArpeggioSemitones = 48
    /// The core reads at most this many offsets; the rest are dead weight.
    static let maxArpeggioSteps = 4

    /// Forces every field back into the range the synth can actually play.
    ///
    /// The UI can't produce a bad instrument — its controls are all bounded —
    /// but a `.chipsong` file is arbitrary JSON from wherever the user got it,
    /// and the numbers here reach the DSP directly. An unclamped arpeggio
    /// offset is the sharp edge: `pow(2, semitones / 12)` goes to infinity, the
    /// voice's phase increment becomes infinite, its output becomes NaN, and
    /// the master DC blocker feeds that NaN back into itself forever — one bad
    /// file and the app is silent until it's relaunched.
    private enum CodingKeys: String, CodingKey {
        case duty, volume, decay, sustain, arpeggio
    }

    init(duty: Int = 2, volume: Double = 0.8, decay: Double = 0.35,
         sustain: Bool = false, arpeggio: [Int] = []) {
        self.duty = duty
        self.volume = volume
        self.decay = decay
        self.sustain = sustain
        self.arpeggio = arpeggio
    }

    /// Written by hand, like `Track`'s and `Song`'s, because the synthesized
    /// decoder emits `decode` rather than `decodeIfPresent` and never applies
    /// the property defaults above. Under it, adding a single field would have
    /// made every `.chipsong` already written — and the autosave restored at
    /// launch — fail to decode, which reads to the user as their song vanishing.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        duty = try c.decodeLenientIntIfPresent(forKey: .duty) ?? 2
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? 0.8
        decay = try c.decodeIfPresent(Double.self, forKey: .decay) ?? 0.35
        arpeggio = try c.decodeLenientIntsIfPresent(forKey: .arpeggio) ?? []
        if let saved = try c.decodeIfPresent(Bool.self, forKey: .sustain) {
            sustain = saved
        } else if decay >= Instrument.legacyHoldDecay {
            // An older file saying hold the only way it could. Leave a real
            // decay behind, or turning hold off would drop to a four-second
            // fade that reads as still held.
            sustain = true
            decay = 0.35
        } else {
            sustain = false
        }
    }

    mutating func normalize() {
        duty = duty.clamped(to: 0...(Instrument.dutyCycles.count - 1))
        volume = volume.isFinite ? volume.clamped(to: 0...1) : 0.8
        decay = decay.isFinite ? decay.clamped(to: 0.01...4.0) : 0.35
        arpeggio = arpeggio.prefix(Instrument.maxArpeggioSteps).map {
            $0.clamped(to: -Instrument.maxArpeggioSemitones...Instrument.maxArpeggioSemitones)
        }
    }

    /// The first preset of the kind — one place to change a channel's sound,
    /// rather than a default here and a menu entry somewhere else that quietly
    /// disagree. The triangle's used to hold, which meant one note left the
    /// channel sounding until the transport stopped.
    static func `default`(for kind: ChannelKind) -> Instrument {
        InstrumentPreset.presets(for: kind).first?.instrument
            ?? Instrument(duty: 2, volume: 0.8, decay: 0.35)
    }
}

struct Track: Codable, Equatable, Identifiable {
    /// Stable across insertion and deletion so per-track view state (an open
    /// editor sheet, say) doesn't jump to a neighbor when a track is removed.
    var id: UUID = UUID()
    var kind: ChannelKind
    var instrument: Instrument
    var muted: Bool = false
    /// What this track is called in the song, overriding the channel code
    /// everywhere a label is drawn. nil rather than "" so an untouched track
    /// adds nothing to the file.
    var name: String?

    /// Long enough for "Harmony", short enough that a grid column header can
    /// still show something recognizable once it truncates.
    static let maxNameLength = 16

    /// Notes read out of a file written before patterns existed. `Song`'s
    /// decoder folds them into pattern A and clears this; it is never encoded.
    var legacyNotes: [Int8]?

    init(kind: ChannelKind) {
        self.kind = kind
        self.instrument = .default(for: kind)
    }

    private enum CodingKeys: String, CodingKey { case id, kind, instrument, muted, notes, name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Songs saved before tracks were addable have no id of their own.
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        // Read as a raw Int rather than a ChannelKind: a value outside 0...3 —
        // a kind written by a newer build, or plain corruption — would fail the
        // raw conversion and lose the whole song over one track. A future kind
        // has no sound here, so it lands on pulse1 and the song still opens.
        let rawKind = try c.decodeLenientIntIfPresent(forKey: .kind)
        kind = rawKind.flatMap(ChannelKind.init(rawValue:)) ?? .pulse1
        // Optional for the same reason every key inside `Instrument` is: a file
        // missing this should cost a voice's settings, not the whole song.
        instrument = try c.decodeIfPresent(Instrument.self, forKey: .instrument)
            ?? .default(for: kind)
        muted = try c.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        name = try c.decodeIfPresent(String.self, forKey: .name)
        // Decoded as [Int] rather than [Int8]: a legacy file with one
        // out-of-range value (e.g. 200) would otherwise fail Int8's raw
        // conversion and lose the whole song instead of just that note.
        legacyNotes = try c.decodeLenientIntsIfPresent(forKey: .notes)?.map(Chip.clampNote)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(instrument, forKey: .instrument)
        try c.encode(muted, forKey: .muted)
        try c.encodeIfPresent(name, forKey: .name)
    }

    /// A name arrives from a `.chipsong` file, so it can be any string at all.
    /// One made of spaces would draw an empty column header, and a long one
    /// would push the grid off screen.
    mutating func normalizeName() {
        guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            name = nil
            return
        }
        name = String(trimmed.prefix(Track.maxNameLength))
    }

    static func == (lhs: Track, rhs: Track) -> Bool {
        lhs.id == rhs.id && lhs.kind == rhs.kind
            && lhs.instrument == rhs.instrument && lhs.muted == rhs.muted
            && lhs.name == rhs.name
    }
}

/// A block of steps — one row per track. Patterns are the unit the grid edits
/// and the unit the arrangement chains together.
struct Pattern: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    /// Short display name, "A" through "P" by default.
    var name: String = "A"
    /// Steps in this pattern, 4...64. Patterns need not be the same length.
    var length: Int = 16
    /// One row per track, each `Chip.maxSteps` long; `Chip.emptyNote` for a rest.
    var rows: [[Int8]] = []
    /// `NoteEffect` raw values, the same shape as `rows`: one per cell, and
    /// `NoteEffect.none` everywhere a pattern has no effects. Kept parallel
    /// rather than folded into the note byte so a cell's pitch and its effect
    /// change independently, and so a file without effects is unchanged.
    /// Only meaningful on a note cell; `normalize` clears it everywhere else.
    var effects: [[Int8]] = []

    init(name: String, length: Int = 16, trackCount: Int) {
        self.name = name
        self.length = length
        self.rows = Array(repeating: Pattern.emptyRow, count: max(trackCount, 1))
        self.effects = Array(repeating: Pattern.plainRow, count: max(trackCount, 1))
    }

    private enum CodingKeys: String, CodingKey { case id, name, length, rows, effects }

    /// Written by hand, like `Track`'s, so `rows` decodes each cell as `Int`
    /// and folds an out-of-range value (past `Int8`'s own range, like a
    /// corrupt `200`) into `Chip.emptyNote` instead of failing the whole
    /// pattern's — and song's — decode.
    ///
    /// `effects` is optional: files from before effects existed, and every
    /// file whose song has none, leave it out. Values this build doesn't know
    /// (a newer build's effect, or corruption) decode as no effect, so the
    /// note still plays.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "A"
        length = try c.decodeLenientIntIfPresent(forKey: .length) ?? 16
        let rawRows = try c.decodeLenientIntRowsIfPresent(forKey: .rows) ?? []
        rows = rawRows.map { $0.map(Chip.clampNote) }
        let rawEffects = try c.decodeLenientIntRowsIfPresent(forKey: .effects) ?? []
        effects = rows.indices.map { track in
            let saved = rawEffects[safe: track] ?? []
            return (0..<max(rows[track].count, Chip.maxSteps)).map { step in
                NoteEffect.decode(saved[safe: step] ?? 0).rawValue
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(length, forKey: .length)
        try c.encode(rows, forKey: .rows)
        // Only when there's something to say: a song without effects saves
        // byte-identical to before they existed.
        if hasEffects { try c.encode(effects, forKey: .effects) }
    }

    /// Compares effects by meaning rather than by array shape, so a pattern
    /// whose effects rows were never padded equals the same pattern after
    /// `normalize`.
    static func == (lhs: Pattern, rhs: Pattern) -> Bool {
        guard lhs.id == rhs.id, lhs.name == rhs.name, lhs.length == rhs.length,
              lhs.rows == rhs.rows else { return false }
        if lhs.effects == rhs.effects { return true }
        let tracks = max(lhs.effects.count, rhs.effects.count, lhs.rows.count)
        for track in 0..<tracks {
            for step in 0..<Chip.maxSteps
            where lhs.effect(track: track, step: step) != rhs.effect(track: track, step: step) {
                return false
            }
        }
        return true
    }

    static var plainRow: [Int8] { Array(repeating: NoteEffect.none.rawValue, count: Chip.maxSteps) }

    /// Any cell with an effect.
    var hasEffects: Bool {
        effects.contains { $0.contains { $0 != NoteEffect.none.rawValue } }
    }

    /// The effect on a cell; none for anything outside the grid.
    func effect(track: Int, step: Int) -> NoteEffect {
        guard let raw = effects[safe: track]?[safe: step] else { return .none }
        return NoteEffect(rawValue: raw) ?? .none
    }

    /// Sets a cell's effect, growing `effects` if a caller built `rows` by hand
    /// without it. Whether the cell holds a note is the caller's business —
    /// `normalize` clears an effect left on a rest.
    mutating func setEffect(_ effect: NoteEffect, track: Int, step: Int) {
        guard track >= 0, track < Chip.maxTracks, step >= 0, step < Chip.maxSteps else { return }
        while effects.count <= track { effects.append(Pattern.plainRow) }
        if effects[track].count < Chip.maxSteps {
            effects[track].append(contentsOf: Array(repeating: NoteEffect.none.rawValue,
                                                    count: Chip.maxSteps - effects[track].count))
        }
        effects[track][step] = effect.rawValue
    }

    static var emptyRow: [Int8] { Array(repeating: Chip.emptyNote, count: Chip.maxSteps) }

    var isEmpty: Bool {
        rows.allSatisfy { $0.allSatisfy { $0 == Chip.emptyNote } }
    }

    /// A pitch at a step the sequencer reaches. Rests and note-offs don't
    /// count: a pattern of nothing but OFFs renders silence.
    var hasNotes: Bool { rows.contains(where: rowHasNotes) }

    /// `hasNotes` for one track's row, so callers that already know which
    /// track they care about don't repeat the pitch range by hand.
    func rowHasNotes(_ row: [Int8]) -> Bool {
        row.prefix(length).contains { $0 >= 0 && $0 <= 127 }
    }

    /// Pads or trims decoded rows so an older or corrupt file can't send the
    /// audio thread past the end of its fixed-size buffers.
    mutating func normalize(trackCount: Int) {
        length = length.clamped(to: Chip.patternLengthRange)
        let want = max(trackCount, 1)
        if rows.count < want {
            rows.append(contentsOf: Array(repeating: Pattern.emptyRow, count: want - rows.count))
        } else if rows.count > want {
            rows = Array(rows.prefix(want))
        }
        for i in rows.indices {
            if rows[i].count < Chip.maxSteps {
                rows[i].append(contentsOf: Array(repeating: Chip.emptyNote,
                                                 count: Chip.maxSteps - rows[i].count))
            } else if rows[i].count > Chip.maxSteps {
                rows[i] = Array(rows[i].prefix(Chip.maxSteps))
            }
            // Cell values too: anything that isn't a rest, a note-off, or a
            // MIDI note would draw as a filled cell with a garbage label while
            // the audio engine ignores it.
            for s in rows[i].indices {
                let n = rows[i][s]
                if n != Chip.emptyNote, n != Chip.noteOff, !(0...127).contains(n) {
                    rows[i][s] = Chip.emptyNote
                }
            }
        }
        // Effects follow the rows' shape exactly, and mean something only on
        // a note: one left on a rest or an OFF would be invisible in the grid
        // and still written to the file.
        if effects.count < rows.count {
            effects.append(contentsOf: Array(repeating: Pattern.plainRow, count: rows.count - effects.count))
        } else if effects.count > rows.count {
            effects = Array(effects.prefix(rows.count))
        }
        for i in effects.indices {
            if effects[i].count < Chip.maxSteps {
                effects[i].append(contentsOf: Array(repeating: NoteEffect.none.rawValue,
                                                    count: Chip.maxSteps - effects[i].count))
            } else if effects[i].count > Chip.maxSteps {
                effects[i] = Array(effects[i].prefix(Chip.maxSteps))
            }
            for s in effects[i].indices where effects[i][s] != NoteEffect.none.rawValue {
                let n = rows[i][s]
                if NoteEffect(rawValue: effects[i][s]) == nil || n < 0 {
                    effects[i][s] = NoteEffect.none.rawValue
                }
            }
        }
    }
}

/// One entry in the arrangement: play this pattern this many times.
struct SongSection: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var patternID: UUID
    var repeats: Int = 1

    static let maxRepeats = 16

    private enum CodingKeys: String, CodingKey { case id, patternID, repeats }
}

extension SongSection {
    /// The synthesized decoder's rules (every key required), except that
    /// `repeats` may be written as a fraction; see `LenientInt`. In an
    /// extension so the memberwise initializer survives.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        patternID = try c.decode(UUID.self, forKey: .patternID)
        repeats = try c.decodeLenientInt(forKey: .repeats)
    }
}

struct Song: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    /// What a new song, or one whose stored name is blank, is called.
    static let defaultName = "Untitled"
    /// Longest song title, in characters as the user sees them. Typing,
    /// renaming and every import hold to it so a hostile file cannot make a
    /// multi-megabyte title that slows every launch.
    static let maxNameLength = 100

    var name: String = Song.defaultName
    var tempo: Double = 120
    var tracks: [Track]
    var patterns: [Pattern]
    /// Play order. An empty arrangement is not representable — `normalize`
    /// falls back to playing the first pattern once.
    var arrangement: [SongSection]
    var modified: Date = Date()
    /// Marks scale notes on the piano. Nil (no key) is the default, and is
    /// left out of the file so older versions read it unchanged.
    var key: MusicalKey? = nil

    init(name: String = Song.defaultName) {
        self.name = name
        let tracks = ChannelKind.allCases.map { Track(kind: $0) }
        let pattern = Pattern(name: "A", length: 16, trackCount: tracks.count)
        self.tracks = tracks
        self.patterns = [pattern]
        self.arrangement = [SongSection(patternID: pattern.id)]
    }

    // MARK: Coding

    private enum CodingKeys: String, CodingKey {
        case id, name, tempo, tracks, patterns, arrangement, modified, key
        /// Pre-arrangement files kept a single pattern length on the song.
        case length
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? Song.defaultName
        tempo = try c.decodeIfPresent(Double.self, forKey: .tempo) ?? 120
        modified = try c.decodeIfPresent(Date.self, forKey: .modified) ?? Date()
        // A key this version can't read (a new scale, a bad root) costs the
        // marks on the piano, never the song.
        key = try? c.decodeIfPresent(MusicalKey.self, forKey: .key)
        tracks = try c.decode([Track].self, forKey: .tracks)

        if let saved = try c.decodeIfPresent([Pattern].self, forKey: .patterns), !saved.isEmpty {
            patterns = saved
            arrangement = try c.decodeIfPresent([SongSection].self, forKey: .arrangement) ?? []
        } else {
            // Written before patterns existed: the tracks' own note arrays are
            // the whole song, so they become pattern A.
            var first = Pattern(name: "A",
                                length: try c.decodeLenientIntIfPresent(forKey: .length) ?? 16,
                                trackCount: tracks.count)
            for (i, track) in tracks.enumerated() {
                if let notes = track.legacyNotes, i < first.rows.count { first.rows[i] = notes }
            }
            patterns = [first]
            arrangement = [SongSection(patternID: first.id)]
        }
        for i in tracks.indices { tracks[i].legacyNotes = nil }
        normalize()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(tempo, forKey: .tempo)
        try c.encode(tracks, forKey: .tracks)
        try c.encode(patterns, forKey: .patterns)
        try c.encode(arrangement, forKey: .arrangement)
        try c.encode(modified, forKey: .modified)
        try c.encodeIfPresent(key, forKey: .key)
    }

    // MARK: Invariants

    mutating func normalize() {
        // Rename refuses a blank name, so a blank one arriving by import (or
        // an old file) would be a song the library cannot show or identify.
        // The title box is one line, so a line break inside an imported
        // name becomes a space.
        let trimmedName = NameNumbering.singleLine(name).trimmingCharacters(in: .whitespacesAndNewlines)
        // Clipped by user-perceived character, then trimmed again so a cut
        // that lands after a space still leaves a normalized name.
        let clipped = NameCap.clip(trimmedName, to: Song.maxNameLength)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        name = clipped.isEmpty ? Song.defaultName : clipped
        // Not just a clamp: `min`/`max` pass NaN straight through, and the
        // sequencer converts the tempo to an Int32 sample count — which traps
        // on a NaN rather than merely sounding wrong.
        tempo = tempo.isFinite ? tempo.clamped(to: Chip.tempoRange) : 120
        if tracks.isEmpty { tracks = ChannelKind.allCases.map { Track(kind: $0) } }
        if tracks.count > Chip.maxTracks { tracks = Array(tracks.prefix(Chip.maxTracks)) }
        for i in tracks.indices {
            tracks[i].instrument.normalize()
            tracks[i].normalizeName()
        }
        // Everything addressing a track, pattern or section does so by id and
        // takes the first match, so a repeated id would strand the later one.
        var seenTracks = Set<UUID>()
        for i in tracks.indices where !seenTracks.insert(tracks[i].id).inserted {
            tracks[i].id = UUID()
        }

        if patterns.isEmpty { patterns = [Pattern(name: "A", length: 16, trackCount: tracks.count)] }
        if patterns.count > Chip.maxPatterns { patterns = Array(patterns.prefix(Chip.maxPatterns)) }
        for i in patterns.indices { patterns[i].normalize(trackCount: tracks.count) }
        normalizePatternNames()
        // Sections that shared a repeated id keep pointing at the first pattern.
        var seenPatterns = Set<UUID>()
        for i in patterns.indices where !seenPatterns.insert(patterns[i].id).inserted {
            patterns[i].id = UUID()
        }

        let known = Set(patterns.map(\.id))
        arrangement.removeAll { !known.contains($0.patternID) }
        for i in arrangement.indices {
            arrangement[i].repeats = arrangement[i].repeats.clamped(to: 1...SongSection.maxRepeats)
        }
        if arrangement.isEmpty { arrangement = [SongSection(patternID: patterns[0].id)] }
        var seenSections = Set<UUID>()
        for i in arrangement.indices where !seenSections.insert(arrangement[i].id).inserted {
            arrangement[i].id = UUID()
        }
    }

    // MARK: Patterns

    var canAddPattern: Bool { patterns.count < Chip.maxPatterns }

    func patternIndex(id: UUID) -> Int? { patterns.firstIndex { $0.id == id } }

    /// "A" for 0, "B" for 1… — pattern names and track suffixes both count
    /// this way, and the 65 belongs in exactly one place.
    static func letter(_ index: Int) -> String {
        String(UnicodeScalar(UInt8(65 + min(index, 25))))
    }

    /// Holds an imported or old file's pattern names to what the pattern bar
    /// enforces: trimmed, at most `PatternNameCheck.maxLength` characters, not
    /// blank, and unique. The first holder of a name keeps it; a blank or
    /// repeated one takes the first unused letter. Valid unique names are
    /// untouched, so running this again changes nothing.
    mutating func normalizePatternNames() {
        let limit = PatternNameCheck.maxLength
        var kept = Set<String>()
        var needsName: [Int] = []
        for i in patterns.indices {
            let trimmed = patterns[i].name.trimmingCharacters(in: .whitespacesAndNewlines)
            let clipped = NameCap.clip(trimmed, to: limit)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !clipped.isEmpty, kept.insert(clipped).inserted {
                patterns[i].name = clipped
            } else {
                needsName.append(i)
            }
        }
        var next = 0
        for i in needsName {
            var candidate = Song.letter(next)
            while kept.contains(candidate), next < 25 {
                next += 1
                candidate = Song.letter(next)
            }
            if kept.contains(candidate) { candidate = String(patterns[i].id.uuidString.prefix(limit)) }
            kept.insert(candidate)
            patterns[i].name = candidate
        }
    }

    /// First unused letter, so deleting B and adding again gives you B back.
    func nextPatternName() -> String {
        let taken = Set(patterns.map(\.name))
        for i in 0..<Chip.maxPatterns {
            let name = Song.letter(i)
            if !taken.contains(name) { return name }
        }
        return "\(patterns.count + 1)"
    }

    // MARK: Arrangement

    /// The arrangement flattened into pattern indices, one entry per play-through.
    /// This is what the audio thread walks.
    var chain: [Int] {
        var out: [Int] = []
        for section in arrangement {
            guard let index = patternIndex(id: section.patternID) else { continue }
            for _ in 0..<max(section.repeats, 1) where out.count < Chip.maxChain {
                out.append(index)
            }
        }
        return out.isEmpty ? [0] : out
    }

    /// Which arrangement section a flattened `chain` slot belongs to, or nil
    /// when the slot is past everything the arrangement plays. `chain` loses
    /// section boundaries — three repeats of one section are three identical
    /// entries — so this walks the same expansion back to a section index.
    func sectionIndex(chainSlot slot: Int) -> Int? {
        guard slot >= 0 else { return nil }
        var remaining = slot
        for (index, section) in arrangement.enumerated() {
            guard patternIndex(id: section.patternID) != nil else { continue }
            let plays = max(section.repeats, 1)
            if remaining < plays { return index }
            remaining -= plays
        }
        return nil
    }

    /// The first flattened `chain` slot a section occupies, or nil when the
    /// section plays nothing — the inverse of `sectionIndex(chainSlot:)`, and
    /// it skips sections with a missing pattern for the same reason that one
    /// does: `chain` never expands them.
    func chainStart(ofSection index: Int) -> Int? {
        guard index >= 0, index < arrangement.count,
              patternIndex(id: arrangement[index].patternID) != nil else { return nil }
        var slot = 0
        for (i, section) in arrangement.enumerated() {
            if i == index { return slot }
            guard patternIndex(id: section.patternID) != nil else { continue }
            slot += max(section.repeats, 1)
        }
        return nil
    }

    /// The full expansion `chain` would need before it gets capped — sections
    /// with a missing pattern don't count, matching what `chain` actually walks.
    var plannedPlaythroughs: Int {
        arrangement.reduce(0) { total, section in
            patternIndex(id: section.patternID) != nil ? total + max(section.repeats, 1) : total
        }
    }

    /// True once `chain` has silently dropped trailing play-throughs past
    /// `Chip.maxChain`. The UI must surface this — `chain` itself stays quiet.
    var exceedsChainCapacity: Bool { plannedPlaythroughs > Chip.maxChain }

    /// Steps in one pass of the whole arrangement.
    var arrangementSteps: Int {
        chain.reduce(0) { $0 + (patterns[safe: $1]?.length ?? 0) }
    }

    /// Seconds for one pass of the arrangement, at the current tempo.
    var arrangementDuration: TimeInterval {
        Double(arrangementSteps) * 60.0 / (max(tempo, 1) * Double(Chip.stepsPerBeat))
    }

    // MARK: Export

    /// Something the export would actually render: a note in a pattern the
    /// arrangement plays. Muted tracks count — muting is a mix decision, and
    /// the message this drives says "no notes", which would be a lie for a
    /// muted one.
    var hasNotes: Bool { Set(chain).contains { patterns[safe: $0]?.hasNotes ?? false } }

    /// A note in any pattern, arranged or not. Tells "nothing written yet"
    /// apart from "written somewhere the arrangement never plays", which want
    /// different advice on the export sheet.
    var hasNotesAnywhere: Bool { patterns.contains(where: \.hasNotes) }

    /// Something the export would actually *sound*: a note the arrangement
    /// plays on a track that isn't muted. Mute is applied inside the synth, so
    /// a song whose every noted track is muted renders silence — which
    /// `hasNotes`, by design, still calls a song with notes.
    var hasAudibleNotes: Bool {
        let reachable = Set(chain)
        return tracks.enumerated().contains { index, track in
            guard !track.muted else { return false }
            return reachable.contains { patternIdx in
                guard let pattern = patterns[safe: patternIdx],
                      let row = pattern.rows[safe: index] else { return false }
                return pattern.rowHasNotes(row)
            }
        }
    }

    /// Longest decay among tracks that can actually be heard ringing out: not
    /// muted, not sustaining (sustain releases in ~15ms via `core.finish()`,
    /// nothing to ring), and carrying at least one playable note the sequencer
    /// actually reaches. `nil` when nothing qualifies.
    var maxAudibleDecay: Double? {
        let reachable = Set(chain)
        var longest: Double?
        for (index, track) in tracks.enumerated() {
            guard !track.muted, !track.instrument.sustain else { continue }
            let plays = patterns.indices.contains(where: { patternIdx in
                guard reachable.contains(patternIdx) else { return false }
                let pattern = patterns[patternIdx]
                guard track.instrument.decay > 0, let row = pattern.rows[safe: index] else { return false }
                return pattern.rowHasNotes(row)
            })
            guard plays else { continue }
            longest = max(longest ?? 0, track.instrument.decay)
        }
        return longest
    }

    // MARK: Track labels

    var canAddTrack: Bool { tracks.count < Chip.maxTracks }

    /// Short column name. Duplicated kinds get a letter — "TRI", or "TRI A" and
    /// "TRI B". Letters rather than numbers, because "PU1 1" is a riddle.
    func label(for index: Int) -> String {
        guard let track = tracks[safe: index] else { return "" }
        if let named = Song.usableName(track.name) { return named }
        guard let suffix = duplicateSuffix(for: index) else { return track.kind.name }
        return "\(track.kind.name) \(suffix)"
    }

    /// Spoken/title name — "Triangle B".
    func fullLabel(for index: Int) -> String {
        guard let track = tracks[safe: index] else { return "" }
        if let named = Song.usableName(track.name) { return named }
        guard let suffix = duplicateSuffix(for: index) else { return track.kind.fullName }
        return "\(track.kind.fullName) \(suffix)"
    }

    /// Checked here as well as in `normalizeName` because the labels are drawn
    /// while the name is being typed, before anything has normalized it.
    private static func usableName(_ name: String?) -> String? {
        guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }

    /// "A", "B", "C"… by position among tracks of the same kind, or nil when
    /// it's the only one of its kind and needs no suffix.
    private func duplicateSuffix(for index: Int) -> String? {
        guard let track = tracks[safe: index] else { return nil }
        let sameKind = tracks.indices.filter { tracks[$0].kind == track.kind }
        guard sameKind.count > 1, let position = sameKind.firstIndex(of: index) else { return nil }
        // maxTracks is 8, so this never runs past "H".
        return Song.letter(position)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Note effects

/// A pitch effect on one note. The raw values are the file format, shared
/// with Android: never renumber them.
enum NoteEffect: Int8, CaseIterable {
    case none = 0
    /// Tracker-style slide: the NES period drops a fixed amount every 60 Hz
    /// frame, so it speeds up as it rises; the voice goes silent at period 8.
    /// See ChipCore's effect tuning.
    case slideUp = 1
    /// The period grows every frame, fast at first: a kick drop on the triangle.
    case slideDown = 2
    /// A ±0.4 semitone wobble at 6 Hz, after a one-step delay.
    case vibrato = 3
    /// Slides from the previous note's pitch into this one instead of
    /// restarting it. On a silent track it's a plain note.
    case glide = 4
    /// Scoops up into the note from two semitones below over three frames.
    case bendIn = 5

    /// The mark drawn after the note name in a cell: "E5↗".
    var symbol: String {
        switch self {
        case .none: return ""
        case .slideUp: return "↗"
        case .slideDown: return "↘"
        case .vibrato: return "~"
        case .glide: return "⌒"
        case .bendIn: return "⤴"
        }
    }

    /// The menu and VoiceOver name.
    var name: String {
        switch self {
        case .none: return "No effect"
        case .slideUp: return "Slide up"
        case .slideDown: return "Slide down"
        case .vibrato: return "Vibrato"
        case .glide: return "Glide"
        case .bendIn: return "Bend in"
        }
    }

    /// A raw file value as an effect; anything unknown, including values
    /// that don't fit in `Int8`, is none.
    static func decode(_ raw: Int) -> NoteEffect {
        guard let small = Int8(exactly: raw) else { return .none }
        return NoteEffect(rawValue: small) ?? .none
    }
}

// MARK: - Note naming

enum NoteName {
    static let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    /// MIDI note number -> "C#4". A note-off labels as "REST" — it's the
    /// armed note in the keyboard readout and a grid cell's spoken value, and
    /// an empty string in either place reads as a blank display.
    static func label(_ midi: Int8) -> String {
        if midi == Chip.noteOff { return "REST" }
        guard midi >= 0 else { return "" }
        let n = Int(midi)
        return "\(names[n % 12])\(n / 12 - 1)"
    }

    /// A cell's label with its effect mark: "E5↗". Rests and OFFs never
    /// carry a mark — an effect there means nothing.
    static func label(_ midi: Int8, effect: NoteEffect) -> String {
        guard midi >= 0 else { return label(midi) }
        return label(midi) + effect.symbol
    }

    static func frequency(_ midi: Int8) -> Double {
        440.0 * pow(2.0, (Double(midi) - 69.0) / 12.0)
    }

}
