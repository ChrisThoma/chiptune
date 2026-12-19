import Foundation
import Observation

/// App-wide state: the song being edited, the audio engine, and the editing
/// cursor. Every mutation pushes the relevant slice down to the DSP core.
@Observable
final class Studio {
    var song: Song {
        didSet {
            // A selection is a rectangle in one song's pattern; another
            // song's cells are not what was chosen.
            if song.id != oldValue.id { pushAll(); clearSelection(); cursorShown = false }
            if song != oldValue { scheduleAutosave() }
        }
    }

    /// Note the keyboard will write into the grid.
    var selectedNote: Int8 = 60 {
        // Every way of choosing a pitch goes through this property, so
        // remembering it here is what keeps the on-screen keys and the typed
        // ones from disagreeing about what OFF should disarm to.
        didSet { if selectedNote >= 0 { lastPitch = selectedNote } }
    }
    /// The pitch OFF was armed over, so a second tap can put it back.
    @ObservationIgnored private var lastPitch: Int8 = 60
    /// Index into `song.tracks`, not a `ChannelKind`.
    var selectedTrack: Int = 0
    /// Step the grid cursor sits on. Paired with `selectedTrack`, this is the
    /// cell the hardware keyboard writes into.
    var selectedStep: Int = 0
    /// Octave the keys write in. Shared by the on-screen keyboard and the
    /// hardware one so the two can't drift apart and disagree about what
    /// pressing a key means.
    var octave: Int = 5
    /// A hardware key has been pressed this session. Keeps the Keyboard
    /// shortcuts menu item, and lets a tap place the cursor, once a keyboard
    /// has said something, even after it's unplugged.
    var hardwareKeyboardInUse = false
    /// The grid draws the cursor, and the keys that edit at it (Option and an
    /// arrow, Cut, Copy and Paste with nothing selected) act on its cell.
    /// Until a key press or a tap shows it, those keys do nothing: with
    /// nothing to move it, a highlighted cell reads as a selection the user
    /// didn't make, and an edit there would land on a cell nobody can see.
    /// Opening another pattern or song hides it again, since the grid jumps
    /// to the top and the row it remembers may be off screen. Note keys and
    /// Delete still write as the first key, and show it where they wrote.
    var cursorShown = false
    /// Bumped each time Escape (or Cmd+.) is pressed with something presented.
    /// A counter rather than a flag because two presses are two requests, and
    /// a flag that was already true would swallow the second; the editor
    /// watches it and closes whatever it has up.
    private(set) var dismissRequests = 0
    /// Asks the grid to bring the selected track's column on screen. Bumped by
    /// each Undo or Redo that restored a snapshot and by each Left or Right
    /// arrow, so the grid can tell those from the taps, reorder drags and
    /// playback that move the selection too and keep their own scrolling.
    private(set) var revealRequest = RevealRequest()
    /// Track reorder mode. Held here, not in the grid's own `@State`, so a pose
    /// change on a folding display that rebuilds the grid does not end it.
    private(set) var reorderingTracks = false
    /// The cells can't be seen well enough to edit: dimmed in track reorder
    /// mode, or covered by full-screen oscilloscopes. No key may select or
    /// change them.
    var cellsLocked: Bool { reorderingTracks || scopes.fillsScreen }
    /// Arrangement's Edit mode. Held here, not in ArrangementView's own
    /// `@State`, so the sheet/popover swap of a Duo pose change, which rebuilds
    /// the view, does not end it. Closing Arrangement and switching songs do.
    private(set) var editingArrangement = false
    /// Index into `song.patterns` — the pattern the grid is editing.
    var selectedPattern: Int = 0 {
        // Every way of changing pattern (a chip, SONG-mode follow, undo, a
        // delete) lands here, so this is the one place that can promise a
        // selection never outlives the pattern it was drawn on. SONG-mode
        // follow puts the cursor back up afterwards (`applyPlayhead`).
        didSet {
            if selectedPattern != oldValue {
                clearSelection()
                cursorShown = false
            }
        }
    }
    /// The rectangle of cells selected in the pattern being edited, as the
    /// selection methods (`StudioSelection.swift`) last set it. Read
    /// `selection`, which clips it to the pattern as it is now; write only
    /// through those methods. Not part of the song, so never saved, and not
    /// part of an undo snapshot: undo keeps it only while it still fits.
    var selectionState: CellSelectionState?
    /// Where copy, cut and paste go. The system pasteboard in the app; tests
    /// swap in one that lives in memory.
    @ObservationIgnored var pasteboard: CellPasteboard = SystemCellPasteboard()
    /// PATT loops the pattern being edited; SONG follows the arrangement.
    var songMode: Bool = false
    var isPlaying: Bool = false
    /// Mirrors the sequencer position for the playhead highlight.
    var playhead: Int = 0
    /// Pattern the sequencer is actually on, which in SONG mode is not always
    /// the one being edited.
    var playingPattern: Int = 0
    /// Arrangement section the sequencer is on in SONG mode. Kept separately
    /// from `playingPattern`: one pattern can fill several sections, so the
    /// pattern index can't say which section is sounding — and with repeats it
    /// can't show progress through a section either.
    var playingSection: Int = 0
    /// What a MIDI keyboard's note on does (`midiNoteOn`). How this session
    /// is working, not part of the song, so it is never saved.
    var recordMode: RecordMode = .off
    /// How many steps step record moves the cursor after each note: 1 for a
    /// run of sixteenths, 4 for one note a beat.
    var recordStepSize: Int = 1 {
        didSet {
            let clamped = recordStepSize.clamped(to: Studio.recordStepRange)
            if clamped != recordStepSize { recordStepSize = clamped }
        }
    }
    static let recordStepRange = 1...16
    /// Seconds on a steady clock. Live record measures how far into its step
    /// a note was played against it; tests swap in one they move by hand.
    @ObservationIgnored var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// `clock` time at which the step under `playhead` began, as of the last
    /// playhead tick. Live record rounds from here (`StudioRecord.swift`).
    @ObservationIgnored var stepStartedAt: TimeInterval = 0
    /// Goes up each time the sequencer starts a pattern over: a PATT loop
    /// wrapping, or SONG playback reaching the next arrangement slot. One
    /// live-record undo step covers one pass.
    @ObservationIgnored var playPass = 0
    /// The flattened `song.chain` slot SONG playback is on, so live record can
    /// tell which pattern comes next.
    @ObservationIgnored var playingChainSlot = 0
    /// Live-recorded notes written ahead of the sequencer, held back from the
    /// core until their step has gone by (see `flushDeferredLiveNotes`).
    @ObservationIgnored var deferredLiveNotes: [DeferredLiveNote] = []
    var exportURL: URL?
    /// The export panel's format, repeats and ending, and what `export()`
    /// uses when it is given no options. Kept here rather than in the panel
    /// so they survive it closing for the share sheet and coming back after
    /// a canceled share. They belong to one export, not to the app: when it
    /// ends, `endExportFlow` puts them back to the defaults.
    var exportOptions = ExportOptions()
    /// True while an export (WAV or MIDI) is running off the main thread.
    var isExporting = false
    /// 0...1 while `isExporting`. A long arrangement takes real time, and a
    /// spinner with no end in sight reads as a hang.
    var exportProgress: Double = 0
    /// Monotonic completion token for views that must observe even an export
    /// which starts and finishes between two SwiftUI render passes.
    var completedExportAttempt = 0
    /// Goes up each time a new song makes a review request due.
    private(set) var reviewRequestAttempt = 0
    /// The last export to finish ended because it was canceled. Read with
    /// `completedExportAttempt`, so VoiceOver hears "Export canceled" only
    /// once the render has actually stopped.
    private(set) var lastExportWasCanceled = false
    /// The song the running export was started from, nil when none is running.
    private(set) var exportingSongID: UUID?

    // MARK: Reported failures
    //
    // Each of these is a thing that used to fail silently. They're plain
    // strings rather than Errors because they exist to be shown to someone
    // who wants to know whether their song is safe, not to be pattern-matched.

    /// The export produced no file.
    var exportError: String?
    /// Audio wouldn't start, so nothing was going to be heard.
    var audioError: String?
    /// A save failed. The one that loses work.
    var storageError: String?
    /// A library delete failed. Kept apart from `storageError` so it can be
    /// titled as a delete, not a save.
    var deleteError: String?
    /// Song files in the library that would not decode. Set once per file,
    /// at the first launch or library load that sees it; a later launch
    /// stays quiet unless the file changes.
    var unreadableSongsNotice: String?

    /// Where songs are read and written. Injectable so tests get a temp
    /// directory instead of the real Documents folder.
    @ObservationIgnored var store: SongStore
    /// The offline renderer, WAV or MIDI by the options' format. Injectable so
    /// a test can make export fail, stall, or report whatever progress it likes without needing a way to
    /// make the real renderer do those things. Async because the video's
    /// awaits AVFoundation (see `VideoExport.render`); a test's plain closure
    /// still fits.
    @ObservationIgnored var renderer: @Sendable (ExportRequest) async -> ExportResult
    /// Seconds of quiet after the last edit before autosave fires. Tests turn
    /// autosave off entirely: a live timer makes editing tests order-dependent.
    @ObservationIgnored var autosaveInterval: TimeInterval = 1.5
    @ObservationIgnored var autosaveEnabled: Bool

    /// Readable by tests so they can assert the DSP core mirrors the model —
    /// the class of bug where an edit lands in `song` but never reaches audio.
    @ObservationIgnored private(set) var engine = AudioEngine()
    /// The oscilloscopes over the grid.
    @ObservationIgnored let scopes: LiveScopes
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var autosaveTimer: Timer?
    @ObservationIgnored private var sessionObserver: AudioSessionObserver?
    @ObservationIgnored private var exportCancel: CancelToken?
    /// Holds the screen awake and asks iOS for background time while a video
    /// renders (see `SystemExportKeepAlive`). Injectable so a test can see it
    /// begun and ended on every way a render finishes.
    @ObservationIgnored var keepAlive: ExportKeepAlive

