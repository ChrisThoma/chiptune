import XCTest
@testable import Chiptune

/// What sends the step rows back to step 01. A pattern switch always did; a
/// different song (opened from Songs, a New song, or the next one after a
/// delete) kept whatever offset playback had left, so steps 01-08 could sit
/// above the top of the grid. Both songs start on pattern 0, so watching the
/// pattern alone never saw the change.
final class GridTopTests: XCTestCase {
    private let songA = UUID()
    private let songB = UUID()

    func testAnotherSongOnTheSamePatternIndexMovesToTheTop() {
        XCTAssertNotEqual(GridTop(song: songA, pattern: 0), GridTop(song: songB, pattern: 0))
    }

    func testAnotherPatternInTheSameSongStillMovesToTheTop() {
        XCTAssertNotEqual(GridTop(song: songA, pattern: 0), GridTop(song: songA, pattern: 1))
    }

    /// Edits, playback and the cursor change neither, so the grid stays put
    /// for them and the playhead and cursor follow keep the offset.
    func testTheSameSongAndPatternLeavesTheGridAlone() {
        XCTAssertEqual(GridTop(song: songA, pattern: 2), GridTop(song: songA, pattern: 2))
    }
}
