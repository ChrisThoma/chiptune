import XCTest
@testable import Chiptune

/// Keys that edit at the cursor act only on a cursor the person can see.
///
/// Note keys and Delete write at the cursor as the very first key (that is
/// documented, and it shows the cursor where it wrote). Every other edit that
/// lands on the cursor's cell (Option and an arrow to transpose, Cut and
/// Paste with nothing selected) does nothing until a key press has shown the
/// cursor. Opening another pattern or song hides it again: the grid jumps to
/// the top of the new block, and the remembered row may be off screen.
@MainActor
final class HiddenCursorEditTests: XCTestCase {

    private var temp: TempStore!
    private var studio: Studio!
    private var pasteboard: FakeCellPasteboard!

    override func setUp() {
        super.setUp()
        temp = makeTempStore()
        studio = Studio(store: temp.store, autosaveEnabled: false)
        studio.open(Song(name: "Hidden"))
        studio.undoCoalescingWindow = 0
        pasteboard = FakeCellPasteboard()
        studio.pasteboard = pasteboard
    }

    override func tearDown() {
        studio.invalidateTimers()
        studio = nil
        pasteboard = nil
        temp = nil
        super.tearDown()
    }

    // MARK: Before any key

    /// The round-8 repro: Option+Up as the first key after launch moved the
    /// note under a cursor nobody could see.
    func testOptionArrowAsTheFirstKeyDoesNothing() {
        studio.song.patterns[0].rows[0][0] = 60
        studio.apply(.transpose(1))
        XCTAssertEqual(studio.note(track: 0, step: 0), 60)
        XCTAssertFalse(studio.canUndo, "no undo step for an edit that didn't happen")
        XCTAssertFalse(studio.cursorShown, "a refused edit key doesn't bring the cursor up either")
    }

    /// Still a keyboard in use, so the Keyboard shortcuts menu item shows.
    func testARefusedEditKeyStillCountsAsTheKeyboardBeingUsed() {
        studio.apply(.transpose(1))
        XCTAssertTrue(studio.hardwareKeyboardInUse)
    }

    func testOptionArrowWorksOnceAnArrowHasShownTheCursor() {
        studio.song.patterns[0].rows[0][1] = 60
        studio.apply(.move(track: 0, step: 1))
        XCTAssertTrue(studio.cursorShown)
        studio.apply(.transpose(1))
        XCTAssertEqual(studio.note(track: 0, step: 1), 61)
    }

    /// The documented exception: a note key writes as the first key, and the
    /// cursor shows where it went.
    func testANoteKeyWritesAsTheFirstKeyAndShowsTheCursor() {
        studio.apply(.type(64))
        XCTAssertEqual(studio.note(track: 0, step: 0), 64)
        XCTAssertTrue(studio.cursorShown)
    }

    func testDeleteClearsAsTheFirstKeyAndShowsTheCursor() {
        studio.song.patterns[0].rows[0][0] = 60
        studio.apply(.clear)
        XCTAssertEqual(studio.note(track: 0, step: 0), Chip.emptyNote)
        XCTAssertTrue(studio.cursorShown)
    }

    // MARK: After switching pattern

    private func cursorOnStep15() {
        studio.setPatternLength(16)
        for _ in 0..<15 { studio.apply(.move(track: 0, step: 1)) }
        XCTAssertEqual(studio.selectedStep, 15, "precondition")
        XCTAssertTrue(studio.cursorShown, "precondition")
    }

    /// The round-8 repro: after switching pattern the next Option+Up edited
    /// the remembered row, off screen, in the pattern just opened.
    func testSwitchingPatternHidesTheCursor() throws {
        cursorOnStep15()
        let b = try XCTUnwrap(studio.addPattern())
        studio.selectPattern(0)
        studio.song.patterns[b].rows[0][15] = 60
        studio.selectPattern(b)
        XCTAssertFalse(studio.cursorShown)

        studio.apply(.transpose(1))
        XCTAssertEqual(studio.note(track: 0, step: 15), 60, "Option+Up did nothing")
    }