    init(store: SongStore = .shared,
         autosaveEnabled: Bool = true,
         // Wrapped in a closure rather than passed as `Export.render`: a
         // bare static-method reference isn't itself `@Sendable`, and the
         // implicit conversion is a warning.
         renderer: @escaping @Sendable (ExportRequest) async -> ExportResult = { await Export.render($0) },
         keepAlive: ExportKeepAlive = SystemExportKeepAlive(),
         samples: SampleSongs = .bundled,
         defaults: UserDefaults = .standard) {
        self.store = store
        scopes = LiveScopes(ring: engine.scopes, defaults: defaults)
        self.keepAlive = keepAlive
        self.autosaveEnabled = autosaveEnabled
        self.renderer = renderer
        // Reopen whatever was last on screen. Losing an unsaved loop to a
        // relaunch is not a thing this app should ever do, so every edit
        // autosaves and the last song is restored here.
        let launchLibrary = store.loadLibrary()
        if let restored = store.loadLast() {
            song = restored
            // Samples this library hasn't had yet. They're stamped newer than
            // its songs, so if the open song was only ever found as the newest
            // file, it's remembered now to keep it the one that reopens.
            if samples.seed(into: store) > 0, store.currentID() != restored.id {
                store.setCurrent(restored.id)
            }
        } else {
            song = Song(name: Song.defaultName)
            seedDemo()
            // Before First Loop's save, which stamps it newest: it stays the
            // open song and the top of the library.
            samples.seed(into: store)
            save(song)
        }
        noteUnreadable(launchLibrary)
        pushAll()
        observeAudioSession()
    }

    /// Loads the library and reports any file not reported before, on this
    /// launch or an earlier one.
    func loadLibrary() -> [Song] {
        let library = store.loadLibrary()
        noteUnreadable(library)
        return library.songs
    }

    private func noteUnreadable(_ library: SongLibrary) {
        let fresh = store.claimUnreported(in: library)
        guard fresh > 0 else { return }
        unreadableSongsNotice = UnreadableSongs.message(count: fresh)
    }

    // MARK: Audio session

    /// The three ways the system silences a running engine. None of them are
    /// things the app does, and all of them leave PLAY lit over silence if
    /// they're ignored.
    private func observeAudioSession() {
        let observer = AudioSessionObserver()

        observer.onInterruptionBegan = { [weak self] in
            guard let self else { return }
            self.stop()
            // The session is gone; drop the engine too so the restart below
            // actually does something rather than seeing `running == true`.
            self.engine.stopEngine()
        }

        observer.onInterruptionEnded = { [weak self] in
            // The engine comes back, the sequencer does not. A song that
            // starts playing by itself when a call ends is startling, and
            // there is no way to know the phone is still in someone's pocket.
            self?.engine.startIfNeeded()
        }

        observer.onOutputDeviceLost = { [weak self] in
            // Headphones out. Carrying on means the speaker suddenly blares.
            self?.stop()
        }

        observer.onMediaServicesReset = { [weak self] in
            guard let self else { return }
            self.stop()
            self.engine.stopEngine()
            // Every audio object the process holds is invalid now, so the
            // graph is rebuilt and the whole song pushed into it again.
            self.engine.buildEngine()
            self.pushAll()
            self.pushArrangement()
            self.pushTransport()
        }

        sessionObserver = observer
    }

    /// Stops the audio engine when the app leaves the foreground. iOS suspends
    /// the process anyway without a background-audio mode, so if playback was
    /// still going, it goes through the same `stop()` the transport button
    /// uses rather than merely tearing down the engine — otherwise `isPlaying`
    /// and the rest of the transport state would keep claiming playback is
    /// ongoing after the audio has actually stopped.
    func stopEngineForBackground() {
        if isPlaying {
            stop()
        }
        engine.stopEngine()
    }

    // MARK: Reporting

    /// Writes a song, surfacing a failure instead of dropping it.
    @discardableResult
    private func save(_ song: Song, makeCurrent: Bool = true) -> Bool {
        var song = song
        // A title cleared mid-edit is not a committed name: write the one it
        // had before, so a relaunch or a Home press with the field empty
        // doesn't turn the song into "Untitled".
        if song.name.trimmingCharacters(in: .whitespaces).isEmpty,
           let held = nameBeforeBlank, held.id == song.id {
            song.name = held.name
        }
        do {
            try store.save(song, makeCurrent: makeCurrent)
            storageError = nil
            countForReview(song)
            return true
        } catch {
            storageError = WriteFailureMessage.save(name: song.name, error: error)
            return false
        }
    }

    /// A song the user started counts the first time it's saved with notes. A
    /// due request waits for the transport's Stop in `togglePlay`.
    private func countForReview(_ song: Song) {
        guard song.hasNotesAnywhere, let made = store.countNewSong(song.id),
              ReviewPromptPolicy.isDue(newSongsMade: made) else { return }
        store.markReviewOwed()
    }

    // MARK: Undo

    /// A point the editor can be put back to.
    ///
    /// The selection travels with the song deliberately: undoing a pattern
    /// delete has to put you back on the pattern you were editing, and
    /// `pushAll()` clamps both indices into whatever the *current* song allows,
    /// so they can't be recovered from the song alone.
    private struct Snapshot {
        var song: Song
        var selectedPattern: Int
        var selectedTrack: Int
    }

    /// A named run of edits that collapses to one undo step regardless of how
    /// long it takes. Distinct from time coalescing: typing a song name has no
    /// natural rhythm, so a wall-clock window would split a slow rename in two.
    enum CheckpointRun: Equatable {
        case rename
        /// Every note live record writes into one pattern during one pass of
        /// the loop. A take is played, not typed, so a pass is the unit worth
        /// undoing; a time window would split a sparse one into many steps.
        case liveRecord(pattern: UUID, pass: Int)
    }

    /// Tags a `checkpoint(coalescing: true)` call with the operation that made
    /// it, so time-coalescing only folds edits of the same kind — tapping the
    /// tempo stepper and then a grid cell within the window must stay two
    /// undo steps.
    ///
    /// Edits that land in one pattern carry that pattern's id, as `repeats`
    /// carries its section's: tapping a cell in A, switching to B and tapping
    /// one there inside the window is two edits to two patterns, and one Undo
    /// must not take back both. Track-indexed kinds need no such id, since
    /// tracks are song-wide and every reorder or delete is a discrete
    /// checkpoint that ends the fold.
    enum CheckpointKind: Equatable {
        case tempo
        case cell(UUID), note(UUID), patternLength(UUID)
        case trackName(Int), volume(Int), sustain(Int), decay(Int), duty(Int), arpeggio(Int)
        case repeats(UUID)
    }

    /// `Song` is a value type whose arrays are copy-on-write, so a snapshot is
    /// a handful of retains rather than a copy of the notes. Observed — not
    /// `@ObservationIgnored` — so `canUndo`/`canRedo` invalidate the buttons.
    private var history = UndoHistory<Snapshot, CheckpointRun, CheckpointKind>()

    var undoCoalescingWindow: TimeInterval {
        get { history.coalescingWindow }
        set { history.coalescingWindow = newValue }
    }
    var undoLimit: Int {
        get { history.limit }
        set { history.limit = newValue }
    }

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    private func snapshot() -> Snapshot {
        Snapshot(song: song,
                 selectedPattern: selectedPattern,
                 selectedTrack: selectedTrack)
    }

    /// Records the state *before* a mutation. Every mutating method below calls
    /// this as its first act. The folding rules live on `UndoHistory`.
    ///
    /// Deliberately not driven from `song.didSet`. `pushAll()` reassigns `song`
    /// (`song = s` after normalizing), so a `didSet` hook would record a
    /// snapshot for every push — including the ones undo itself performs, which
    /// corrupts the stack the moment you undo twice.
    func checkpoint(coalescing: Bool = false, kind: CheckpointKind? = nil, run: CheckpointRun? = nil) {
        history.record(snapshot(), coalescing: coalescing, kind: kind, run: run)
    }

    /// The id that scopes a pattern edit's undo kind to the selected pattern.
    private var selectedPatternID: UUID? {
        song.patterns.indices.contains(selectedPattern) ? song.patterns[selectedPattern].id : nil
    }

    /// Ends the current named run, so the next edit of that kind starts a fresh
    /// undo step. Called when the name field gives up focus or is submitted.
    private func endCheckpointRun() {
        history.endRun()
    }

    /// The keyboard asking for whatever is on screen to close. Raised rather
    /// than acted on: the key catcher is a UIKit view with no idea which
    /// SwiftUI screen is presented, and the editor that does know is watching.
    func requestDismiss() {
        dismissRequests += 1
    }

    func undo() {
        guard let previous = history.undo(current: snapshot()) else { return }
        apply(previous)
    }

    func redo() {
        guard let next = history.redo(current: snapshot()) else { return }
        apply(next)
    }

