import SwiftUI
import XCTest
@testable import Chiptune

/// The Mac menu bar's commands: their chords, and when each is enabled. The
/// menus themselves are SwiftUI `Commands` and can't be opened from a unit
/// test; these are the decisions they are built from.
final class MacMenuTests: XCTestCase {

    private func chord(_ command: MacMenuCommand) -> String {
        "\(command.modifiers.rawValue)-\(command.key.character)"
    }

    func testEveryChordIsUsedOnce() {
        var seen: [String: MacMenuCommand] = [:]
        for command in MacMenuCommand.allCases {
            XCTAssertNil(seen[chord(command)], "\(command) and \(seen[chord(command)].map { "\($0)" } ?? "") share a chord")
            seen[chord(command)] = command
        }
    }

    /// The note row owns the letters unmodified, so every letter chord has
    /// Command, and the editor's key catcher hands every Command press on to
    /// the menus.
    func testEveryLetterChordCarriesCommandAndIsLeftForTheMenus() {
        for command in MacMenuCommand.allCases where command.key.character.isLetter {
            XCTAssertTrue(command.modifiers.contains(.command), "\(command)")
            XCTAssertNil(KeyAction.forKey(usage: .keyboardErrorUndefined,
                                          characters: String(command.key.character),
                                          modifiers: [.command], octave: 5),
                         "The editor would swallow \(command)")
        }
    }

    /// The chords the Mac's own menus keep: Close, Quit, Hide, Minimize and
    /// Settings. ⌘X, ⌘C, ⌘V and ⌘A are the Edit menu's, which this app
    /// replaces with its own Cut, Copy, Paste and Select All (and those
    /// hand the chord to a text field being typed into).
    func testNoChordTakesOneTheSystemMenusKeep() {
        let system: Set<String> = ["w", "q", "h", "m", ","]
        for command in MacMenuCommand.allCases where command.modifiers == .command {
            XCTAssertFalse(system.contains(String(command.key.character)), "\(command)")
        }
        let edit: [MacMenuCommand: Character] = [.cut: "x", .copy: "c", .paste: "v", .selectAll: "a"]
        for command in MacMenuCommand.allCases where command.modifiers == .command
            && ["x", "c", "v", "a"].contains(command.key.character) {
            XCTAssertEqual(edit[command], command.key.character, "\(command) takes an Edit chord")
        }
    }

    /// Play/Stop shows Space, which is the key the editor already reads for
    /// it, unmodified.
    func testPlayStopIsTheBareSpaceTheEditorAlreadyReads() {
        XCTAssertEqual(MacMenuCommand.playStop.key, .space)
        XCTAssertEqual(MacMenuCommand.playStop.modifiers, [])
        XCTAssertEqual(KeyAction.forKey(usage: .keyboardSpacebar, characters: " ",
                                        modifiers: [], octave: 5), .togglePlay)
    }

    func testTheFileChordsAreTheMacOnes() {
        XCTAssertEqual(chord(.open), chord(of: "o", .command))
        XCTAssertEqual(chord(.newSong), chord(of: "n", .command))
        XCTAssertEqual(chord(.exportSong), chord(of: "s", [.command, .shift]))
        XCTAssertEqual(chord(.undo), chord(of: "z", .command))
        XCTAssertEqual(chord(.redo), chord(of: "z", [.command, .shift]))
    }

    private func chord(of key: Character, _ modifiers: EventModifiers) -> String {
        "\(modifiers.rawValue)-\(key)"
    }

    // MARK: Enabled

    private var idle: MacMenuState {
        MacMenuState(hasEditor: true, canChangeSong: true, anyPresented: false,
                     canUndo: true, canRedo: true, textEditing: false)
    }

    func testEverythingIsEnabledInAnIdleEditor() {
        for command in MacMenuCommand.allCases {
            XCTAssertTrue(idle.isEnabled(command), "\(command)")
        }
    }

    func testNothingIsEnabledWithNoEditor() {
        var state = idle
        state.hasEditor = false
        for command in MacMenuCommand.allCases {
            XCTAssertFalse(state.isEnabled(command), "\(command)")
        }
    }

    /// Undo and Redo follow the song's history.
    func testUndoAndRedoFollowTheHistory() {
        var state = idle
        state.canUndo = false
        XCTAssertFalse(state.isEnabled(.undo))
        XCTAssertTrue(state.isEnabled(.redo))
        state.canRedo = false
        XCTAssertFalse(state.isEnabled(.redo))
    }

