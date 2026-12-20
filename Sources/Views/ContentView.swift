import SwiftUI
import StoreKit
#if os(iOS)
import UIKit
#else
import AppKit
#endif
import GameController

/// Which screen `AppStore/shoot.sh` asked the app to open on launch.
///
/// App Store screenshots have to show that the app is more than one screen —
/// four framings of the grid is the "minimum functionality" impression
/// `AppStore/REVIEW-NOTES.md` warns about — and the screens worth showing are
/// two or three taps in. Driving those taps from outside is brittle, so the
/// shoot passes an argument instead and the app opens the sheet itself.
///
/// Launch arguments of the form `-key YES` land in `UserDefaults` for the
/// launch that passed them and nowhere else, so nothing here persists and no
/// ordinary launch sees any of it. The bare `-key` form does *not* work: the
/// value is required, or the argument is ignored and every shot silently comes
/// out as the grid.
enum ScreenshotMode: String, CaseIterable {
    // The raw values are the launch-argument keys shoot.sh passes; they are
    // its command-line interface and outlive any renaming of the cases.
    case arrangement = "shotArrangement"
    case instrument = "shotEditor"
    case library = "shotLibrary"
    case export = "shotExport"
    case playing = "shotPlaying"
    case pattern = "shotPatternB"
    case songPlaying = "shotSongPlaying"

    /// Debug builds only: every shoot (shoot.sh, the App Preview and Duo
    /// video takes) installs the Debug product, and a store build has no
    /// business opening on a staged screen because of a stray default.
    static var requested: ScreenshotMode? {
        allCases.first { flag($0.rawValue) }
    }

    /// One of the shoot's launch arguments (`-shotSelection YES` and the
    /// like), read only in Debug builds; always false in a Release build.
    static func flag(_ key: String) -> Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: key)
        #else
        false
        #endif
    }
}

enum SongLibraryPresentation {
    /// Opening a different song routes back to the editor. This also handles a
    /// document URL arriving while the library sheet is already presented.
    static func afterOpeningSong(isPresented: Bool,
                                 previousSongID: UUID,
                                 currentSongID: UUID) -> Bool {
        isPresented && previousSongID == currentSongID
    }
}

/// Every surface that edits or exports the open song. A different song
/// opening (an import by URL, say) must close all of them, or they would keep
/// editing and exporting a song the title bar no longer names.
struct PresentedSurfaces: Equatable {
    var songs = false
    var arrangement = false
    var export = false
    var instrumentEditor = false
    /// A finished export's share sheet, offering a file rendered from the
    /// song that was open.
    var exportShare = false
    /// The song file's share sheet (••• Share song file).
    var songFileShare = false

    func afterOpeningSong(previousSongID: UUID, currentSongID: UUID) -> PresentedSurfaces {
        previousSongID == currentSongID ? self : PresentedSurfaces()
    }
}

enum SongNameFieldAccessibility {
    static let label = "Song title"
}

enum KeyboardShortcutsMenuVisibility {
    /// The song menu's "Keyboard shortcuts" row means nothing on a phone that
    /// has never seen a keyboard, so it stays hidden until one has actually
    /// said something: connected right now (`keyboardConnected`, kept live
    /// from `GCKeyboard.coalesced` via the connect/disconnect notifications),
    /// or connected earlier this session and used, which
    /// `studio.hardwareKeyboardInUse` remembers even after it's unplugged.
    static func visible(keyboardConnected: Bool, hardwareKeyboardInUse: Bool) -> Bool {
        keyboardConnected || hardwareKeyboardInUse
    }
}

/// What became of a share sheet. Canceling and failing are both "not
/// completed", but kept distinct so a failure can still surface through
/// `shareError` without being conflated with a plain cancel.
enum ShareOutcome { case completed, canceled, failed }

/// When a Photos retry is spent. Open Settings arms it, and it fires on the
/// first `.active` after the scene has been through `.background`, which is
/// the trip to Settings and back. An `.active` with no background in between
/// (Settings never came up) leaves it waiting rather than putting the share
/// sheet up over whatever the user does next, and a new export, the export
/// ending or another song opening clears it.
struct PhotosRetryWatch: Equatable {
    private(set) var pending: PhotosRetry?
    private var leftForeground = false

    mutating func settingsOpened(for retry: PhotosRetry) {
        pending = retry
        leftForeground = false
    }

    /// The retry to offer now, if this phase is the return from Settings.
    mutating func phaseChanged(to phase: ScenePhase) -> PhotosRetry? {
        guard let retry = pending else { return nil }
        switch phase {
        case .background:
            leftForeground = true
            return nil
        case .active where leftForeground:
            clear()
            return retry
        default:
            return nil
        }
    }

    mutating func clear() {
        pending = nil
        leftForeground = false
    }
}

/// Getting from a finished render to the share sheet.
///
/// The export panel and the share sheet are presented by different hosts — the
/// panel hangs off the ••• menu as a popover, the share sheet off the editor
/// root — and UIKit will not present the second while the first is still going
/// away. So the render says what is owed and the panel's disappearance is what
/// pays it, rather than both flags flipping in one transaction.
enum ExportFlow {
    struct Step: Equatable {
        /// Take the export panel down; the render it was watching is done.
        var closeExport = false
        /// Raise the share sheet once that panel has actually gone.
        var shareWhenExportCloses = false
        /// Nothing to wait for: raise it now.
        var shareNow = false
        /// The export is over, so its options go back to the defaults and
        /// the next opening starts at WAV, 1x, Seamless loop.
        var endsFlow = false
    }

    /// Whether the share sheet comes up over the export panel, which then
    /// stays on screen until the sheet covers it. `UIActivityViewController`
    /// takes a couple of seconds to appear, and with the panel already gone
    /// those seconds showed only the editor. The Mac's save panel keeps the
    /// close-first hand-off.
    #if os(macOS)
    static let sharesOverPanel = false
    #else
    static let sharesOverPanel = true
    #endif

    static func afterRender(url: URL?, exportPresented: Bool, sharesOverPanel: Bool = false) -> Step {
        guard url != nil else { return Step() }
        // With no panel up there is no disappearance to wait for — a queued
        // share would sit there unspent — so that case goes straight out.
        // Neither is there over a panel that stays up.
        guard exportPresented, !sharesOverPanel else { return Step(shareNow: true) }
        return Step(closeExport: true, shareWhenExportCloses: true)
    }

    /// A share made over the panel has ended. Backing out of it leaves the
    /// panel up for another try, as `reopensExportAfterShare` brings it back
    /// after the close-first hand-off. Anything else takes it down: the job
    /// is done, a failure's alert needs the panel gone, and a panel for a
    /// song no longer open has nothing to offer.
    static func closesPanelAfterShare(outcome: ShareOutcome,
                                      sharedSongID: UUID?, currentSongID: UUID) -> Bool {
        !reopensExportAfterShare(outcome: outcome, sharedSongID: sharedSongID, currentSongID: currentSongID)
    }

    /// An alert's message as the editor should see it. SwiftUI won't put an
    /// alert up from the editor while the panel is on screen, and a failed
    /// share over the panel sets its message before the panel has gone, so
    /// the message waits for the panel to leave.
    static func alertMessage(_ message: String?, panelOnScreen: Bool) -> String? {
        panelOnScreen ? nil : message
    }

    /// The panel had to close for the share sheet to come up, but backing out
    /// of that sheet without sharing usually means trying another ending or
    /// repeat count, so it returns. A completed share is the end of the job,
    /// and a failed one is already putting up its own alert.
    ///
    /// Only for the song the file came from. A .chipsong opened from another
    /// app while the sheet is up swaps the song underneath it, and the panel
    /// coming back then would offer to export a song nobody asked to, with
    /// the old one's options.
    static func reopensExportAfterShare(outcome: ShareOutcome,
                                        sharedSongID: UUID?, currentSongID: UUID) -> Bool {
        outcome == .canceled && sharedSongID == currentSongID
    }