    private func apply(_ snapshot: Snapshot) {
        // Undo and redo renumber patterns and chain slots just as the edits
        // they reverse did, so the sequencer is re-aimed the same way: read
        // where it is in the song being replaced, point it back there after.
        let sounding = soundingPosition()
        let selectedTracks = rememberSelectedTracks()
        song = snapshot.song
        pushAll()
        pushArrangement()
        pushTransport()
        // After `pushAll` — it clamps both indices against the restored song,
        // which would otherwise throw away the selection we just recovered.
        selectedPattern = min(max(snapshot.selectedPattern, 0), song.patterns.count - 1)
        selectedTrack = min(max(snapshot.selectedTrack, 0), song.tracks.count - 1)
        // Straight assignment above, so `selectPattern`'s pin never runs. An
        // undo that put the cursor back only to have the next boundary take it
        // away again reads as the undo having failed.
        pinToSelectedPattern()
        engine.core.focus(pattern: selectedPattern)
        // Not `reconcileRingingVoices`: `pushAll` above reloads every pattern,
        // which drops each voice's record of the cell that started it. Nothing
        // is left to aim at, and any note still sounding may belong to a cell
        // the restored song no longer has.
        engine.core.releaseAll()
        restore(sounding)
        if !songMode { playingPattern = selectedPattern }
        // The next edit starts a fresh coalescing window rather than folding
        // itself into whatever was undone. Same for a named run: typing after
        // an undo must not fold into the step the undo just restored.
        history.closeFolding()
        followSelectedTracks(selectedTracks, shrinking: false, holdingWhenSplit: true)
        dropSelectionIfItNoLongerFits()
        revealRequest.bump(.undoRedo)
    }

    private func resetHistory() {
        history.reset()
    }

    /// Stops the autosave and playhead timers. Tests call this in `tearDown`;
    /// a timer left on the main run loop outlives its test and fires into the
    /// next one.
    func invalidateTimers() {
        timer?.invalidate()
        timer = nil
        autosaveTimer?.invalidate()
        autosaveTimer = nil
    }

    /// Kind of the track the keyboard is writing to.
    var selectedKind: ChannelKind {
        song.tracks[safe: selectedTrack]?.kind ?? .pulse1
    }

    var pattern: Pattern {
        song.patterns[safe: selectedPattern] ?? song.patterns[0]
    }

    /// Number of steps shown in the grid.
    var patternLength: Int { pattern.length }

    // MARK: Transport

    func togglePlay() {
        guard isPlaying else { return play() }
        stop()
        // Only here, not in `stop()`: leaving the app, opening a song and an
        // interruption stop playback too, with no one listening for a prompt.
        if store.takeReviewOwed() { reviewRequestAttempt += 1 }
    }

    func play() {
        // A PLAY button that lights up over silence is worse than an error.
        guard engine.startIfNeeded() else {
            audioError = audioFailureMessage()
            return
        }
        audioError = nil
        pushAll()
        engine.core.setSongMode(songMode)
        armSongFollow()
        scopes.wake()
        engine.core.start()
        isPlaying = true
        // Each new play-through follows the arrangement again until the user
        // pins a pattern by selecting one.
        followsArrangement = true
        // `start()` rewinds the chain on the next buffer; say so now rather
        // than leaving the indicator on the last section until it lands.
        playingSection = 0
        startPlayheadTimer()
    }

    /// SONG Play starts from the head of the arrangement whatever played before.
    ///
    /// `applyPlayhead` ignores a tick whose pattern equals the stored
    /// `playingPattern`, and that value outlives playback: a stale copy equal
    /// to the head pattern left the grid on whatever the user had selected.
    /// So Play re-seeds it from the arrangement itself and moves the grid to
    /// the head now, rather than waiting on a tick that may never differ.
    /// PATT mode is untouched.
    func armSongFollow() {
        guard songMode else { return }
        followsArrangement = true
        guard let head = song.chain.first, head < song.patterns.count else { return }
        playingPattern = head
        playingSection = 0
        selectedPattern = head
        engine.core.focus(pattern: head)
        clampCursor()
    }

    func stop() {
        engine.core.stop()
        // Notes held back from a pass that will now never reach them.
        flushDeferredLiveNotes(all: true)
        isPlaying = false
        timer?.invalidate()
        timer = nil
        playhead = 0
    }

    /// The playhead used to freeze whenever a scroll was in flight: a timer
    /// scheduled the usual way only fires in the default run loop mode, and
    /// UIKit switches to tracking mode for the duration of a drag. Adding it in
    /// `.common` keeps it running through the scroll.
    private func startPlayheadTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.applyPlayhead(step: Int(self.engine.core.currentStep),
                               pattern: Int(self.engine.core.currentPattern),
                               slot: Int(self.engine.core.currentChainSlot),
                               secondsIntoStep: self.engine.core.secondsIntoStep)
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// One tick of the playhead: 60 a second from the timer above, and one at a
    /// time from the tests. Lifting it out of the closure is what makes the
    /// follow behavior reachable without a run loop or a live audio engine.
    ///
    /// `secondsIntoStep` is how far the sequencer already is into `step`, read
    /// from the core alongside it. The timer fires up to a 60th of a second
    /// after a step begins, so without it live record would place every
    /// step's start late by however long the tick took to come.
    func applyPlayhead(step: Int, pattern: Int, slot: Int? = nil, secondsIntoStep: TimeInterval? = nil) {
        // A step going backwards is the loop wrapping; a new pattern or chain
        // slot is the arrangement moving on. Either starts a new pass.
        let newPass = step < playhead || pattern != playingPattern
            || (songMode && slot.map { $0 != playingChainSlot } == true)
        if newPass { playPass += 1 }
        if let secondsIntoStep {
            stepStartedAt = clock() - max(secondsIntoStep, 0)
        } else if newPass || step != playhead {
            stepStartedAt = clock()
        }
        if let slot { playingChainSlot = slot }
        defer { flushDeferredLiveNotes() }
        playhead = step
        // Before the pattern guard below: a section's repeats all play the same
        // pattern, so the slot moves on boundaries the pattern index doesn't.
        if songMode, let slot, let section = song.sectionIndex(chainSlot: slot) {
            playingSection = section
        }
        guard playingPattern != pattern else { return }
        playingPattern = pattern
        // Following the arrangement means the grid should follow too, otherwise
        // you're watching a playhead run over the wrong notes. Unless the user
        // has pinned a pattern by selecting or editing one mid-playback — then
        // their pattern wins and only the playing dot moves.
        // The person didn't change pattern, the song moved on, so a cursor
        // they brought up with a key stays up (held to the new pattern's
        // length) instead of vanishing at every section.
        if songMode, followsArrangement, pattern < song.patterns.count {
            let shown = cursorShown
            selectedPattern = pattern
            if shown {
                cursorShown = true
                clampCursor()
            }
        }
    }

    func setSongMode(_ on: Bool) {
        songMode = on
        engine.core.setSongMode(on)
        if !on { playingPattern = selectedPattern }
    }

    func setTempo(_ bpm: Double) {
        // A write that changes nothing is not an edit (it would wipe Redo).
        guard bpm.clamped(to: Chip.tempoRange) != song.tempo else { return }
        checkpoint(coalescing: true, kind: .tempo)
        song.tempo = bpm.clamped(to: Chip.tempoRange)
        pushTransport()
    }

    func setKey(_ key: MusicalKey?) {
        guard key != song.key else { return }
        // Not coalesced: each menu pick is a deliberate choice, unlike the
        // tempo stepper's run of taps.
        checkpoint()
        song.key = key
    }

    // MARK: Editing

    func note(track: Int, step: Int) -> Int8 {
        guard let row = pattern.rows[safe: track], let note = row[safe: step] else {
            return Chip.emptyNote
        }
        return note
    }

    /// Writes a note into the grid and mirrors it into the live pattern so an
    /// edit is heard on the very next pass without restarting playback.
    func setNote(track: Int, step: Int, note: Int8) {
        guard selectedPattern < song.patterns.count,
              track < song.tracks.count, step < Chip.maxSteps else { return }
        pinToSelectedPattern()
        song.patterns[selectedPattern].rows[track][step] = note
        engine.core.setNote(pattern: selectedPattern, track: track, step: step, note: note)
        // An effect belongs to a note. Typing a new pitch over one keeps it;
        // a rest or an OFF has nothing for it to act on.
        if note < 0, song.patterns[selectedPattern].effect(track: track, step: step) != .none {
            song.patterns[selectedPattern].setEffect(.none, track: track, step: step)
            engine.core.setEffect(pattern: selectedPattern, track: track, step: step, effect: .none)
        }
        reconcileRingingVoices()
    }

    func effect(track: Int, step: Int) -> NoteEffect {
        pattern.effect(track: track, step: step)
    }

    /// Puts a pitch effect on a note in the pattern being edited, as one undo
    /// step of its own. Refused on a rest or an OFF, and a no-op when the note
    /// already has that effect.
    func setEffect(track: Int, step: Int, effect: NoteEffect) {
        guard selectedPattern < song.patterns.count,
              track >= 0, track < song.tracks.count,
              step >= 0, step < Chip.maxSteps,
              note(track: track, step: step) >= 0,
              self.effect(track: track, step: step) != effect else { return }
        checkpoint()
        pinToSelectedPattern()
        song.patterns[selectedPattern].setEffect(effect, track: track, step: step)
        engine.core.setEffect(pattern: selectedPattern, track: track, step: step, effect: effect)
    }

    /// Cuts any voice whose originating cell no longer holds a note.
    ///
    /// A sustaining instrument has nothing else to stop it — no decay runs out
    /// and no pattern step comes along — so erasing the note that started it
    /// would otherwise leave it sounding until STOP.
    ///
    /// Aimed at the cell that actually started the note, not fired on any edit:
    /// clearing some later step on a track must not cut the note ringing from
    /// an earlier one. A cell overwritten with a *different* pitch is left
    /// alone too, since the sequencer retriggers it on the next pass.
    func reconcileRingingVoices() {
        for track in song.tracks.indices {
            guard let source = engine.core.ringingSource(track: track),
                  let note = song.patterns[safe: source.pattern]?
                      .rows[safe: track]?[safe: source.step],
                  note == Chip.emptyNote || note == Chip.noteOff
            else { continue }
            engine.core.release(track: track)
        }
    }

