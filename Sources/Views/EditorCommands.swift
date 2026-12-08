import SwiftUI

/// The app's Command-key chords, in one list.
///
/// Each chord has exactly one home. A `.keyboardShortcut` on a `Menu` row
/// doesn't fire app-wide on iOS, and a chord registered both here and on a
/// visible button appears twice in the Cmd-hold overlay — so the `…` menu rows
/// and the title-bar buttons deliberately carry no modifiers, and this enum is
/// the only place a chord is written down. The tests read it to check that no
/// two actions collide and that nothing lands on a bare note-row letter.
enum EditorShortcut: CaseIterable {
    case undo
    case redo
    case newSong
    case songs
    case duplicateSong
    case export
    case shareSong
    case newPattern
    case arrangement
    case clearPattern

    var key: KeyEquivalent {
        switch self {
        case .undo, .redo: return "z"
        case .newSong, .newPattern: return "n"
        case .songs: return "o"
        case .duplicateSong: return "d"
        case .export: return "e"
        case .shareSong: return "s"
        case .arrangement: return "a"
        case .clearPattern: return .delete
        }
    }

    /// Command on every one of them: the note row owns A through K
    /// unmodified, and Command is also what tells `KeyAction.forKey` to pass
    /// the press on up the responder chain instead of typing it into the
    /// pattern.
    var modifiers: EventModifiers {
        switch self {
        case .undo, .newSong, .songs, .duplicateSong, .export, .clearPattern:
            return .command
        // Cmd+Shift+A can't be exercised in the Simulator: the Simulator app
        // itself owns it (Features > Toggle Appearance) and swallows it before
        // iPadOS sees it, as it does Cmd+R, Cmd+S, Cmd+W, Cmd+L, Cmd+K and
        // Cmd+1–4. It isn't a system chord on iPadOS, so it's the right one on
        // a device; Cmd+Shift+N, registered identically here, is the proof the
        // path works.
        case .redo, .shareSong, .newPattern, .arrangement:
            return [.command, .shift]
        }
    }

    /// What the Cmd-hold overlay shows. Named after the action rather than the
    /// screen it opens, so the overlay reads as a list of things you can do.
    var title: String {
        switch self {
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .newSong: return "New Song"
        case .songs: return "Songs"
        case .duplicateSong: return "Duplicate Song"
        case .export: return "Export…"
        case .shareSong: return "Share Song File"
        case .newPattern: return "New Pattern"
        case .arrangement: return "Arrangement"
        case .clearPattern: return "Clear Pattern"
        }
    }
}

/// Whether a command may open a screen right now.
///
/// Commands keep firing while a sheet is up — unlike the grid's key catcher,
/// which resigns first responder for the duration. iOS answers a request to
/// present a second thing with silence, so Cmd+E behind the Arrangement sheet
/// would set `showingExport` and leave it set, and the export sheet would then
/// appear unbidden the next time something else dismissed. Pure so the rule is
/// testable without a window.
enum EditorPresentation {
    static func canOpen(anyPresented: Bool) -> Bool { !anyPresented }

    /// Whether a chord may change the song (undo, redo, new, duplicate, add
    /// pattern, share). Narrower than `canOpen`: the Songs, Arrangement and
    /// Export screens are built to survive the song changing under them, so
    /// Cmd+N there stays a feature. A pattern dialog, the tempo alert or a
    /// track's sound sheet holds an index or a number read from the song as
    /// it was, and acts on whatever song is current when confirmed.
    static func canChangeSong(songBoundPresented: Bool) -> Bool { !songBoundPresented }

    /// Whether a chord's menu row shows as enabled. The same two conditions the
    /// action itself guards on, so a chord that would do nothing is dimmed in
    /// the Cmd-hold overlay instead of looking pressable.
    static func commandEnabled(hasEditor: Bool, canChangeSong: Bool) -> Bool {
        hasEditor && canChangeSong
    }

