import Foundation

/// A chiptune synthesizer and pattern sequencer.
///
/// Everything the render callback touches lives in manually allocated memory so
/// the audio thread never allocates, locks, or triggers copy-on-write. The main
/// thread writes parameters field-by-field; each field is word-sized and
/// independently meaningful, so a torn read is impossible and a stale read is
/// harmless (it lasts one buffer at most).
///
/// The core holds every pattern in the song plus the flattened chain, so
/// following an arrangement costs the audio thread one extra index lookup at
/// each pattern boundary and never a trip back to the main thread.
final class ChipCore {

    // MARK: Shared parameter blocks

    private struct VoiceParams {
        /// `ChannelKind.rawValue`. A voice's waveform travels with its params
        /// because several voices can share one kind.
        var kind: Int32 = 0
        var duty: Double = 0.5
        var volume: Double = 0.8
        /// Per-sample multiplier for the amplitude envelope.
        var decayCoeff: Double = 0.9999
        /// 1 when the note should hold instead of decaying.
        var sustain: Int32 = 0
        /// Bumped when the main thread wants this voice cut. The audio thread
        /// compares it against its own ack rather than reading a flag, because
        /// `voiceSample` rewrites the whole voice struct every sample and would
        /// silently overwrite anything set into `voices` from outside.
        var releaseToken: Int32 = 0
        var muted: Int32 = 0
        var arpCount: Int32 = 0
        var arp0: Int32 = 0
        var arp1: Int32 = 0
        var arp2: Int32 = 0
        var arp3: Int32 = 0

        func arp(_ i: Int) -> Int32 {
            switch i {
            case 0: return arp0
            case 1: return arp1
            case 2: return arp2
            default: return arp3
            }
        }
    }

    private struct VoiceState {
        var phase: Double = 0
        var inc: Double = 0
        var env: Double = 0
        var baseFreq: Double = 0
        var lfsr: UInt16 = 1
        var noisePhase: Double = 0
        var noiseLevel: Double = 0
        var arpIndex: Int32 = 0
        var arpCounter: Int32 = 0
        var active: Bool = false
        /// Samples left before a keyboard preview releases. 0 means "not a
        /// bounded preview" — sequencer notes are cut by the pattern instead.
        var previewSamples: Int32 = 0
        /// Set when a preview's time is up, or when a note-off cuts a note;
        /// overrides the sustain flag.
        var releasing: Bool = false
        /// Samples of ramp left before the envelope reaches full level. Every
        /// note starts with one so the waveform is never switched on mid-swing.
        var attack: Int32 = 0
        var attackInc: Double = 0
        /// Samples of fade-out left before `pendingNote` is triggered. Retriggering
        /// a voice that is still ringing goes through this, otherwise the jump in
        /// both amplitude and phase is a click — very audible on a run of the
        /// same note, where the level is still near 1.0 when the next one lands.
        var declick: Int32 = 0
        /// Per-sample amount to subtract during the fade. Linear rather than
        /// exponential: an exponential short enough to finish in a couple of
        /// milliseconds sheds >10% of the level per sample at the top, which is
        /// its own audible step.
        var declickDec: Double = 0
        var pendingNote: Int8 = -1
        /// Preview lifetime to apply once `pendingNote` starts.
        var pendingPreview: Int32 = 0
        /// Last `releaseToken` this voice has acted on.
        var releaseAck: Int32 = 0
        /// The pattern cell that started the note now sounding, or -1 when it
        /// came from the keyboard rather than from the sequencer. Lets the main
        /// thread ask "is the note I just erased the one I can hear?".
        var sourcePattern: Int32 = -1
        var sourceStep: Int32 = -1
        /// `NoteEffect` raw value of the note now sounding. 0 (none) keeps
        /// the voice on the original pitch path, untouched by any of the
        /// fields below.
        var fx: Int8 = 0
        /// Samples since the effect started — the effect's clock.
        var fxSamples: Int32 = 0
        /// The 60 Hz tick `fxOffset` was computed for, or -1 before the first.
        var fxFrame: Int32 = -1
        /// The effect's pitch offset in semitones, held between ticks the
        /// way a tracker only moves pitch once a frame.
        var fxOffset: Double = 0
        /// Samples in one step when the effect started. A glide's length
        /// and vibrato's delay are measured in steps, so they follow the
        /// tempo; slides and bends run on ticks and don't.
        var fxStep: Double = 1
        /// Where a glide starts, in semitones from the new note.
        var glideFrom: Double = 0
        /// The arpeggio offset `inc` is currently built on, in semitones.
        var arpSemis: Double = 0
        /// Effect to apply once `pendingNote` starts.
        var pendingEffect: Int8 = 0
    }

    // MARK: Storage

    /// `maxPatterns * maxTracks * maxSteps` note bytes, pattern-major then track-major.
    private let pattern: UnsafeMutablePointer<Int8>
    /// `NoteEffect` raw values, indexed exactly like `pattern`.
    private let effects: UnsafeMutablePointer<Int8>
    private let patternLengths: UnsafeMutablePointer<Int32>
    /// Pattern slots to play in order, already expanded by section repeats.
    private let chain: UnsafeMutablePointer<Int32>
    private let params: UnsafeMutablePointer<VoiceParams>
    private let voices: UnsafeMutablePointer<VoiceState>
    /// Two slots: `[0]` is bumped by `start()` to ask the audio thread to
    /// rewind, `[1]` is the last value the audio thread acted on. Same shape as
    /// `VoiceParams.releaseToken`, and here for the same reason it lives in
    /// allocated memory rather than in a stored property — see `start()`.
    private let transport: UnsafeMutablePointer<Int32>
    /// One slot, backing `chainPos` — see there for why it isn't a property.
    private let chainCursor: UnsafeMutablePointer<Int32>

    private let sampleRate: Double