    /// Tap behavior: an empty cell takes the selected note; a filled cell
    /// overwrites with the selected note, or clears if it already matches.
    func toggleCell(track: Int, step: Int) {
        checkpoint(coalescing: true, kind: selectedPatternID.map(CheckpointKind.cell))
        let existing = note(track: track, step: step)
        if existing == selectedNote {
            setNote(track: track, step: step, note: Chip.emptyNote)
        } else {
            setNote(track: track, step: step, note: selectedNote)
            audition(selectedNote, on: track)
        }
    }

    // MARK: Hardware keyboard
    //
    // An iPad is often a keyboard-and-trackpad machine, and a step sequencer
    // is one of the app types where that changes how it's used rather than
    // just how it's driven. Entering a run of notes is a cell tap plus a key
    // tap each, and typing them instead is the obvious faster path.

    /// Pulls the cursor back inside the grid. Both counts move under it — a
    /// pattern can be shortened, a track deleted — so every cursor operation
    /// starts here rather than trusting whoever wrote it last.
    func clampCursor() {
        selectedTrack = selectedTrack.clamped(to: 0...max(song.tracks.count - 1, 0))
        selectedStep = selectedStep.clamped(to: 0...max(patternLength - 1, 0))
    }

    /// Arrow-key movement. Stops at the edges rather than wrapping: an arrow
    /// held down should come to rest somewhere predictable.
    ///
    /// Left and Right also ask the grid to follow sideways: with more tracks
    /// than fit, the cursor would otherwise walk off screen and Return write
    /// into a column nobody can see. Asked even at the end of the row, so a
    /// cursor scrolled out of sight comes back the way a caret does.
    func moveCursor(track trackDelta: Int = 0, step stepDelta: Int = 0) {
        showCursor()
        // A plain arrow ends a selection, as it does in a spreadsheet; Shift
        // and an arrow is `extendSelection`.
        clearSelection()
        clampCursor()
        selectedTrack = (selectedTrack + trackDelta)
            .clamped(to: 0...max(song.tracks.count - 1, 0))
        selectedStep = (selectedStep + stepDelta)
            .clamped(to: 0...max(patternLength - 1, 0))
        if trackDelta != 0 { revealRequest.bump(.cursor) }
    }

    /// Asks the grid to bring the cursor's column on screen, as a Left or
    /// Right arrow does. For Shift+arrows, which move the cursor from
    /// `StudioSelection.swift` and can't reach `revealRequest`'s setter.
    func revealCursorColumn() {
        revealRequest.bump(.cursor)
    }

    /// Follows a tap, but only once the keyboard is in play. A touch-only
    /// session never sees the cursor, so moving it would be invisible; a mixed
    /// one would otherwise have taps and arrows disagreeing about where "here"
    /// is.
    func placeCursor(track: Int, step: Int) {
        // A plain click or tap ends a selection, keyboard or not: on the Mac
        // a drag makes one without a key ever being pressed.
        clearSelection()
        guard hardwareKeyboardInUse else { return }
        cursorShown = true
        selectedTrack = track
        selectedStep = step
        clampCursor()
    }

    /// A key press that moves or writes at the cursor: the keyboard is in
    /// use, and the grid draws the cursor from here on.
    func showCursor() {
        hardwareKeyboardInUse = true
        cursorShown = true
    }

    /// Writes a note at the cursor and steps down, the way a tracker does.
    /// Typing a run of notes is the whole point, and reaching for an arrow key
    /// between each one would give most of it back.
    ///
    /// `steps` is how far it steps down: 1 for typing, `recordStepSize` for a
    /// MIDI keyboard in step record.
    func typeNote(_ note: Int8, advancingBy steps: Int = 1) {
        showCursor()
        // Typing walks the cursor away down the track; a rectangle left
        // behind would be a selection nobody is using.
        clearSelection()
        clampCursor()
        guard !song.tracks.isEmpty else { return }
        // A cell that already holds this note is not an edit (it would wipe Redo).
        if self.note(track: selectedTrack, step: selectedStep) != note {
            checkpoint(coalescing: true, kind: selectedPatternID.map(CheckpointKind.note))
            setNote(track: selectedTrack, step: selectedStep, note: note)
        } else {
            pinToSelectedPattern()
        }
        selectedNote = note
        audition(note)
        advanceCursor(by: steps)
    }

    /// Empties the cell under the cursor and steps down, so holding delete
    /// walks a run of notes off the same way typing walked it on.
    func clearAtCursor() {
        showCursor()
        clampCursor()
        guard !song.tracks.isEmpty else { return }
        if note(track: selectedTrack, step: selectedStep) != Chip.emptyNote {
            checkpoint(coalescing: true, kind: selectedPatternID.map(CheckpointKind.note))
            setNote(track: selectedTrack, step: selectedStep, note: Chip.emptyNote)
        } else {
            pinToSelectedPattern()
        }
        advanceCursor()
    }

    /// Wraps, unlike the arrow keys: this one runs off the end of a pattern
    /// you're filling in, and stopping dead on the last step would mean
    /// reaching for the mouse to carry on.
    func advanceCursor(by steps: Int = 1) {
        guard patternLength > 0 else { return }
        selectedStep = (selectedStep + max(steps, 1)) % patternLength
    }

    /// The octaves the keyboard can reach — one source for `shiftOctave` and
    /// for the buttons that gray out at the ends.
    static let octaveRange = 0...8

    /// Shared by the on-screen octave buttons and the hardware ones. The range
    /// is the one the on-screen keyboard has always offered.
    func shiftOctave(_ delta: Int) {
        octave = (octave + delta).clamped(to: Studio.octaveRange)
    }

    /// Whether the keyboard is about to write a note off rather than a pitch.
    /// The readout leans on this to explain what OFF does at the one moment
    /// anyone needs to know.
    var noteOffArmed: Bool { selectedNote == Chip.noteOff }

    /// Arms a note off, or disarms back to the pitch it was armed over.
    ///
    /// The arm used to be one-way, which left tapping some other key as the
    /// only way out — so the button read as a toggle that had jammed.
    func toggleNoteOff() {
        selectedNote = selectedNote == Chip.noteOff ? lastPitch : Chip.noteOff
    }

    /// The note a track header's tap demos, or nil when there's nothing to
    /// play. Split out from `previewTrack` because what it picks is the whole
    /// substance of the feature and rendering audio to assert on it is a slow,
    /// indirect way to ask.
    func previewNote(forTrack index: Int) -> Int8? {
        // Muted tracks return early, which reads as cosmetic and isn't:
        // `audition` marks the voice it takes as having no originating cell,
        // and that record is what `reconcileRingingVoices` needs to release a
        // held note. Previewing a muted track would be a silent no-op that
        // strands the next sustained note on it. The mute speaker sits right
        // under the name, so the silence explains itself.
        guard let track = song.tracks[safe: index], !track.muted else { return nil }
        // Noise has no melody — the LFSR runs off the note's frequency, so a
        // bass C2 is a slow rattle rather than the drum the track plays. And an
        // armed OFF is not a pitch at all; the core drops the sentinel, which
        // would leave the header dead at seemingly random times.
        if track.kind == .noise { return Chip.defaultPreviewNote }
        return selectedNote >= 0 ? selectedNote : Chip.defaultPreviewNote
    }

    /// Demos a track's sound. The tester tapped the top row expecting to hear
    /// what each channel sounded like, and nothing happened.
    func previewTrack(_ index: Int) {
        guard let note = previewNote(forTrack: index) else { return }
        audition(note, on: index)
    }

    /// Plays the note already in a cell. Writes nothing, arms nothing, moves
    /// nothing — a beta tester had no way to hear what was in a cell except by
    /// tapping it, and tapping it wrote over it.
    ///
    /// Empty and OFF cells are turned away here rather than left to the core's
    /// own `note >= 0` guard. `audition` starts the audio engine on its way
    /// through and can raise an error doing it, so leaning on the core would
    /// make previewing an empty cell inaudible but not harmless.
    ///
    /// Reports whether anything was played, which is what the tests assert on.
    @discardableResult
    func previewCell(track: Int, step: Int) -> Bool {
        let note = self.note(track: track, step: step)
        // An OFF has no sound of its own, and releasing the track's voice to
        // demonstrate it would be an audible change from a read-only gesture.
        guard note != Chip.emptyNote, note != Chip.noteOff else { return false }
        audition(note, on: track, effect: effect(track: track, step: step))
        return true
    }

    /// Previews a note on a track — the selected one unless told otherwise.
    /// With an effect, the preview plays it (a glide, having nothing ringing
    /// to slide from, plays plain unless the track is still sounding).
    func audition(_ note: Int8, on track: Int? = nil, effect: NoteEffect = .none) {
        guard engine.startIfNeeded() else {
            audioError = audioFailureMessage()
            return
        }
        audioError = nil
        scopes.wake()
        engine.core.audition(track: track ?? selectedTrack, note: note, effect: effect)
    }

    private func audioFailureMessage() -> String {
        AudioFailureMessage.start(error: engine.lastError)
    }

    /// Clears one track in the pattern being edited.
    func clearTrack(_ track: Int) {
        clearTrack(track, in: selectedPattern)
    }

    /// Clears one track in one named pattern. The pattern is named rather than
    /// read from the selection because a confirmation dialog resolves long
    /// after it was raised, and in SONG mode the playhead moves the selection
    /// underneath it — so a live read erases the wrong pattern's part.
    func clearTrack(_ track: Int, in pattern: Int) {
        guard track < song.tracks.count, pattern < song.patterns.count else { return }
        // Already empty: not an edit, so no Undo step and Redo survives. The
        // rest still runs so the grid pins as before.
        if song.patterns[pattern].rows[track].contains(where: { $0 != Chip.emptyNote })
            || song.patterns[pattern].effects[safe: track]?.contains(where: { $0 != NoteEffect.none.rawValue }) == true {
            checkpoint()
        }
        erase(track, in: pattern)
    }