    /// The same, read off the scene value's snapshot rather than the live
    /// check, so the row's state changes exactly when the value does.
    static func commandEnabled(editor: EditorActions?) -> Bool {
        commandEnabled(hasEditor: editor != nil, canChangeSong: editor?.canChangeSong ?? false)
    }
}

extension View {
    /// Mirrors a presentation flag into the studio's shared presenter set.
    /// Observes only: the flag's own binding is untouched, so no alert or
    /// sheet is re-bound to anything the view beneath it presents.
    func reportsPresentation(_ surface: SongBoundPresenters.Surface,
                             isPresented: Bool, studio: Studio) -> some View {
        onChange(of: isPresented, initial: true) { _, now in
            studio.songBoundPresenters.set(surface, presented: now)
        }
        .onDisappear {
            studio.songBoundPresenters.set(surface, presented: false)
        }
    }
}

/// What the commands act on: the studio plus the bits of editor state that
/// only `ContentView` holds.
///
/// Published as a *scene* value rather than a focused one because this editor
/// never gives SwiftUI focus to anything — nothing in the grid or the chrome
/// is a focusable control — and a plain focused value would be nil forever.
/// Equatable on the studio's identity and the `canChangeSong` snapshot. The
/// closures can't be compared, and a rebuilt set of them over the same studio
/// is the same editor. The snapshot has to count: the commands only re-read
/// this value when it compares unequal, so without it a row dimmed while a
/// dialog was up could stay dimmed after it closed, and a dimmed row's chord
/// doesn't fire.
struct EditorActions: Equatable {
    let studio: Studio
    let endRenaming: () -> Void
    let openSongs: () -> Void
    let openArrangement: () -> Void
    let openExport: () -> Void
    let confirmClearPattern: () -> Void
    /// False while a dialog, alert or sheet holds state about this song, as of
    /// when this value was built. What the menu rows dim from.
    let canChangeSong: Bool
    /// The same, read at the moment it's called. What the actions guard on.
    let canChangeSongNow: () -> Bool

    static func == (lhs: EditorActions, rhs: EditorActions) -> Bool {
        lhs.studio === rhs.studio && lhs.canChangeSong == rhs.canChangeSong
    }
}

private struct EditorActionsKey: FocusedValueKey {
    typealias Value = EditorActions
}

extension FocusedValues {
    var editor: EditorActions? {
        get { self[EditorActionsKey.self] }
        set { self[EditorActionsKey.self] = newValue }
    }
}

/// The app-wide chords. Attached to the `WindowGroup`, so they work with no
/// view focused and show up in the Cmd-hold overlay.
struct EditorCommands: Commands {
    @FocusedValue(\.editor) private var editor

    var body: some Commands {
        // The app has its own `UndoHistory`, not an `UndoManager`, so the
        // system's undo group has nothing to drive and has to be replaced.
        // Accepted side effect: Cmd+Z inside the song-name field runs the
        // app's undo, which is what the title bar's undo button does too.
        CommandGroup(replacing: .undoRedo) {
            button(.undo) { $0.studio.undo() }
            button(.redo) { $0.studio.redo() }
        }
        CommandGroup(replacing: .newItem) {
            button(.newSong) { $0.studio.newSong() }
            button(.songs) { $0.openSongs() }
            button(.duplicateSong) { $0.studio.duplicateSong() }
        }
        CommandGroup(after: .importExport) {
            button(.export) { $0.openExport() }
            button(.shareSong) { $0.studio.share($0.studio.song) }
        }
        CommandMenu("Pattern") {
            button(.newPattern) { $0.studio.addPattern() }
            button(.arrangement) { $0.openArrangement() }
            button(.clearPattern) { $0.confirmClearPattern() }
        }
    }

