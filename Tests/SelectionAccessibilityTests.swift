import SwiftUI
import XCTest
@testable import Chiptune

final class SelectionAccessibilityTests: XCTestCase {
    func testSelectedReadsAsSelectedButton() {
        let traits = SelectionAccessibility.traits(selected: true)
        XCTAssertTrue(traits.contains(.isSelected))
        XCTAssertTrue(traits.contains(.isButton))
    }

    func testUnselectedIsAPlainButton() {
        let traits = SelectionAccessibility.traits(selected: false)
        XCTAssertFalse(traits.contains(.isSelected))
        XCTAssertTrue(traits.contains(.isButton))
    }

    func testGridCellInsideTheSelectionReadsAsSelected() {
        let selection = CellRange(tracks: 0...1, steps: 4...7)
        XCTAssertTrue(SelectionAccessibility.gridCellTraits(selection: selection, track: 1, step: 4)
            .contains(.isSelected))
    }

    func testGridCellOutsideTheSelectionIsNotSelected() {
        let selection = CellRange(tracks: 0...1, steps: 4...7)
        XCTAssertFalse(SelectionAccessibility.gridCellTraits(selection: selection, track: 2, step: 4)
            .contains(.isSelected))
        XCTAssertFalse(SelectionAccessibility.gridCellTraits(selection: nil, track: 0, step: 4)
            .contains(.isSelected))
    }
}