    // Transport — written by the main thread, read by the audio thread.
    var tempo: Double = 120
    /// How many of the `maxTracks` voices the song actually uses.
    var trackCount: Int32 = 4
    var patternCount: Int32 = 1
    var chainCount: Int32 = 1
    /// When false the sequencer loops `focusPattern` — the pattern being edited.
    /// When true it walks the chain.
    var songMode: Bool = false
    var focusPattern: Int32 = 0
    var playing: Bool = false
    var masterVolume: Double = 0.9

    /// Advance on the audio thread; the UI polls them to draw the playhead.
    private(set) var currentStep: Int32 = 0
    private(set) var currentPattern: Int32 = 0

    /// How far through the chain playback has got: advanced by the audio
    /// thread at each pattern boundary, reset by the main thread from
    /// `setChain` and `setSongMode`.
    ///
    /// It lives in `chainCursor` to keep it out of the hazard `start()` ran
    /// into — but note that as written it is *not* an instance of it. Swift
    /// enforces exclusivity only on long-term accesses: an `inout` argument,
    /// which is what a compound assignment like `lpState += …` or
    /// `currentStep += 1` compiles to. `chainPos = (chainPos + 1) % links` is
    /// an ordinary read followed by an ordinary write, neither of them held,
    /// so a main-thread write between the two is a plain stale value and
    /// nothing worse. That was measured, not assumed: with this field a stored
    /// property, `testChainCursorSurvivesResetsWhileTheChainIsAdvancing`
    /// crosses thousands of boundaries under a thread doing nothing but
    /// resetting it, and TSan reports only data races — while the same suite
    /// against the pre-`transport` `start()` reports a Swift access race.
    ///
    /// What the pointer buys is narrower than it first appears, and worth
    /// stating exactly, because a wrong version of this claim cost a CI
    /// failure: pointer memory is *not* immune to exclusivity enforcement.
    /// `release` proved it — `params[track].releaseToken &+= 1` passes a field
    /// of a pointer element as `inout`, which takes a modifying access to the
    /// element and reports as a Swift access race. What matters is the form of
    /// the mutation, not where the memory lives.
    ///
    /// The accessors below are a plain `get`/`set` pair, so even `chainPos +=
    /// 1` would compile to a get, an add, and a set, with no access held
    /// across them. That is what makes this placement a guard rather than a
    /// fix: it takes the field out of reach of the one construct — a compound
    /// assignment straight onto storage — that turns this pattern into
    /// undefined behavior. Same placement as `transport`, for a weaker
    /// reason, and the same ordinary word-sized race the rest of this file
    /// already runs on.
    private var chainPos: Int32 {
        get { chainCursor.pointee }
        set { chainCursor.pointee = newValue }
    }

    /// The chain slot SONG playback is currently on, for the UI to read.
    /// `currentPattern` alone can't say which arrangement section is sounding:
    /// the same pattern can appear in several sections, and a section with
    /// repeats occupies several slots. A racy read like the rest of the
    /// playhead — worst case it is one buffer stale.
    var currentChainSlot: Int32 { chainCursor.pointee }

    private var sampleCounter: Int32 = 0
    /// One-pole lowpass state, just enough to take the fizz off the aliasing.
    private var lpState: Double = 0
    /// DC blocker state. Narrow pulse duties are strongly asymmetric (a 12%
    /// pulse sits at -0.75 on average), which eats headroom and clicks on note
    /// changes, so the master output is high-passed at about 10 Hz.
    private var dcX: Double = 0
    private var dcY: Double = 0

    /// One track's share of the master filters, for a stem render
    /// (`render(frames:into:stems:)`): the same lowpass and DC blocker run
    /// on each track's part alone, laid out as lowpass, DC x, DC y per track.
    /// Both filters are linear and start from zero with the master's, so
    /// the parts' outputs add up to the master's input to the clipper.
    /// Allocated once here, never on the audio thread; the live callback
    /// only touches them while the editor's oscilloscopes are shown.
    private let busState: UnsafeMutablePointer<Double>
    /// Each track's sample this frame, before the filters.
    private let busInput: UnsafeMutablePointer<Double>

    /// How long a sustaining instrument rings when auditioned from the keyboard.
    private static let previewSeconds = 0.9

    // MARK: Effect tuning
    //
    // Named so they can be retuned by ear in one place. Android's core keeps
    // the same numbers; change both.

    /// Effects move the pitch once per tick, like a tracker on an NTSC NES.
    /// Arpeggio keeps its own 50 Hz clock.
    static let tickHertz = 60.0
    /// Slides move the NES timer period, so they run in period units per
    /// tick: an even step in period is a slide that speeds up as it climbs,
    /// the way a FamiTracker 1xx/2xx does. The period is
    /// `nesCPUHertz / (k * frequency)`, k = 32 on triangle, 16 elsewhere.
    static let nesCPUHertz = 1789773.0
    static let slideUpUnitsPerFrame = 16.0
    static let slideDownUnitsPerFrame = 64.0
    /// The 11-bit timer's usable range; a slide holds at the limit.
    static let periodMin = 8.0
    static let periodMax = 2047.0
    /// Vibrato depth either side of the note, in semitones, and its rate.
    static let vibratoSemitones = 0.4
    static let vibratoHertz = 6.0
    /// Vibrato waits this many steps, then fades in over this many ticks.
    static let vibratoDelaySteps = 1.0
    static let vibratoRampFrames = 3.0
    /// Glide: steps to travel from the old note's pitch to the new note,
    /// and the farthest away (in semitones) a glide may start.
    static let glideSteps = 0.5
    static let glideMaxSemitones = 24.0
    /// Bend in: how far below the note it starts, and ticks to reach it.
    static let bendInSemitones = 2.0
    static let bendInFrames = 3.0
    /// NTSC noise timer periods. A noise note with an effect clocks its
    /// shift register at the nearest of these, as the hardware could.
    private static let noisePeriods: [Double] = [4, 8, 16, 32, 64, 96, 128, 160, 202, 254,
                                                 380, 508, 762, 1016, 2034, 4068]
    /// An effect can't push the pitch outside the note range: past MIDI 127
    /// it would alias, and far below MIDI 0 it stalls toward 0 Hz.
    private static let lowestFrequency = NoteName.frequency(0)
    private static let highestFrequency = NoteName.frequency(127)
    /// Per-sample multiplier that takes a released preview to silence in ~15 ms.
    private let releaseCoeff: Double
    /// ~2.5 ms of fade before a retrigger, then ~1.2 ms ramping the new note up.
    /// Short enough that the attack still reads as instant, long enough that
    /// neither edge is a step.
    private let declickSamples: Int32
    private let attackSamples: Int32
    /// Samples in one effect tick.
    private let tickSamples: Double
    /// `nesCPUHertz / noisePeriods`, copied out of the array at init so the
    /// audio thread reads plain memory.
    private let noiseClocks: UnsafeMutablePointer<Double>
    private let noiseClockCount: Int
    /// Geometric midpoints between neighbouring `noiseClocks`: entry i
    /// splits clock i (faster) from clock i + 1.
    private let noiseSplits: UnsafeMutablePointer<Double>

