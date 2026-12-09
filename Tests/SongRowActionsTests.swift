import XCTest
@testable import Chiptune

final class SongRowActionsTests: XCTestCase {
    func testVoiceOverGetsEachRowActionOnce() {
        let actions = SongRowActions.accessibilityActions
        for action in SongRowAction.allCases {
            XCTAssertEqual(actions.filter { $0 == action }.count, 1, "\(action)")
        }
    }

    func testSwipeButtonsStayVisibleToVoiceOverBeforeIOS27() {
        for major in 17...26 {
            XCTAssertFalse(SongRowActions.hidesSwipeButtonsFromAccessibility(isMac: false, iOSMajorVersion: major),
                           "iOS \(major)")
        }
    }

    func testSwipeButtonsHiddenFromVoiceOverOnIOS27AndLater() {
        XCTAssertTrue(SongRowActions.hidesSwipeButtonsFromAccessibility(isMac: false, iOSMajorVersion: 27))
        XCTAssertTrue(SongRowActions.hidesSwipeButtonsFromAccessibility(isMac: false, iOSMajorVersion: 28))
    }

    func testMacKeepsSwipeButtonsHidden() {
        XCTAssertTrue(SongRowActions.hidesSwipeButtonsFromAccessibility(isMac: true, iOSMajorVersion: 0))
    }

    func testVoiceOverGetsEachRowActionOnceOnEveryIOSVersion() {
        for major in 17...28 {
            let actions = SongRowActions.accessibilityActions(isMac: false, iOSMajorVersion: major)
            for action in SongRowAction.allCases {
                XCTAssertEqual(actions.filter { $0 == action }.count, 1, "iOS \(major) \(action)")
            }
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
