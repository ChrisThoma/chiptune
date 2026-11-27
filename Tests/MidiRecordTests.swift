import XCTest
@testable import Chiptune

/// Recording from a MIDI keyboard. Off, a note on picks and plays a pitch the
/// way a clicked key does. Step record writes it at the cursor and moves on,
/// as typing does. Live record, while the sequencer plays, writes it at the
/// step nearest to when it was played.
///
/// The model is driven directly: `midiNoteOn` is what the Mac's MIDI input
/// calls, and the playhead is fed one tick at a time through `applyPlayhead`
/// with a fake clock, so nothing here waits on real time.
@MainActor
final class MidiRecordTests: XCTestCase {

    private var temp: TempStore!
    private var studio: Studio!
    /// What `studio.clock` reads. Seconds, on no particular epoch.
    private var now: TimeInterval = 1000

    override func setUp() {
        super.setUp()
        temp = makeTempStore()
        studio = Studio(store: temp.store, autosaveEnabled: false)
        studio.open(Song(name: "Record"))
        studio.clock = { [unowned self] in self.now }
    }

    override func tearDown() {
        studio.invalidateTimers()
        studio = nil
        temp = nil
        super.tearDown()
    }

    /// One step at the song's tempo (120 BPM, four steps a beat).
    private var step: TimeInterval { 60.0 / (studio.song.tempo * Double(Chip.stepsPerBeat)) }

    private func cell(_ pattern: Int, _ track: Int, _ step: Int) -> Int8 {
        studio.song.patterns[pattern].rows[track][step]
    }

    private func coreCell(_ pattern: Int, _ track: Int, _ step: Int) -> Int8 {
        studio.engine.core.note(pattern: pattern, track: track, step: step)
    }

    /// PATT playback, without the audio engine: the parts of `play()` the
    /// model reads.
    private func pretendPlaying() {
        studio.isPlaying = true
    }

    // MARK: Mode

    func testRecordIsOffByDefaultAndCycles() {
        XCTAssertEqual(studio.recordMode, .off)
        studio.cycleRecordMode()
        XCTAssertEqual(studio.recordMode, .step)
        studio.cycleRecordMode()
        XCTAssertEqual(studio.recordMode, .live)
        studio.cycleRecordMode()
        XCTAssertEqual(studio.recordMode, .off)
    }

    func testStepSizeStaysBetweenOneAndSixteen() {
        XCTAssertEqual(studio.recordStepSize, 1)
        studio.recordStepSize = 0
        XCTAssertEqual(studio.recordStepSize, 1)
        studio.recordStepSize = 40
        XCTAssertEqual(studio.recordStepSize, 16)
    }

    /// A record mode is how this session is working, not part of the song:
    /// opening another song keeps it, and the song's file never holds it.
    func testRecordModeIsNotSavedInTheSong() throws {
        studio.recordMode = .step
        let data = try JSONEncoder().encode(studio.song)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(json.contains("record"), json)
    }

    // MARK: Off

    func testOffPicksAndPlaysThePitchAndWritesNothing() {
        studio.selectedStep = 3
        let before = studio.song
        studio.midiNoteOn(67)
        XCTAssertEqual(studio.selectedNote, 67)
        XCTAssertEqual(studio.song, before, "off must not write")
        XCTAssertEqual(studio.selectedStep, 3, "off must not move the cursor")
        XCTAssertFalse(studio.canUndo)
    }

    func testOffKeepsTheSelection() {
        studio.select(from: CellPosition(track: 0, step: 0), to: CellPosition(track: 1, step: 3))
        XCTAssertNotNil(studio.selection, "precondition")
        studio.midiNoteOn(67)
        XCTAssertNotNil(studio.selection, "off behaves exactly as before: the selection stays")
    }

    // MARK: Step record