    init(sampleRate: Double = 44100) {
        self.sampleRate = sampleRate
        releaseCoeff = pow(0.001, 1.0 / (0.015 * sampleRate))
        declickSamples = max(Int32(sampleRate * 0.0025), 8)
        attackSamples = max(Int32(sampleRate * 0.0012), 8)
        tickSamples = sampleRate / ChipCore.tickHertz
        noiseClockCount = ChipCore.noisePeriods.count
        noiseClocks = .allocate(capacity: noiseClockCount)
        for (i, period) in ChipCore.noisePeriods.enumerated() {
            (noiseClocks + i).initialize(to: ChipCore.nesCPUHertz / period)
        }
        noiseSplits = .allocate(capacity: noiseClockCount - 1)
        for i in 0..<(noiseClockCount - 1) {
            (noiseSplits + i).initialize(to: (noiseClocks[i] * noiseClocks[i + 1]).squareRoot())
        }

        let cells = Chip.maxPatterns * Chip.maxTracks * Chip.maxSteps
        pattern = .allocate(capacity: cells)
        pattern.initialize(repeating: Chip.emptyNote, count: cells)
        effects = .allocate(capacity: cells)
        effects.initialize(repeating: NoteEffect.none.rawValue, count: cells)
        patternLengths = .allocate(capacity: Chip.maxPatterns)
        patternLengths.initialize(repeating: 16, count: Chip.maxPatterns)
        chain = .allocate(capacity: Chip.maxChain)
        chain.initialize(repeating: 0, count: Chip.maxChain)
        params = .allocate(capacity: Chip.maxTracks)
        params.initialize(repeating: VoiceParams(), count: Chip.maxTracks)
        voices = .allocate(capacity: Chip.maxTracks)
        voices.initialize(repeating: VoiceState(), count: Chip.maxTracks)
        transport = .allocate(capacity: 2)
        transport.initialize(repeating: 0, count: 2)
        chainCursor = .allocate(capacity: 1)
        chainCursor.initialize(to: 0)
        busState = .allocate(capacity: Chip.maxTracks * 3)
        busState.initialize(repeating: 0, count: Chip.maxTracks * 3)
        busInput = .allocate(capacity: Chip.maxTracks)
        busInput.initialize(repeating: 0, count: Chip.maxTracks)
    }

    deinit {
        pattern.deallocate()
        effects.deallocate()
        patternLengths.deallocate()
        chain.deallocate()
        params.deallocate()
        voices.deallocate()
        transport.deallocate()
        chainCursor.deallocate()
        busState.deallocate()
        busInput.deallocate()
        noiseClocks.deallocate()
        noiseSplits.deallocate()
    }

    private func cell(_ pat: Int, _ track: Int, _ step: Int) -> Int {
        ((pat * Chip.maxTracks) + track) * Chip.maxSteps + step
    }

    // MARK: Main-thread writes

    /// The note the core holds for a cell; empty outside the buffer. For
    /// tests that check what the sequencer will play, as `effect` is.
    func note(pattern pat: Int, track: Int, step: Int) -> Int8 {
        guard pat >= 0, pat < Chip.maxPatterns,
              track >= 0, track < Chip.maxTracks,
              step >= 0, step < Chip.maxSteps else { return Chip.emptyNote }
        return pattern[cell(pat, track, step)]
    }

    /// How long the step under `currentStep` has been playing, in seconds.
    /// Racy like `currentStep`, and read beside it by the playhead timer so
    /// live record can place a step's start exactly rather than at the tick.
    var secondsIntoStep: Double {
        guard playing else { return 0 }
        let elapsed = samplesPerStep() - sampleCounter
        return Double(min(max(elapsed, 0), samplesPerStep())) / sampleRate
    }

    func setNote(pattern pat: Int, track: Int, step: Int, note: Int8) {
        guard pat >= 0, pat < Chip.maxPatterns,
              track >= 0, track < Chip.maxTracks,
              step >= 0, step < Chip.maxSteps else { return }
        pattern[cell(pat, track, step)] = note
    }

    /// Mirrors one cell's effect, the way `setNote` mirrors its note.
    func setEffect(pattern pat: Int, track: Int, step: Int, effect: NoteEffect) {
        guard pat >= 0, pat < Chip.maxPatterns,
              track >= 0, track < Chip.maxTracks,
              step >= 0, step < Chip.maxSteps else { return }
        effects[cell(pat, track, step)] = effect.rawValue
    }

    /// The effect the core holds for a cell; none outside the buffer.
    func effect(pattern pat: Int, track: Int, step: Int) -> NoteEffect {
        guard pat >= 0, pat < Chip.maxPatterns,
              track >= 0, track < Chip.maxTracks,
              step >= 0, step < Chip.maxSteps else { return .none }
        return NoteEffect(rawValue: effects[cell(pat, track, step)]) ?? .none
    }