    /// One command row. The optional is unwrapped inside the action rather
    /// than around the row: a `CommandsBuilder` has no `if let`, and
    /// `Commands.body` isn't guaranteed to re-evaluate when an `@Observable`
    /// changes. So `.disabled` reads the snapshot carried in the scene value,
    /// which changes whenever a dialog opens or closes, and never anything
    /// live. It only keeps the overlay from showing a blocked chord as live;
    /// the guard in the action, which does read live, is what keeps it safe.
    private func button(_ shortcut: EditorShortcut,
                        action: @escaping (EditorActions) -> Void) -> some View {
        Button(shortcut.title) {
            guard let editor, editor.canChangeSongNow() else { return }
            // Same as every button in the chrome: commit whatever is in the
            // song-name field first, so the action lands on the state the user
            // can see rather than on one still being typed.
            editor.endRenaming()
            action(editor)
        }
        .keyboardShortcut(shortcut.key, modifiers: shortcut.modifiers)
        .disabled(!EditorPresentation.commandEnabled(editor: editor))
    }
}

/// The keys that work without a modifier, listed for the `…` menu.
///
/// The Cmd-hold overlay can only show chords, so the half of the keyboard that
/// matters most while writing a part — space, the arrows, the note row — is
/// invisible there. This is that half, written out.
enum UnmodifiedKeyHelp {
    struct Row: Identifiable {
        let id = UUID()
        let keys: String
        let action: String
    }

    static let rows: [Row] = [
        Row(keys: "Space", action: "Play or stop"),
        Row(keys: "← → ↑ ↓", action: "Move the cursor"),
        Row(keys: "A W S E D F T G Y H U J K", action: "Type a note, C upwards"),
        Row(keys: "Z / X", action: "Octave down or up"),
        Row(keys: "Return", action: "Type the selected note"),
        Row(keys: "\\", action: "Arm or disarm a rest"),
        Row(keys: "Delete", action: "Clear the step"),
        // Not unmodified, but the Cmd-hold overlay can't show these either:
        // Shift and Option aren't Command chords, and Cut, Copy and Paste come
        // from the system's Edit menu rather than from EditorShortcut.
        Row(keys: "Shift + arrows", action: "Select steps"),
        Row(keys: "Option + ↑ ↓", action: "Move the notes up or down a semitone"),
        Row(keys: "Option + Shift + ↑ ↓", action: "Move the notes up or down an octave"),
        Row(keys: "⌘X ⌘C ⌘V", action: "Cut, copy or paste the steps"),
    ]
}

/// The list above, as a popover on iPad and a sheet on a phone.
struct KeyboardHelpView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("KEYBOARD")
                .chipFont(11, weight: .bold)
                .foregroundStyle(Theme.dim)
                .tracking(2)

            ForEach(UnmodifiedKeyHelp.rows) { row in
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.keys)
                        .chipFont(13, weight: .bold)
                        .foregroundStyle(Theme.text)
                    Text(row.action)
                        .chipFont(12)
                        .foregroundStyle(Theme.dim)
                }
                .accessibilityElement(children: .combine)
            }

            Text("Hold Command for the rest.")
                .chipFont(12)
                .foregroundStyle(Theme.dim)
        }
        .padding(20)
        // The ideal width is what the popover sizes itself from; the maximum
        // is what lets the phone's sheet fill the screen instead.
        .frame(idealWidth: 320, maxWidth: .infinity, alignment: .leading)
        .background(Theme.background)
        .presentationCompactAdaptation(.sheet)
        .preferredColorScheme(.dark)
    }
}

/// What a song-bound dialog (pattern clear, delete or rename, the tempo alert)
/// does when the open song is replaced from outside, as an imported file is.
/// The dialog asked about the old song's pattern or tempo; confirming it
/// would act on the new one, so it closes without acting.
enum SongChangeDismissal {
    static func keep<T>(_ pending: T?, previousSongID: UUID, currentSongID: UUID) -> T? {
        previousSongID == currentSongID ? pending : nil
    }

    static func keep(_ presented: Bool, previousSongID: UUID, currentSongID: UUID) -> Bool {
        previousSongID == currentSongID ? presented : false
    }
}