    func testStepWritesAtTheCursorAndAdvancesOne() {
        studio.recordMode = .step
        studio.selectedTrack = 1
        studio.selectedStep = 4
        studio.midiNoteOn(64)
        XCTAssertEqual(cell(0, 1, 4), 64)
        XCTAssertEqual(studio.selectedStep, 5)
        XCTAssertEqual(studio.selectedNote, 64)
    }

    func testStepAdvancesByTheStepSize() {
        studio.recordMode = .step
        studio.recordStepSize = 4
        studio.selectedStep = 0
        studio.midiNoteOn(60)
        studio.midiNoteOn(62)
        XCTAssertEqual(cell(0, 0, 0), 60)
        XCTAssertEqual(cell(0, 0, 4), 62)
        XCTAssertEqual(studio.selectedStep, 8)
    }

    func testStepWrapsAtThePatternEnd() {
        studio.recordMode = .step
        studio.recordStepSize = 3
        studio.selectedStep = 14
        studio.midiNoteOn(60)
        XCTAssertEqual(cell(0, 0, 14), 60)
        XCTAssertEqual(studio.selectedStep, 1, "14 + 3 wraps to 1 in a 16-step pattern")
    }

    func testStepRunIsOneUndoLikeTyping() {
        studio.recordMode = .step
        studio.midiNoteOn(60)
        studio.midiNoteOn(62)
        studio.midiNoteOn(64)
        studio.undo()
        XCTAssertEqual(cell(0, 0, 0), Chip.emptyNote)
        XCTAssertEqual(cell(0, 0, 1), Chip.emptyNote)
        XCTAssertEqual(cell(0, 0, 2), Chip.emptyNote)
        XCTAssertFalse(studio.canUndo)
    }

    func testStepClearsTheSelection() {
        studio.recordMode = .step
        studio.select(from: CellPosition(track: 0, step: 0), to: CellPosition(track: 1, step: 3))
        studio.midiNoteOn(60)
        XCTAssertNil(studio.selection)
    }

    /// Mirrored to the core, so the next pass plays it.
    func testStepWriteReachesTheCore() {
        studio.recordMode = .step
        studio.selectedStep = 2
        studio.midiNoteOn(65)
        XCTAssertEqual(coreCell(0, 0, 2), 65)
    }

    // MARK: Live record

    func testLiveWhenStoppedActsLikeStep() {
        studio.recordMode = .live
        studio.recordStepSize = 2
        studio.selectedStep = 5
        studio.midiNoteOn(60)
        XCTAssertEqual(cell(0, 0, 5), 60)
        XCTAssertEqual(studio.selectedStep, 7)
    }

    func testLiveWritesAtThePlayheadEarlyInAStep() {
        studio.recordMode = .live
        studio.selectedTrack = 2
        studio.selectedStep = 11
        pretendPlaying()
        studio.applyPlayhead(step: 4, pattern: 0)
        now += step * 0.3
        studio.midiNoteOn(64)
        XCTAssertEqual(cell(0, 2, 4), 64)
        XCTAssertEqual(studio.selectedStep, 11, "live record leaves the cursor alone")
    }

    /// A note played just before a step is meant for that step.
    func testLiveRoundsUpToTheNextStepLateInAStep() {
        studio.recordMode = .live
        pretendPlaying()
        studio.applyPlayhead(step: 4, pattern: 0)
        now += step * 0.7
        studio.midiNoteOn(64)
        XCTAssertEqual(cell(0, 0, 5), 64)
        XCTAssertEqual(cell(0, 0, 4), Chip.emptyNote)
    }

    /// The timer's tick reports how far into its step the sequencer already
    /// is, so the step's start is placed in the past, not at the tick.
    func testLiveUsesTheSequencersOwnTimeIntoTheStep() {
        studio.recordMode = .live
        pretendPlaying()
        studio.applyPlayhead(step: 4, pattern: 0, secondsIntoStep: step * 0.4)
        now += step * 0.2
        studio.midiNoteOn(64)
        XCTAssertEqual(cell(0, 0, 5), 64, "0.4 + 0.2 of a step is past halfway")
    }