    /// Whatever doesn't bring the panel back ends the export. One that does
    /// is the same export, and the panel shows what was picked in it.
    ///
    /// Except a share Photos turned down: its alert offers to share the
    /// same video again after Settings, and backing out of that retried
    /// share brings the panel back, so the options are kept until the retry
    /// is either used or dropped (`endsFlowAfterPhotosAlert`,
    /// `endsFlowAfterPhotosRetry`).
    static func endsFlowAfterShare(outcome: ShareOutcome,
                                   sharedSongID: UUID?, currentSongID: UUID,
                                   photosRetryOffered: Bool = false) -> Bool {
        if photosRetryOffered { return false }
        return !reopensExportAfterShare(outcome: outcome, sharedSongID: sharedSongID, currentSongID: currentSongID)
    }

    /// The Photos alert was answered. OK drops the retry, and the export
    /// ends with it; Open Settings keeps both until the user is back.
    static func endsFlowAfterPhotosAlert(openedSettings: Bool) -> Bool {
        !openedSettings
    }

    /// Back from Settings. A reshare carries the export on; a retry that
    /// can no longer be offered (another song, the file gone) ends it.
    static func endsFlowAfterPhotosRetry(reshares: Bool) -> Bool {
        !reshares
    }

    /// The file a just-finished render left to share, read off the studio's
    /// attempt counter rather than its URL. Exporting the same song in the
    /// same format again writes the same path, and a MIDI file can be written
    /// before SwiftUI's next pass, so the URL's clear-then-set can fold into
    /// no change at all and the second export would end with nothing on
    /// screen. The counter moves for every finished render; one that left no
    /// file (canceled, failed) and a counter that hasn't moved forward ask for
    /// nothing.
    static func finishedExport(previousAttempt: Int, completedAttempt: Int, url: URL?) -> URL? {
        guard completedAttempt > previousAttempt else { return nil }
        return url
    }

    /// The panel closing with no share owed was closed by hand (Close, a
    /// swipe, Escape, another song opening), which ends the export. Closing
    /// for the share sheet doesn't: a canceled share brings the panel back.
    ///
    /// A Photos refusal over the panel closes it with a retry on offer, and
    /// that keeps the export going like a share does (`endsFlowAfterShare`).
    static func afterExportClosed(pendingShare: Bool, photosRetryOffered: Bool = false) -> Step {
        Step(shareNow: pendingShare, endsFlow: !pendingShare && !photosRetryOffered)
    }

    /// The export panel can disappear without the Close button ever running —
    /// a swipe-to-dismiss on the sheet a compact window turns it into, or an
    /// outside tap on the popover a regular-width one keeps it as. Either way
    /// `onDisappear` is the one place that sees it happen. A render still
    /// going at that moment has to be canceled there too, or its eventual
    /// success or failure lands on a studio nothing is watching anymore.
    ///
    /// Unless the presentation flag is still on: that is SwiftUI rebuilding
    /// the popover or sheet under a size-class change (an iPhone Duo pose
    /// change), which fires `onDisappear` and shows a new panel at once.
    static func afterPanelDisappeared(isExporting: Bool, stillPresented: Bool = false) -> Bool {
        isExporting && !stillPresented
    }

    /// `onDisappear` was a rebuild of the panel, not a close: the flag that
    /// shows the panel never went off. Whether or not a render is running,
    /// the render, the chosen options, a shown error and the pending share
    /// all stay as they are.
    static func panelRebuilt(stillPresented: Bool) -> Bool {
        stillPresented
    }
}

/// Asks for a review when a new song makes one due. StoreKit decides whether
/// a request is actually shown. A modifier of its own because `ContentView`'s
/// `body` is already as long as the type checker will take.
struct ReviewRequests: ViewModifier {
    let studio: Studio
    @Environment(\.requestReview) private var requestReview

    func body(content: Content) -> some View {
        content.onChange(of: studio.reviewRequestAttempt) { requestReview() }
    }
}

/// How the export's share sheet ended, once both halves of the news are in.
///
/// The sheet reports its end twice, in no fixed order: SwiftUI's `onDismiss`
/// when it has gone, and `UIActivityViewController`'s completion handler with
/// what the activity did. After the Photos permission prompt (a first Save
/// Video, Allow) the dismissal comes first, so deciding on it alone treated
/// a saved video as a canceled share and the Export panel came back. Each
/// callback hands its half over here, and whichever arrives second gets the
/// outcome to act on — once.
struct ShareSheetEnding: Equatable {
    private var outcome: ShareOutcome?
    private var dismissed = false
    private var decided = false

    /// The sheet has gone. The outcome, if the activity already reported it.
    mutating func sheetDismissed() -> ShareOutcome? {
        dismissed = true
        return decide()
    }

    /// The activity reported. A canceled activity can leave the sheet up for
    /// another try, so a later report replaces an earlier one until the
    /// sheet goes. The outcome, if the sheet has already gone.
    mutating func activityFinished(_ outcome: ShareOutcome) -> ShareOutcome? {
        if !decided { self.outcome = outcome }
        return decide()
    }

    /// The app took the sheet down itself (a different song opened under
    /// it). `UIActivityViewController` may then never call its completion,
    /// so this can't wait for it: an outcome already reported stands, and
    /// with none it's a cancel. Whatever arrives later decides nothing.
    mutating func sheetClosedByApp() -> ShareOutcome? {
        if !decided, outcome == nil { outcome = .canceled }
        dismissed = true
        return decide()
    }

    private mutating func decide() -> ShareOutcome? {
        guard !decided, dismissed, let outcome else { return nil }
        decided = true
        return outcome
    }
}

/// The border that says a dragged song will land here.
///
/// Nothing but the border: the editor and the library both already say what
/// they are, and a drop hint with words in it would cover the thing being
/// dropped onto.
struct SongDropBorder: View {
    let isTargeted: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .strokeBorder(Theme.accentGreen, lineWidth: 2)
            .opacity(isTargeted ? 1 : 0)
            .animation(.easeOut(duration: 0.12), value: isTargeted)
            // The highlight is feedback, never a target.
            .allowsHitTesting(false)
    }
}