    /// The effect on the note a track is sounding, or about to sound once a
    /// retrigger's fade ends. Racy like `ringingSource`; for tests and checks.
    func soundingEffect(track: Int) -> NoteEffect {
        guard track >= 0, track < Chip.maxTracks else { return .none }
        let voice = voices[track]
        let raw = voice.declick > 0 && voice.pendingNote >= 0 ? voice.pendingEffect : voice.fx
        guard voice.active else { return .none }
        return NoteEffect(rawValue: raw) ?? .none
    }

    /// The frequency a track's oscillator is running at, in Hz: the pitch
    /// the last rendered sample used. Racy like `ringingSource`; for tests.
    func soundingFrequency(track: Int) -> Double {
        guard track >= 0, track < Chip.maxTracks else { return 0 }
        return voices[track].inc * sampleRate
    }

    /// Cuts a voice the sequencer has no way to stop. A sustaining note is
    /// otherwise ended only by a note-off cell, a new note, or `stop()` — erase
    /// the note that started it and nothing is left to release it.
    func release(track: Int) {
        guard track >= 0, track < Chip.maxTracks else { return }
        // Not `&+= 1`: a compound assignment passes the field as `inout`,
        // which takes a modifying access to the element and holds it across
        // the bump. The audio thread reads this element while triggering, so
        // that overlap is an exclusivity violation rather than the stale read
        // the rest of this contract trades on — TSan calls it a Swift access
        // race, and CI rejects it. Read then write, and neither access is
        // held. Same reason `start()` bumps `transport[0]` this way.
        params[track].releaseToken = params[track].releaseToken &+ 1
    }

    func releaseAll() {
        // Read then write rather than `&+=`, for the reason given in `release`.
        for track in 0..<Chip.maxTracks {
            params[track].releaseToken = params[track].releaseToken &+ 1
        }
    }

    /// Which pattern cell started the note currently sounding on `track`, or
    /// nil when it is silent or came from a keyboard preview.
    ///
    /// Racy by construction: the audio thread can retrigger the voice while the
    /// answer is in flight. A stale answer costs one missed or one extra
    /// release, never a wrong note, which is why this needs no synchronization.
    func ringingSource(track: Int) -> (pattern: Int, step: Int)? {
        guard track >= 0, track < Chip.maxTracks else { return nil }
        let voice = voices[track]
        guard voice.active, voice.sourcePattern >= 0, voice.sourceStep >= 0 else { return nil }
        return (Int(voice.sourcePattern), Int(voice.sourceStep))
    }

    func setLength(pattern pat: Int, length: Int) {
        guard pat >= 0, pat < Chip.maxPatterns else { return }
        patternLengths[pat] = Int32(min(max(length, 1), Chip.maxSteps))
    }

    func load(song: Song) {
        tempo = song.tempo
        let count = min(song.tracks.count, Chip.maxTracks)

        for (p, pat) in song.patterns.enumerated() where p < Chip.maxPatterns {
            patternLengths[p] = Int32(min(max(pat.length, 1), Chip.maxSteps))
            for track in 0..<Chip.maxTracks {
                let row = track < count ? pat.rows[safe: track] : nil
                for step in 0..<Chip.maxSteps {
                    pattern[cell(p, track, step)] = row?[safe: step] ?? Chip.emptyNote
                    effects[cell(p, track, step)] = track < count
                        ? pat.effect(track: track, step: step).rawValue
                        : NoteEffect.none.rawValue
                }
            }
        }
        patternCount = Int32(max(min(song.patterns.count, Chip.maxPatterns), 1))

        for (i, track) in song.tracks.enumerated() where i < Chip.maxTracks {
            setInstrument(track.instrument, kind: track.kind, track: i, muted: track.muted)
        }
        // Silence anything the song no longer uses before the render loop can
        // stop looking at it, so a deleted track can't be left ringing.
        for c in count..<Chip.maxTracks {
            voices[c].active = false
            voices[c].env = 0
            voices[c].declick = 0
        }
        trackCount = Int32(max(count, 1))

        setChain(song.chain)
        if focusPattern >= patternCount { focusPattern = 0 }
        if currentPattern >= patternCount { currentPattern = 0 }
    }

    /// Replaces the play order. Writes the count last so the audio thread never
    /// walks entries that haven't been written yet.
    func setChain(_ slots: [Int]) {
        let clamped = slots.prefix(Chip.maxChain)
        for (i, slot) in clamped.enumerated() {
            chain[i] = Int32(min(max(slot, 0), Chip.maxPatterns - 1))
        }
        let count = Int32(max(clamped.count, 1))
        if chainPos >= count { chainPos = 0 }
        chainCount = count
    }

    /// Points pattern-mode playback at the pattern being edited.
    func focus(pattern index: Int) {
        let slot = Int32(min(max(index, 0), Chip.maxPatterns - 1))
        focusPattern = slot
        if !songMode { currentPattern = slot }
    }

    /// Moves SONG playback to a different chain slot and pattern without
    /// restarting anything.
    ///
    /// Renumbering the song's patterns — deleting one, duplicating one —
    /// leaves the cursor and the pattern index here naming different music
    /// than they did a moment ago, because both are raw indices into lists the
    /// main thread has just rewritten. The main thread works out where the
    /// sounding pattern and section ended up and says so here, so the step
    /// under way carries on in the right place rather than jumping to whatever
    /// took the old number.
    ///
    /// Both fields are the ordinary word-sized main/audio-thread race this
    /// file already runs on: worst case the audio thread crosses a boundary in
    /// between and one of the two writes lands a beat late. Plain get/set, no
    /// compound assignment — see the comment above `chainPos`.
    func retarget(chainSlot: Int, pattern: Int) {
        chainPos = Int32(min(max(chainSlot, 0), Int(max(chainCount, 1)) - 1))
        currentPattern = Int32(min(max(pattern, 0), Int(max(patternCount, 1)) - 1))
    }