    func testPasteAfterSwitchingPatternDoesNothing() throws {
        cursorOnStep15()
        let b = try XCTUnwrap(studio.addPattern())
        studio.selectPattern(0)
        studio.selectPattern(b)
        pasteboard.write(CellBlock(notes: [[72]], effects: nil)!)

        XCTAssertFalse(CellEditCommand.paste.isAvailable(in: studio))
        XCTAssertFalse(CellEditCommand.cut.isAvailable(in: studio))
        CellEditCommand.paste.perform(on: studio)
        XCTAssertEqual(studio.note(track: 0, step: 15), Chip.emptyNote, "Cmd-V did nothing")
        XCTAssertNil(studio.selection)
    }

    /// An arrow brings it back, from where it was, and edits work again.
    func testAnArrowAfterASwitchShowsTheCursorAgain() throws {
        cursorOnStep15()
        let b = try XCTUnwrap(studio.addPattern())
        studio.selectPattern(0)
        studio.selectPattern(b)
        studio.apply(.move(track: 0, step: -1))
        XCTAssertTrue(studio.cursorShown)
        studio.song.patterns[b].rows[0][14] = 60
        studio.apply(.transpose(1))
        XCTAssertEqual(studio.note(track: 0, step: 14), 61)
    }

    /// A note key after a switch still writes, at the cursor's row, and shows it.
    func testANoteKeyAfterASwitchStillWrites() throws {
        cursorOnStep15()
        let b = try XCTUnwrap(studio.addPattern())
        studio.selectPattern(0)
        studio.selectPattern(b)
        studio.apply(.type(64))
        XCTAssertEqual(studio.note(track: 0, step: 15), 64)
        XCTAssertTrue(studio.cursorShown)
    }

    /// With the keyboard in play a tap puts the cursor on the tapped cell
    /// and shows it there, so the next edit key acts on a cell in view.
    func testATapAfterASwitchShowsTheCursorWhereItLanded() throws {
        cursorOnStep15()
        let b = try XCTUnwrap(studio.addPattern())
        studio.selectPattern(0)
        studio.selectPattern(b)
        studio.placeCursor(track: 1, step: 2)
        XCTAssertTrue(studio.cursorShown)
        XCTAssertEqual(studio.selectedTrack, 1)
        XCTAssertEqual(studio.selectedStep, 2)
    }

    /// The keyboard is still in use after a switch, so the menu item stays.
    func testSwitchingPatternKeepsTheKeyboardInUse() throws {
        cursorOnStep15()
        let b = try XCTUnwrap(studio.addPattern())
        studio.selectPattern(b)
        XCTAssertTrue(studio.hardwareKeyboardInUse)
    }

    // MARK: After switching song

    func testOpeningAnotherSongHidesTheCursor() {
        cursorOnStep15()
        var other = Song(name: "Other")
        other.patterns[0].length = 16
        other.patterns[0].rows[0][15] = 60
        studio.open(other)
        XCTAssertFalse(studio.cursorShown)

        studio.apply(.transpose(1))
        XCTAssertEqual(studio.note(track: 0, step: 15), 60, "Option+Up did nothing in the song just opened")
    }

    func testANewSongHidesTheCursor() {
        cursorOnStep15()
        studio.newSong()
        XCTAssertFalse(studio.cursorShown)
    }

    // MARK: SONG-mode playback following the arrangement

    /// Playback moving the grid to the next section is not the person
    /// changing pattern: the cursor they brought up with a key stays up.
    func testSongModeFollowKeepsTheCursorShown() throws {
        cursorOnStep15()
        _ = try XCTUnwrap(studio.addPattern())
        studio.selectPattern(0)
        studio.apply(.move(track: 0, step: -1))
        XCTAssertTrue(studio.cursorShown, "precondition")
        studio.songMode = true
        studio.isPlaying = true

        studio.applyPlayhead(step: 0, pattern: 1)

        XCTAssertEqual(studio.selectedPattern, 1, "precondition: the grid followed")
        XCTAssertTrue(studio.cursorShown, "following playback must not hide the cursor")
    }

    /// The person picking a pattern mid-playback still hides it.
    func testSelectingAPatternWhilePlayingStillHidesTheCursor() throws {
        cursorOnStep15()
        let b = try XCTUnwrap(studio.addPattern())
        studio.selectPattern(0)
        studio.apply(.move(track: 0, step: -1))
        studio.songMode = true
        studio.isPlaying = true

        studio.selectPattern(b)

        XCTAssertFalse(studio.cursorShown)
    }
}
