import SwiftUI
import XCTest
@testable import Chiptune

/// The hover tooltips on the editor's icon and abbreviation controls. A
/// tooltip that names a shortcut has to name the one the menu or the editor
/// actually answers, so each chord is checked against `MacMenuCommand` and
/// each bare key against `KeyAction`.
final class ControlHelpTests: XCTestCase {

    /// Spelled out here, independently of `ControlHelp.chord`, the way the
    /// Mac's menus draw a chord: Control, Option, Shift, Command, then the key.
    private func expectedChord(_ command: MacMenuCommand) -> String {
        var text = ""
        if command.modifiers.contains(.control) { text += "⌃" }
        if command.modifiers.contains(.option) { text += "⌥" }
        if command.modifiers.contains(.shift) { text += "⇧" }
        if command.modifiers.contains(.command) { text += "⌘" }
        switch command.key {
        case .space: text += "Space"
        case .delete: text += "⌫"
        case .upArrow: text += "↑"
        case .downArrow: text += "↓"
        default: text += String(command.key.character).uppercased()
        }
        return text
    }

    func testEveryMenuChordIsSpelledTheMacWay() {
        XCTAssertEqual(ControlHelp.chord(.undo), "⌘Z")
        XCTAssertEqual(ControlHelp.chord(.redo), "⇧⌘Z")
        XCTAssertEqual(ControlHelp.chord(.playStop), "Space")
        XCTAssertEqual(ControlHelp.chord(.transposeUp), "⌥↑")
        XCTAssertEqual(ControlHelp.chord(.octaveDown), "⌥⇧↓")
        for command in MacMenuCommand.allCases {
            XCTAssertEqual(ControlHelp.chord(command), expectedChord(command), "\(command)")
        }
    }

    /// Every tooltip that carries a menu chord ends with that command's
    /// chord in parentheses, and nothing else in it looks like one.
    func testEveryMenuShortcutMatchesTheMenu() {
        for control in ControlHelp.Control.allCases {
            let text = ControlHelp.text(control, shortcuts: true)
            if let command = control.menuCommand {
                XCTAssertTrue(text.hasSuffix(" (\(expectedChord(command)))"),
                              "\(control): \(text) should end with \(expectedChord(command))")
            }
        }
    }

    func testTheChordsAreTheOnesTheControlsDo() {
        XCTAssertEqual(ControlHelp.Control.undo.menuCommand, .undo)
        XCTAssertEqual(ControlHelp.Control.redo.menuCommand, .redo)
        XCTAssertEqual(ControlHelp.Control.songs.menuCommand, .songs)
        XCTAssertEqual(ControlHelp.Control.hideSongs.menuCommand, .songs)
        XCTAssertEqual(ControlHelp.Control.play.menuCommand, .playStop)
        XCTAssertEqual(ControlHelp.Control.stop.menuCommand, .playStop)
        XCTAssertEqual(ControlHelp.Control.patternMode.menuCommand, .patternMode)
        XCTAssertEqual(ControlHelp.Control.songMode.menuCommand, .songMode)
        XCTAssertEqual(ControlHelp.Control.arrangement.menuCommand, .arrangement)
        XCTAssertEqual(ControlHelp.Control.newPattern.menuCommand, .newPattern)
    }

    /// The bare keys a tooltip names are the editor's own: pressing the key
    /// it shows does what the control does.
    func testEveryEditorKeyDoesWhatTheControlDoes() {
        let expected: [ControlHelp.Control: KeyAction] = [
            .octaveDown: .octave(-1),
            .octaveUp: .octave(1),
            .restArm: .toggleNoteOff,
            .restDisarm: .toggleNoteOff,
        ]
        for control in ControlHelp.Control.allCases {
            guard let key = control.editorKey else {
                XCTAssertNil(expected[control], "\(control) should name its key")
                continue
            }
            let usage: KeyUsage = key == "\\" ? .keyboardBackslash : .keyboardErrorUndefined
            XCTAssertEqual(KeyAction.forKey(usage: usage, characters: String(key),
                                            modifiers: [], octave: 5),
                           expected[control], "\(control)")
            XCTAssertTrue(ControlHelp.text(control, shortcuts: true)
                .hasSuffix(" (\(String(key).uppercased()))"), "\(control)")
        }
    }

    /// The songs button shows or hides the Mac's sidebar, and says which.
    func testTheSongsButtonSaysWhetherItShowsOrHides() {
        XCTAssertEqual(ControlHelp.text(.songs, shortcuts: true), "Show your songs (⌃⌘S)")
        XCTAssertEqual(ControlHelp.text(.hideSongs, shortcuts: true), "Hide your songs (⌃⌘S)")
        XCTAssertEqual(ControlHelp.songs(sidebarVisible: false), .songs)
        XCTAssertEqual(ControlHelp.songs(sidebarVisible: true), .hideSongs)
    }

    /// iOS gets no Mac chords: without shortcuts, nothing in parentheses.
    func testWithoutShortcutsThereAreNoChords() {
        for control in ControlHelp.Control.allCases {
            let text = ControlHelp.text(control, shortcuts: false)
            XCTAssertFalse(text.contains("("), "\(control): \(text)")
            XCTAssertFalse(text.contains("⌘"), "\(control): \(text)")
        }
    }

    /// Short, sentence-style, and no trailing period, the way Mac tooltips
    /// read.
    func testEveryTooltipIsShortAndSentenceStyle() {
        var all = ControlHelp.Control.allCases.map { ControlHelp.text($0, shortcuts: true) }
        all += [ControlHelp.mute("Pulse 1", muted: false), ControlHelp.mute("Pulse 1", muted: true),
                ControlHelp.track("Pulse 1")]
        for text in all {
            XCTAssertFalse(text.isEmpty)
            XCTAssertLessThanOrEqual(text.count, 50, text)
            XCTAssertFalse(text.hasSuffix("."), text)
            XCTAssertTrue(text.first?.isUppercase == true || text.first?.isNumber == true, text)
            XCTAssertFalse(text.contains("—"), text)
        }
    }

    func testMuteSaysWhatAClickWillDo() {
        XCTAssertEqual(ControlHelp.mute("Triangle", muted: false), "Mute Triangle")
        XCTAssertEqual(ControlHelp.mute("Triangle", muted: true), "Unmute Triangle")
    }

    #if os(macOS)
    func testTheWindowTitleIsTheSongName() {
        XCTAssertEqual(MacWindowTitle.title(songName: "Crystal Cavern"), "Crystal Cavern")
        XCTAssertEqual(MacWindowTitle.title(songName: "  Bonewake "), "Bonewake")
    }

    func testTheWindowTitleFallsBackToTheAppName() {
        XCTAssertEqual(MacWindowTitle.title(songName: nil), "Chiptune")
        XCTAssertEqual(MacWindowTitle.title(songName: ""), "Chiptune")
        XCTAssertEqual(MacWindowTitle.title(songName: "   "), "Chiptune")
    }
    #endif
}
