import XCTest
@testable import Chiptune

/// On iOS the share sheet comes up over the Export panel instead of after it.
/// `UIActivityViewController` takes about two seconds to appear even when the
/// app is warm, and with the panel taken down first those seconds showed the
/// bare editor, as if the tap had done nothing. Now the panel stays up saying
/// it's getting the file ready to share until the sheet covers it.
final class ExportShareOverPanelTests: XCTestCase {

    private let url = URL(fileURLWithPath: "/tmp/song.wav")
    private let song = UUID()
    private let other = UUID()

    func testRenderFromThePanelSharesOverItWithoutClosingIt() {
        let step = ExportFlow.afterRender(url: url, exportPresented: true, sharesOverPanel: true)
        XCTAssertFalse(step.closeExport, "the panel stays up under the share sheet")
        XCTAssertFalse(step.shareWhenExportCloses)
        XCTAssertTrue(step.shareNow)
    }

    /// The Mac keeps the old hand-off: its panel closes, then the save panel.
    func testWithoutSharingOverThePanelItStillClosesFirst() {
        let step = ExportFlow.afterRender(url: url, exportPresented: true, sharesOverPanel: false)
        XCTAssertTrue(step.closeExport)
        XCTAssertTrue(step.shareWhenExportCloses)
        XCTAssertFalse(step.shareNow)
    }

    func testNoFileStillAsksForNothing() {
        XCTAssertEqual(ExportFlow.afterRender(url: nil, exportPresented: true, sharesOverPanel: true),
                       ExportFlow.Step())
    }

    // MARK: After a share made over the panel

    /// Backing out of the share sheet leaves the panel where it was, with
    /// the options picked, for another try.
    func testACanceledShareLeavesThePanelUp() {
        XCTAssertFalse(ExportFlow.closesPanelAfterShare(outcome: .canceled, sharedSongID: song, currentSongID: song))
    }

    func testACompletedShareClosesThePanel() {
        XCTAssertTrue(ExportFlow.closesPanelAfterShare(outcome: .completed, sharedSongID: song, currentSongID: song))
    }

    /// A failure puts up its own alert, which can only come up once the
    /// panel is gone.
    func testAFailedShareClosesThePanel() {
        XCTAssertTrue(ExportFlow.closesPanelAfterShare(outcome: .failed, sharedSongID: song, currentSongID: song))
    }

    /// Another song opened under the sheet: the panel was for the old one.
    func testACanceledShareForAnotherSongClosesThePanel() {
        XCTAssertTrue(ExportFlow.closesPanelAfterShare(outcome: .canceled, sharedSongID: song, currentSongID: other))
    }

    /// The panel closing after a Photos refusal keeps the export going, so
    /// Open Settings can offer the same video again.
    func testPanelClosingWithAPhotosRetryKeepsTheFlow() {
        XCTAssertFalse(ExportFlow.afterExportClosed(pendingShare: false, photosRetryOffered: true).endsFlow)
        XCTAssertTrue(ExportFlow.afterExportClosed(pendingShare: false, photosRetryOffered: false).endsFlow)
    }

    // MARK: Alerts wait for the panel

    /// SwiftUI drops an alert asked of the editor while the panel is up, so
    /// a share failure's message waits until the panel has gone.
    func testAlertsWaitForThePanelToGo() {
        XCTAssertNil(ExportFlow.alertMessage("Couldn't share", panelOnScreen: true))
        XCTAssertEqual(ExportFlow.alertMessage("Couldn't share", panelOnScreen: false), "Couldn't share")
        XCTAssertNil(ExportFlow.alertMessage(nil, panelOnScreen: false))
    }
}

/// What the panel shows where its Export button sits.
final class ExportActionRowTests: XCTestCase {

    func testBeforeAnyExportItIsTheButton() {
        XCTAssertEqual(ExportActionRow.state(isExporting: false, startedAttempt: nil, hasFile: false), .button)
    }

    func testWhileRenderingItIsTheProgress() {
        XCTAssertEqual(ExportActionRow.state(isExporting: true, startedAttempt: 1, hasFile: false), .progress)
    }

    /// The render made a file and the share sheet is on its way.
    func testAfterAFinishedRenderItSaysTheShareIsComing() {
        XCTAssertEqual(ExportActionRow.state(isExporting: false, startedAttempt: 1, hasFile: true), .openingShare)
    }

    /// A canceled or failed render frees the button (`freesExportButton`
    /// clears the attempt), and so does a canceled share.
    func testWithNoAttemptRunningItIsTheButtonAgain() {
        XCTAssertEqual(ExportActionRow.state(isExporting: false, startedAttempt: nil, hasFile: true), .button)
    }

    func testTheWaitingLineIsPlain() {
        XCTAssertEqual(ExportActionRow.openingShareText, "Getting it ready to share…")
    }
}

/// The Export button is held under the form in a popover, where an iPhone
/// Duo's inner display left it half off the bottom; a sheet keeps it inline.
final class ExportActionPlacementTests: XCTestCase {
    func testAPopoverPinsTheButton() {
        #if os(macOS)
        // The Mac's grouped form draws its own rows, so it never pins.
        XCTAssertFalse(ExportActionPlacement.pinned(popover: true))
        #else
        XCTAssertTrue(ExportActionPlacement.pinned(popover: true))
        #endif
    }

    func testASheetKeepsItInTheForm() {
        XCTAssertFalse(ExportActionPlacement.pinned(popover: false))
    }
}
