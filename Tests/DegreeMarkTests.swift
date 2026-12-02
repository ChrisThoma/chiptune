import XCTest
@testable import Chiptune

/// How a scale-degree number is drawn on a piano key. On a white key (0.88
/// grey) every track colour is too faint to read (amber 1.18:1, cyan 1.26:1,
/// violet 1.97:1, red 2.30:1), so the root's 1 is dark like the other
/// degrees and is marked by a dark bar beneath it instead.
final class DegreeMarkTests: XCTestCase {

    func testRootOnWhiteKeyIsDarkWithADarkBar() {
        let mark = DegreeMark.style(degree: 1, black: false, selected: false)
        XCTAssertEqual(mark.ink, .dark)
        XCTAssertEqual(mark.rootBar, .dark)
    }

    func testRootOnBlackKeyKeepsTheTrackColourAndHasNoBar() {
        let mark = DegreeMark.style(degree: 1, black: true, selected: false)
        XCTAssertEqual(mark.ink, .accent)
        XCTAssertNil(mark.rootBar)
    }

    func testOtherDegreesAreUnchanged() {
        for degree in 2...7 {
            XCTAssertEqual(DegreeMark.style(degree: degree, black: false, selected: false),
                           DegreeMark(ink: .dark, rootBar: nil))
            XCTAssertEqual(DegreeMark.style(degree: degree, black: true, selected: false),
                           DegreeMark(ink: .light, rootBar: nil))
        }
    }

    func testSelectedKeyIsDarkOnTheAccentFill() {
        // The lit key is filled with the track colour, so the number goes dark.
        XCTAssertEqual(DegreeMark.style(degree: 3, black: true, selected: true).ink, .dark)
        XCTAssertEqual(DegreeMark.style(degree: 1, black: true, selected: true).ink, .dark)
        // A lit white root keeps its bar so it still reads as the root.
        XCTAssertEqual(DegreeMark.style(degree: 1, black: false, selected: true),
                       DegreeMark(ink: .dark, rootBar: .dark))
    }
}
