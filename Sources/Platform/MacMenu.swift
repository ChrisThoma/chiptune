import SwiftUI

/// The Mac menu bar's commands, in one list: the chord, the title, and (in
/// `MacMenuState`) when each is enabled. iOS keeps `EditorShortcut`; the Mac
/// moves a few chords to where a Mac user looks for them (⌘O opens a file,
/// ⌘⇧S saves a copy), so it has a list of its own. Pure, so the chords and
/// the enabled rules are tested without a menu bar.
enum MacMenuCommand: CaseIterable {
    // File
    case newSong, open, duplicateSong, exportSong, exportMedia
    // Edit
    case undo, redo
    case cut, copy, paste, selectAll
    // Pattern
    case newPattern, arrangement, clearPattern
    // Pattern > Transpose
    case transposeUp, transposeDown, octaveUp, octaveDown
    // Playback
    case playStop, patternMode, songMode, cycleRecordMode
    // View: shows or hides the songs sidebar.
    case songs
    // Help
    case help

    var key: KeyEquivalent {
        switch self {
        case .newSong, .newPattern: return "n"
        case .open: return "o"
        case .duplicateSong: return "d"
        case .exportSong, .songs: return "s"
        case .exportMedia: return "e"
        case .undo, .redo: return "z"
        case .cut: return "x"
        case .copy: return "c"
        case .paste: return "v"
        case .selectAll: return "a"
        case .transposeUp, .octaveUp: return .upArrow
        case .transposeDown, .octaveDown: return .downArrow
        case .cycleRecordMode: return "r"
        case .arrangement: return "a"
        case .clearPattern: return .delete
        case .playStop: return .space
        case .patternMode: return "1"
        case .songMode: return "2"
        case .help: return "?"
        }
    }

    /// Command on every letter, for the same reason as `EditorShortcut`: the
    /// note row owns them unmodified. Play/Stop is the bare Space the editor
    /// already reads; the menu only shows it.
    var modifiers: EventModifiers {
        switch self {
        case .newSong, .open, .duplicateSong, .exportMedia, .undo, .clearPattern,
             .patternMode, .songMode, .help, .cut, .copy, .paste, .selectAll:
            return .command
        case .exportSong, .redo, .newPattern, .arrangement, .cycleRecordMode:
            return [.command, .shift]
        // The keys the editor already reads (`KeyAction.transpose`).
        case .transposeUp, .transposeDown:
            return .option
        case .octaveUp, .octaveDown:
            return [.option, .shift]
        // The Mac's sidebar chord (Finder, Mail, Notes).
        case .songs:
            return [.control, .command]
        case .playStop:
            return []
        }
    }

    var title: String {
        switch self {
        case .newSong: return "New Song"
        case .open: return "Open…"
        case .songs: return Self.songsTitle(sidebarVisible: false)
        case .duplicateSong: return "Duplicate Song"
        case .exportSong: return "Export Song…"
        case .exportMedia: return "Export Audio or Video…"
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .cut: return "Cut"
        case .copy: return "Copy"
        case .paste: return "Paste"
        case .selectAll: return "Select All"
        case .transposeUp: return "Up a Semitone"
        case .transposeDown: return "Down a Semitone"
        case .octaveUp: return "Up an Octave"
        case .octaveDown: return "Down an Octave"
        case .cycleRecordMode: return "Cycle Record Mode"
        case .newPattern: return "New Pattern"
        case .arrangement: return "Arrangement…"
        case .clearPattern: return "Clear Pattern…"
        case .playStop: return "Play/Stop"
        case .patternMode: return "Loop Pattern (PATT)"
        case .songMode: return "Play Song (SONG)"
        case .help: return "Chiptune Help"
        }
    }

    /// The grid command an Edit row runs while no text field is being typed
    /// into.
    var cellEdit: CellEditCommand? {
        switch self {
        case .cut: return .cut
        case .copy: return .copy
        case .paste: return .paste
        case .selectAll: return .selectAll
        default: return nil
        }
    }

    /// How far a Transpose row moves the selection, or nil for other rows.
    var semitones: Int? {
        switch self {
        case .transposeUp: return 1
        case .transposeDown: return -1
        case .octaveUp: return 12
        case .octaveDown: return -12
        default: return nil
        }
    }

    /// View > Show Songs or Hide Songs: what choosing the row will do.
    static func songsTitle(sidebarVisible: Bool) -> String {
        sidebarVisible ? "Hide Songs" : "Show Songs"
    }
}

/// What the menus are enabled from: a snapshot the editor publishes each
/// time any of it changes (see `MacEditorActions`).
struct MacMenuState: Equatable {
    var hasEditor: Bool
    /// False while a dialog, alert or sheet holds state about this song.
    var canChangeSong: Bool
    /// Anything is up over the editor: a sheet, popover or alert.
    var anyPresented: Bool
    var canUndo: Bool
    var canRedo: Bool
    /// A text field is being typed into.
    var textEditing: Bool
    /// The song has a track, so the grid has cells to select and edit.
    var hasTracks = true
    /// The pasteboard may hold copied cells (`Studio.canPaste`).
    var canPaste = true

    /// Where ⌘Z goes. While a field is being typed into it is the field's
    /// undo, so a slip doesn't undo the last note behind the name being
    /// typed; otherwise the song's.
    enum UndoTarget: Equatable { case song, textField }
    var undoTarget: UndoTarget { textEditing ? .textField : .song }

    /// Where Cut, Copy, Paste and Select All go: the field being typed into,
    /// or the grid's cells.
    enum EditTarget: Equatable { case grid, textField }
    var editTarget: EditTarget { textEditing ? .textField : .grid }

    func isEnabled(_ command: MacMenuCommand) -> Bool {
        guard hasEditor else { return false }
        switch command {
        case .undo: return textEditing || (canChangeSong && canUndo)
        case .redo: return textEditing || (canChangeSong && canRedo)
        // A field's own Edit commands; otherwise the grid's, which need a
        // track. Cut and Paste change the song, Copy and Select All don't.
        case .cut, .paste:
            if textEditing { return true }
            guard !anyPresented, canChangeSong, hasTracks else { return false }
            return command == .cut || canPaste
        case .copy, .selectAll:
            return textEditing || (!anyPresented && hasTracks)
        // Option-arrows move a field's caret, so these wait for the typing
        // to end, as for a dialog about the song.
        case .transposeUp, .transposeDown, .octaveUp, .octaveDown:
            return !textEditing && !anyPresented && canChangeSong && hasTracks
        // The library and the export panel are built to survive the song
        // changing under them, as on iOS.
        case .newSong, .open, .duplicateSong, .exportSong, .newPattern, .clearPattern:
            return canChangeSong
        // The sidebar neither presents anything nor changes the song.
        case .songs:
            return true
        // A second presentation is ignored, and Space behind a sheet does
        // nothing on iOS.
        case .exportMedia, .arrangement, .help, .playStop, .patternMode, .songMode, .cycleRecordMode:
            return !anyPresented
        }
    }
}
