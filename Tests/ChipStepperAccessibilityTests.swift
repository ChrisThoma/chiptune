import SwiftUI
import XCTest
@testable import Chiptune

/// The stepper's readout, read as one element. Ignoring its children drops
/// the Button's own trait, so a tappable readout (BPM, whose hint is "Double
/// tap to edit") has to put it back to be announced as a button (round-8
/// decision 20). STEPS' readout isn't tappable and stays plain.
final class ChipStepperAccessibilityTests: XCTestCase {

    func testATappableReadoutIsAButton() {
        XCTAssertEqual(ChipStepper.readoutTraits(tappable: true), .isButton)
    }

    func testAPlainReadoutIsNot() {
        XCTAssertEqual(ChipStepper.readoutTraits(tappable: false), [])
    }
}