    /// Switches between looping one pattern and following the arrangement,
    /// restarting the chain so SONG always begins at the top.
    func setSongMode(_ on: Bool) {
        songMode = on
        if on {
            chainPos = 0
            currentPattern = chain[0]
        } else {
            currentPattern = focusPattern
        }
    }

    func setInstrument(_ inst: Instrument, kind: ChannelKind, track: Int, muted: Bool) {
        guard track >= 0, track < Chip.maxTracks else { return }
        let wasSustaining = params[track].sustain == 1
        var p = params[track]
        p.kind = Int32(kind.rawValue)
        p.duty = kind.hasDuty ? Instrument.dutyCycles[min(max(inst.duty, 0), Instrument.dutyCycles.count - 1)] : 0.5
        p.volume = min(max(inst.volume, 0), 1)
        p.muted = muted ? 1 : 0
        if inst.sustain {
            p.sustain = 1
            p.decayCoeff = 1.0
        } else {
            p.sustain = 0
            let seconds = max(inst.decay, 0.01)
            // Reach -60 dB after `seconds`.
            p.decayCoeff = pow(0.001, 1.0 / (seconds * sampleRate))
        }
        let arp = inst.arpeggio.prefix(4)
        p.arpCount = Int32(arp.count)
        for (i, semi) in arp.enumerated() {
            // `Int32(_:)` traps on anything that doesn't fit, so a file with a
            // wild offset would crash here rather than merely sound wrong.
            // `Instrument.normalize` clamps these to ±48 long before they
            // arrive; the saturating conversion is the belt to that's braces.
            let value = Int32(clamping: semi)
            switch i {
            case 0: p.arp0 = value
            case 1: p.arp1 = value
            case 2: p.arp2 = value
            default: p.arp3 = value
            }
        }
        params[track] = p

        // A preview started under a decaying instrument has no lifetime of its
        // own — the decay was going to end it. Turning hold on while it rings
        // removes the only thing that ever would, so it inherits the lifetime
        // `audition` would have given it. The source guard keeps this away from
        // sequencer notes, which the pattern is still responsible for cutting.
        if p.sustain == 1, !wasSustaining,
           voices[track].active, !voices[track].releasing,
           voices[track].previewSamples == 0, voices[track].sourceStep < 0 {
            voices[track].previewSamples = Int32(sampleRate * ChipCore.previewSeconds)
        }
    }

    func start() {
        for c in 0..<Chip.maxTracks {
            voices[c].env = 0
            voices[c].active = false
            voices[c].declick = 0
            voices[c].pendingNote = Chip.emptyNote
        }
        // The playhead and the filter state are deliberately not written here.
        // `render` mutates both in place — `currentStep += 1`, `lpState += …` —
        // and Swift treats a read-modify-write of a stored property as an
        // exclusive access. A main-thread write landing inside one is an
        // exclusivity violation, which is undefined behavior, not the harmless
        // stale read the rest of this contract trades on: the compiler is
        // entitled to assume nothing else writes for the duration. Thread
        // Sanitizer names it a "Swift access race" rather than a data race, and
        // that is the distinction — the benign reports here are the latter.
        //
        // Note this applies to the stored properties only. `voices`, `params`
        // and `pattern` are reached through `UnsafeMutablePointer`, which
        // exclusivity enforcement does not cover, so the writes above stay.
        //
        // So the rewind is requested and performed on the audio thread that
        // owns those fields, exactly as `releaseToken` does for voices. The
        // token is bumped before `playing`, so a buffer that sees playback
        // start has already rewound; a buffer that sees only the token rewinds
        // and stays silent one more buffer, which is inaudible.
        //
        // It lives in `transport` rather than in a stored property for the very
        // reason described above: `token &+= 1` on a property is itself a
        // read-modify-write, so a token kept there would only move the
        // exclusivity violation from `lpState` into the mechanism meant to
        // avoid it. Through a pointer it is an ordinary word-sized write.
        transport[0] = transport[0] &+ 1
        playing = true
    }

    func stop() {
        playing = false
        // Release rather than cut: a hard stop mid-waveform is a click.
        for c in 0..<Chip.maxTracks {
            voices[c].previewSamples = 0
            voices[c].declick = 0
            voices[c].pendingNote = Chip.emptyNote
            voices[c].attack = 0
            if voices[c].active { voices[c].releasing = true }
        }
    }

    /// Ends offline playback at the tail. Stops the sequencer and releases any
    /// voice that would otherwise sustain forever — a sustaining instrument has
    /// no next note to cut it once the song runs out — while leaving decaying
    /// voices alone so they ring out naturally through the tail rather than
    /// holding at full level and then hard-cutting at the end of the file.
    func finish() {
        playing = false
        for c in 0..<Chip.maxTracks {
            voices[c].previewSamples = 0
            guard params[c].sustain == 1 else { continue }
            voices[c].declick = 0
            voices[c].pendingNote = Chip.emptyNote
            if voices[c].active { voices[c].releasing = true }
        }
    }

    /// Plays a single note immediately, for keyboard previews.
    ///
    /// A sustaining instrument (the triangle ships that way) has no pattern step
    /// to cut it here, so the preview gets its own fixed lifetime. Decaying
    /// instruments are left alone and preview exactly as they'll sound.
    func audition(track: Int, note: Int8, effect: NoteEffect = .none) {
        guard track >= 0, track < Chip.maxTracks, note >= 0 else { return }
        trigger(track: track, note: note, effect: effect)
        voices[track].sourcePattern = -1
        voices[track].sourceStep = -1
        let preview = params[track].sustain == 1 ? Int32(sampleRate * ChipCore.previewSeconds) : 0
        // A retrigger defers the note past its de-click fade, so the preview
        // lifetime has to wait with it.
        if voices[track].declick > 0 {
            voices[track].pendingPreview = preview
        } else {
            voices[track].previewSamples = preview
        }
    }

