import XCTest
@testable import Chiptune

/// Why Rename is greyed out. A name that differed from another song's only in
/// case, or that clipped to one, turned the button off with nothing saying
/// why; now the alert says the name is taken.
final class SongRenameRefusalTests: XCTestCase {
    private let renaming = UUID()
    private let other = UUID()

    func testAFreeNameHasNoRefusal() {
        XCTAssertNil(SongRename.refusal(for: "New", renaming: renaming,
                                        existing: [(id: other, name: "Old")]))
    }

    func testABlankNameIsRefusedAsBlank() {
        XCTAssertEqual(SongRename.refusal(for: "   ", renaming: renaming, existing: []), .blank)
    }

    func testAnotherSongsNameInAnotherCaseIsTaken() {
        XCTAssertEqual(SongRename.refusal(for: "tower climb", renaming: renaming,
                                          existing: [(id: other, name: "Tower Climb")]), .taken)
    }

    func testANameThatClipsToAnotherSongsIsTaken() {
        let taken = String(repeating: "a", count: Song.maxNameLength)
        XCTAssertEqual(SongRename.refusal(for: taken + "extra", renaming: renaming,
                                          existing: [(id: other, name: taken)]), .taken)
    }

    func testASongsOwnNameInAnotherCaseIsFine() {
        XCTAssertNil(SongRename.refusal(for: "tower climb", renaming: renaming,
                                        existing: [(id: renaming, name: "Tower Climb")]))
    }

    /// The button and the message can't disagree.
    func testRefusalMatchesIsAllowed() {
        let existing: [(id: UUID, name: String)] = [(id: other, name: "Tower Climb"), (id: renaming, name: "Mine")]
        for typed in ["", "  ", "Tower Climb", "TOWER CLIMB", "Mine", "mine", "Fresh"] {
            XCTAssertEqual(SongRename.refusal(for: typed, renaming: renaming, existing: existing) == nil,
                           SongRename.isAllowed(typed, renaming: renaming, existing: existing), typed)
        }
    }

    /// Only a taken name gets a line: a blank field already says why.
    func testOnlyATakenNameIsExplained() {
        XCTAssertEqual(SongRename.Refusal.taken.message, "Another song already has this name.")
        XCTAssertNil(SongRename.Refusal.blank.message)
    }
}
