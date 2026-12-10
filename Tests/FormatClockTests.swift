import XCTest
@testable import Chiptune

/// The export sheet's length and the arrangement summary. Whole seconds,
/// rounded, at every length: a 16-step song read "0:01.8" beside a longer
/// one's "0:33", two formats for one readout.
final class FormatClockTests: XCTestCase {
    func testShortDurationsRoundToWholeSeconds() {
        XCTAssertEqual(Format.clock(1.8), "0:02")
        XCTAssertEqual(Format.clock(1.4), "0:01")
        XCTAssertEqual(Format.clock(9.4), "0:09")
        XCTAssertEqual(Format.clock(3.6), "0:04")
    }

    /// Something that lasts never reads as nothing: under a second is "0:01".
    func testUnderASecondReadsAsOneSecond() {
        XCTAssertEqual(Format.clock(0.5), "0:01")
        XCTAssertEqual(Format.clock(0.1), "0:01")
    }

    func testTenSecondsAndUpRoundToWholeSeconds() {
        XCTAssertEqual(Format.clock(10), "0:10")
        XCTAssertEqual(Format.clock(12.6), "0:13")
        XCTAssertEqual(Format.clock(67.2), "1:07")
    }

    func testJustUnderTenRoundsUpToTen() {
        XCTAssertEqual(Format.clock(9.96), "0:10")
    }

    func testRoundingCarriesIntoTheMinute() {
        XCTAssertEqual(Format.clock(59.6), "1:00")
    }

    func testZeroIsWhole() {
        XCTAssertEqual(Format.clock(0), "0:00")
    }
}

/// How many times the export plays the arrangement, said the same way on
/// the WAV, video and MIDI footers: "once" where it used to say "1 time" on
/// one tab and "once" on the other.
final class FormatTimesTests: XCTestCase {
    func testOneIsOnce() {
        XCTAssertEqual(Format.times(1), "once")
    }

    func testMoreAreCounted() {
        XCTAssertEqual(Format.times(2), "2 times")
        XCTAssertEqual(Format.times(16), "16 times")
    }
}