    // MARK: Audio thread

    private func samplesPerStep() -> Int32 {
        Int32(Chip.samplesPerStep(tempo: tempo, sampleRate: sampleRate))
    }

    /// Starts a note on a voice that is already at silence.
    ///
    /// A glide here has nothing ringing to slide from, so it starts plain.
    private func begin(_ v: inout VoiceState, kind: Int32, note: Int8, effect: Int8) {
        v.baseFreq = NoteName.frequency(note)
        v.inc = v.baseFreq / sampleRate
        v.fx = effect == NoteEffect.glide.rawValue ? NoteEffect.none.rawValue : effect
        v.fxSamples = 0
        v.fxFrame = -1
        v.fxOffset = 0
        v.glideFrom = 0
        v.arpSemis = 0
        v.pendingEffect = NoteEffect.none.rawValue
        if v.fx != NoteEffect.none.rawValue {
            v.fxStep = Double(max(samplesPerStep(), 1))
            advanceEffect(&v, kind: kind)
        }
        v.env = 0
        v.attack = attackSamples
        v.attackInc = 1.0 / Double(attackSamples)
        v.active = true
        v.arpIndex = 0
        v.arpCounter = 0
        v.releasing = false
        v.declick = 0
        v.pendingNote = Chip.emptyNote
        v.previewSamples = v.pendingPreview
        v.pendingPreview = 0
        // Noise keeps its shift register running; retriggering it sounds worse.
        if kind != Int32(ChannelKind.noise.rawValue) { v.phase = 0 }
        if v.lfsr == 0 { v.lfsr = 1 }
    }

    private func trigger(track: Int, note: Int8, effect: NoteEffect = .none) {
        var v = voices[track]
        let ringing = v.active && v.env > 0.002
        if effect == .glide, ringing, v.declick == 0, !v.releasing {
            // Legato: the voice keeps its phase and its envelope, so there's
            // no fade and no new attack, and the pitch slides from the old
            // note's own pitch — its base plus whatever its effect has done,
            // but not the arpeggio's chord tone — to the new note.
            // `glideFrom` is that distance in semitones, run down to 0.
            let oldBase = v.baseFreq
            let oldOffset = v.fx != NoteEffect.none.rawValue ? v.fxOffset : 0
            v.baseFreq = NoteName.frequency(note)
            v.glideFrom = oldBase > 0
                ? (12 * log2(oldBase / v.baseFreq) + oldOffset)
                    .clamped(to: -ChipCore.glideMaxSemitones...ChipCore.glideMaxSemitones)
                : 0
            v.fx = NoteEffect.glide.rawValue
            v.fxSamples = 0
            v.fxFrame = -1
            v.fxStep = Double(max(samplesPerStep(), 1))
            v.arpSemis = 0
            v.arpIndex = 0
            v.arpCounter = 0
            v.pendingNote = Chip.emptyNote
            v.pendingPreview = 0
            v.pendingEffect = NoteEffect.none.rawValue
            v.previewSamples = 0
            advanceEffect(&v, kind: params[track].kind)
        } else if ringing {
            // Still ringing — fade it out first and start the new note from the
            // far side of the fade.
            v.pendingNote = note
            v.pendingEffect = effect.rawValue
            v.pendingPreview = 0
            v.declick = declickSamples
            v.declickDec = v.env / Double(declickSamples)
            v.attack = 0
            v.releasing = false
        } else {
            v.pendingPreview = 0
            begin(&v, kind: params[track].kind, note: note, effect: effect.rawValue)
        }
        voices[track] = v
    }

    /// The effect's pitch offset in semitones at tick `v.fxFrame`.
    private func effectSemitones(_ v: VoiceState, kind: Int32) -> Double {
        let frame = Double(v.fxFrame)
        switch NoteEffect(rawValue: v.fx) ?? .none {
        case .none:
            return 0
        case .slideUp:
            // A note already past a limit (only the very top of the
            // triangle) holds where it is rather than jumping to it.
            let p0 = period(v.baseFreq, kind: kind)
            let p = max(p0 - ChipCore.slideUpUnitsPerFrame * frame, min(ChipCore.periodMin, p0))
            return 12 * log2(p0 / p)
        case .slideDown:
            let p0 = period(v.baseFreq, kind: kind)
            let p = min(p0 + ChipCore.slideDownUnitsPerFrame * frame, max(ChipCore.periodMax, p0))
            return 12 * log2(p0 / p)
        case .vibrato:
            let after = frame * tickSamples - v.fxStep * ChipCore.vibratoDelaySteps
            guard after > 0 else { return 0 }
            let ramp = min(1, after / (ChipCore.vibratoRampFrames * tickSamples))
            return ChipCore.vibratoSemitones * ramp
                * sin(2 * .pi * ChipCore.vibratoHertz * after / sampleRate)
        case .glide:
            return v.glideFrom * max(0, 1 - frame * tickSamples / (v.fxStep * ChipCore.glideSteps))
        case .bendIn:
            return -ChipCore.bendInSemitones * max(0, 1 - frame / ChipCore.bendInFrames)
        }
    }

    /// The NES timer period for `freq` on a channel of `kind`.
    private func period(_ freq: Double, kind: Int32) -> Double {
        let k = kind == Int32(ChannelKind.triangle.rawValue) ? 32.0 : 16.0
        return ChipCore.nesCPUHertz / (k * freq)
    }

    /// Recomputes the effect's offset when the effect clock crosses into a
    /// new tick, and holds it otherwise.
    private func advanceEffect(_ v: inout VoiceState, kind: Int32) {
        let frame = Int32(Double(v.fxSamples) / tickSamples)
        guard frame != v.fxFrame else { return }
        v.fxFrame = frame
        v.fxOffset = effectSemitones(v, kind: kind)
        applyPitch(&v, kind: kind)
        // A 2A03 channel goes silent below period 8, so a slide up that
        // gets there releases the note. One that started there holds.
        if v.fx == NoteEffect.slideUp.rawValue {
            let p0 = period(v.baseFreq, kind: kind)
            if p0 > ChipCore.periodMin,
               p0 - ChipCore.slideUpUnitsPerFrame * Double(frame) <= ChipCore.periodMin {
                v.releasing = true
            }
        }
    }

