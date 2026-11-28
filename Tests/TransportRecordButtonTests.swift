import XCTest
@testable import Chiptune

/// The record button beside Play: what it says in each mode, whether it is
/// drawn armed, and where it is shown. Only the Mac takes MIDI input, so only
/// the Mac's transport carries it, and the phone's row keeps its 375pt fit.
final class TransportRecordButtonTests: XCTestCase {

    func testTheLabelNamesTheMode() {
        XCTAssertEqual(TransportRecordButton.label(.off), "REC")
        XCTAssertEqual(TransportRecordButton.label(.step), "STEP")
        XCTAssertEqual(TransportRecordButton.label(.live), "LIVE")
    }

    func testOnlyStepAndLiveAreArmed() {
        XCTAssertFalse(TransportRecordButton.isArmed(.off))
        XCTAssertTrue(TransportRecordButton.isArmed(.step))
        XCTAssertTrue(TransportRecordButton.isArmed(.live))
    }

    /// The button is Play's width.
    func testItIsPlaysWidth() {
        XCTAssertEqual(TransportRecordButton.width, ChipLayout.playButtonWidth)
    }

    /// The tooltip names the mode a click moves to, and the menu's chord.
    func testTheTooltipSaysWhatAClickDoes() {
        XCTAssertEqual(ControlHelp.record(.off).menuCommand, .cycleRecordMode)
        XCTAssertEqual(ControlHelp.text(ControlHelp.record(.off), shortcuts: false), "Step record from a MIDI keyboard")
        XCTAssertEqual(ControlHelp.text(ControlHelp.record(.step), shortcuts: false), "Live record while playing")
        XCTAssertEqual(ControlHelp.text(ControlHelp.record(.live), shortcuts: false), "Stop recording")
        XCTAssertEqual(ControlHelp.text(ControlHelp.record(.live), shortcuts: true), "Stop recording (⇧⌘R)")
    }

    #if os(macOS)
    /// The Mac's row pays for the button and the gap after it, in each form.
    func testTheMacsTransportWidthsIncludeTheButton() {
        let mac = MacWindow.layout(for: MacWindow.minimumSize)
        XCTAssertTrue(mac.recordButtonShown)
        var withoutRecord = mac
        withoutRecord.recordButtonShown = false
        let slot = ChipLayout.playButtonWidth + ChipLayout.chromeRowSpacing
        XCTAssertEqual(mac.transportRowMinimumWidth(), withoutRecord.transportRowMinimumWidth() + slot)
        XCTAssertEqual(mac.transportTwoRowMinimumWidth(), withoutRecord.transportTwoRowMinimumWidth() + slot)
    }

    /// At the smallest window the grid's chrome still has room for the
    /// whole row beside the sound column.
    func testTheMacsRowStillFitsTheSmallestWindow() {
        let size = MacWindow.minimumSize
        let mac = MacWindow.layout(for: size)
        XCTAssertTrue(mac.transportRowFits(width: size.width - MacWindow.soundColumnWidth - mac.sideGapWidth))
    }
    #endif

    /// Phones and iPads take no MIDI input, so their transport is unchanged.
    func testThePhoneAndPadRowsAreUnchanged() {
        XCTAssertFalse(ChipLayout.phone.recordButtonShown)
        XCTAssertFalse(ChipLayout.pad.recordButtonShown)
        XCTAssertLessThanOrEqual(ChipLayout.phone.transportRowMinimumWidth(), 375)
    }
}
