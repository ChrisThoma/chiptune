import XCTest
@testable import Chiptune

/// The Rename button and `Studio.rename` judge the name the song would get,
/// clipped to `Song.maxNameLength`, not the raw text typed.
final class SongRenameCapTests: XCTestCase {
    private let renaming = UUID()
    private let other = UUID()

    func testNameIsTrimmedAndClippedToTheCap() {
        let long = "  " + String(repeating: "a", count: Song.maxNameLength + 20)
        XCTAssertEqual(SongRename.finalName(long), String(repeating: "a", count: Song.maxNameLength))
    }

    func testOverlongNameWhoseClipMatchesAnotherSongIsRefused() {
        let taken = String(repeating: "a", count: Song.maxNameLength)
        let typed = taken + "extra"
        XCTAssertFalse(SongRename.isAllowed(typed, renaming: renaming,
                                            existing: [(id: other, name: taken)]))
    }

    func testBlankNameIsRefused() {
        XCTAssertFalse(SongRename.isAllowed("   ", renaming: renaming, existing: []))
    }

    func testOwnNameIsAllowed() {
        XCTAssertTrue(SongRename.isAllowed("Song", renaming: renaming,
                                           existing: [(id: renaming, name: "Song")]))
    }

    func testFreeNameIsAllowed() {
        XCTAssertTrue(SongRename.isAllowed("New", renaming: renaming,
                                           existing: [(id: other, name: "Old")]))
    }
}