    /// Rebuilds `inc` from the base pitch, the arpeggio offset and the held
    /// effect offset, clamped to the note range. On noise the effect moves
    /// the pitch in hardware-rate-sized jumps from the plain note. Only
    /// voices with an effect come here; a plain note keeps the original
    /// arithmetic, bit for bit.
    private func applyPitch(_ v: inout VoiceState, kind: Int32) {
        let range = ChipCore.lowestFrequency...ChipCore.highestFrequency
        var freq = (v.baseFreq * pow(2.0, (v.arpSemis + v.fxOffset) / 12.0)).clamped(to: range)
        if kind == Int32(ChannelKind.noise.rawValue) {
            // The shift register clocks at 8 × freq. Start from the plain
            // pitch (arp, no effect) and scale it by how far the effect has
            // moved in NES noise rates, so offset 0 is exactly the plain
            // note. Not clamped again.
            let plain = (v.baseFreq * pow(2.0, v.arpSemis / 12.0)).clamped(to: range)
            let c0 = 8 * plain
            freq = c0 * (noiseRate(8 * freq) / noiseRate(c0)) / 8
        }
        v.inc = freq / sampleRate
    }

    /// The NES noise rate nearest `clock` in log pitch. The clocks run
    /// fastest first, so the first split the clock reaches names its rate;
    /// a clock exactly on a split takes the faster one.
    private func noiseRate(_ clock: Double) -> Double {
        for i in 0..<(noiseClockCount - 1) where clock >= noiseSplits[i] {
            return noiseClocks[i]
        }
        return noiseClocks[noiseClockCount - 1]
    }

    private func triggerStep(_ pat: Int32, _ step: Int32, tracks: Int) {
        let s = Int(step)
        let p = Int(pat)
        for c in 0..<tracks {
            let note = pattern[cell(p, c, s)]
            if note == Chip.noteOff {
                if voices[c].active { voices[c].releasing = true }
                voices[c].declick = 0
                voices[c].pendingNote = Chip.emptyNote
            } else if note >= 0 {
                trigger(track: c, note: note,
                        effect: NoteEffect(rawValue: effects[cell(p, c, s)]) ?? .none)
                // Recorded here rather than in `begin`, because a retrigger
                // defers the note past its de-click fade — the cell it came
                // from is known now, not when it eventually starts.
                voices[c].sourcePattern = pat
                voices[c].sourceStep = step
            }
        }
    }

    /// Produces one sample for a voice, advancing its oscillator state.
    private func voiceSample(_ c: Int) -> Double {
        var v = voices[c]
        // A voice mid-attack sits at env 0 and must not be culled here.
        guard v.active, v.env > 0.0001 || v.attack > 0 || v.declick > 0 else {
            if v.active { v.active = false; v.env = 0; voices[c] = v }
            return 0
        }
        let p = params[c]

        // Arpeggio: step through the offsets at ~50 Hz for that "fake chord" trill.
        if p.arpCount > 1 {
            v.arpCounter += 1
            if Double(v.arpCounter) >= sampleRate / 50.0 {
                v.arpCounter = 0
                v.arpIndex = (v.arpIndex + 1) % p.arpCount
                let semis = Double(p.arp(Int(v.arpIndex)))
                v.arpSemis = semis
                if v.fx == NoteEffect.none.rawValue {
                    v.inc = (v.baseFreq * pow(2.0, semis / 12.0)) / sampleRate
                } else {
                    // The new arp note takes the effect offset this tick holds.
                    applyPitch(&v, kind: p.kind)
                }
            }
        }

        // An effect moves the pitch once per tick, on top of the arpeggio.
        if v.fx != NoteEffect.none.rawValue {
            advanceEffect(&v, kind: p.kind)
            if v.fxSamples < Int32.max { v.fxSamples += 1 }
        }

        var out: Double
        switch ChannelKind(rawValue: Int(p.kind)) ?? .pulse1 {
        case .pulse1, .pulse2:
            v.phase += v.inc
            if v.phase >= 1 { v.phase -= 1 }
            out = v.phase < p.duty ? 1.0 : -1.0

        case .triangle:
            v.phase += v.inc
            if v.phase >= 1 { v.phase -= 1 }
            // 16 quantization steps per half cycle, like the NES triangle channel.
            let tri = v.phase < 0.5 ? v.phase * 4.0 - 1.0 : 3.0 - v.phase * 4.0
            out = (tri * 8.0).rounded(.down) / 8.0

        case .noise:
            // Clock a 15-bit LFSR at a multiple of the note frequency so the
            // noise is pitched rather than a flat hiss.
            v.noisePhase += v.inc * 8.0
            while v.noisePhase >= 1 {
                v.noisePhase -= 1
                let bit = (v.lfsr ^ (v.lfsr >> 1)) & 1
                v.lfsr = (v.lfsr >> 1) | (bit << 14)
                v.noiseLevel = (v.lfsr & 1) == 1 ? 1.0 : -1.0
            }
            out = v.noiseLevel
        }

        if v.previewSamples > 0 {
            v.previewSamples -= 1
            if v.previewSamples == 0 { v.releasing = true }
        }

        // Envelope. The order matters: a pending retrigger owns the voice until
        // its fade completes, and the note that follows starts in attack.
        if v.declick > 0 {
            v.declick -= 1
            v.env = max(0, v.env - v.declickDec)
            if v.declick == 0 {
                let note = v.pendingNote
                if note >= 0 {
                    begin(&v, kind: p.kind, note: note, effect: v.pendingEffect)
                } else {
                    v.env = 0
                    v.active = false
                }
            }
        } else if v.attack > 0 {
            v.attack -= 1
            v.env = min(1.0, v.env + v.attackInc)
        } else if v.releasing {
            v.env *= releaseCoeff
        } else if p.sustain == 0 {
            v.env *= p.decayCoeff
        }

        out *= v.env * p.volume
        if p.muted == 1 { out = 0 }
        voices[c] = v
        return out
    }