    private func erase(_ track: Int, in pattern: Int) {
        guard pattern < song.patterns.count,
              track < song.tracks.count else { return }
        // Batched like `clearPattern(at:)`: one pin, one reconcile pass at the
        // end — not one per step via `setNote`. And, like it, only pin when
        // this is the pattern on screen: clearing a track in B has no business
        // pinning the grid to A.
        if pattern == selectedPattern { pinToSelectedPattern() }
        for step in 0..<Chip.maxSteps {
            song.patterns[pattern].rows[track][step] = Chip.emptyNote
            song.patterns[pattern].setEffect(.none, track: track, step: step)
            engine.core.setNote(pattern: pattern, track: track, step: step,
                                note: Chip.emptyNote)
            engine.core.setEffect(pattern: pattern, track: track, step: step, effect: .none)
        }
        reconcileRingingVoices()
    }

    /// Clears every track in the pattern being edited. Other patterns are left
    /// alone — the arrangement is the song, so this is not "clear everything".
    func clearPattern() {
        clearPattern(at: selectedPattern)
    }

    /// Clears every track in one pattern without moving the editor to it —
    /// clearing B from its chip menu must not yank the grid off the pattern
    /// being edited.
    func clearPattern(at index: Int) {
        guard index < song.patterns.count else { return }
        // One checkpoint for the lot — a per-track checkpoint would make
        // undoing a cleared pattern take one press per track. Skipped when
        // the pattern is already empty: not an edit, so Redo survives.
        if song.patterns[index].rows.contains(where: { $0.contains { $0 != Chip.emptyNote } })
            || song.patterns[index].hasEffects {
            checkpoint()
        }
        // Only when it's the pattern on screen. Clearing B from its chip menu
        // doesn't move the editor off A, so it has no business pinning A.
        if index == selectedPattern { pinToSelectedPattern() }
        for track in 0..<song.tracks.count {
            for step in 0..<Chip.maxSteps {
                song.patterns[index].rows[track][step] = Chip.emptyNote
                song.patterns[index].setEffect(.none, track: track, step: step)
                engine.core.setNote(pattern: index, track: track, step: step, note: Chip.emptyNote)
                engine.core.setEffect(pattern: index, track: track, step: step, effect: .none)
            }
        }
        reconcileRingingVoices()
    }

    // MARK: Parameter sync

    func pushAll() {
        var s = song
        s.normalize()
        song = s
        selectedPattern = min(selectedPattern, s.patterns.count - 1)
        selectedTrack = min(selectedTrack, s.tracks.count - 1)
        engine.core.load(song: s)
        engine.core.focus(pattern: selectedPattern)
        engine.core.masterVolume = 0.9
    }

    func pushTransport() {
        engine.core.tempo = song.tempo
        for (i, p) in song.patterns.enumerated() {
            engine.core.setLength(pattern: i, length: p.length)
        }
    }

    func pushArrangement() {
        engine.core.setChain(song.chain)
    }

    func pushInstrument(_ index: Int) {
        guard index < song.tracks.count else { return }
        let track = song.tracks[index]
        engine.core.setInstrument(track.instrument, kind: track.kind, track: index, muted: track.muted)
    }

    func toggleMute(track index: Int) {
        guard song.tracks.indices.contains(index) else { return }
        checkpoint()
        song.tracks[index].muted.toggle()
        pushInstrument(index)
    }

    func setInstrument<T: Equatable>(_ keyPath: WritableKeyPath<Instrument, T>, to value: T,
                                     track index: Int, kind: CheckpointKind) {
        guard song.tracks.indices.contains(index),
              song.tracks[index].instrument[keyPath: keyPath] != value else { return }
        // Before the write, so undo restores the sound as it was.
        // Coalesced: a slider drag is a stream of writes and should be
        // one undo, not one per pixel.
        checkpoint(coalescing: true, kind: kind)
        song.tracks[index].instrument[keyPath: keyPath] = value
        pushInstrument(index)
    }

    // MARK: Patterns

    /// True while SONG-mode playback should drag the grid along with the
    /// sequencer. Selecting a pattern or editing one turns it off for the rest
    /// of the play-through so editing isn't yanked away at the next boundary;
    /// selecting the pattern that's currently sounding turns it back on.
    @ObservationIgnored private(set) var followsArrangement = true

    /// Keeps the grid on the pattern being edited for the rest of the
    /// play-through. Editing counts as claiming a pattern just as much as
    /// selecting one does — otherwise writing a note over playback lasts only
    /// until the next arrangement boundary hauls the grid somewhere else.
    ///
    /// Deliberately not called from instrument, tempo, or arrangement edits.
    /// Those aren't pattern-local — an instrument sounds in every pattern — so
    /// being carried along doesn't interrupt them.
    func pinToSelectedPattern() {
        if isPlaying, songMode { followsArrangement = false }
    }

    func selectPattern(_ index: Int) {
        guard index >= 0, index < song.patterns.count else { return }
        // Jumping to the pattern that's already sounding means "back to the
        // song", and re-arms; any other choice pins the grid there.
        if isPlaying, songMode { followsArrangement = (index == playingPattern) }
        selectedPattern = index
        engine.core.focus(pattern: index)
        // A shorter pattern can leave the cursor past its last step.
        clampCursor()
        if !songMode { playingPattern = index }
    }

    func setPatternLength(_ length: Int) {
        guard selectedPattern < song.patterns.count else { return }
        checkpoint(coalescing: true, kind: selectedPatternID.map(CheckpointKind.patternLength))
        pinToSelectedPattern()
        song.patterns[selectedPattern].length = length.clamped(to: Chip.patternLengthRange)
        engine.core.setLength(pattern: selectedPattern, length: song.patterns[selectedPattern].length)
        clampCursor()
    }

    /// Adds an empty pattern, appends it to the arrangement, and starts editing it.
    @discardableResult
    func addPattern() -> Int? {
        guard song.canAddPattern else { return nil }
        checkpoint()
        let new = Pattern(name: song.nextPatternName(),
                          length: pattern.length,
                          trackCount: song.tracks.count)
        song.patterns.append(new)
        song.arrangement.append(SongSection(patternID: new.id))
        pushAll()
        pushArrangement()
        selectPattern(song.patterns.count - 1)
        return song.patterns.count - 1
    }

    /// Where SONG playback is, in terms that survive a renumbering of the
    /// patterns: which pattern is sounding, which section it is sounding from,
    /// and how far into that section's repeats the chain cursor had got.
    ///
    /// The core holds both of those as raw indices, so an edit that inserts or
    /// removes a pattern leaves them pointing at different music than they did
    /// a moment before. Identities don't move, so the position is recorded as
    /// ids before the edit and turned back into indices after it.
    private struct SoundingPosition {
        let patternID: UUID
        let sectionID: UUID
        /// Which play of the section's repeats, counted from its first slot.
        let offset: Int
        /// The sections after it, in order: who takes over if it is deleted.
        let followingSectionIDs: [UUID]
    }

    /// Reads the sequencer's position, or nil when nothing is following the
    /// arrangement and there is therefore nothing to preserve.
    private func soundingPosition() -> SoundingPosition? {
        guard isPlaying, songMode else { return nil }
        let core = engine.core
        guard let sounding = song.patterns[safe: Int(core.currentPattern)] else { return nil }
        let slot = Int(core.currentChainSlot)
        guard let section = song.sectionIndex(chainSlot: slot),
              let start = song.chainStart(ofSection: section) else { return nil }
        return SoundingPosition(patternID: sounding.id,
                                sectionID: song.arrangement[section].id,
                                offset: slot - start,
                                followingSectionIDs: song.arrangement[(section + 1)...].map(\.id))
    }

    /// Points the sequencer back at the music it was playing before the edit.
    ///
    /// Call after `pushAll`/`pushArrangement` and before `selectPattern`: the
    /// follow rearms itself by comparing the new selection against
    /// `playingPattern`, so that has to already say where playback ended up or
    /// a delete the user made elsewhere reads as them pinning the grid.
    ///
    /// A sounding pattern that the edit deleted has no place to carry on from,
    /// and the core's raw indices now name whichever pattern inherited the
    /// number, which may be in no section at all. The next section in the
    /// rebuilt chain takes over instead.
    private func restore(_ position: SoundingPosition?) {
        guard let position else { return }
        let chain = song.chain
        var target: (section: Int, slot: Int)?
        if let section = song.arrangement.firstIndex(where: { $0.id == position.sectionID }),
           let start = song.chainStart(ofSection: section) {
            // The same section instance: keep its play-through, clamped into
            // a repeats count the edit may have changed.
            let repeats = max(song.arrangement[section].repeats, 1)
            target = (section, start + min(position.offset, repeats - 1))
        } else {
            // The sounding section is gone: the next surviving one takes over
            // from its first play, and past the last the arrangement wraps.
            for id in position.followingSectionIDs {
                if let section = song.arrangement.firstIndex(where: { $0.id == id }),
                   let start = song.chainStart(ofSection: section) {
                    target = (section, start)
                    break
                }
            }
        }
        var slot = target?.slot ?? 0
        if !chain.indices.contains(slot) { slot = 0 }
        let pattern = chain[slot]
        guard pattern < song.patterns.count else { return }
        engine.core.retarget(chainSlot: slot, pattern: pattern)
        playingPattern = pattern
        playingSection = song.sectionIndex(chainSlot: slot) ?? 0
    }

