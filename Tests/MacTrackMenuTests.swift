#if os(macOS)
import AppKit
import XCTest
@testable import Chiptune

/// The `NSMenu` a right-click on a track header pops up, built from
/// `TrackMenu`'s rows. Popping it needs a real mouse event, so these check
/// what's built and which presses the header's catcher claims.
@MainActor
final class MacTrackMenuTests: XCTestCase {

    private func rows(enabled: Bool = true) -> [[TrackMenu.Item]] {
        var song = Song(name: "Menu")
        song.tracks[1].muted = true
        return TrackMenu.sections(track: 1, song: song, pattern: 0, canChangeSong: enabled)
    }

    func testItemsFollowTheRowsWithASeparatorBetweenSections() {
        let menu = MacTrackMenu.menu(rows()) { _ in }
        XCTAssertEqual(menu.items.map { $0.isSeparatorItem ? "-" : $0.title }, [
            "Duplicate Track", "Clear Track in Pattern A…", "Delete Track…", "-",
            "Unmute", "-",
            "Move Left", "Move Right",
        ])
    }

    /// Auto-enabling would light every item that has a target, dimmed rows
    /// included.
    func testEnabledStateIsTheRowsNotAppKits() {
        let menu = MacTrackMenu.menu(rows(enabled: false)) { _ in }
        XCTAssertFalse(menu.autoenablesItems)
        XCTAssertTrue(menu.items.filter { !$0.isSeparatorItem }.allSatisfy { !$0.isEnabled })
    }

    /// Each item runs its own row's action, and keeps its target alive
    /// without the caller holding on to anything.
    func testChoosingAnItemPerformsItsAction() throws {
        var performed: [TrackMenu.Action] = []
        let menu = MacTrackMenu.menu(rows()) { performed.append($0) }
        let items = menu.items.filter { !$0.isSeparatorItem }
        for item in items {
            let action = try XCTUnwrap(item.action)
            let target = try XCTUnwrap(item.target as? NSObject)
            target.perform(action, with: item)
        }
        XCTAssertEqual(performed, [.duplicate, .clear(pattern: 0), .delete, .toggleMute,
                                   .move(to: 0), .move(to: 2)])
    }

    private func event(_ type: NSEvent.EventType, flags: NSEvent.ModifierFlags = []) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                           windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1,
                           pressure: 1)
    }

    /// The catcher lies over the header's buttons, so it may claim only the
    /// presses that open a context menu.
    func testCatcherClaimsOnlyRightClickAndControlClick() throws {
        typealias Catcher = MacTrackMenuCatcher.CatcherView
        XCTAssertTrue(Catcher.opensMenu(try XCTUnwrap(event(.rightMouseDown))))
        XCTAssertTrue(Catcher.opensMenu(try XCTUnwrap(event(.leftMouseDown, flags: .control))))
        XCTAssertFalse(Catcher.opensMenu(try XCTUnwrap(event(.leftMouseDown))))
        XCTAssertFalse(Catcher.opensMenu(try XCTUnwrap(event(.leftMouseDown, flags: .command))))
        XCTAssertFalse(Catcher.opensMenu(try XCTUnwrap(event(.mouseMoved))))
        XCTAssertFalse(Catcher.opensMenu(try XCTUnwrap(event(.rightMouseUp))))
    }
}
#endif