    /// Renders `frames` mono samples. Used by both the live render callback and
    /// the offline WAV exporter.
    ///
    /// With `stems`, also writes each track's part of the same samples:
    /// track `c`'s frame `i` at `stems[c * frames + i]`, for every track up to
    /// `trackCount`. Rendered in this one pass rather than a pass per track
    /// with the others muted, because the soft clip at the end is not
    /// linear: a track clipped on its own is louder than it is in the mix,
    /// and the parts would not add back up to it. Each part goes through its
    /// own copy of the linear filters and then takes the clipper's gain for
    /// that sample (`tanh(1.2 y) / y` of the whole mix), so the parts sum to
    /// `out` to floating-point rounding. A muted track's part is silence,
    /// as it is in the mix. `out` is the same with or without `stems`.
    func render(frames: Int, into out: UnsafeMutablePointer<Float>,
                stems: UnsafeMutablePointer<Float>? = nil) {
        let sps = samplesPerStep()
        let patterns = Int32(min(max(patternCount, 1), Int32(Chip.maxPatterns)))
        let links = Int32(min(max(chainCount, 1), Int32(Chip.maxChain)))
        let tracks = Int(min(max(trackCount, 1), Int32(Chip.maxTracks)))
        // Four tracks keep the level they always had; beyond that the mix is
        // pulled down so eight voices at once don't ride the soft clipper.
        let gain = 0.32 * (4.0 / Double(max(tracks, 4))).squareRoot()

        // Pick up anything the main thread asked to cut since the last buffer.
        // Once per buffer rather than per sample, and via the token rather than
        // a flag written straight into `voices`, which the per-sample
        // read-modify-write below would clobber.
        // `releaseAck` is written only here, on the audio thread. A token
        // bumped while the transport was stopped is acked against a voice
        // `start`/`load` has already silenced, so the `active` guard drops it —
        // no main-thread sync needed, and none wanted: writing into `voices`
        // from outside is the hazard this whole mechanism exists to avoid.
        for c in 0..<tracks where params[c].releaseToken != voices[c].releaseAck {
            voices[c].releaseAck = params[c].releaseToken
            guard voices[c].active else { continue }
            voices[c].releasing = true
            voices[c].previewSamples = 0
            voices[c].declick = 0
            voices[c].pendingNote = Chip.emptyNote
        }

        // A `start()` since the last buffer rewinds the transport here rather
        // than on the main thread — see `start()` for why it cannot do it
        // itself. Before the sample loop, so the first step lands on frame 0.
        if transport[0] != transport[1] {
            transport[1] = transport[0]
            chainPos = 0
            currentPattern = songMode ? chain[0] : focusPattern
            currentStep = 0
            sampleCounter = 0
            lpState = 0
            dcX = 0
            dcY = 0
            busState.update(repeating: 0, count: Chip.maxTracks * 3)
        }

        for i in 0..<frames {
            if playing {
                if currentPattern >= patterns { currentPattern = 0 }
                let len = min(max(patternLengths[Int(currentPattern)], 1), Int32(Chip.maxSteps))
                // The edited pattern can shrink under the playhead, and a mode
                // switch can move it to a shorter pattern mid-bar.
                if currentStep >= len { currentStep = 0 }

                if sampleCounter <= 0 {
                    triggerStep(currentPattern, currentStep, tracks: tracks)
                    sampleCounter = sps
                }
                sampleCounter -= 1
                if sampleCounter <= 0 {
                    currentStep += 1
                    if currentStep >= len {
                        currentStep = 0
                        if songMode {
                            chainPos = (chainPos + 1) % links
                            currentPattern = min(chain[Int(chainPos)], patterns - 1)
                        } else {
                            currentPattern = min(focusPattern, patterns - 1)
                        }
                    }
                }
            }

            var mix = 0.0
            if stems != nil {
                for c in 0..<tracks {
                    let sample = voiceSample(c)
                    busInput[c] = sample
                    mix += sample
                }
            } else {
                for c in 0..<tracks { mix += voiceSample(c) }
            }
            mix *= gain * masterVolume

            // The DC blocker below feeds `dcY` back into itself, so a single
            // non-finite sample reaching it doesn't glitch — it latches, and
            // the app outputs NaN until it's relaunched. `Instrument.normalize`
            // is what stops such a sample existing; this is the backstop that
            // keeps a miss to one bad buffer instead of a dead audio engine.
            if !mix.isFinite {
                mix = 0
                lpState = 0
                dcX = 0
                dcY = 0
                if stems != nil {
                    busState.update(repeating: 0, count: Chip.maxTracks * 3)
                    busInput.update(repeating: 0, count: tracks)
                }
            }

            // Gentle lowpass, DC blocker, then a soft clip so stacked channels
            // never crack.
            lpState += (mix - lpState) * 0.55
            dcY = lpState - dcX + 0.9985 * dcY
            dcX = lpState
            let clipped = tanh(dcY * 1.2)
            out[i] = Float(clipped)

            if let stems {
                // The clipper's gain at this sample; its limit at silence.
                let clipGain = abs(dcY) > 1e-12 ? clipped / dcY : 1.2
                let scale = gain * masterVolume
                for c in 0..<tracks {
                    let bus = busState + c * 3
                    bus[0] += (busInput[c] * scale - bus[0]) * 0.55
                    bus[2] = bus[0] - bus[1] + 0.9985 * bus[2]
                    bus[1] = bus[0]
                    stems[c * frames + i] = Float(bus[2] * clipGain)
                }
            }
        }
    }
}