    /// After an edit that moved playback, a grid that follows the arrangement
    /// goes to what now sounds; a pinned grid stays where the user put it.
    private func carryGridToSounding(_ position: SoundingPosition?) {
        guard position != nil, followsArrangement,
              playingPattern < song.patterns.count,
              selectedPattern != playingPattern else { return }
        selectedPattern = playingPattern
        engine.core.focus(pattern: playingPattern)
        clampCursor()
    }

    /// Copies a pattern's notes into a new one — the usual way to write a
    /// variation on a section you already like.
    func duplicatePattern(at index: Int) {
        guard song.canAddPattern, index < song.patterns.count else { return }
        checkpoint()
        // Inserting shifts every later pattern up a number, the sounding one
        // included.
        let sounding = soundingPosition()
        var copy = song.patterns[index]
        copy.id = UUID()
        copy.name = song.nextPatternName()
        song.patterns.insert(copy, at: index + 1)
        song.arrangement.append(SongSection(patternID: copy.id))
        pushAll()
        pushArrangement()
        restore(sounding)
        selectPattern(index + 1)
    }

    func removePattern(at index: Int) {
        guard song.patterns.count > 1, index < song.patterns.count else { return }
        checkpoint()
        // Removing shifts every later pattern down a number and takes this
        // pattern's sections out of the chain, so both of the sequencer's raw
        // indices are about to mean something else.
        let sounding = soundingPosition()
        let id = song.patterns[index].id
        // Follow the pattern being edited, not the slot that was deleted:
        // dropping a chip from its menu must not yank the grid elsewhere.
        let survivor = index < selectedPattern ? selectedPattern - 1 : selectedPattern
        let deletesSelection = index == selectedPattern
        song.patterns.remove(at: index)
        song.arrangement.removeAll { $0.patternID == id }
        pushAll()
        pushArrangement()
        restore(sounding)
        // During SONG playback the grid follows the arrangement to what sounds
        // now when it was following the deleted, sounding pattern, or when the
        // pattern it was pinned to is the one deleted (a pin on a pattern that
        // no longer exists is void). Otherwise the grid would land on whatever
        // pattern inherited the number, which may be in no section at all.
        let soundingDeleted = sounding.map { song.patternIndex(id: $0.patternID) == nil } ?? false
        if sounding != nil, deletesSelection || (followsArrangement && soundingDeleted),
           playingPattern < song.patterns.count {
            selectPattern(playingPattern)
            return
        }
        selectPattern(min(survivor, song.patterns.count - 1))
    }

    /// Writes a track's name as it's typed. Coalesced per track so a typing run
    /// is one undo step.
    func setTrackName(_ newValue: String, at index: Int) {
        guard song.tracks.indices.contains(index) else { return }
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let accepted = trimmed.isEmpty ? nil : String(newValue.prefix(Track.maxNameLength))
        // A write that changes nothing is not an edit: checkpointing it left
        // phantom Undo steps that restored the name already showing.
        guard accepted != song.tracks[index].name else { return }
        checkpoint(coalescing: true, kind: .trackName(index))
        song.tracks[index].name = accepted
    }

    func renamePattern(at index: Int, to name: String) {
        guard index < song.patterns.count,
              let accepted = acceptablePatternName(name, for: index),
              accepted != song.patterns[index].name else { return }
        checkpoint()
        song.patterns[index].name = accepted
    }

    /// The name a rename would actually store — trimmed and truncated — or nil
    /// when it's empty or collides with another pattern's name. Two chips both
    /// labeled "A" are indistinguishable in the strip, the ••• menu, and to
    /// VoiceOver, so duplicates are refused. The UI uses this to disable the
    /// Rename button rather than letting it silently do nothing.
    func acceptablePatternName(_ name: String, for index: Int) -> String? {
        PatternNameCheck.evaluate(name, among: song.patterns.map(\.name), renaming: index).acceptedName
    }

    // MARK: Arrangement

    /// Editing the arrangement renumbers the chain the same way editing the
    /// pattern list renumbers the patterns, so these four take the same care
    /// of the sequencer's raw slot index: read the sounding position first,
    /// point the core back at it once the new chain is in.

    func addSection(patternID: UUID) {
        checkpoint()
        let sounding = soundingPosition()
        song.arrangement.append(SongSection(patternID: patternID))
        pushArrangement()
        restore(sounding)
        carryGridToSounding(sounding)
    }

    func removeSection(at offsets: IndexSet) {
        checkpoint()
        let sounding = soundingPosition()
        song.arrangement.remove(atOffsets: offsets)
        if song.arrangement.isEmpty, let first = song.patterns.first {
            song.arrangement = [SongSection(patternID: first.id)]
        }
        pushArrangement()
        restore(sounding)
        carryGridToSounding(sounding)
    }

    func moveSection(from offsets: IndexSet, to destination: Int) {
        checkpoint()
        let sounding = soundingPosition()
        song.arrangement.move(fromOffsets: offsets, toOffset: destination)
        pushArrangement()
        restore(sounding)
        carryGridToSounding(sounding)
    }

    /// Replaces a track's whole instrument with a preset; a no-op when the
    /// instrument already is that preset.
    func applyPreset(_ preset: InstrumentPreset, to index: Int) {
        guard song.tracks.indices.contains(index),
              song.tracks[index].instrument != preset.instrument else { return }
        checkpoint()
        song.tracks[index].instrument = preset.instrument
        pushInstrument(index)
    }

    /// A tap on a preset chip: puts the sound on the track, then plays a note
    /// of it so you hear what you picked without writing anything.
    ///
    /// The preview runs even when the preset is already the track's sound —
    /// re-tapping the lit chip is how you hear it again — while
    /// `applyPreset` keeps that re-tap from becoming an Undo step.
    ///
    /// Held presets ("Pad (holds)", "Drone (holds)") need nothing extra: the
    /// core gives a sustaining audition its own short lifetime, as it does for
    /// the keyboard and the track headers.
    ///
    /// Reports whether a note was played; a muted track takes the sound
    /// silently, for the reason `previewNote(forTrack:)` gives.
    @discardableResult
    func pickPreset(_ preset: InstrumentPreset, for index: Int) -> Bool {
        guard song.tracks.indices.contains(index) else { return false }
        applyPreset(preset, to: index)
        guard let note = previewNote(forTrack: index) else { return false }
        audition(note, on: index)
        return true
    }

    func setSection(_ id: UUID, patternID: UUID) {
        guard let i = song.arrangement.firstIndex(where: { $0.id == id }),
              song.arrangement[i].patternID != patternID else { return }
        checkpoint()
        let sounding = soundingPosition()
        song.arrangement[i].patternID = patternID
        pushArrangement()
        restore(sounding)
        carryGridToSounding(sounding)
    }

    func setSection(_ id: UUID, repeats: Int) {
        guard let i = song.arrangement.firstIndex(where: { $0.id == id }) else { return }
        let accepted = repeats.clamped(to: 1...SongSection.maxRepeats)
        guard accepted != song.arrangement[i].repeats else { return }
        checkpoint(coalescing: true, kind: .repeats(id))
        let sounding = soundingPosition()
        song.arrangement[i].repeats = accepted
        pushArrangement()
        restore(sounding)
        carryGridToSounding(sounding)
    }

    // MARK: Tracks

    /// Appends a track of `kind` and selects it. A song can hold several of the
    /// same kind — three pulses, two triangles — up to `Chip.maxTracks`.
    func addTrack(kind: ChannelKind) {
        guard song.canAddTrack else { return }
        checkpoint()
        song.tracks.append(Track(kind: kind))
        for i in song.patterns.indices {
            song.patterns[i].normalize(trackCount: song.tracks.count - 1)
            song.patterns[i].rows.append(Pattern.emptyRow)
            song.patterns[i].effects.append(Pattern.plainRow)
        }
        pushAll()
        selectedTrack = song.tracks.count - 1
    }

    /// Copies a track's sound *and* its notes in every pattern, which is the
    /// quick way to build an octave double or a delayed echo line.
    func duplicateTrack(at index: Int) {
        guard song.canAddTrack, index < song.tracks.count else { return }
        checkpoint()
        let selectedTracks = rememberSelectedTracks()
        var copy = song.tracks[index]
        copy.id = UUID()
        // "Lead 2", so the copy can be told apart. An unnamed track already
        // is: its label gets a letter ("PU1 A", "PU1 B").
        if let name = copy.name {
            copy.name = NameNumbering.trackCopy(of: name, taken: song.tracks.compactMap(\.name))
        }
        song.tracks.insert(copy, at: index + 1)
        for i in song.patterns.indices {
            // Squared up first so the effects rows sit at the same indices as
            // the note rows they belong to.
            song.patterns[i].normalize(trackCount: song.tracks.count - 1)
            let row = song.patterns[i].rows[safe: index] ?? Pattern.emptyRow
            let effects = song.patterns[i].effects[safe: index] ?? Pattern.plainRow
            song.patterns[i].rows.insert(row, at: min(index + 1, song.patterns[i].rows.count))
            song.patterns[i].effects.insert(effects, at: min(index + 1, song.patterns[i].effects.count))
        }
        pushAll()
        followSelectedTracks(selectedTracks, shrinking: false)
        selectedTrack = index + 1
    }

    func removeTrack(at index: Int) {
        guard song.tracks.count > 1, index < song.tracks.count else { return }
        checkpoint()
        let selectedTracks = rememberSelectedTracks()
        song.tracks.remove(at: index)
        for i in song.patterns.indices where index < song.patterns[i].rows.count {
            song.patterns[i].normalize(trackCount: song.tracks.count + 1)
            song.patterns[i].rows.remove(at: index)
            song.patterns[i].effects.remove(at: index)
        }
        pushAll()
        // After `pushAll` — `load` acks any outstanding release, so one issued
        // before it would be swallowed. Every voice from `index` up now belongs
        // to a different track, so there is nothing sensible to aim at.
        engine.core.releaseAll()
        followSelectedTracks(selectedTracks, shrinking: true)
        selectedTrack = min(selectedTrack, song.tracks.count - 1)
    }

