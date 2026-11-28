import XCTest
@testable import Chiptune

/// The Mac's right-click menu on a track header. The menu itself is an
/// `NSMenu` popped from a mouse event and can't be opened from a unit test;
/// this is the list it's built from, and the rules that dim each row.
final class TrackMenuTests: XCTestCase {

    /// Four tracks, patterns A and B, nothing presented.
    private func song(tracks: Int = 4) -> Song {
        var song = Song(name: "Menu")
        song.tracks = (0..<tracks).map { _ in Track(kind: .pulse1) }
        song.patterns = [Pattern(name: "A", length: 16, trackCount: tracks),
                         Pattern(name: "B", length: 16, trackCount: tracks)]
        return song
    }

    private func items(track: Int = 1, song: Song? = nil, pattern: Int = 0,
                       canChangeSong: Bool = true) -> [[TrackMenu.Item]] {
        TrackMenu.sections(track: track, song: song ?? self.song(), pattern: pattern,
                           canChangeSong: canChangeSong)
    }

    private func item(_ action: TrackMenu.Action, in sections: [[TrackMenu.Item]]) -> TrackMenu.Item? {
        sections.joined().first { $0.action == action }
    }

    func testMenuListsTheTrackActionsThenMuteThenTheMoves() {
        XCTAssertEqual(items().map { $0.map(\.title) }, [
            ["Duplicate Track", "Clear Track in Pattern A…", "Delete Track…"],
            ["Mute"],
            ["Move Left", "Move Right"],
        ])
    }

    /// The clear names the pattern it will empty when the menu opens, the
    /// way the sound column's button does, and carries that pattern to the
    /// confirmation rather than reading the selection again later.
    func testClearNamesAndCarriesThePatternOnScreen() throws {
        let clear = try XCTUnwrap(items(pattern: 1).first?.dropFirst().first)
        XCTAssertEqual(clear.title, "Clear Track in Pattern B…")
        XCTAssertEqual(clear.action, .clear(pattern: 1))
    }

    func testMuteRowSaysUnmuteOnAMutedTrack() {
        var muted = song()
        muted.tracks[1].muted = true
        XCTAssertEqual(item(.toggleMute, in: items(song: muted))?.title, "Unmute")
    }

    func testClearAndDeleteAreDestructiveAndTheRestAreNot() {
        let destructive = items().joined().filter(\.isDestructive).map(\.action)
        XCTAssertEqual(destructive, [.clear(pattern: 0), .delete])
    }

    func testEverythingIsEnabledOnAMiddleTrackWithRoomToGrow() {
        let rows = Array(items().joined())
        XCTAssertEqual(rows.count, 6)
        XCTAssertTrue(rows.allSatisfy(\.isEnabled))
    }

    func testDuplicateDimsWhenTheSongIsFull() {
        let full = song(tracks: Chip.maxTracks)
        XCTAssertEqual(item(.duplicate, in: items(song: full))?.isEnabled, false)
    }

    func testDeleteDimsOnTheOnlyTrack() {
        let one = song(tracks: 1)
        XCTAssertEqual(item(.delete, in: items(track: 0, song: one))?.isEnabled, false)
    }

    func testMoveLeftDimsOnTheFirstTrackAndMoveRightOnTheLast() {
        let first = moves(items(track: 0))
        XCTAssertEqual(first.map(\.isEnabled), [false, true])
        XCTAssertEqual(first.last?.action, .move(to: 1))

        let last = moves(items(track: 3))
        XCTAssertEqual(last.map(\.isEnabled), [true, false])
        XCTAssertEqual(last.first?.action, .move(to: 2))
    }

    /// The last section, without indexing past the end of an empty list.
    private func moves(_ sections: [[TrackMenu.Item]]) -> [TrackMenu.Item] {
        sections.count == 3 ? sections[2] : []
    }

    /// One track can't be reordered (`Song.canReorderTracks`), so both
    /// moves dim.
    func testMovesDimWhenTheSongCantReorder() {
        let one = song(tracks: 1)
        XCTAssertEqual(moves(items(track: 0, song: one)).map(\.isEnabled), [false, false])
    }

    /// The same rule the menu bar follows: while a dialog or sheet holds
    /// state read from the song, nothing here may change it.
    func testEveryRowDimsWhileSomethingHoldsTheSong() {
        let sections = items(canChangeSong: false)
        XCTAssertFalse(sections.isEmpty)
        XCTAssertTrue(sections.joined().allSatisfy { !$0.isEnabled })
    }

    func testATrackThatIsGoneHasNoMenu() {
        XCTAssertTrue(items(track: 4).isEmpty)
        XCTAssertTrue(items(track: -1).isEmpty)
    }

    /// What the menu checks again when a row is chosen: the row is still
    /// there and still enabled for the song as it is now.
    func testAllowsOnlyAnActionTheMenuWouldStillOffer() {
        XCTAssertTrue(TrackMenu.allows(.delete, track: 1, song: song(), pattern: 0, canChangeSong: true))
        XCTAssertFalse(TrackMenu.allows(.delete, track: 0, song: song(tracks: 1), pattern: 0, canChangeSong: true))
        XCTAssertFalse(TrackMenu.allows(.duplicate, track: 1, song: song(), pattern: 0, canChangeSong: false))
        // A clear raised for pattern B is still B's even after the selection moved to A.
        XCTAssertTrue(TrackMenu.allows(.clear(pattern: 1), track: 1, song: song(), pattern: 0, canChangeSong: true))
        XCTAssertFalse(TrackMenu.allows(.clear(pattern: 2), track: 1, song: song(), pattern: 0, canChangeSong: true))
        XCTAssertFalse(TrackMenu.allows(.move(to: 4), track: 3, song: song(), pattern: 0, canChangeSong: true))
    }
}
