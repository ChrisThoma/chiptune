import XCTest
@testable import Chiptune

/// The Grid video's header line under the title: pattern, step and tempo,
/// each set off by a spaced dot. d6d69a7 lost the spaces before the tempo
/// ("·120 BPM"); Android's `VideoLayout.gridReadout` must say the same.
final class VideoHeaderReadoutTests: XCTestCase {

    func testTheReadoutSpacesEveryDot() {
        XCTAssertEqual(VideoFrameRenderer.gridReadout(patternName: "A", step: 0, tempo: 120),
                       "A  ·  STEP 01  ·  120 BPM")
    }

    func testTheTempoIsDrawnWholeAndTheStepCountsFromOne() {
        XCTAssertEqual(VideoFrameRenderer.gridReadout(patternName: "VERSE", step: 15, tempo: 87.9),
                       "VERSE  ·  STEP 16  ·  87 BPM")
    }
}
