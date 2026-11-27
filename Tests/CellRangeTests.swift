import XCTest
@testable import Chiptune

/// The rectangle a selection covers. A drag can start in any corner and end
/// in any other, and the pattern under it can be shorter or narrower than the
/// rectangle was when it was drawn, so both have to be settled here rather
/// than by every caller that reads a selection.
final class CellRangeTests: XCTestCase {

    private func range(_ anchor: (Int, Int), _ head: (Int, Int)) -> CellRange {
        CellRange(anchor: CellPosition(track: anchor.0, step: anchor.1),
                  head: CellPosition(track: head.0, step: head.1))
    }

    func testADragDownAndRightIsTheRectangleItCovers() {
        let r = range((1, 2), (3, 5))
        XCTAssertEqual(r.tracks, 1...3)
        XCTAssertEqual(r.steps, 2...5)
        XCTAssertEqual(r.width, 3)
        XCTAssertEqual(r.height, 4)
        XCTAssertEqual(r.topLeft, CellPosition(track: 1, step: 2))
    }

    /// Up, left, and both at once all name the same rectangle as the drag
    /// the other way round.
    func testEveryDragDirectionNormalizes() {
        let expected = range((1, 2), (3, 5))
        XCTAssertEqual(range((3, 5), (1, 2)), expected, "up and left")
        XCTAssertEqual(range((3, 2), (1, 5)), expected, "down and left")
        XCTAssertEqual(range((1, 5), (3, 2)), expected, "up and right")
    }

    func testASingleCellIsAOneByOneRange() {
        let r = range((2, 7), (2, 7))
        XCTAssertEqual(r.width, 1)
        XCTAssertEqual(r.height, 1)
        XCTAssertEqual(r.cellCount, 1)
    }

    func testContainmentIsInclusiveAtEveryEdge() {
        let r = range((1, 2), (3, 5))
        XCTAssertTrue(r.contains(track: 1, step: 2))
        XCTAssertTrue(r.contains(track: 3, step: 5))
        XCTAssertTrue(r.contains(track: 2, step: 4))
        XCTAssertFalse(r.contains(track: 0, step: 3))
        XCTAssertFalse(r.contains(track: 4, step: 3))
        XCTAssertFalse(r.contains(track: 2, step: 1))
        XCTAssertFalse(r.contains(track: 2, step: 6))
    }

    func testClippingCutsTheRectangleToThePattern() {
        let r = range((2, 10), (6, 40))
        let clipped = r.clipped(trackCount: 4, length: 16)
        XCTAssertEqual(clipped?.tracks, 2...3)
        XCTAssertEqual(clipped?.steps, 10...15)
    }

    func testClippingARangeInsideThePatternLeavesItAlone() {
        let r = range((0, 0), (1, 3))
        XCTAssertEqual(r.clipped(trackCount: 4, length: 16), r)
    }

    /// A rectangle wholly past the last track or step has nothing left to
    /// select, which is nil rather than an empty range nobody can draw.
    func testClippingARangeWhollyOutsideIsNil() {
        XCTAssertNil(range((5, 0), (6, 3)).clipped(trackCount: 4, length: 16))
        XCTAssertNil(range((0, 20), (1, 30)).clipped(trackCount: 4, length: 16))
        XCTAssertNil(range((0, 0), (0, 0)).clipped(trackCount: 0, length: 16))
    }

    /// A drag that runs off the top or left of the grid still starts at the
    /// first row and column.
    func testClippingPullsNegativeEdgesIn() {
        let clipped = range((-2, -3), (1, 2)).clipped(trackCount: 4, length: 16)
        XCTAssertEqual(clipped?.tracks, 0...1)
        XCTAssertEqual(clipped?.steps, 0...2)
    }

    func testWholePatternCoversEveryTrackAndStep() {
        let all = CellRange.whole(trackCount: 4, length: 32)
        XCTAssertEqual(all?.tracks, 0...3)
        XCTAssertEqual(all?.steps, 0...31)
        XCTAssertNil(CellRange.whole(trackCount: 0, length: 32))
    }
}