    /// Moves a track so it ends up at `destination`, taking its row in every
    /// pattern with it. `destination` is the final index, not
    /// `Array.move(fromOffsets:toOffset:)`'s pre-removal offset: a header
    /// drag knows which column it was dropped on, and that is all it has.
    func moveTrack(from source: Int, to destination: Int) {
        guard source != destination,
              song.tracks.indices.contains(source),
              song.tracks.indices.contains(destination) else { return }
        checkpoint()
        // By identity rather than index: moving any track across the selected
        // one shifts its index, and the docked editor would jump to a neighbor.
        let selectedID = song.tracks[safe: selectedTrack]?.id
        let selectedTracks = rememberSelectedTracks()
        song.tracks.insert(song.tracks.remove(at: source), at: destination)
        for i in song.patterns.indices where source < song.patterns[i].rows.count {
            song.patterns[i].normalize(trackCount: song.tracks.count)
            let row = song.patterns[i].rows.remove(at: source)
            song.patterns[i].rows.insert(row, at: min(destination, song.patterns[i].rows.count))
            let effects = song.patterns[i].effects.remove(at: source)
            song.patterns[i].effects.insert(effects, at: min(destination, song.patterns[i].effects.count))
        }
        pushAll()
        // After `pushAll`, for the reason `removeTrack` gives. Voices are
        // indexed by track, so a held note would carry on under whichever
        // track now owns its voice, and nothing aimed at the right index
        // could stop it.
        engine.core.releaseAll()
        followSelectedTracks(selectedTracks, shrinking: false, holdingWhenSplit: true)
        if let selectedID, let moved = song.tracks.firstIndex(where: { $0.id == selectedID }) {
            selectedTrack = moved
        }
    }

    /// Switches a track's waveform, keeping its notes. Volume/decay/duty come
    /// from the new kind's defaults, since a bass triangle's envelope makes no
    /// sense on noise.
    func setKind(_ kind: ChannelKind, for index: Int) {
        guard index < song.tracks.count, song.tracks[index].kind != kind else { return }
        checkpoint()
        song.tracks[index].kind = kind
        song.tracks[index].instrument = .default(for: kind)
        pushInstrument(index)
    }

    // MARK: Song management

    /// Autosave keeps the file on disk within a couple of seconds of the last
    /// edit; this forces it out now (backgrounding, opening another song).
    @discardableResult
    func saveNow() -> Bool {
        autosaveTimer?.invalidate()
        autosaveTimer = nil
        return save(song)
    }

    /// The last real name of the open song while its title field is blank or
    /// whitespace, so saves in that window keep it. Cleared when editing ends
    /// or a real name is typed.
    private var nameBeforeBlank: (id: UUID, name: String)?
    /// The open song's name when the current title edit began, so ending
    /// the edit numbers a clash only when this edit made it. Tapping in and
    /// out must leave a name an older build let two songs share alone.
    private var nameAtEditStart: (id: UUID, name: String)?

    private func scheduleAutosave() {
        guard autosaveEnabled else { return }
        autosaveTimer?.invalidate()
        let timer = Timer(timeInterval: autosaveInterval, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.save(self.song)
        }
        RunLoop.main.add(timer, forMode: .common)
        autosaveTimer = timer
    }

    func newSong() {
        stop()
        // Bail before replacing `song` if the outgoing save failed, so the
        // failed song stays on screen and `storageError` names it correctly.
        guard saveNow() else { return }
        resetHistory()
        song = Song(name: Song.defaultName)
        reorderingTracks = false
        editingArrangement = false
        selectedPattern = 0
        songMode = false
        pushAll()
        engine.core.setSongMode(false)
        // The only path that counts: First Loop, the samples, duplicates and
        // imports never come through here.
        store.rememberNewSong(song.id)
        saveNow()
    }

    func beginReorderingTracks() {
        guard song.canReorderTracks else { return }
        reorderingTracks = true
    }

    /// Done, or a tap on the dimmed cells. A selection whose tracks the moves
    /// left split apart goes now: there is no rectangle that covers just them.
    func endReorderingTracks() {
        reorderingTracks = false
        if selectionState?.held != nil { clearSelection() }
    }

    func setEditingArrangement(_ editing: Bool) { editingArrangement = editing }

    func open(_ other: Song) {
        stop()
        // Bail before replacing `song` if the outgoing save failed, so the
        // failed song stays on screen and `storageError` names it correctly.
        guard saveNow() else { return }
        // Undo does not reach across songs: restoring a snapshot of a song you
        // are no longer editing would silently replace the one you are.
        resetHistory()
        var s = other
        s.normalize()
        song = s
        reorderingTracks = false
        editingArrangement = false
        selectedPattern = 0
        songMode = false
        pushAll()
        engine.core.setSongMode(false)
        saveNow()
    }

    /// Renames a song in the library.
    ///
    /// If it's the song currently on screen the open copy is renamed too —
    /// writing straight to the store would work for a moment and then be
    /// overwritten by the next autosave, which still holds the old name.
    func rename(_ other: Song, to name: String) {
        let trimmed = SongRename.finalName(name)
        guard !trimmed.isEmpty else { return }
        // Two songs sharing a name are indistinguishable in the library list
        // and in the "OPEN" indicator, so a collision with a *different*
        // song's name is refused rather than silently renaming into it.
        let collides = !SongRename.isAllowed(trimmed, renaming: other.id,
                                             existing: store.loadAll().map { ($0.id, $0.name) })
        guard !collides else { return }
        if other.id == song.id {
            // One step, not folded into whatever came before: a rename from the
            // library is a single deliberate act, unlike typing in the title bar.
            guard trimmed != song.name else { return }
            checkpoint()
            song.name = trimmed
            saveNow()
        } else {
            var copy = other
            copy.name = trimmed
            save(copy, makeCurrent: false)
        }
    }

    /// Renames the open song as it's typed.
    ///
    /// Writes straight through to the model rather than holding a draft in the
    /// view: undo restores a snapshot of the *same* song, so a view-side draft
    /// has no id change to resynchronize on and would re-commit the name the
    /// undo just removed. Keeping the model authoritative also means autosave
    /// and a background-kill see the name the user can see.
    ///
    /// No trimming here — rejecting whitespace mid-word makes a space
    /// untypeable. `normalizeSongName()` cleans up when editing ends.
    func setSongName(_ typed: String) {
        // One line as it's typed: a pasted line break becomes a space now,
        // not only when the song is next loaded.
        let oneLine = NameNumbering.singleLine(typed)
        guard oneLine != song.name else { return }
        if oneLine.trimmingCharacters(in: .whitespaces).isEmpty {
            if !song.name.trimmingCharacters(in: .whitespaces).isEmpty {
                nameBeforeBlank = (song.id, song.name)
            }
        } else {
            nameBeforeBlank = nil
        }
        let name = NameCap.clip(oneLine, to: Song.maxNameLength)
        guard name != song.name else { return }
        if nameAtEditStart?.id != song.id { nameAtEditStart = (song.id, song.name) }
        checkpoint(run: .rename)
        song.name = name
    }

