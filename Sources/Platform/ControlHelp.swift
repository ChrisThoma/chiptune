import SwiftUI

/// The hover tooltips for the editor's icon and abbreviation controls: the
/// chevrons, the speaker, PATT, ARR and the rest, which a Mac user points at
/// and can't read. Pure, so `ControlHelpTests` can hold every chord a tooltip
/// names to the menu (`MacMenuCommand`) or the editor key (`NoteKeys`,
/// `KeyAction`) that actually answers it.
///
/// Mac only: `chipHelp` shows nothing on iOS, where `.help` would also stand
/// in for the VoiceOver hints these controls already have.
enum ControlHelp {
    enum Control: CaseIterable {
        case songs, hideSongs, undo, redo, songMenu
        case play, stop, patternMode, songMode, arrangement
        case recordOff, recordStep, recordLive
        case newPattern, stepsDown, stepsUp
        case tempoDown, tempoUp, tempoValue
        case addTrack, moveLeft, moveRight, soundHelp
        case octaveDown, octaveUp, key, restArm, restDisarm

        /// The menu command that does the same thing, whose chord the
        /// tooltip shows.
        var menuCommand: MacMenuCommand? {
            switch self {
            case .songs, .hideSongs: return .songs
            case .undo: return .undo
            case .redo: return .redo
            case .play, .stop: return .playStop
            case .patternMode: return .patternMode
            case .songMode: return .songMode
            case .arrangement: return .arrangement
            case .newPattern: return .newPattern
            case .recordOff, .recordStep, .recordLive: return .cycleRecordMode
            default: return nil
            }
        }

        /// The unmodified key the editor reads for the same thing.
        var editorKey: Character? {
            switch self {
            case .octaveDown: return NoteKeys.octaveDown
            case .octaveUp: return NoteKeys.octaveUp
            case .restArm, .restDisarm: return "\\"
            default: return nil
            }
        }

        fileprivate var words: String {
            switch self {
            case .songs: return "Show your songs"
            case .hideSongs: return "Hide your songs"
            case .undo: return "Undo"
            case .redo: return "Redo"
            case .songMenu: return "New song, import, export and more"
            case .play: return "Play"
            case .stop: return "Stop"
            case .patternMode: return "Loop this pattern"
            case .songMode: return "Play the whole song"
            case .arrangement: return "Set the order patterns play in"
            // What a click moves to: off, step, live, off.
            case .recordOff: return "Step record from a MIDI keyboard"
            case .recordStep: return "Live record while playing"
            case .recordLive: return "Stop recording"
            case .newPattern: return "New pattern"
            case .stepsDown: return "4 fewer steps"
            case .stepsUp: return "4 more steps"
            case .tempoDown: return "Slower by 4 BPM"
            case .tempoUp: return "Faster by 4 BPM"
            case .tempoValue: return "Type a tempo"
            case .addTrack: return "Add a track"
            case .moveLeft: return "Move left"
            case .moveRight: return "Move right"
            case .soundHelp: return "How the sound controls work"
            case .octaveDown: return "Octave down"
            case .octaveUp: return "Octave up"
            case .key: return "Pick a key to mark its notes on the piano"
            case .restArm: return "Write rests instead of notes"
            case .restDisarm: return "Back to writing notes"
            }
        }
    }

    /// The tooltip, with its shortcut where the Mac has one.
    static func text(_ control: Control) -> String {
        #if os(macOS)
        text(control, shortcuts: true)
        #else
        text(control, shortcuts: false)
        #endif
    }

    static func text(_ control: Control, shortcuts: Bool) -> String {
        guard shortcuts else { return control.words }
        if let command = control.menuCommand {
            return "\(control.words) (\(chord(command)))"
        }
        if let key = control.editorKey {
            return "\(control.words) (\(String(key).uppercased()))"
        }
        return control.words
    }

    /// The songs button's tooltip: on the Mac it shows or hides the
    /// sidebar, and says which.
    static func songs(sidebarVisible: Bool) -> Control {
        sidebarVisible ? .hideSongs : .songs
    }

    /// The record button's tooltip, for the mode it is in now.
    static func record(_ mode: RecordMode) -> Control {
        switch mode {
        case .off: return .recordOff
        case .step: return .recordStep
        case .live: return .recordLive
        }
    }

    /// Says what a click will do, as the menu would.
    static func mute(_ trackName: String, muted: Bool) -> String {
        "\(muted ? "Unmute" : "Mute") \(trackName)"
    }

    /// The header's name is often an abbreviation (PU1, TRI); the tooltip
    /// gives the full name and what a click does beside the docked sound
    /// controls.
    static func track(_ trackName: String) -> String {
        "Select \(trackName) and hear it"
    }

    /// A chord as the Mac's menus draw it: ⌃⌥⇧⌘, then the key.
    static func chord(_ command: MacMenuCommand) -> String {
        var text = ""
        let modifiers = command.modifiers
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        switch command.key {
        case .space: text += "Space"
        case .delete: text += "⌫"
        case .upArrow: text += "↑"
        case .downArrow: text += "↓"
        default: text += String(command.key.character).uppercased()
        }
        return text
    }
}

extension View {
    /// A hover tooltip on the Mac; nothing on iOS.
    func chipHelp(_ text: String) -> some View {
        #if os(macOS)
        help(text)
        #else
        self
        #endif
    }

    func chipHelp(_ control: ControlHelp.Control) -> some View {
        chipHelp(ControlHelp.text(control))
    }
}