    /// While a text field is being typed into, Undo is the field's own,
    /// whatever the song's history says, and it goes to the field.
    func testWhileTypingUndoBelongsToTheTextField() {
        var state = idle
        state.canUndo = false
        state.canRedo = false
        state.textEditing = true
        XCTAssertTrue(state.isEnabled(.undo))
        XCTAssertTrue(state.isEnabled(.redo))
        XCTAssertEqual(state.undoTarget, .textField)
        XCTAssertEqual(idle.undoTarget, .song)
    }

    /// A dialog holding state about the song dims every command that would
    /// change the song, as on iOS.
    func testADialogAboutTheSongDimsTheSongChangingCommands() {
        var state = idle
        state.canChangeSong = false
        for command in [MacMenuCommand.newSong, .open, .duplicateSong, .exportSong,
                        .newPattern, .clearPattern, .undo, .redo] {
            XCTAssertFalse(state.isEnabled(command), "\(command)")
        }
    }

    /// Anything up over the editor dims the commands that open a screen or
    /// drive playback: iOS ignores a second presentation, and Space behind a
    /// sheet does nothing there either.
    func testAnythingPresentedDimsTheScreensAndPlayback() {
        var state = idle
        state.anyPresented = true
        for command in [MacMenuCommand.exportMedia, .arrangement, .help,
                        .playStop, .patternMode, .songMode] {
            XCTAssertFalse(state.isEnabled(command), "\(command)")
        }
        XCTAssertTrue(state.isEnabled(.newSong), "The library and export survive a song change")
    }

    // MARK: Songs sidebar

    /// View > Show Songs is the Mac's sidebar chord, ⌃⌘S, as in Finder,
    /// Mail and Notes; the File menu's ⇧⌘O sheet is gone rather than kept
    /// as a second way in.
    func testSongsIsTheSidebarChord() {
        XCTAssertEqual(MacMenuCommand.songs.key, "s")
        XCTAssertEqual(MacMenuCommand.songs.modifiers, [.control, .command])
        XCTAssertFalse(MacMenuCommand.allCases.contains {
            $0.key == "o" && $0.modifiers == [.command, .shift]
        }, "⇧⌘O no longer opens anything")
    }

    /// The row says what choosing it will do.
    func testSongsTitleFollowsTheSidebar() {
        XCTAssertEqual(MacMenuCommand.songsTitle(sidebarVisible: false), "Show Songs")
        XCTAssertEqual(MacMenuCommand.songsTitle(sidebarVisible: true), "Hide Songs")
        XCTAssertEqual(MacMenuCommand.songs.title, "Show Songs")
    }

    /// Showing or hiding the sidebar neither presents anything nor changes
    /// the song, so nothing over the editor dims it.
    func testTheSongsSidebarToggleIsNeverDimmedByAPresentation() {
        var state = idle
        state.anyPresented = true
        state.canChangeSong = false
        XCTAssertTrue(state.isEnabled(.songs))
        state.hasEditor = false
        XCTAssertFalse(state.isEnabled(.songs))
    }

    // MARK: Cut, Copy, Paste, Select All

    func testTheEditChordsAreTheMacOnes() {
        XCTAssertEqual(chord(.cut), chord(of: "x", .command))
        XCTAssertEqual(chord(.copy), chord(of: "c", .command))
        XCTAssertEqual(chord(.paste), chord(of: "v", .command))
        XCTAssertEqual(chord(.selectAll), chord(of: "a", .command))
        XCTAssertEqual(MacMenuCommand.cut.title, "Cut")
        XCTAssertEqual(MacMenuCommand.selectAll.title, "Select All")
    }

    /// Each Edit row is the grid's `CellEditCommand` of the same name.
    func testTheEditRowsAreTheGridsCellCommands() {
        XCTAssertEqual(MacMenuCommand.cut.cellEdit, .cut)
        XCTAssertEqual(MacMenuCommand.copy.cellEdit, .copy)
        XCTAssertEqual(MacMenuCommand.paste.cellEdit, .paste)
        XCTAssertEqual(MacMenuCommand.selectAll.cellEdit, .selectAll)
        XCTAssertNil(MacMenuCommand.undo.cellEdit)
    }

