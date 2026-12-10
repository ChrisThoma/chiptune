import XCTest
@testable import Chiptune

/// The step numbers down the grid's side and in the Grid video count from
/// 01, as VoiceOver's "step 1" does (round-8 decision 18). The steps
/// themselves stay 0-based inside the app.
final class StepLabelTests: XCTestCase {

    func testTheFirstStepIs01() {
        XCTAssertEqual(StepLabel.text(0), "01")
    }

    func testTwoDigitsAllTheWayToTheLongestPattern() {
        XCTAssertEqual(StepLabel.text(8), "09")
        XCTAssertEqual(StepLabel.text(9), "10")
        XCTAssertEqual(StepLabel.text(Chip.maxSteps - 1), "64")
    }
}