    /// Ends a title-bar rename: trims, restores the previous name if what's
    /// left is empty, and closes the run so the next rename is its own step.
    func normalizeSongName() {
        let start = nameAtEditStart
        defer { endCheckpointRun(); nameBeforeBlank = nil; nameAtEditStart = nil }
        let trimmed = song.name.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            // Undoing rather than substituting a placeholder: the name before
            // the edit is the one the user last chose, and it's already on the
            // stack. The redo entry that undo just pushed is dropped — the
            // empty name was rejected, and Redo must not reinstate it.
            if history.lastRunIs(.rename) {
                undo()
                history.dropRedo()
            }
            return
        }
        // Another song's name (Rename's comparison) is numbered rather than
        // kept, so two songs never read the same in the list. Only here, as
        // editing ends: numbering per keystroke would fight the typing. The
        // open song's own name doesn't count, so a change of case stays.
        // Only when this edit changed the name: an unchanged one may be a
        // clash an older build left, and tapping in and out mustn't rename it.
        let changed = start.map { $0.id == song.id && $0.name != trimmed } ?? false
        let others = changed ? store.loadAll().filter { $0.id != song.id }.map(\.name) : []
        let final = others.contains { NameNumbering.same($0, trimmed) }
            ? NameNumbering.songTitle(trimmed, taken: others) : trimmed
        if final != song.name { song.name = final }
        saveNow()
    }

    func delete(_ other: Song) {
        do {
            try store.delete(other)
        } catch {
            // The file is still there, so the song is still real — leave the
            // editor and library alone and say what happened.
            deleteError = DeleteFailureMessage.song(name: other.name, error: error)
            return
        }
        store.forgetNewSong(other.id)
        // Its exports would otherwise sit in tmp with nothing left to
        // replace them. Not while one is on offer or rendering, possibly in
        // another window: the launch sweep takes those.
        if ExportFiles.removesExportsOnDelete(songID: other.id, exportURL: exportURL,
                                              exportingSongID: exportingSongID) {
            ExportFiles.removeExports(forSongID: other.id)
        }
        // Deleting the song on screen: the editor has to move off it, or the
        // next autosave writes the "deleted" song straight back to disk.
        guard other.id == song.id else { return }
        stop()
        autosaveTimer?.invalidate()
        autosaveTimer = nil
        resetHistory()
        if var next = store.loadAll().first(where: { $0.id != other.id }) {
            next.normalize()
            song = next
        } else {
            song = Song(name: Song.defaultName)
        }
        reorderingTracks = false
        editingArrangement = false
        selectedPattern = 0
        songMode = false
        pushAll()
        engine.core.setSongMode(false)
        save(song)
    }

    // MARK: Sharing

    /// Set when an import fails, for the library to alert on.
    var importError: String?
    /// Set when preparing a song to share fails. Separate from `importError`
    /// because the two alert under different titles — a share failure reported
    /// as "Import failed" is just wrong.
    var shareError: String?
    /// A `.chipsong` file written out and waiting to be shared.
    var shareURL: URL?
    /// Which of the editor's dialogs, alerts and sheets are up and hold state
    /// about the current song. Reported by the views that own them; read by
    /// the Command chords. Not persisted, not part of the song.
    var songBoundPresenters = SongBoundPresenters()

    /// Writes `other` out as a `.chipsong` and publishes the URL for a share
    /// sheet to pick up.
    func share(_ other: Song) {
        do {
            shareURL = try SongDocument.write(other)
            // A share that works clears the last one that didn't; otherwise a
            // stale alert fires on the next unrelated state change.
            shareError = nil
        } catch {
            shareError = ShareFailureMessage.songFile(name: other.name, error: error)
        }
    }

    /// Imports a song from a file and opens it.
    ///
    /// The file is arbitrary JSON from outside the app, so it goes through
    /// `SongDocument` (which normalizes) and through the collision check
    /// (so an imported song can't overwrite one already in the library).
    @discardableResult
    func importSong(from url: URL) -> Bool {
        do {
            return importSong(decoded: try SongDocument.read(contentsOf: url))
        } catch {
            importError = ImportFailureMessage.file(error: error)
            return false
        }
    }

    /// Imports a song dropped on the library or the editor and opens it. A
    /// dropped file that isn't a song gets the same alert the Import picker
    /// gives it.
    @discardableResult
    func importDropped(_ drop: SongDrop) -> Bool {
        switch drop.result {
        case .success(let song):
            return importSong(decoded: song)
        case .failure(let error):
            importError = ImportFailureMessage.file(error: error)
            return false
        }
    }

    /// Adds an already-decoded song to the library and opens it.
    ///
    /// A drag-and-drop arrives as bytes rather than as a file the app can
    /// re-read, so it decodes for itself and joins the library here — the same
    /// collision check, save and open the file importer gets.
    @discardableResult
    func importSong(decoded incoming: Song) -> Bool {
        var incoming = incoming
        // `open` normalizes, but only after the song has been written out.
        // A value the UI can't produce — a NaN tempo — fails to encode, so
        // without this the import would land in the editor and nowhere else.
        incoming.normalize()
        let library = store.loadAll()
        let song = SongDocument.resolvingCollision(incoming, against: library.map(\.id),
                                                   takenNames: library.map(\.name))
        do {
            try store.save(song, makeCurrent: false)
        } catch {
            // Written here rather than through `save` so the failure names the
            // song that failed to import. Going through `save` reported it as
            // "Couldn't save <the song already open>" — the wrong song and the
            // wrong operation — and `open` then bailed on that same failed
            // write, so the import vanished while the caller was told it
            // worked. `storageError` is cleared with it: one failed write is
            // one alert, and this is the one that explains it.
            importError = ImportFailureMessage.save(name: song.name, error: error)
            storageError = nil
            return false
        }
        open(song)
        importError = nil
        return true
    }

    /// Copies a song in the library without opening it.
    func duplicate(_ other: Song) {
        var copy = other
        copy.id = UUID()
        copy.name = copyName(of: other.name)
        save(copy, makeCurrent: false)
    }

    /// A duplicate's name: "X copy", or "X copy 2" and up when a song in the
    /// library (or the open one) already has that name, case aside. The base
    /// is shortened so the suffix survives the length cap.
    private func copyName(of name: String) -> String {
        NameNumbering.songCopy(of: name, taken: store.loadAll().map(\.name) + [song.name])
    }

    func duplicateSong() {
        saveNow()
        var copy = song
        copy.id = UUID()
        copy.name = copyName(of: song.name)
        open(copy)
    }

    /// The export is over (the panel closed by hand, or a share that won't
    /// bring it back), so the next one starts at WAV, 1x, Seamless loop
    /// rather than whatever this one picked.
    func endExportFlow() {
        exportOptions = ExportOptions()
        exportFlowEnds += 1
    }

    /// Counts `endExportFlow` calls, so every window (they share this
    /// studio) can drop what it held for the export that ended, such as a
    /// pending Photos retry.
    private(set) var exportFlowEnds = 0

    /// Renders the export (WAV or MIDI) off the main thread; a long arrangement can take a
    /// while, and the render must not freeze the UI. `exportURL` clears at the
    /// start so observers see a fresh value when the file is ready. With no
    /// `options`, it takes the ones the export sheet keeps in `exportOptions`.
    @discardableResult
    func export(options: ExportOptions? = nil) -> Int? {
        let options = options ?? exportOptions
        guard !isExporting else { return nil }
        // Opening the Export sheet leaves the song playing, so it can still
        // be heard while choosing; starting an export, of any kind, stops it.
        if isPlaying { stop() }
        let attempt = completedExportAttempt + 1
        isExporting = true
        exportingSongID = song.id
        exportURL = nil
        exportError = nil
        exportProgress = 0
        // Only a video needs it: its frames are encoded on hardware that iOS
        // takes away in the background. Ended in `finish`, however the
        // render ends, and held here rather than through `self` so it is let
        // go even if the studio has gone.
        let keepAlive = options.format == .video ? keepAlive : nil
        keepAlive?.begin()

        let token = CancelToken()
        exportCancel = token
        let song = song
        // Captured before the detached task so the closure reads the injected
        // renderer rather than reaching back through `self` off the main actor.
        let renderer = renderer

        // Both closures capture self weakly *here*, while it is still the
        // method's immutable `self`. Swift 6 (the CI compiler) rejects a
        // nested concurrent closure reading a `[weak self]` captured by the
        // detached task — that capture is a var — so nothing inside the
        // detach may name `self` at all.
        // Bound to `attempt`, not just `isExporting`: a delayed update from
        // this export landing after `finish()` must not resurrect the bar,
        // and — because attempts are monotonic — an update from a stale,
        // already-finished export must not overwrite a later export's
        // in-flight progress either.
        let progress: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor in
                guard let self, self.isExporting,
                      self.completedExportAttempt < attempt else { return }
                self.exportProgress = fraction
            }
        }
        let finish: @MainActor @Sendable (ExportResult) -> Void = { [weak self] result in
            let leftForeground = keepAlive?.end() ?? false
            guard let self else { return }
            self.isExporting = false
            self.exportingSongID = nil
            self.exportProgress = 0
            self.exportCancel = nil
            if case .canceled = result {
                self.lastExportWasCanceled = true
            } else {
                self.lastExportWasCanceled = false
            }
            switch result {
            case .success(let url):
                self.exportURL = url
            case .canceled:
                // Deliberately silent. Canceling is not failing, and an
                // alert for something the user just asked to stop is noise.
                break
            case .tooLong:
                self.exportError = ExportTooLongMessage.text(format: options.format)
            case .failed(let error):
                self.exportError = WriteFailureMessage.export(
                    name: song.name, error: error,
                    format: options.format, leftForeground: leftForeground,
                    stems: options.writesStems)
            }
            self.completedExportAttempt = attempt
        }

        // Read here, on the main actor, rather than as the request's default
        // inside the detached task: a video is drawn in the theme on screen
        // when Export was tapped.
        let theme = Theme.current
        Task.detached(priority: .userInitiated) {
            let result = await renderer(ExportRequest(
                song: song,
                options: options,
                progress: progress,
                isCanceled: { token.isCanceled },
                theme: theme))
            await MainActor.run { finish(result) }
        }
        return attempt
    }

    /// Abandons a running export. The renderer notices at its next chunk
    /// boundary and cleans up whatever it had written.
    func cancelExport() {
        exportCancel?.cancel()
    }

    /// A short riff so the app makes noise the moment it opens.
    private func seedDemo() {
        song.name = "First Loop"
        song.tempo = 132
        let lead: [Int8] = [72, -1, 76, -1, 79, -1, 76, -1, 74, -1, 77, -1, 81, -1, 79, -1]
        let harmony: [Int8] = [-1, 64, -1, 67, -1, 64, -1, 67, -1, 65, -1, 69, -1, 65, -1, 62]
        let bass: [Int8] = [48, -1, -1, -1, 48, -1, -1, -1, 53, -1, -1, -1, 43, -1, -1, -1]
        let drums: [Int8] = [60, -1, -1, 60, -1, -1, 60, -1, -1, 60, -1, -1, 60, -1, 60, -1]
        for (i, notes) in [lead, harmony, bass, drums].enumerated() {
            for (step, n) in notes.enumerated() { song.patterns[0].rows[i][step] = n }
        }
    }
}

extension Studio {
    /// A request for the grid to bring the selected track's column on screen.
    /// Counted rather than flagged, because two presses are two requests and
    /// a flag that was already set would swallow the second.
    struct RevealRequest: Equatable {
        enum Reason: Equatable {
            /// A snapshot was restored. Revealed only when that moved the
            /// selection, and centred, since it may land anywhere in the row.
            case undoRedo
            /// Left or Right. Scrolled just far enough, like a text caret.
            case cursor
        }

        var generation = 0
        var reason = Reason.undoRedo

        mutating func bump(_ reason: Reason) {
            generation += 1
            self.reason = reason
        }
    }
}

/// A cancellation flag shared between the main actor and the render thread.
///
/// Locked rather than a bare `Bool`: the render polls it from a detached task
/// while the main actor sets it, and the whole point of the flag is that the
/// write is seen promptly.
final class CancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var canceled = false

    func cancel() {
        lock.lock()
        canceled = true
        lock.unlock()
    }

    var isCanceled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return canceled
    }
}
