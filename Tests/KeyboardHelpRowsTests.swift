import XCTest
@testable import Chiptune

/// The iPad's keyboard help lists the selection keys, which the Cmd-hold
/// overlay can't show (they aren't Command chords, or come from the system's
/// Edit menu).
final class KeyboardHelpRowsTests: XCTestCase {
    private var keys: [String] { UnmodifiedKeyHelp.rows.map(\.keys) }

    func testListsShiftArrowsForSelecting() {
        XCTAssertTrue(keys.contains("Shift + arrows"))
    }

    func testListsOptionUpDownForTransposing() {
        XCTAssertTrue(keys.contains("Option + ↑ ↓"))
        XCTAssertTrue(keys.contains("Option + Shift + ↑ ↓"))
    }

    func testListsCutCopyPaste() {
        XCTAssertTrue(keys.contains("⌘X ⌘C ⌘V"))
    }
}
