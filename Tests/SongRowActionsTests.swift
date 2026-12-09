import XCTest
@testable import Chiptune

final class SongRowActionsTests: XCTestCase {
    func testVoiceOverGetsEachRowActionOnce() {
        let actions = SongRowActions.accessibilityActions
        for action in SongRowAction.allCases {
            XCTAssertEqual(actions.filter { $0 == action }.count, 1, "\(action)")
        }
    }

    func testSwipesOfferEveryActionOnce() {
        let swipes = SongRowActions.leadingSwipe + SongRowActions.trailingSwipe
        XCTAssertEqual(Set(swipes), Set(SongRowAction.allCases))
        XCTAssertEqual(swipes.count, SongRowAction.allCases.count)
    }

    func testLongPressMenuOffersEveryActionOnce() {
        XCTAssertEqual(Set(SongRowActions.contextMenu), Set(SongRowAction.allCases))
        XCTAssertEqual(SongRowActions.contextMenu.count, SongRowAction.allCases.count)
    }
}
