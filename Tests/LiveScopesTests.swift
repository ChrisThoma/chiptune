import XCTest
@testable import Chiptune

/// The editor's oscilloscopes: the sound they read, when they're on, and what
/// the keyboard may do while they cover the grid.
@MainActor
final class LiveScopesTests: XCTestCase {

    private var temp: TempStore!
    private var studio: Studio!
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUp() {
        super.setUp()
        suite = "LiveScopesTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        temp = makeTempStore()
        studio = Studio(store: temp.store, autosaveEnabled: false, defaults: defaults)
        studio.open(Song(name: "Scopes"))
    }

    override func tearDown() {
        studio.invalidateTimers()
        studio = nil
        temp = nil
        defaults.removePersistentDomain(forName: suite)
        defaults = nil
        super.tearDown()
    }

    private func startedCore() -> ChipCore {
        let core = ChipCore(sampleRate: 44100)
        core.load(song: TestSongs.golden())
        core.start()
        return core
    }

    // MARK: Sound

    /// The speaker gets the same samples whether or not the scopes listen,
    /// including when they're switched on partway.
    func testTheSoundIsTheSameWithScopesOn() {
        let plain = startedCore(), scoped = startedCore()
        let ring = ScopeRing(sliceLength: 1024)
        var a = [Float](repeating: 0, count: 1024), b = a
        for slice in 0..<60 {
            ring.isOn = slice % 20 >= 5
            plain.render(frames: 1024, into: &a)
            ring.render(scoped, frames: 1024, into: &b)
            XCTAssertEqual(a, b, "slice \(slice)")
        }
    }

    /// Past the ring's end too, the newest samples are the tracks' own parts.
    func testTheRingHoldsTheNewestPartsAfterItWraps() {
        let reference = startedCore(), core = startedCore()
        let ring = ScopeRing(sliceLength: 1000)
        ring.isOn = true
        var out = [Float](repeating: 0, count: 1000)
        var stems = [Float](repeating: 0, count: Chip.maxTracks * 1000)
        for _ in 0..<40 {
            reference.render(frames: 1000, into: &out, stems: &stems)
            ring.render(core, frames: 1000, into: &out)
        }
        let tracks = TestSongs.golden().tracks.count
        for track in 0..<tracks {
            XCTAssertEqual(ring.latest(track: track, count: 1000),
                           Array(stems[track * 1000..<(track + 1) * 1000]), "track \(track)")
        }
        XCTAssertTrue((0..<tracks).contains { ring.latest(track: $0, count: 1000).contains { $0 != 0 } })
    }

    func testOffNothingIsKeptAndClearFlattens() {
        let core = startedCore()
        let ring = ScopeRing(sliceLength: 1024)
        var out = [Float](repeating: 0, count: 1024)
        ring.render(core, frames: 1024, into: &out)
        XCTAssertTrue(ring.latest(track: 0, count: 1024).allSatisfy { $0 == 0 })
        ring.isOn = true
        for _ in 0..<4 { ring.render(core, frames: 1024, into: &out) }
        ring.clear()
        for track in 0..<Chip.maxTracks {
            XCTAssertTrue(ring.latest(track: track, count: 4096).allSatisfy { $0 == 0 })
        }
        XCTAssertEqual(ring.latest(track: 99, count: 3), [0, 0, 0])
    }

    /// A held note is drawn from the same point in its cycle however far the
    /// sound has moved on, and from its newest whole window.
    func testALiveTraceStandsStillOnTheNewestSound() {
        let window = ScopeWindow.strip
        let length = ScopeTrace.length(for: window)
        func square(from start: Int) -> [Float] {
            (start..<start + length).map { $0 % 100 < 50 ? 0.5 : -0.5 }
        }
        let first = ScopeTrace.points(square(from: 0), reach: 0.5, window: window, pitched: true, newest: true)
        XCTAssertEqual(first.count, 300)
        for start in [7, 133, 1024, 2500] {
            XCTAssertEqual(ScopeTrace.points(square(from: start), reach: 0.5, window: window, pitched: true, newest: true),
                           first, "\(start)")
        }
        // Silent until the last 500 samples: only the newest end has a wave.
        var late = square(from: 0)
        for i in 0..<(length - 500) { late[i] = 0 }
        let points = ScopeTrace.points(late, reach: 0.5, window: window, pitched: true, newest: true)
        XCTAssertEqual(points.max() ?? 0, 1, accuracy: 0.001)
    }

    // MARK: Showing them

    func testOffAtFirstAndRememberedAfter() {
        XCTAssertFalse(studio.scopes.shown)
        XCTAssertFalse(studio.engine.scopes.isOn)
        studio.scopes.setShown(true)
        XCTAssertTrue(studio.engine.scopes.isOn)
        XCTAssertTrue(LiveScopes(ring: ScopeRing(sliceLength: 1), defaults: defaults).shown)
        studio.scopes.setShown(false)
        XCTAssertFalse(studio.engine.scopes.isOn)
        XCTAssertFalse(LiveScopes(ring: ScopeRing(sliceLength: 1), defaults: defaults).shown)
    }

