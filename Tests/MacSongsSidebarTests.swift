#if os(macOS)
import XCTest
@testable import Chiptune

/// The Mac's songs sidebar: whether it is open, kept across launches, and
/// the order its rows keep while it stays open.
final class MacSongsSidebarTests: XCTestCase {

    private var defaults: UserDefaults!
    private let suite = "MacSongsSidebarTests"

    override func setUp() {
        super.setUp()
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        super.tearDown()
    }

    /// Open on a first launch, so the library is found without looking.
    func testOpenUntilClosed() {
        XCTAssertTrue(MacSongsSidebar.isVisible(in: defaults))
    }

    func testTheChoiceIsKept() {
        MacSongsSidebar.setVisible(false, in: defaults)
        XCTAssertFalse(MacSongsSidebar.isVisible(in: defaults))
        MacSongsSidebar.setVisible(true, in: defaults)
        XCTAssertTrue(MacSongsSidebar.isVisible(in: defaults))
    }

    /// A launch argument (`-songsSidebarVisible NO`) arrives as a string.
    func testALaunchArgumentIsRead() {
        defaults.set("NO", forKey: MacSongsSidebar.defaultsKey)
        XCTAssertFalse(MacSongsSidebar.isVisible(in: defaults))
        defaults.set("YES", forKey: MacSongsSidebar.defaultsKey)
        XCTAssertTrue(MacSongsSidebar.isVisible(in: defaults))
    }

    // MARK: Row order

    private func song(_ name: String) -> Song { Song(name: name) }

    /// The library comes newest first, and opening a song saves it, so a
    /// plain reload would move the row just clicked to the top under the
    /// pointer. Rows already shown keep their places.
    func testRowsAlreadyShownKeepTheirPlaces() {
        let a = song("A"), b = song("B"), c = song("C")
        let shown = [a, b, c]
        // B was opened and saved, so the library now has it first.
        let merged = SongSidebarOrder.merge(shown: shown.map(\.id), library: [b, a, c])
        XCTAssertEqual(merged.map(\.name), ["A", "B", "C"])
    }

    /// A new, imported or duplicated song arrives at the top, where the
    /// library's own order puts it; a deleted one leaves.
    func testNewSongsArriveAtTheTopAndDeletedOnesLeave() {
        let a = song("A"), b = song("B"), c = song("C"), d = song("D"), e = song("E")
        let merged = SongSidebarOrder.merge(shown: [a.id, b.id, c.id], library: [e, d, c, a])
        XCTAssertEqual(merged.map(\.name), ["E", "D", "A", "C"])
    }

    /// The copy in the library, not the one remembered, is what's shown, so
    /// a rename or a new tempo appears.
    func testTheLibrarysCopyIsShown() {
        var a = song("A")
        let shown = [a.id]
        a.name = "Renamed"
        XCTAssertEqual(SongSidebarOrder.merge(shown: shown, library: [a]).map(\.name), ["Renamed"])
    }

    func testAFirstLoadIsTheLibrarysOrder() {
        let a = song("A"), b = song("B")
        XCTAssertEqual(SongSidebarOrder.merge(shown: [], library: [b, a]).map(\.name), ["B", "A"])
    }
}
#endif