    func testLiveWrapsToStepZeroAtThePatternEnd() {
        studio.recordMode = .live
        pretendPlaying()
        studio.applyPlayhead(step: 15, pattern: 0)
        now += step * 0.8
        studio.midiNoteOn(64)
        XCTAssertEqual(cell(0, 0, 0), 64)
    }

    func testLiveClearsTheSelection() {
        studio.recordMode = .live
        studio.select(from: CellPosition(track: 0, step: 0), to: CellPosition(track: 1, step: 3))
        pretendPlaying()
        studio.applyPlayhead(step: 4, pattern: 0)
        studio.midiNoteOn(64)
        XCTAssertNil(studio.selection)
    }

    /// In SONG mode the note goes where it was heard: the pattern sounding,
    /// even with the grid pinned to another one.
    func testLiveWritesToThePlayingPatternInSongMode() {
        studio.addPattern()
        studio.selectPattern(0)
        studio.recordMode = .live
        studio.setSongMode(true)
        pretendPlaying()
        studio.applyPlayhead(step: 0, pattern: 0, slot: 0)
        studio.applyPlayhead(step: 6, pattern: 1, slot: 1)
        studio.selectPattern(0)
        XCTAssertEqual(studio.selectedPattern, 0, "precondition: grid pinned to A")
        XCTAssertEqual(studio.playingPattern, 1, "precondition: B sounding")
        studio.midiNoteOn(70)
        XCTAssertEqual(cell(1, 0, 6), 70)
        XCTAssertEqual(cell(0, 0, 6), Chip.emptyNote)
        XCTAssertEqual(coreCell(1, 0, 6), 70)
    }

    /// Rounding past the last step of a SONG pattern lands on the first step
    /// of the pattern that plays next.
    func testLiveRoundsIntoTheNextPatternInSongMode() {
        studio.addPattern()
        studio.recordMode = .live
        studio.setSongMode(true)
        pretendPlaying()
        studio.applyPlayhead(step: 15, pattern: 0, slot: 0)
        now += step * 0.9
        studio.midiNoteOn(70)
        XCTAssertEqual(cell(1, 0, 0), 70)
        XCTAssertEqual(cell(0, 0, 0), Chip.emptyNote)
    }

    func testLivePassIsOneUndoStep() {
        studio.recordMode = .live
        studio.undoCoalescingWindow = 0
        pretendPlaying()
        studio.applyPlayhead(step: 2, pattern: 0)
        studio.midiNoteOn(60)
        now += 5
        studio.applyPlayhead(step: 9, pattern: 0)
        studio.midiNoteOn(62)
        studio.undo()
        XCTAssertEqual(cell(0, 0, 2), Chip.emptyNote)
        XCTAssertEqual(cell(0, 0, 9), Chip.emptyNote)
        XCTAssertFalse(studio.canUndo, "the whole pass was one step")
    }

    func testANoteInTheNextPassIsANewUndoStep() {
        studio.recordMode = .live
        pretendPlaying()
        studio.applyPlayhead(step: 2, pattern: 0)
        studio.midiNoteOn(60)
        studio.applyPlayhead(step: 14, pattern: 0)
        studio.applyPlayhead(step: 1, pattern: 0)          // wrapped: pass two
        studio.midiNoteOn(62)
        studio.undo()
        XCTAssertEqual(cell(0, 0, 1), Chip.emptyNote, "pass two undone")
        XCTAssertEqual(cell(0, 0, 2), 60, "pass one kept")
        studio.undo()
        XCTAssertEqual(cell(0, 0, 2), Chip.emptyNote)
    }