    func testFullScreenNeedsThemShownAndGoesWithThem() {
        studio.scopes.setFillsScreen(true)
        XCTAssertFalse(studio.scopes.fillsScreen)
        studio.scopes.setShown(true)
        studio.scopes.setFillsScreen(true)
        XCTAssertTrue(studio.scopes.fillsScreen)
        studio.scopes.setShown(false)
        XCTAssertFalse(studio.scopes.fillsScreen)
    }

    /// Nothing redraws in silence, but not before a note has had time to come
    /// out, and never while the song plays.
    func testTheyRestOnceItIsQuiet() {
        let start = Date()
        studio.scopes.wake(now: start)
        studio.scopes.settle(isPlaying: false, now: start.addingTimeInterval(0.5))
        XCTAssertFalse(studio.scopes.resting)
        studio.scopes.settle(isPlaying: true, now: start.addingTimeInterval(5))
        XCTAssertFalse(studio.scopes.resting)
        studio.scopes.settle(isPlaying: false, now: start.addingTimeInterval(5))
        XCTAssertTrue(studio.scopes.resting)
        studio.scopes.wake()
        XCTAssertFalse(studio.scopes.resting)
    }

    private func loud() -> Song {
        var song = Song(name: "Loud")
        song.patterns[0].rows[0][0] = 60
        return song
    }

    private func started(_ song: Song) -> ChipCore {
        let core = ChipCore(sampleRate: 44100)
        core.load(song: song)
        core.start()
        return core
    }

    /// A trace starts up to a tenth of a second back, so a note that has only
    /// just ended is still in it, and resting then would leave it on screen.
    func testTheyDoNotRestWhileATraceStillShowsANote() {
        let ring = ScopeRing(sliceLength: 4096)
        let scopes = LiveScopes(ring: ring, defaults: defaults)
        let start = Date(), later = start.addingTimeInterval(5), id = UUID()
        scopes.setShown(true)
        scopes.wake(now: start)
        func drawn() -> [Float] { scopes.points(track: 0, id: id, window: ScopeWindow.lane, pitched: true) }
        var out = [Float](repeating: 0, count: 4096)
        ring.render(started(loud()), frames: 4096, into: &out)
        _ = drawn() // sets the track's scale
        let silent = ChipCore(sampleRate: 44100)
        ring.render(silent, frames: 2000, into: &out)
        XCTAssertTrue(drawn().contains { $0 != 0 }, "the note is still drawn")
        scopes.settle(isPlaying: false, now: later)
        XCTAssertFalse(scopes.resting)
        ring.render(silent, frames: 4096, into: &out)
        scopes.settle(isPlaying: false, now: later)
        XCTAssertTrue(scopes.resting)
        XCTAssertTrue(drawn().allSatisfy { $0 == 0 })
    }

    /// A track's place in the ring still holds the last one's sound for a
    /// moment after a reorder or a delete. Taking its scale from that would
    /// leave a quiet track small for good.
    func testAMovedTrackKeepsItsOwnScale() {
        let ring = ScopeRing(sliceLength: 4096)
        let scopes = LiveScopes(ring: ring, defaults: defaults)
        scopes.setShown(true)
        let start = Date(), first = UUID(), quiet = UUID()
        func peak(_ index: Int, _ id: UUID, after seconds: Double) -> Float {
            scopes.points(track: index, id: id, window: ScopeWindow.lane, pitched: true,
                          now: start.addingTimeInterval(seconds)).map(abs).max() ?? 0
        }
        var out = [Float](repeating: 0, count: 4096)
        ring.render(started(loud()), frames: 4096, into: &out)
        XCTAssertGreaterThan(peak(0, first, after: 0), 0.9)
        _ = peak(5, quiet, after: 0) // an empty place
        // The quiet one takes the loud one's place; the ring hasn't caught up.
        _ = peak(0, quiet, after: 0)
        var song = loud()
        song.tracks[0].instrument.volume = 0.05
        let soft = started(song)
        for _ in 0..<3 { ring.render(soft, frames: 4096, into: &out) }
        XCTAssertGreaterThan(peak(0, quiet, after: 1), 0.9, "the moved track fills its lane")
    }

    // MARK: Keys

    func testNoKeyEditsCellsTheScopesCover() {
        studio.scopes.setShown(true)
        XCTAssertTrue(studio.claims(.type(60)), "the strip leaves the grid editable")
        studio.scopes.setFillsScreen(true)
        for action in [KeyAction.type(60), .typeSelected, .clear, .transpose(1), .toggleNoteOff, .octave(1),
                       .move(track: 0, step: 1), .extendSelection(track: 0, step: 1)] {
            XCTAssertFalse(studio.claims(action), "\(action)")
        }
        XCTAssertTrue(studio.claims(.togglePlay))
        XCTAssertFalse(CellEditCommand.selectAll.isAvailable(in: studio))
    }

    func testEscapeClosesFullScreen() {
        studio.scopes.setShown(true)
        studio.scopes.setFillsScreen(true)
        XCTAssertTrue(studio.claims(.clearSelection))
        studio.apply(.clearSelection)
        XCTAssertFalse(studio.scopes.fillsScreen)
        XCTAssertTrue(studio.scopes.shown)
        XCTAssertFalse(studio.claims(.clearSelection), "Escape is left alone again")
    }
}
