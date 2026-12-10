import XCTest
import SwiftUI
@testable import Chiptune

/// The editor's chrome (title, transport, pattern strip) stops growing at the
/// first accessibility size. At the largest one it filled the whole of an
/// iPhone above the keys, so the grid wasn't on the first screen at all.
final class ChromeTypeCapTests: XCTestCase {
    func testDefaultAndLargerNonAccessibilitySizesAreUntouched() {
        for size in [DynamicTypeSize.xSmall, .large, .xxxLarge] {
            XCTAssertEqual(ChromeTypeCap.applied(to: size), size)
        }
    }

    func testTheLargestSizeIsHeldAtTheFirstAccessibilitySize() {
        XCTAssertEqual(ChromeTypeCap.applied(to: .accessibility5), .accessibility1)
        XCTAssertEqual(ChromeTypeCap.applied(to: .accessibility2), .accessibility1)
        XCTAssertEqual(ChromeTypeCap.applied(to: .accessibility1), .accessibility1)
    }

    /// The same cap as the grid's headers and the KEY/REST row, so the
    /// whole editor stops at one size.
    func testTheCapMatchesTheGridAndKeys() {
        XCTAssertEqual(ChromeTypeCap.limit, .accessibility1)
        XCTAssertTrue(ChromeTypeCap.limit.isAccessibilitySize)
    }
}