    /// A note played early is heard as it was played. Were the cell mirrored
    /// to the core at once, the sequencer would play it again a moment later
    /// when it reaches the step, so the core gets it only once that step has
    /// gone by; the next pass plays it as written.
    func testAnEarlyNoteIsNotPlayedAgainOnTheSamePass() {
        studio.recordMode = .live
        pretendPlaying()
        studio.applyPlayhead(step: 4, pattern: 0)
        now += step * 0.8
        studio.midiNoteOn(64)
        XCTAssertEqual(cell(0, 0, 5), 64)
        XCTAssertEqual(coreCell(0, 0, 5), Chip.emptyNote, "the sequencer must not retrigger it this pass")
        studio.applyPlayhead(step: 5, pattern: 0)
        XCTAssertEqual(coreCell(0, 0, 5), Chip.emptyNote, "still on that step")
        studio.applyPlayhead(step: 6, pattern: 0)
        XCTAssertEqual(coreCell(0, 0, 5), 64, "past it: the next pass plays it")
    }

    /// The same over a cell that already held a note: the old note mustn't
    /// sound right after the new one either.
    func testAnEarlyNoteOverAnOldOneSilencesTheOldOneThisPass() {
        studio.setNote(track: 0, step: 5, note: 48)
        studio.recordMode = .live
        pretendPlaying()
        studio.applyPlayhead(step: 4, pattern: 0)
        now += step * 0.8
        studio.midiNoteOn(64)
        XCTAssertEqual(coreCell(0, 0, 5), Chip.emptyNote)
        studio.stop()
        XCTAssertEqual(coreCell(0, 0, 5), 64, "stopping hands the core every deferred note")
    }

    /// A late note's step has already sounded, so it is written straight
    /// through for the next pass.
    func testALateNoteGoesStraightToTheCore() {
        studio.recordMode = .live
        pretendPlaying()
        studio.applyPlayhead(step: 4, pattern: 0)
        now += step * 0.2
        studio.midiNoteOn(64)
        XCTAssertEqual(coreCell(0, 0, 4), 64)
    }

    /// Recording is for the pattern sounding; it must not pin the grid and
    /// stop SONG mode following the arrangement.
    func testLiveRecordDoesNotPinTheGrid() {
        studio.addPattern()
        studio.recordMode = .live
        studio.setSongMode(true)
        pretendPlaying()
        studio.applyPlayhead(step: 3, pattern: 0, slot: 0)
        studio.midiNoteOn(64)
        studio.applyPlayhead(step: 0, pattern: 1, slot: 1)
        XCTAssertEqual(studio.selectedPattern, 1, "the grid still follows the song")
    }

    /// The playhead timer reads this beside `currentStep`; it has to count
    /// from the step's start, not from the tick.
    func testCoreReportsTimeIntoTheStep() {
        let core = ChipCore(sampleRate: RenderHarness.sampleRate)
        core.tempo = 120
        XCTAssertEqual(core.secondsIntoStep, 0, "stopped: nothing to measure")
        core.start()
        let sps = Chip.samplesPerStep(tempo: 120, sampleRate: RenderHarness.sampleRate)
        _ = RenderHarness.renderMono(core, frames: sps + sps / 4)
        XCTAssertEqual(core.currentStep, 1)
        XCTAssertEqual(core.secondsIntoStep, 0.125 / 4, accuracy: 0.001)
    }

    #if os(macOS)
    // MARK: The Mac's MIDI input

    func testKeyboardNoteOnRecordsWhenArmed() {
        studio.recordMode = .step
        MIDIKeyboard.press(.on(note: 67), studio: studio)
        XCTAssertEqual(cell(0, 0, 0), 67)
    }

    func testKeyboardNoteOffWritesNothing() {
        studio.recordMode = .step
        studio.selectedStep = 3
        MIDIKeyboard.press(.off(note: 67), studio: studio)
        XCTAssertEqual(cell(0, 0, 3), Chip.emptyNote)
        XCTAssertEqual(studio.selectedStep, 3)
        XCTAssertFalse(studio.canUndo)
    }
    #endif
}
