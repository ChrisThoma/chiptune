import XCTest
@testable import Chiptune

final class TempoEntryTests: XCTestCase {
    func testWholeNumbersInRangeAreAccepted() {
        XCTAssertEqual(TempoEntry.bpm(from: "120"), 120)
        XCTAssertEqual(TempoEntry.bpm(from: " 40 "), 40)
        XCTAssertEqual(TempoEntry.bpm(from: "300"), 300)
    }

    /// 1280 used to be quietly turned into 300 by Set.
    func testOutOfRangeEntryIsRejectedRatherThanClamped() {
        XCTAssertNil(TempoEntry.bpm(from: "1280"))
        XCTAssertNil(TempoEntry.bpm(from: "39"))
        XCTAssertNil(TempoEntry.bpm(from: "301"))
        XCTAssertNil(TempoEntry.bpm(from: "0"))
    }

    /// Numbers typed in the device's locale (issue 14): ar_SA's number pad
    /// types Arabic-Indic digits, which `Double(_:)` reads as nil.
    func testLocaleWrittenNumbersAreRead() {
        let ar = Locale(identifier: "ar_SA")
        XCTAssertEqual(TempoEntry.bpm(from: "\u{0661}\u{0662}\u{0660}", locale: ar), 120)
        XCTAssertEqual(TempoEntry.bpm(from: "\u{0661}\u{0662}\u{0660}\u{066B}\u{0665}", locale: ar), 120.5)
        XCTAssertEqual(TempoEntry.bpm(from: "120", locale: ar), 120)
        XCTAssertEqual(TempoEntry.bpm(from: "120,5", locale: Locale(identifier: "de_DE")), 120.5)
        XCTAssertEqual(TempoEntry.bpm(from: "120.5", locale: Locale(identifier: "de_DE")), 120.5)
        XCTAssertEqual(TempoEntry.bpm(from: "\u{06F1}\u{06F2}\u{06F0}", locale: Locale(identifier: "fa_IR")), 120)
        XCTAssertEqual(TempoEntry.bpm(from: "120", locale: Locale(identifier: "en_US")), 120)
        XCTAssertNil(TempoEntry.bpm(from: "\u{0661}\u{0662}\u{0660}0x", locale: ar))
        XCTAssertNil(TempoEntry.bpm(from: "\u{0663}\u{0660}\u{0660}\u{0660}", locale: ar))
    }

    func testBlankOrNonNumericEntryIsRejected() {
        XCTAssertNil(TempoEntry.bpm(from: ""))
        XCTAssertNil(TempoEntry.bpm(from: "  "))
        XCTAssertNil(TempoEntry.bpm(from: "abc"))
    }
}

#if os(iOS)
import UIKit

/// `configure` runs again on every redraw of the transport while the tempo
/// alert is up. It must leave one edit handler on the field, not one more
/// each time.
final class TempoEntryConfigureTests: XCTestCase {

    private func editingChangedHandlers(_ field: UITextField) -> Int {
        var count = 0
        field.enumerateEventHandlers { _, _, event, _ in
            if event == .editingChanged { count += 1 }
        }
        return count
    }

    func testConfiguringTwiceLeavesOneEditHandler() {
        let field = UITextField()
        TempoEntry.configure(field) { _ in }
        TempoEntry.configure(field) { _ in }
        XCTAssertEqual(editingChangedHandlers(field), 1)
    }

    /// The handler left is the latest one, so an edit is reported once.
    func testAnEditIsReportedOnceToTheLatestHandler() {
        let field = UITextField()
        var first: [String] = [], second: [String] = []
        TempoEntry.configure(field) { first.append($0) }
        TempoEntry.configure(field) { second.append($0) }
        field.text = "140"
        field.sendActions(for: .editingChanged)
        XCTAssertEqual(first, [])
        XCTAssertEqual(second, ["140"])
    }
}
#endif
