import XCTest
@testable import Chiptune

/// A name field at its cap refuses further characters rather than accepting
/// them and cutting the name later.
final class NameCapEditTests: XCTestCase {
    private let limit = Song.maxNameLength
    private func a(_ n: Int) -> String { String(repeating: "a", count: n) }

    func testTypingUnderTheCapIsAccepted() {
        XCTAssertEqual(NameCap.edit(from: "Son", to: "Song", limit: limit), "Song")
    }

    func testTypingAtTheCapIsRefused() {
        XCTAssertEqual(NameCap.edit(from: a(limit), to: a(limit) + "b", limit: limit), a(limit))
    }

    func testTypingInTheMiddleAtTheCapKeepsTheTail() {
        let full = "x" + a(limit - 2) + "z"
        let typed = "x" + "b" + a(limit - 2) + "z"
        XCTAssertEqual(NameCap.edit(from: full, to: typed, limit: limit), full)
    }

    func testPastingALongStringKeepsItsFirstCharactersThatFit() {
        let paste = "b" + a(200)
        XCTAssertEqual(NameCap.edit(from: "", to: paste, limit: limit), "b" + a(limit - 1))
    }

    func testPastingAfterExistingTextFillsOnlyTheRoomLeft() {
        let result = NameCap.edit(from: "Hi ", to: "Hi " + "b" + a(200), limit: limit)
        XCTAssertEqual(result, "Hi " + "b" + a(limit - 4))
        XCTAssertEqual(result.count, limit)
    }

    func testReplacingASelectionWithALongPasteKeepsBothEnds() {
        // "start MIDDLE end" with MIDDLE selected and replaced by a long paste.
        let result = NameCap.edit(from: "start MIDDLE end", to: "start " + a(300) + " end", limit: limit)
        XCTAssertEqual(result, "start " + a(limit - 10) + " end")
    }

    func testDeletingIsAlwaysAccepted() {
        XCTAssertEqual(NameCap.edit(from: a(limit), to: a(limit - 1), limit: limit), a(limit - 1))
    }

    func testAGraphemeIsNotSplit() {
        let family = "👨‍👩‍👧‍👦"
        let result = NameCap.edit(from: a(limit - 1), to: a(limit - 1) + family + family, limit: limit)
        XCTAssertEqual(result, a(limit - 1) + family)
    }
}