struct ContentView: View {
    @Bindable var studio: Studio
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingSongs = false
    #if os(macOS)
    /// The Mac's songs sidebar, in place of the iOS sheet; kept across
    /// launches (`MacSongsSidebar`).
    @State private var songsSidebarVisible = MacSongsSidebar.isVisible(in: .standard)
    #endif
    @State private var showingArrangement = false
    @State private var showingShare = false
    // Snapshot which pattern the clear dialog targets at the moment it's
    // raised. In SONG mode the playhead moves `studio.selectedPattern` at every
    // arrangement boundary while the dialog is up, so reading it again at
    // confirm time erased whichever pattern playback had reached, not the one
    // the title named. Same rule as `InstrumentEditor`'s track snapshot.
    @State private var pendingClearPatternIndex: Int?
    @State private var showingExport = false
    @State private var showingImporter = false
    @State private var showingKeyboardHelp = false
    @State private var showingGuide = false
    /// Kept live by `GCKeyboardDidConnect`/`DidDisconnect` below, rather than
    /// read once, because a keyboard can arrive or leave without the view
    /// re-appearing. See `KeyboardShortcutsMenuVisibility`.
    @State private var hardwareKeyboardConnected = GCKeyboard.coalesced != nil
    /// A finished render owes the user a share sheet, held until the export
    /// panel has left the screen — `.popover` has no `onDismiss:`, so the
    /// content's `.onDisappear` is what spends this.
    @State private var shareWhenExportCloses = false
    /// The export share sheet is up over the Export panel rather than on its
    /// own (`ExportFlow.sharesOverPanel`), so the panel's own `.sheet`
    /// presents it and the editor's doesn't.
    @State private var shareOverPanel = false
    /// The Export panel is on screen, from its `onAppear` to its
    /// `onDisappear`. Alerts from the editor wait for it to go
    /// (`ExportFlow.alertMessage`).
    @State private var exportPanelOnScreen = false
    /// The export share sheet's dismissal and its completion handler, put
    /// together: whichever lands second decides what happens next. Started
    /// fresh each time the sheet is (re-)presented, so a previous share's
    /// outcome never carries over. `UIActivityViewController` calls its
    /// handler on every way out, a plain close included (as canceled).
    @State private var shareEnding = ShareSheetEnding()
    /// The song the export share sheet's file was rendered from, so a
    /// canceled share brings the Export panel back only if that song is
    /// still the one open. See `ExportFlow.reopensExportAfterShare`.
    @State private var sharedSongID: UUID?
    /// Save Video was turned down by Photos: the alert with Open Settings is
    /// up for this video.
    @State private var photosDenied: PhotosRetry?
    /// Open Settings was tapped for this video, so coming back offers it
    /// again. See `PhotosRetry` and `PhotosRetryWatch`.
    @State private var photosRetryWatch = PhotosRetryWatch()
    /// A `.chipsong` is hovering over the editor, waiting to be dropped.
    @State private var songDropTargeted = false
    @FocusState private var nameFocused: Bool
    /// What the title field shows. A field bound straight to the model keeps
    /// showing keystrokes past `Song.maxNameLength` that the model dropped, so
    /// the field types into this draft, which refuses them, and the model
    /// follows it. A model change (undo, a trim, another song) flows back.
    @State private var titleDraft = ""
    /// The docked instrument editor's Name field holds focus, and with it
    /// what the side column needs to keep that field above the keyboard.
    /// See `DockedKeyboardAvoidance`.
    @State private var dockedNameEditing = false
    @State private var dockedColumnFrame: CGRect = .zero
    @State private var dockedKeysHeight: CGFloat = 0
    /// Top of the on-screen keyboard in global space, or the bottom of the
    /// safe area while there is none.
    @State private var keyboardTop: CGFloat = .greatestFiniteMagnitude
    /// Height of the scrolling editor's scroll view, the space above its
    /// pinned keys. Nil until it's been measured, which happens on the first
    /// layout pass, so the grid's height falls back to the window's until then.
    @State private var scrollingViewportHeight: CGFloat?
    /// The title, transport and pattern rows, which full-screen oscilloscopes
    /// start below.
    @State private var chromeHeight: CGFloat = 0

    /// Fixed for the life of the process — the bundle can't change under a
    /// running app — so it's read once rather than per menu open.
    private let build = BuildStamp()