    /// While a field is being typed into the four rows are the field's, and
    /// enabled whatever the grid could do; otherwise they go to the grid.
    func testWhileTypingTheEditRowsBelongToTheTextField() {
        var state = idle
        state.hasTracks = false
        state.canPaste = false
        state.textEditing = true
        for command in [MacMenuCommand.cut, .copy, .paste, .selectAll] {
            XCTAssertTrue(state.isEnabled(command), "\(command)")
        }
        XCTAssertEqual(state.editTarget, .textField)
        XCTAssertEqual(idle.editTarget, .grid)
    }

    /// The grid's rows: a song with no tracks has no cells, and Paste needs
    /// cells on the pasteboard.
    func testTheGridsEditRowsFollowTheCells() {
        var state = idle
        state.canPaste = false
        XCTAssertTrue(state.isEnabled(.copy))
        XCTAssertFalse(state.isEnabled(.paste))
        state.hasTracks = false
        for command in [MacMenuCommand.cut, .copy, .selectAll, .transposeUp] {
            XCTAssertFalse(state.isEnabled(command), "\(command)")
        }
    }

    /// Cut and Paste change the song, so a dialog about it dims them; Copy
    /// and Select All don't. Anything up over the editor dims all four.
    func testCutAndPasteWaitForADialogCopyDoesnt() {
        var state = idle
        state.canChangeSong = false
        XCTAssertFalse(state.isEnabled(.cut))
        XCTAssertFalse(state.isEnabled(.paste))
        XCTAssertTrue(state.isEnabled(.copy))
        XCTAssertTrue(state.isEnabled(.selectAll))
        state = idle
        state.anyPresented = true
        for command in [MacMenuCommand.cut, .copy, .paste, .selectAll] {
            XCTAssertFalse(state.isEnabled(command), "\(command)")
        }
    }

    // MARK: Pattern > Transpose

    /// The editor's own ⌥↑ / ⌥↓ (a semitone) and ⇧⌥↑ / ⇧⌥↓ (an octave): the
    /// menu shows the keys `KeyAction` already reads, and moves by the same
    /// amount.
    func testTransposeShowsTheEditorsArrowChords() {
        let cases: [(MacMenuCommand, KeyEquivalent, EventModifiers, Int)] = [
            (.transposeUp, .upArrow, .option, 1),
            (.transposeDown, .downArrow, .option, -1),
            (.octaveUp, .upArrow, [.option, .shift], 12),
            (.octaveDown, .downArrow, [.option, .shift], -12),
        ]
        for (command, key, modifiers, semitones) in cases {
            XCTAssertEqual(command.key, key, "\(command)")
            XCTAssertEqual(command.modifiers, modifiers, "\(command)")
            XCTAssertEqual(command.semitones, semitones, "\(command)")
            let usage: KeyUsage = key == .upArrow ? .keyboardUpArrow : .keyboardDownArrow
            var keyModifiers: KeyModifiers = .alternate
            if modifiers.contains(.shift) { keyModifiers.insert(.shift) }
            XCTAssertEqual(KeyAction.forKey(usage: usage, characters: "", modifiers: keyModifiers, octave: 5),
                           .transpose(semitones), "\(command)")
        }
        XCTAssertEqual(MacMenuCommand.transposeUp.title, "Up a Semitone")
        XCTAssertEqual(MacMenuCommand.octaveDown.title, "Down an Octave")
    }

    /// Option-arrows move the caret in a text field, so transposing waits
    /// while one is being typed into, as it waits for a dialog about the song.
    func testTransposeIsOffWhileTypingOrInADialog() {
        var state = idle
        state.textEditing = true
        XCTAssertFalse(state.isEnabled(.transposeUp))
        state = idle
        state.canChangeSong = false
        XCTAssertFalse(state.isEnabled(.octaveDown))
    }

    // MARK: Playback > Cycle Record Mode

    func testCycleRecordModeIsShiftCommandR() {
        XCTAssertEqual(chord(.cycleRecordMode), chord(of: "r", [.command, .shift]))
        XCTAssertEqual(MacMenuCommand.cycleRecordMode.title, "Cycle Record Mode")
        var state = idle
        state.anyPresented = true
        XCTAssertFalse(state.isEnabled(.cycleRecordMode))
    }
}