    /// `body` is built in three pieces, `editorRoot`, then
    /// `editorWithPresentations`, then the alerts in `body`. As one modifier
    /// chain, CI's pinned Xcode 16.4 type checker ran out of time on it.
    private var editorRoot: some View {
        // The window decides the metrics, so the layout has to be read from
        // the actual size rather than the device: an iPad in a Split View
        // slice gets the phone layout, and a rotation swaps arrangements.
        GeometryReader { geo in
            #if os(iOS)
            let layout = ChipLayout.resolve(size: geo.size,
                                            horizontalSizeClass: horizontalSizeClass,
                                            fold: Self.fold(in: geo),
                                            showsScopes: studio.scopes.shown)
            #else
            let layout = MacWindow.layout(for: geo.size)
            #endif
            Group {
                #if os(macOS)
                // The window's minimum size keeps the Mac out of the
                // scrolling editor, and its keys never change sides.
                bottomKeysEditor(layout)
                #else
                // Kept apart from `editor`, so crossing into or out of it
                // still rebuilds the editor. Both are rare mid-task: a text
                // size change, or a Stage Manager window dragged short.
                if dynamicTypeSize.isAccessibilitySize || layout.scrollsEditor {
                    scrollingEditor(layout, availableHeight: geo.size.height)
                } else {
                    editor(layout)
                }
                #endif
            }
            .environment(\.chipLayout, layout)
            #if os(macOS)
            // The rest of what the Mac's menu bar reads (`MacCommands`).
            // Here rather than beside `\.editor` below, whose modifier chain
            // is already at the type checker's limit.
            .focusedSceneValue(\.macEditor, macEditorActions)
            // The window can't be dragged narrower than the editor plus an
            // open sidebar.
            .background(MacWindowWidth(songsSidebar: songsSidebarVisible))
            #endif
            // Dropping a song file on the editor opens it, the same as
            // picking it in the importer, and a file that isn't a song gets
            // the same "Import failed" alert. Deferred one runloop tick, the
            // same as the library's drop: an alert raised inside the drop's
            // own transaction can be lost.
            .dropDestination(for: SongDrop.self) { drops, _ in
                guard let drop = drops.first else { return false }
                DispatchQueue.main.async {
                    studio.importDropped(drop)
                }
                return true
            } isTargeted: { songDropTargeted = $0 }
            .overlay {
                SongDropBorder(isTargeted: songDropTargeted)
            }
        }
        // The window, not the window less the on-screen keyboard; see
        // `ChipLayout.measurementIgnoresSafeArea`.
        .ignoresSafeArea(ChipLayout.measurementIgnoresSafeArea)
        // Outside the keyboard-ignoring region, so this one still sees the
        // keyboard: its frame ends at the keyboard's top edge (or at the
        // bottom of the safe area when there is none), which is what the
        // docked editor's column has to stay above.
        .background {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .global).maxY
                } action: { keyboardTop = $0 }
        }
        .background(Theme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .hardwareKeys(studio: studio)
        // What the Command chords in `EditorCommands` act on. A scene value
        // rather than a focused one: nothing in this editor is a focusable
        // control, so no view ever holds focus and a plain focused value would
        // stay nil for the whole session.
        .focusedSceneValue(\.editor, EditorActions(
            studio: studio,
            endRenaming: { endRenaming() },
            openSongs: { openSongs() },
            openArrangement: { openArrangement() },
            openExport: { openExport() },
            confirmClearPattern: { confirmClearPattern() },
            canChangeSong: EditorPresentation.canChangeSong(songBoundPresented: songBoundPresented),
            canChangeSongNow: { EditorPresentation.canChangeSong(songBoundPresented: songBoundPresented) }))
    }

    /// `editorRoot` with its sheets and what opening another song closes.
    private var editorWithPresentations: some View {
        editorRoot
        .sheet(isPresented: $showingSongs) {
            SongListView(studio: studio)
        }
        .onChange(of: studio.song.id) { previousSongID, currentSongID in
            pendingClearPatternIndex = SongChangeDismissal.keep(
                pendingClearPatternIndex, previousSongID: previousSongID, currentSongID: currentSongID)
            showingSongs = SongLibraryPresentation.afterOpeningSong(
                isPresented: showingSongs,
                previousSongID: previousSongID,
                currentSongID: currentSongID
            )
            let after = PresentedSurfaces(songs: showingSongs,
                                          arrangement: showingArrangement,
                                          export: showingExport,
                                          exportShare: showingShare,
                                          songFileShare: studio.shareURL != nil)
                .afterOpeningSong(previousSongID: previousSongID,
                                  currentSongID: currentSongID)
            if showingExport && !after.export { studio.cancelExport() }
            showingArrangement = after.arrangement
            showingExport = after.export
            // A share sheet still offering the previous song's file goes too.
            // The activity may never report after a dismissal it didn't
            // make, so the ending is settled here (a cancel, unless it had
            // already said otherwise) rather than left waiting. `afterShare`
            // sees a different song open and neither reopens the Export
            // panel nor keeps the choices.
            if showingShare && !after.exportShare {
                showingShare = false
                if let outcome = shareEnding.sheetClosedByApp() { afterShare(outcome) }
            }
            if !after.songFileShare { studio.shareURL = nil }
            // The export options belong to the song that was open. With the
            // share sheet up there is no panel to close, so nothing else
            // would put them back to the defaults until that share ends.
            if previousSongID != currentSongID {
                studio.endExportFlow()
                photosRetryWatch.clear()
            }
        }
        // Arrangement and Export are no longer presented here: each hangs off
        // the control that opens it — ARR in the transport, the ••• menu — so
        // at regular width it arrives as a popover beside its button with the
        // grid still visible, and adapts back to a sheet on a phone.
        .sheet(isPresented: Binding(get: { showingShare && !shareOverPanel },
                                    set: { showingShare = $0 }),
               onDismiss: exportShareDismissed) {
            exportShareSheet
        }
        .songShareSheet(for: studio)
        // Export renders off the main thread; the share sheet waits for the
        // render to finish rather than racing it. Watched through the attempt
        // counter, not the URL: see `ExportFlow.finishedExport`.
        .onChange(of: studio.completedExportAttempt) { previous, completed in
            guard let url = ExportFlow.finishedExport(previousAttempt: previous,
                                                      completedAttempt: completed,
                                                      url: studio.exportURL) else { return }
            Haptics.exportSucceeded()
            shareEnding = ShareSheetEnding()
            sharedSongID = studio.song.id
            // On iOS the share sheet comes up over the panel, which stays
            // on screen until the sheet covers it. Elsewhere the panel gets
            // out of the way first, and the share sheet waits for it to
            // actually be gone — see `ExportFlow`.
            let step = ExportFlow.afterRender(url: url, exportPresented: showingExport,
                                              sharesOverPanel: ExportFlow.sharesOverPanel)
            shareOverPanel = step.shareNow && showingExport
            if step.closeExport { showingExport = false }
            shareWhenExportCloses = step.shareWhenExportCloses
            if step.shareNow { showingShare = true }
        }
        // The keyboard asked for whatever is up to close. A counter rather
        // than a flag, so a second Escape is a second request.
        .onChange(of: studio.dismissRequests) { _, _ in
            closePresentation()
        }
    }

    var body: some View {
        editorWithPresentations
        .alert(
            pendingClearPatternIndex.map { "Clear pattern \(studio.song.patterns[safe: $0]?.name ?? "")?" } ?? "",
            isPresented: Binding(get: { pendingClearPatternIndex != nil },
                                 set: { if !$0 { pendingClearPatternIndex = nil } })) {
            if let target = pendingClearPatternIndex {
                Button("Clear pattern", role: .destructive) { studio.clearPattern(at: target) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(ConfirmationCopy.clearPattern)
        }
        // Three things that used to fail without saying so. The save one
        // matters most: there's no Save button to retry with, so a write that
        // fails quietly is work quietly lost.
        .errorAlert("Save failed", message: $studio.storageError)
        .errorAlert("Audio unavailable", message: $studio.audioError)
        .errorAlert("Import failed", message: $studio.importError)
        .errorAlert("Share failed", message: Binding(
            get: { ExportFlow.alertMessage(studio.shareError, panelOnScreen: exportPanelOnScreen) },
            set: { studio.shareError = $0 }))
        .alert(PhotosDeniedAlert.title,
               isPresented: Binding(get: { photosDenied != nil && !exportPanelOnScreen },
                                    set: { if !$0 { photosDenied = nil } }),
               presenting: photosDenied) { retry in
            Button(PhotosDeniedAlert.openSettings) {
                photosRetryWatch.settingsOpened(for: retry)
                #if os(iOS)
                if let settings = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(settings)
                }
                #else
                // Never raised on the Mac, whose export saves rather than
                // going through Photos; kept so the alert compiles unchanged.
                if let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
                    NSWorkspace.shared.open(settings)
                }
                #endif
            }
            Button("OK", role: .cancel) {
                if ExportFlow.endsFlowAfterPhotosAlert(openedSettings: false) { studio.endExportFlow() }
            }
        } message: { _ in
            Text(PhotosDeniedAlert.message)
        }
        // Back from Settings after the Photos alert: the same video, offered
        // again, without another render.
        .onChange(of: scenePhase) { _, phase in
            guard let retry = photosRetryWatch.phaseChanged(to: phase) else { return }
            let reshares = retry.reshares(exportURL: studio.exportURL,
                                          currentSongID: studio.song.id,
                                          fileExists: FileManager.default.fileExists(atPath: retry.url.path),
                                          anyPresented: anyPresented)
            if ExportFlow.endsFlowAfterPhotosRetry(reshares: reshares) { studio.endExportFlow() }
            guard reshares else { return }
            shareEnding = ShareSheetEnding()
            sharedSongID = retry.songID
            showingShare = true
        }
        // A retry belongs to the export it came from. A new export, that
        // export ending, or another song opening (which ends it) drops it.
        .onChange(of: studio.isExporting) { _, exporting in
            if exporting { photosRetryWatch.clear() }
        }
        .onChange(of: studio.exportFlowEnds) { _, _ in
            photosRetryWatch.clear()
        }
        .errorAlert(UnreadableSongs.title, message: $studio.unreadableSongsNotice)
        .songFileImporter(isPresented: $showingImporter, studio: studio)
        // Opens whichever screen the screenshot shoot asked for. Inert unless
        // launched with one of its arguments; see `ScreenshotMode`.
        //
        // The instrument editor isn't here: it's opened from the track header
        // instead, so a shot catches the presentation that window really uses
        // — a popover on a portrait iPad, a sheet on a phone, and nothing at
        // all where the panel is already docked beside the grid.
        .task {
            switch ScreenshotMode.requested {
            case .arrangement: showingArrangement = true
            case .library:
                #if os(macOS)
                setSongsSidebar(visible: true)
                #else
                showingSongs = true
                #endif
            case .export: showingExport = true
            // The shot is taken several seconds after launch, so starting the
            // transport here — same call the PLAY button makes — leaves
            // plenty of time for the playhead row to be lit by the time the
            // screenshot fires.
            case .playing: studio.play()
            // SONG playback, so the Mac's arrangement strip marks the section
            // sounding.
            case .songPlaying:
                studio.setSongMode(true)
                studio.play()
            // Pattern B is the second pattern; `make_song.py` gives it 32
            // steps so this shot can show that patterns aren't all the same
            // length.
            case .pattern: studio.selectPattern(1)
            case .instrument, .none: break
            }
        }
        // Only signal that flips the "Keyboard shortcuts" row without a menu
        // re-open to trigger a re-read; see `hardwareKeyboardConnected`.
        .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidConnect)) { _ in
            hardwareKeyboardConnected = GCKeyboard.coalesced != nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidDisconnect)) { _ in
            hardwareKeyboardConnected = GCKeyboard.coalesced != nil
        }
    }

    /// Everything this view knows to be on screen over the editor. The docked
    /// or popover instrument editor isn't here: it's owned by the grid, not by
    /// this view, and it resigns the keyboard the same way a sheet does.
    private var anyPresented: Bool {
        showingSongs || showingArrangement || showingExport || showingShare
            || showingKeyboardHelp || songBoundPresented || studio.shareURL != nil
    }

    /// The presenters that hold state read from the current song: this
    /// view's clear-pattern confirmation plus the ones the pattern bar,
    /// transport and track headers report into the studio.
    private var songBoundPresented: Bool {
        pendingClearPatternIndex != nil || studio.songBoundPresenters.isPresented
    }

    /// The four screens a command can open, each behind the same guard. A
    /// second presentation request while one is up is answered with silence by
    /// iOS, so the flag would stay set and the screen would appear later, on
    /// whatever dismissal happened next.
    private func openSongs() {
        guard EditorPresentation.canOpen(anyPresented: anyPresented) else { return }
        // Before the save, or the library lists the name as it was before
        // whatever is still being typed in the field.
        endRenaming()
        if studio.saveNow() {
            showingSongs = true
        }
    }

    #if os(macOS)
    private var macEditorActions: MacEditorActions {
        MacEditorActions(
            state: MacMenuState(
                hasEditor: true,
                canChangeSong: EditorPresentation.canChangeSong(songBoundPresented: songBoundPresented),
                anyPresented: anyPresented || showingGuide,
                canUndo: studio.canUndo,
                canRedo: studio.canRedo,
                textEditing: MacTextEditing.shared.isEditing),
            isPlaying: studio.isPlaying,
            songMode: studio.songMode,
            songsVisible: songsSidebarVisible,
            openGuide: { openGuide() },
            toggleSongs: { setSongsSidebar(visible: !songsSidebarVisible) })
    }

    /// The songs button and View > Show Songs. Not a presentation, so
    /// nothing over the editor blocks it; the window widens first if the
    /// sidebar wouldn't otherwise fit (`MacWindow.contentWidth`).
    private func setSongsSidebar(visible: Bool) {
        if visible { MacWindowWidth.ensure(songsSidebar: true) }
        songsSidebarVisible = visible
        MacSongsSidebar.setVisible(visible, in: .standard)
    }

    /// Whether the sidebar may swap the open song now: not while a dialog
    /// holds state about this one (the same guard as File > New), and with
    /// a title-bar rename closed out first, as the sheet did before opening.
    private func sidebarMayChangeSong() -> Bool {
        guard EditorPresentation.canChangeSong(songBoundPresented: songBoundPresented) else {
            NSSound.beep()
            return false
        }
        endRenaming()
        return true
    }

    /// Help > Chiptune Help, behind the same guard as the other screens.
    private func openGuide() {
        guard EditorPresentation.canOpen(anyPresented: anyPresented || showingGuide) else { return }
        endRenaming()
        showingGuide = true
    }
    #endif

    private func openArrangement() {
        guard EditorPresentation.canOpen(anyPresented: anyPresented) else { return }
        showingArrangement = true
    }

    private func openExport() {
        guard EditorPresentation.canOpen(anyPresented: anyPresented) else { return }
        showingExport = true
    }

    private func confirmClearPattern() {
        guard EditorPresentation.canOpen(anyPresented: anyPresented) else { return }
        pendingClearPatternIndex = studio.selectedPattern
    }

    /// Escape, and Cmd+. with it, arriving from the key catcher — see
    /// `KeyAction.forPresentedKey` for why it can't come from a command or
    /// from a sheet's own Close button. Every screen this view presents,
    /// closed the way that button would — including the export, which has a
    /// render to call off.
    ///
    /// The share sheet is left alone: it's UIKit's, it has its own Cancel, and
    /// dismissing it from underneath would skip the completion handler the
    /// export flow reads. The instrument editor is grid-owned state, so its
    /// track header watches the same request and closes it there.
    private func closePresentation() {
        if showingExport {
            studio.cancelExport()
        }
        showingSongs = false
        showingArrangement = false
        showingExport = false
        showingKeyboardHelp = false
        showingGuide = false
        pendingClearPatternIndex = nil
    }

    /// The export panel has left the screen. If it left behind a rendered
    /// file, this is the first moment UIKit will present anything else.
    private func shareAfterExport() {
        if ExportFlow.panelRebuilt(stillPresented: showingExport) { return }
        if ExportFlow.afterPanelDisappeared(isExporting: studio.isExporting,
                                            stillPresented: showingExport) {
            studio.cancelExport()
        }
        // Closed (Close, Escape) while the share sheet over it was still
        // coming up: that sheet went with it, and may never say so.
        if shareOverPanel && showingShare {
            showingShare = false
            if let outcome = shareEnding.sheetClosedByApp() { afterShare(outcome) }
        }
        let step = ExportFlow.afterExportClosed(pendingShare: shareWhenExportCloses,
                                                photosRetryOffered: photosDenied != nil || photosRetryWatch.pending != nil)
        shareWhenExportCloses = false
        if step.endsFlow { studio.endExportFlow() }
        guard step.shareNow else { return }
        showingShare = true
    }

    /// The finished export's share sheet, presented by the editor or, on
    /// iOS, over the Export panel (`ExportFlow.sharesOverPanel`).
    @ViewBuilder
    private var exportShareSheet: some View {
        if let url = studio.exportURL {
            ShareSheet(items: [url], onComplete: { completed, error in
                if let error {
                    switch ShareFailureMessage.sheetFailure(file: WriteFailureMessage.fileNoun(for: url),
                                                            error: error) {
                    case .photosDenied:
                        switch PhotosRetry.afterDenial(url: url, sharedSongID: sharedSongID) {
                        case .retry(let retry): photosDenied = retry
                        case .message(let text): studio.shareError = text
                        }
                    case .message(let text):
                        studio.shareError = text
                    }
                }
                let outcome: ShareOutcome = completed ? .completed : (error != nil ? .failed : .canceled)
                if let decided = shareEnding.activityFinished(outcome) { afterShare(decided) }
            })
        }
    }

    private func exportShareDismissed() {
        if let outcome = shareEnding.sheetDismissed() { afterShare(outcome) }
    }

    /// The share sheet has gone and its activity has said how it went (see
    /// `ShareSheetEnding`).
    private func afterShare(_ outcome: ShareOutcome) {
        if shareOverPanel {
            // The panel is still up under it. Closing it ends the export
            // (`shareAfterExport`), unless a Photos retry is on offer.
            shareOverPanel = false
            if ExportFlow.closesPanelAfterShare(outcome: outcome, sharedSongID: sharedSongID,
                                                currentSongID: studio.song.id) {
                showingExport = false
            }
            sharedSongID = nil
            return
        }
        if ExportFlow.reopensExportAfterShare(outcome: outcome, sharedSongID: sharedSongID,
                                              currentSongID: studio.song.id) {
            showingExport = true
        }
        if ExportFlow.endsFlowAfterShare(outcome: outcome, sharedSongID: sharedSongID,
                                         currentSongID: studio.song.id,
                                         photosRetryOffered: photosDenied != nil || photosRetryWatch.pending != nil) {
            studio.endExportFlow()
        }
        sharedSongID = nil
    }

    /// Song name, transport and patterns. As wide as the grid under them, so
    /// Songs lines up with the step numbers and BPM and STEPS with the last
    /// column; any cap is the editor's as a whole (see `EditorColumn`).
    private func chrome(_ layout: ChipLayout) -> some View {
        VStack(spacing: 0) {
            titleBar(layout)
            // Same reason the grid and the piano close the rename out: these
            // are buttons and steppers, so UIKit hands them no focus and the
            // name field above keeps the keyboard — and the hardware keys with
            // it — while the user is plainly working on something else. The
            // gesture is attached to each bar rather than the stack, or it
            // would fire on the tap that opens the name field.
            TransportBar(studio: studio, showingArrangement: $showingArrangement)
                .simultaneousGesture(TapGesture().onEnded { endRenaming() })
            PatternBar(studio: studio)
                .simultaneousGesture(TapGesture().onEnded { endRenaming() })
        }
        .dynamicTypeSize(...ChromeTypeCap.limit)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { chromeHeight = $0 }
    }

    /// The display's fold, as `ChipLayout.resolve` takes it: the first
    /// division region in the GeometryReader's own space, or nil on a
    /// display without one and on anything before iOS 27.1, which is the
    /// first to report it. Inactive regions are included, so a Duo lying
    /// flat gets the same layout it has half folded and opening or closing
    /// the hinge a little never re-lays out the editor.
    ///
    /// `#available` only gates the call at run time; an older SDK can't
    /// compile it at all (CI's pinned Xcode 16.4 failed on 2026-10-24), so
    /// the call is also compiled only against SwiftUICore from the iOS 27.1
    /// SDK, where `reservedRegions` first appears.
    private static func fold(in geo: GeometryProxy) -> CGRect? {
        #if canImport(SwiftUICore, _version: 8.0.85.29)
        if #available(iOS 27.1, *) {
            return geo.reservedRegions(kind: .division, options: .includeInactive)
                .first?.frame
        }
        #endif
        return nil
    }

    /// The editor in both of its arrangements.
    ///
    /// Phone, and any iPad window taller than it is wide: the keys sit under
    /// the grid across the full width.
    ///
    /// iPad in landscape: stacking would leave the grid a squat band with
    /// three or four steps visible and a keyboard stretched a meter wide, so
    /// the keys move into a column of their own and the grid takes the height
    /// back — which is the whole reason to run natively on the thing. The
    /// chrome rides above the grid rather than the whole window, so the
    /// transport and the pattern strip stay over the thing they act on
    /// instead of spanning the keyboard column too.
    ///
    /// One tree for both, with only the container's axis switching (see
    /// `ChipLayout.editorAxis`). Two branches gave the chrome, grid and keys
    /// a different identity in each, so a rotation, or a Stage Manager window
    /// crossing the split threshold, rebuilt all of it: an export rendering
    /// behind the ••• popover was canceled, and the tempo alert, the pattern
    /// rename and the popovers this view owns lost their state.
    private func editor(_ layout: ChipLayout) -> some View {
        let side = layout.editorAxis == .horizontal
        let arrangement = side
            ? AnyLayout(HStackLayout(spacing: 0))
            : AnyLayout(VStackLayout(spacing: 0))
        return arrangement {
            VStack(spacing: 0) {
                chrome(layout)
                editorGrid
            }

            // The grid used to run straight into the keys; this is the
            // breathing room between the two, whichever way they meet. Side
            // by side the line sits centered in a slot `sideGapWidth` wide:
            // just the line, or on a folding display the whole hinge, so
            // the grid ends where the fold starts and the keys begin where
            // it ends.
            Rectangle()
                .fill(Theme.grid.opacity(0.5))
                .frame(width: side ? 1 : nil, height: side ? nil : 1)
                .frame(width: side ? layout.sideGapWidth : nil)
                .padding(.top, side ? 12 : 10)
                .padding(.bottom, side ? 12 : 0)
                .padding(.horizontal, side ? 0 : 14)
                .coveredByScopes(studio)

            keyPanel(layout)
                .frame(width: side ? layout.sideColumnWidth : nil)
                .coveredByScopes(studio)
        }
        .scopeLanes(studio: studio, chromeHeight: chromeHeight)
        // Nothing sits under the grid in the side arrangement, so without
        // this the last step row runs beneath the home indicator.
        .padding(.bottom, side ? 8 : 0)
        .modifier(EditorColumn(layout: layout))
    }

    #if os(macOS)
    /// The Mac's arrangement (`MacWindow`): the grid and its chrome top
    /// left, the selected track's sound controls in a column to the right,
    /// and the piano across the full width underneath both. A Mac never
    /// switches arrangement mid-session, so this is its own tree rather than
    /// another axis of `editor`'s.
    private func bottomKeysEditor(_ layout: ChipLayout) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                // The songs sidebar pushes the grid right and stops at the
                // piano, which keeps the full width (`MacWindow`).
                if songsSidebarVisible {
                    SongListView(studio: studio, style: .sidebar,
                                 mayChangeSong: { sidebarMayChangeSong() })
                        .frame(width: MacWindow.songsSidebarWidth)
                    Rectangle()
                        .fill(Theme.grid.opacity(0.5))
                        .frame(width: 1)
                }
                VStack(spacing: 0) {
                    chrome(layout)
                    // The song's sections, always in view on a Mac rather
                    // than only in the ARR popover (`MacWindow` counts its
                    // height against the grid's rows).
                    ArrangementStripView(studio: studio)
                        .simultaneousGesture(TapGesture().onEnded { endRenaming() })
                    editorGrid
                }
                Rectangle()
                    .fill(Theme.grid.opacity(0.5))
                    .frame(width: 1)
                    .padding(.vertical, 12)
                    .frame(width: layout.sideGapWidth)
                InstrumentEditor(studio: studio, index: studio.selectedTrack, docked: true,
                                 onNameFocusChange: { dockedNameEditing = $0 },
                                 keyboardInset: 0)
                    .padding(.top, 4)
                    .frame(width: layout.sideColumnWidth)
                    .coveredByScopes(studio)
            }
            columnHairline
                .coveredByScopes(studio)
            editorKeyboard
                .padding(.top, 10)
                .padding(.bottom, 4)
                .coveredByScopes(studio)
        }
        .scopeLanes(studio: studio, chromeHeight: chromeHeight,
                    leading: songsSidebarVisible ? MacWindow.songsSidebarWidth + 1 : 0)
    }
    #endif

    /// The keys, and in the side column the selected track's sound under
    /// them.
    ///
    /// The keyboard alone left most of that column empty, and the one thing
    /// worth putting beside a keyboard is the voice it plays. Docking the
    /// instrument controls there also takes the editor off the sheet path,
    /// which on an iPad covered the grid every time you nudged a decay — and
    /// nudging a decay is something you do against the part you just wrote.
    ///
    /// On an iPad the keys sit above the controls: they're what your hands go
    /// to, and the bottom edge of a 13-inch iPad is a long way from where the
    /// hands holding it are. Split at a Duo's fold they sit below, where the
    /// thumbs of a phone held open like a book already are (see
    /// `ChipLayout.keysAtColumnBottom`).
    ///
    /// The root ignores the keyboard safe area, so while the docked Name field
    /// is typed into the column pads its own bottom up to the keyboard and,
    /// when that leaves the editor no room under the piano, folds the piano
    /// away until the rename ends (see `DockedKeyboardAvoidance`). The piano
    /// is collapsed rather than removed so its state survives, and the column
    /// keeps its width, so the grid beside it never moves.
    private func keyPanel(_ layout: ChipLayout) -> some View {
        let avoidance = layout.docksInstrumentEditor
            ? DockedKeyboardAvoidance.resolve(nameEditing: dockedNameEditing,
                                              column: dockedColumnFrame,
                                              keyboardTop: keyboardTop,
                                              keysHeight: dockedKeysHeight)
            : .none
        let keysBelow = layout.docksInstrumentEditor && layout.keysAtColumnBottom
        let keys = VStack(spacing: 0) {
            if keysBelow {
                columnHairline
                    .padding(.top, 10)
            }

            // Docked at the top, the octave row starts level with the title
            // bar beside it, which pads its own top by 4. An iPad's status
            // bar hid the difference; a Duo's inner display has no top inset,
            // and at 0 the row sat flush against the glass.
            editorKeyboard
                .padding(.top, layout.docksInstrumentEditor && !keysBelow ? 4 : 10)

            if layout.docksInstrumentEditor && !keysBelow {
                columnHairline
                    .padding(.bottom, 10)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            // Read only while no rename is under way. Folding the piano
            // changes this height, and feeding that back into the
            // decision that folded it made the layout oscillate forever.
            if height > 0, !dockedNameEditing { dockedKeysHeight = height }
        }
        .frame(height: avoidance.hidesKeys ? 0 : nil, alignment: .top)
        .clipped()
        .opacity(avoidance.hidesKeys ? 0 : 1)
        .allowsHitTesting(!avoidance.hidesKeys)
        .accessibilityHidden(avoidance.hidesKeys)

        return VStack(spacing: 0) {
            if !keysBelow { keys }

            if layout.docksInstrumentEditor {
                InstrumentEditor(studio: studio, index: studio.selectedTrack, docked: true,
                                 onNameFocusChange: { dockedNameEditing = $0 },
                                 keyboardInset: avoidance.bottomInset)
                    // At the top of the column the controls' heading would
                    // otherwise sit against the glass; this brings it down
                    // to the song title's line beside it.
                    .padding(.top, keysBelow ? 16 : 0)
            }

            if keysBelow { keys }
        }
        .padding(.bottom, avoidance.bottomInset)
        .animation(.easeOut(duration: 0.2), value: avoidance)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            dockedColumnFrame = frame
        }
    }

    /// The rule between the keys and the docked sound controls, on whichever
    /// side of the keys the controls are.
    private var columnHairline: some View {
        Rectangle()
            .fill(Theme.grid.opacity(0.5))
            .frame(height: 1)
            .padding(.horizontal, 14)
    }

    /// The grid and the piano, with the rename closed out first.
    ///
    /// A grid cell is a tap gesture on a shape and a piano key is a plain
    /// button, so neither is something UIKit will hand focus to: touching one
    /// while the song name field is being edited leaves that field first
    /// responder, and a hardware key then keeps typing into the title instead
    /// of the pattern. Nothing else takes the focus away — no other focusable
    /// control, no dismiss affordance — so the editor has to say so itself.
    ///
    /// Simultaneous rather than `onTapGesture`, or this would swallow the tap
    /// the cell or key is there to receive.
    private var editorGrid: some View {
        GridView(studio: studio)
            .coveredByScopes(studio)
            .simultaneousGesture(TapGesture().onEnded { endRenaming() })
    }

    private var editorKeyboard: some View {
        KeyboardView(studio: studio)
            .simultaneousGesture(TapGesture().onEnded { endRenaming() })
    }

    /// Accessibility text makes the chrome several rows tall, and a short
    /// Stage Manager window leaves the fixed editor's chrome and keys no room
    /// for a grid (see `ChipLayout.scrollsEditor`). Either way, give the
    /// chrome, grid and divider a vertical escape hatch instead of squeezing
    /// the grid into whatever sliver remains between them and the piano.
    ///
    /// The keys stay pinned under the scroll view rather than scrolling with
    /// it. At the end of a long column they started off-screen, and someone
    /// who didn't think to scroll never found them. Pinned, they cost the
    /// scroll view their height, so the grid is capped to what's left (see
    /// `ChipLayout.scrollingGridHeight`).
    private func scrollingEditor(_ layout: ChipLayout,
                                 availableHeight: CGFloat) -> some View {
        // A landscape iPad normally docks the instrument editor beside the
        // grid. This layout deliberately stacks instead, so its
        // descendants must also stop believing that editor is still docked;
        // the selected track can then open it. ARR and the headers can sit
        // low in this long column, so Arrangement and the sound controls
        // come up as sheets rather than popovers squeezed under them.
        let stackedLayout = layout.scrollingEditorLayout
        let gridHeight = ChipLayout.scrollingGridHeight(
            available: availableHeight,
            viewport: scrollingViewportHeight ?? availableHeight,
            scopeStrip: studio.scopes.shown ? layout.scopeStripSpace : 0)
        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    chrome(layout)
                    editorGrid
                        .frame(height: gridHeight)
                    Rectangle()
                        .fill(Theme.grid.opacity(0.5))
                        .frame(height: 1)
                        .padding(.top, 10)
                        .padding(.horizontal, 14)
                }
                .modifier(EditorColumn(layout: stackedLayout))
            }
            // The rows scroll under nothing: unclipped, the chrome slid up
            // into the status bar and under the Dynamic Island.
            .clipped()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                if height > 0 { scrollingViewportHeight = height }
            }
            editorKeyboard
                .padding(.top, 10)
                .modifier(EditorColumn(layout: stackedLayout))
        }
        // The chrome scrolls here and can be most of the window, so the
        // scopes take all of it.
        .coveredByScopes(studio)
        .scopeLanes(studio: studio, chromeHeight: 0)
        .environment(\.chipLayout, stackedLayout)
    }

    /// Narrower than the 44pt targets either side of them on the phone — two
    /// more of those would squeeze the song name to nothing — but the pad has
    /// the room, so `layout.historyButtonWidth` gives it the full 44pt there.
    /// Still comfortably tappable at either size, and dimmed rather than
    /// hidden when there's nothing to undo, so the row doesn't reflow as you
    /// edit.
    private func historyButton(_ symbol: String, label: String, help: ControlHelp.Control,
                               enabled: Bool, width: CGFloat,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolFont(15, weight: .semibold)
                .foregroundStyle(enabled ? Theme.text : Theme.dim.opacity(0.4))
                .frame(width: width, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressDimStyle())
        .disabled(!enabled)
        .hoverEffect(.highlight)
        // A dimmed undo/redo shouldn't glow as if it were live.
        .hoverEffectDisabled(!enabled)
        .accessibilityLabel(label)
        .chipHelp(help)
    }

    /// Commits whatever is in the name field and closes the undo run, for the
    /// controls that act on the song while the field still has focus. Calls
    /// through directly rather than relying on the focus change alone, which
    /// arrives a beat later than the action that triggered it.
    ///
    /// The keyboard is taken back unconditionally, even when `nameFocused`
    /// already reads false: the flag is what SwiftUI intends, not what UIKit
    /// has done, and the two can disagree. When they do, this tap is the only
    /// signal that the user is finished with the field — returning early on
    /// the flag alone left a field that never actually resigned holding every
    /// hardware key for the rest of the session. Reclaiming when nothing
    /// borrowed the keyboard is a no-op.
    private func endRenaming() {
        if nameFocused {
            nameFocused = false
            studio.normalizeSongName()
        }
        HardwareKeyCapture.reclaim()
    }

    private func titleBar(_ layout: ChipLayout) -> some View {
        HStack(spacing: 8) {
            // Browsing saved songs used to be buried two levels into the •••
            // menu, which made it feel like the app had no library at all.
            Button {
                #if os(macOS)
                setSongsSidebar(visible: !songsSidebarVisible)
                #else
                openSongs()
                #endif
            } label: {
                Image(systemName: "music.note.list")
                    .symbolFont(layout.titleIconGlyphSize)
                    .foregroundStyle(Theme.text)
                    .frame(width: layout.titleIconTargetSize, height: layout.titleIconTargetSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressDimStyle())
            .hoverEffect(.highlight)
            .accessibilityLabel("Songs")
            #if os(macOS)
            .accessibilityValue(songsSidebarVisible ? "Shown" : "Hidden")
            .chipHelp(ControlHelp.songs(sidebarVisible: songsSidebarVisible))
            #else
            .chipHelp(.songs)
            #endif

            // Written through `setSongName` rather than at `song.name` directly,
            // so a rename is one undo step. The draft follows the model back,
            // so an undo of that step shows up in the field immediately.
            TextField("Song name", text: $titleDraft)
                .onAppear { titleDraft = studio.song.name }
                .onChange(of: titleDraft) { old, new in
                    // Past the cap the keystroke or the rest of a paste is
                    // refused here, so it never shows and nothing is cut later.
                    let capped = NameCap.edit(from: old, to: new, limit: Song.maxNameLength)
                    if capped != new { titleDraft = capped; return }
                    studio.setSongName(capped)
                }
                .onChange(of: studio.song.name) { _, stored in
                    if stored != titleDraft { titleDraft = stored }
                }
                .chipFont(16, weight: .bold)
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(-1)
                .accessibilityLabel(SongNameFieldAccessibility.label)
                #if os(macOS)
                // The title reads as the title, as on iOS, rather than as a
                // bordered Mac text box.
                .textFieldStyle(.plain)
                #endif
                .textInputAutocapitalization(.words)
                // A song title is a name: autocorrect turned "Zq" into "Zach"
                // as the keyboard went away.
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($nameFocused)
                .onSubmit { studio.normalizeSongName() }
                .onChange(of: nameFocused) { _, focused in
                    if !focused {
                        studio.normalizeSongName()
                        // Covers every path back out of the field (tapping
                        // away, endRenaming(), a rename alert taking focus),
                        // since updateUIView reaching KeyCatcher again isn't
                        // guaranteed to happen, and isn't guaranteed to see
                        // the field as resigned yet even when it does.
                        HardwareKeyCapture.reclaim()
                    }
                }

            // Both close any open rename first, so undo lands on the step the
            // user can see rather than on one still being typed.
            historyButton("arrow.uturn.backward", label: "Undo", help: .undo,
                          enabled: studio.canUndo,
                          width: layout.historyButtonWidth) { endRenaming(); studio.undo() }
            historyButton("arrow.uturn.forward", label: "Redo", help: .redo,
                          enabled: studio.canRedo,
                          width: layout.historyButtonWidth) { endRenaming(); studio.redo() }

            // Export hangs off the same button the menu does, one layer out:
            // both presentations are anchored to the ••• glyph, and keeping
            // them on separate views means neither modifier has to share a
            // presentation slot with the other.
            menuButton(layout)
                .popover(isPresented: $showingExport,
                         attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                    ExportSheet(studio: studio, popover: layout.isRegularWidth,
                                sharing: showingShare && shareOverPanel)
                        .presentationCompactAdaptation(.sheet)
                        // On iOS the finished export's share sheet comes up
                        // over the panel (`ExportFlow.sharesOverPanel`).
                        .sheet(isPresented: Binding(get: { showingShare && shareOverPanel },
                                                    set: { showingShare = $0 }),
                               onDismiss: exportShareDismissed) {
                            exportShareSheet
                        }
                        .onAppear { exportPanelOnScreen = true }
                        // A popover has no `onDismiss:`, and elsewhere the
                        // share sheet can't be presented until this is off
                        // screen.
                        .onDisappear {
                            exportPanelOnScreen = false
                            shareAfterExport()
                        }
                }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private func menuButton(_ layout: ChipLayout) -> some View {
        Group {
            Menu {
                Button {
                    studio.newSong()
                } label: {
                    Label("New song", systemImage: "doc.badge.plus")
                }
                Button {
                    showingImporter = true
                } label: {
                    Label("Import song…", systemImage: "square.and.arrow.down")
                }
                Button {
                    studio.duplicateSong()
                } label: {
                    Label("Duplicate song", systemImage: "plus.square.on.square")
                }
                Divider()
                // Export first: it's what most people tap the menu open for, and
                // the song-file share below it is the less common ask. The
                // sheet it opens chooses WAV or MIDI.
                Button {
                    openExport()
                } label: {
                    Label(studio.isExporting ? "Exporting…" : "Export…",
                          systemImage: "arrow.up.doc")
                }
                .disabled(studio.isExporting)
                Button {
                    studio.share(studio.song)
                } label: {
                    Label("Share song file", systemImage: "square.and.arrow.up")
                }
                Divider()
                Button(role: .destructive) {
                    confirmClearPattern()
                } label: {
                    Label("Clear pattern \(studio.pattern.name)", systemImage: "trash")
                }
                Divider()
                // The Cmd-hold overlay lists the chords and can't list anything
                // else, so the keys that do the actual writing — space, the
                // arrows, the note row — are only discoverable here. Hidden
                // unless a keyboard has said something this session: see
                // `KeyboardShortcutsMenuVisibility`.
                if KeyboardShortcutsMenuVisibility.visible(keyboardConnected: hardwareKeyboardConnected,
                                                            hardwareKeyboardInUse: studio.hardwareKeyboardInUse) {
                    Button {
                        showingKeyboardHelp = true
                    } label: {
                        Label("Keyboard shortcuts", systemImage: "keyboard")
                    }
                }
                // The editor's colours. Every themed `Theme` colour reads the
                // selection, so the whole editor redraws on a pick.
                Menu {
                    Picker("Theme", selection: Binding(
                        get: { ThemeSelection.shared.theme.id },
                        set: { ThemeSelection.shared.select(EditorTheme.named($0)) }
                    )) {
                        ForEach(EditorTheme.all) { theme in
                            Text(theme.name).tag(theme.id)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Theme", systemImage: "paintpalette")
                }
                Toggle(isOn: Binding(get: { studio.scopes.shown },
                                     set: { studio.scopes.setShown($0) })) {
                    Label("Oscilloscopes", systemImage: "waveform.path")
                }
                Button {
                    showingGuide = true
                } label: {
                    Label("How it works", systemImage: "questionmark.circle")
                }
                Link(destination: StoreLinks.writeReview) {
                    Label("Rate Chiptune", systemImage: "star")
                }
                Link(destination: URL(string: "https://individuation.dev/contact/")!) {
                    // Opens the contact page in Safari, not an email, so
                    // no envelope.
                    Label("Contact support", systemImage: "questionmark.bubble")
                }
                if !build.lines.isEmpty {
                    // Which build this is, last in the menu because it's read
                    // rarely and never while writing a part. Tapping copies
                    // the release and commit, since the reason to look is
                    // almost always a bug report.
                    Button {
                        #if os(iOS)
                        UIPasteboard.general.string = build.copyText
                        #else
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(build.copyText, forType: .string)
                        #endif
                    } label: {
                        // A menu row takes a title and a subtitle, so the
                        // first line leads and the rest stack underneath it.
                        Text(build.lines[0])
                        Text(build.lines.dropFirst().joined(separator: "\n"))
                        Image(systemName: "info.circle")
                    }
                    .accessibilityHint("Copies the version and commit to the clipboard")
                }
            } label: {
                Image(systemName: "ellipsis.circle.fill")
                    .symbolFont(layout.titleIconGlyphSize)
                    .foregroundStyle(Theme.text)
                    .frame(width: layout.titleIconTargetSize, height: layout.titleIconTargetSize)
                    .contentShape(Rectangle())
                    .hoverEffect(.highlight)
            }
            .chipMenuStyle()
            .accessibilityLabel("Song menu")
            .chipHelp(.songMenu)
            // Anchored to the menu it was chosen from, so the list appears
            // where the finger already is; a phone gets it as a sheet.
            .popover(isPresented: $showingKeyboardHelp) {
                KeyboardHelpView()
            }
            .helpGuide(isPresented: $showingGuide, start: nil, studio: studio)
        }
    }
}

/// The column the editor draws in: the whole window on a phone, a portrait
/// iPad and beside the side keyboard, centered past
/// `ChipLayout.stackedEditorMaxWidth` otherwise. Applied to the chrome, grid
/// and keys together so they keep one leading and one trailing edge.
private struct EditorColumn: ViewModifier {
    let layout: ChipLayout

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: layout.editorMaxWidth)
            .frame(maxWidth: .infinity)
    }
}
