import SwiftUI
#if os(iOS)
import UIKit

/// The rename alert's text field is native UIKit, not SwiftUI, and its
/// background flips between OS versions: white on iOS 17's alert, dark on
/// iOS 26's. SwiftUI never tells us which one we got, so the ink is decided
/// from the field's own container's real background at apply time instead of
/// a fixed color.
enum SongRenameAlertStyle {
    /// The ink to use over a given background: whichever of the two theme
    /// inks actually contrasts more with it, by WCAG contrast ratio -- not a
    /// fixed luminance cut, which stops being the true crossover once the two
    /// candidate inks aren't pure black and white.
    static func textColor(over background: UIColor) -> UIColor {
        let onLight = UIColor(Theme.onLight)
        let text = UIColor(Theme.text)
        return contrastRatio(onLight, background) >= contrastRatio(text, background) ? onLight : text
    }

    /// The WCAG contrast ratio between two colors: (Lmax + 0.05) / (Lmin + 0.05).
    static func contrastRatio(_ a: UIColor, _ b: UIColor) -> CGFloat {
        let luminanceA = relativeLuminance(of: a)
        let luminanceB = relativeLuminance(of: b)
        return (max(luminanceA, luminanceB) + 0.05) / (min(luminanceA, luminanceB) + 0.05)
    }

    /// The first opaque-enough background found walking up from `view`'s own
    /// superview, or nil if none of its ancestors have one.
    static func containerBackground(of view: UIView) -> UIColor? {
        var candidate = view.superview
        while let view = candidate {
            if let background = view.backgroundColor, background.cgColor.alpha > 0.5 {
                return background
            }
            candidate = view.superview
        }
        return nil
    }

    /// Colors `field`'s text from its real container's background, falling
    /// back to the system label color when no ancestor has one to read.
    static func apply(to field: UITextField) {
        field.textColor = containerBackground(of: field).map(textColor(over:)) ?? .label
    }

    static func relativeLuminance(of color: UIColor) -> CGFloat {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)

        func linear(_ component: CGFloat) -> CGFloat {
            component <= 0.04045
                ? component / 12.92
                : pow((component + 0.055) / 1.055, 2.4)
        }

        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

extension SongNameFieldAccessibility {
    static func apply(to textField: UITextField) {
        textField.accessibilityLabel = label
    }
}
#endif

extension SongListView {
    #if os(iOS)
    static let closePlacement = ToolbarItemPlacement.topBarLeading
    static let addPlacement = ToolbarItemPlacement.topBarTrailing
    #else
    // The Mac has no top bar; a sheet's toolbar puts these at its foot.
    static let closePlacement = ToolbarItemPlacement.cancellationAction
    static let addPlacement = ToolbarItemPlacement.primaryAction
    #endif
}

/// The order the Mac's songs sidebar keeps its rows in while it stays open.
///
/// The library comes newest first, and opening a song saves it, so a plain
/// reload would move the row just clicked to the top, out from under the
/// pointer. Rows already shown keep their places, songs new to the list
/// (a new song, an import, a duplicate) arrive at the top in the library's
/// order, and deleted ones leave. The library's copy of each song is the one
/// returned, so a rename shows.
enum SongSidebarOrder {
    static func merge(shown: [UUID], library: [Song]) -> [Song] {
        let byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let known = Set(shown)
        let arrived = library.filter { !known.contains($0.id) }
        return arrived + shown.compactMap { byID[$0] }
    }
}

/// What the library does after its New song. `Studio.newSong` won't replace a
/// song it couldn't save (a read-only Songs folder), so the open song is
/// unchanged and `storageError` says why. The library then stays up and shows
/// that on its own Save failed alert, as it does for its other failures
/// (`claimStorageError`). Once the new song is open, the library closes.
enum NewSongFromLibrary {
    enum Outcome: Equatable { case close, showSaveFailure }

    static func after(previousSongID: UUID, currentSongID: UUID) -> Outcome {
        previousSongID == currentSongID ? .showSaveFailure : .close
    }
}

/// Browse, open, duplicate and delete saved songs. Everything is autosaved, so
/// this is the whole library rather than a list of things you remembered to save.
///
/// A sheet on iOS. On the Mac it is a sidebar beside the editor instead
/// (`Style.sidebar`), which stays open while songs are opened from it: the
/// same rows, actions, alerts and claims, without the navigation chrome, and
/// asking `mayChangeSong` before anything that would swap the open song.
struct SongListView: View {
    enum Style { case sheet, sidebar }

    @Bindable var studio: Studio
    var style: Style = .sheet
    /// Asked before the sidebar opens, creates, imports or deletes the open
    /// song, or renames it. The sheet is only ever up when nothing else is,
    /// so it never needs to ask.
    var mayChangeSong: () -> Bool = { true }
    @Environment(\.dismiss) private var dismiss
    @State private var songs: [Song] = []
    /// Song queued for deletion, held while the confirmation is up.
    @State private var pendingDelete: Song?
    @State private var renaming: Song?
    @State private var renameText = ""
    /// Why the Rename alert's button is off, if it is: a blank name, or one
    /// another song has (`SongRename.refusal`). The button and the message
    /// under the field both read it.
    private var renameRefusal: SongRename.Refusal? {
        SongRename.refusal(for: renameText, renaming: renaming?.id,
                           existing: songs.map { (id: $0.id, name: $0.name) })
    }
    @State private var showingImporter = false
    /// A save failure raised by an action taken here, moved out of the studio
    /// so only this sheet's alert presents it. See `claimStorageError()`.
    @State private var saveError: String?
    /// A delete failure, claimed the same way and titled as a delete.
    @State private var deleteFailure: String?
    /// An import failure, claimed the same way and for the same reason.
    @State private var importFailure: String?
    /// A share failure, claimed the same way and for the same reason.
    @State private var shareFailure: String?
    /// Claimed from the studio, like the failures above.
    @State private var unreadableNotice: String?
    /// A `.chipsong` is hovering over the library, waiting to be dropped.
    @State private var dropTargeted = false

    var body: some View {
        presented
        .preferredColorScheme(.dark)
        .onAppear { reload() }
        // The sidebar outlives song changes made elsewhere (File > New,
        // an import, Duplicate, a delete), so it re-reads the library then.
        .onChange(of: studio.song.id) { _, _ in
            if style == .sidebar { reload() }
        }
        // On iOS 26 iPhone and on every iPad this presents as a popover, and
        // UIKit drops `.cancel`-role actions from a popover, so a
        // confirmationDialog here would leave no way out but tapping
        // outside. `.alert` always presents modally and keeps both buttons.
        .alert("Delete “\(pendingDelete?.name ?? "")”?",
               isPresented: Binding(isPresenting: $pendingDelete)) {
            Button("Delete song", role: .destructive) {
                if let song = pendingDelete, song.id != studio.song.id || mayChangeSong() {
                    studio.delete(song)
                }
                claimDeleteError()
                pendingDelete = nil
                reload()
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("This can't be undone.")
        }
        .songFileImporter(isPresented: $showingImporter, studio: studio) { imported in
            if imported {
                finish()
            } else {
                claimImportError()
            }
        }
        // Deferred one runloop tick, the same as the file importer and the
        // drop destination above: presenting this alert in the same
        // transaction as the share sheet's own dismissal can make SwiftUI
        // drop the alert's presentation.
        .songShareSheet(for: studio, onFailure: { message in
            DispatchQueue.main.async { shareFailure = message }
        })
        #if os(iOS)
        .background {
            AlertTextFieldBridge(isPresented: renaming != nil) { field in
                SongNameFieldAccessibility.apply(to: field)
                SongRenameAlertStyle.apply(to: field)
            }
        }
        #endif
        // The rename field is held to the song-name cap as it's typed or
        // pasted, so text past it never shows; see `NameCap.edit`. Attached
        // here rather than to the alert's TextField, which drops modifiers
        // on iOS 17.
        .onChange(of: renameText) { old, new in
            let capped = NameCap.edit(from: old, to: new, limit: Song.maxNameLength)
            if capped != new { renameText = capped }
        }
        .alert("Rename song", isPresented: Binding(isPresenting: $renaming)) {
            TextField("Name", text: $renameText)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Rename") {
                if let song = renaming, song.id != studio.song.id || mayChangeSong() {
                    studio.rename(song, to: renameText)
                }
                claimStorageError()
                renaming = nil
                reload()
            }
            // A blank name, or one that collides with a different existing
            // song's name, is rejected by the model; gray the button out
            // instead of letting it dismiss and silently do nothing.
            .disabled(renameRefusal != nil)
        } message: {
            // Says why Rename is off when the name is taken; a blank field
            // already shows its own reason.
            if let message = renameRefusal?.message {
                Text(message)
            }
        }
        // Failures raised in here get their own presenters, bound to local
        // state rather than to the studio; see `claimStorageError()`.
        .errorAlert("Save failed", message: $saveError)
        .errorAlert("Delete failed", message: $deleteFailure)
        .errorAlert("Import failed", message: $importFailure)
        .errorAlert("Share failed", message: $shareFailure)
        .errorAlert(UnreadableSongs.title, message: $unreadableNotice)
    }

    @ViewBuilder
    private var presented: some View {
        switch style {
        case .sheet: sheet
        case .sidebar: sidebar
        }
    }

    private var sheet: some View {
        NavigationStack {
            Group {
                if songs.isEmpty {
                    ContentUnavailableView {
                        Label("No songs yet", systemImage: "waveform")
                            .foregroundStyle(Theme.text)
                    } description: {
                        Text("Start writing and this one shows up here — songs save themselves as you go.")
                            .foregroundStyle(Theme.dim)
                    }
                } else {
                    List {
                        ForEach(songs) { song in
                            row(song)
                                .listRowBackground(Theme.background)
                        }
                        // Deliberately not `.onDelete`: swipe-to-delete removes
                        // the song the moment the swipe completes, and a song
                        // is not recoverable. The swipe now only asks.
                        .onDelete { offsets in
                            pendingDelete = offsets.first.map { songs[$0] }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .listRowSeparatorTint(Theme.grid)
                }
            }
            // Dropping a song file here imports it, the same as the Import
            // item in the Add menu. Attached out here rather than to the
            // `List` so an empty library — the one most likely to be dropped
            // on — is a target too.
            .dropDestination(for: SongDrop.self) { drops, _ in
                guard let drop = drops.first else { return false }
                // Deferred one runloop tick for the same reason the file
                // importer defers: importing (and dismissing) inside the
                // drop's own transaction can make SwiftUI drop the error
                // alert's presentation.
                DispatchQueue.main.async { importDropped(drop) }
                return true
            } isTargeted: { dropTargeted = $0 }
            .overlay {
                SongDropBorder(isTargeted: dropTargeted)
            }
            // A song row is a name and a date; across the full width of an
            // iPad form sheet that leaves a long empty gutter after each one,
            // so the list is capped and centered and the background keeps the
            // rest.
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Songs")
            .navigationBarTitleDisplayMode(.inline)
            // `.cancellationAction`/`.confirmationAction` get bridged to legacy
            // UIBarButtonItems that drop the accessibility metadata attached
            // here; the topBar placements stay SwiftUI-native and keep it.
            .toolbar {
                ToolbarItem(id: "SongListView.CloseButton", placement: SongListView.closePlacement) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Close")
                            .accessibilityLabel("Close")
                    }
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("SongListView.CloseButton")
                }
                ToolbarItem(id: "SongListView.AddMenu", placement: SongListView.addPlacement) {
                    Menu {
                        addMenuItems
                    } label: {
                        Image(systemName: "plus")
                            .accessibilityLabel("Add")
                    }
                    .accessibilityLabel("Add")
                    .accessibilityIdentifier("SongListView.AddMenu")
                    #if os(macOS)
                    // A toolbar "+" that opens a menu; the chevron is iOS's
                    // pull-down look and doubles the button's width here.
                    .menuIndicator(.hidden)
                    #endif
                }
            }
            .tint(Theme.text)
        }
        .macSheetSize(width: 560, height: 620)
    }

    /// Moves a storage failure off the studio and onto this sheet's alert.
    ///
    /// The library is itself a sheet, so the presenter on ContentView is
    /// underneath it and SwiftUI won't surface it — see
    /// `songShareSheet(for:)`'s doc comment for the same reasoning. Worse,
    /// leaving the message on the studio means two live presenters bound to
    /// the same property try to present at once, and the editor's, whose view
    /// controller is already presenting this sheet, tears the sheet down
    /// instead. Claiming the message leaves exactly one presenter for it.
    private func claimStorageError() {
        guard let error = studio.storageError else { return }
        studio.storageError = nil
        saveError = error
    }

    /// The same claim for a delete failure.
    private func claimDeleteError() {
        guard let error = studio.deleteError else { return }
        studio.deleteError = nil
        deleteFailure = error
    }

    /// The same claim for an import failure, which has the same two-presenter
    /// problem.
    private func claimImportError() {
        guard let error = studio.importError else { return }
        studio.importError = nil
        importFailure = error
    }

    /// The same claim for a share failure, which has the same two-presenter
    /// problem.
    private func claimShareError() {
        guard let error = studio.shareError else { return }
        studio.shareError = nil
        shareFailure = error
    }

    private func reload() {
        let library = studio.loadLibrary()
        songs = style == .sidebar
            ? SongSidebarOrder.merge(shown: songs.map(\.id), library: library)
            : library
        // An unread-song notice still waiting on the editor (launch alert not
        // yet shown) moves onto this sheet, the one presenter that is visible.
        if let notice = studio.unreadableSongsNotice {
            studio.unreadableSongsNotice = nil
            unreadableNotice = notice
        }
    }

    /// The sheet closes once it has done its job; the sidebar stays.
    private func finish() {
        if style == .sheet { dismiss() }
    }

    private func open(_ song: Song) {
        if song.id != studio.song.id {
            guard mayChangeSong() else { return }
            studio.open(song)
        }
        finish()
    }

    private func importDropped(_ drop: SongDrop) {
        guard mayChangeSong() else { return }
        if studio.importDropped(drop) {
            reload()
            finish()
        } else {
            claimImportError()
        }
    }

    /// New song and Import song…, the "+" menu's two rows in the sheet's
    /// toolbar and the sidebar's header.
    @ViewBuilder
    private var addMenuItems: some View {
        Button {
            guard mayChangeSong() else { return }
            let previous = studio.song.id
            studio.newSong()
            switch NewSongFromLibrary.after(previousSongID: previous, currentSongID: studio.song.id) {
            case .close: finish()
            case .showSaveFailure: claimStorageError()
            }
        } label: {
            Label("New song", systemImage: "doc.badge.plus")
        }
        Button {
            guard mayChangeSong() else { return }
            showingImporter = true
        } label: {
            Label("Import song…", systemImage: "square.and.arrow.down")
        }
    }

    // MARK: Sidebar

    /// The Mac's sidebar: a SONGS header with the same "+" menu, then a row
    /// per song. The open song is marked with the transport's ▸ and its name
    /// in bold, the way the editor marks a selected pattern, rather than a
    /// coloured row band; right-click has every per-song action.
    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("SONGS")
                    .chipFont(12, weight: .bold)
                    .foregroundStyle(Theme.dim)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    addMenuItems
                } label: {
                    Image(systemName: "plus")
                        .symbolFont(15, weight: .semibold)
                        .foregroundStyle(Theme.text)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(PressDimStyle())
                #if os(macOS)
                .menuIndicator(.hidden)
                #endif
                .fixedSize()
                .accessibilityLabel("Add")
                .chipHelp("New song or import one")
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .frame(height: 48)

            Rectangle()
                .fill(Theme.grid.opacity(0.5))
                .frame(height: 1)

            if songs.isEmpty {
                Text("No songs yet. Songs save themselves as you go.")
                    .chipFont(12, weight: .regular)
                    .foregroundStyle(Theme.dim)
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(songs) { song in
                            sidebarRow(song)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.automatic)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.background)
        // Dropping a song file here imports it, as in the sheet.
        .dropDestination(for: SongDrop.self) { drops, _ in
            guard let drop = drops.first else { return false }
            DispatchQueue.main.async { importDropped(drop) }
            return true
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            SongDropBorder(isTargeted: dropTargeted)
        }
    }

    private func sidebarRow(_ listed: Song) -> some View {
        let isOpen = listed.id == studio.song.id
        // The open song as it is now: its name is typed in the title bar and
        // its tempo nudged in the transport, ahead of the next autosave.
        let song = isOpen ? studio.song : listed

        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("▸")
                .chipFont(13, weight: .bold)
                .foregroundStyle(Theme.accentGreen)
                .opacity(isOpen ? 1 : 0)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(song.name)
                    .chipFont(13, weight: isOpen ? .bold : .medium)
                    .foregroundStyle(isOpen ? Theme.text : Theme.text.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(sidebarDetail(song))
                    .chipFont(10, weight: .regular)
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { open(listed) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { open(listed) }
        .draggable(SongFile(song: listed))
        .contextMenu {
            renameAction(listed)
            duplicateAction(listed)
            shareAction(listed)
            Divider()
            deleteAction(listed)
        }
    }

    /// The sheet's detail line, fitted to the sidebar: the date without its
    /// year when it's this year's.
    private func sidebarDetail(_ song: Song) -> String {
        let sameYear = Calendar.current.isDate(song.modified, equalTo: Date(), toGranularity: .year)
        let date = sameYear
            ? song.modified.formatted(.dateTime.month(.abbreviated).day())
            : song.modified.formatted(.dateTime.month(.abbreviated).year())
        return "\(Format.bpm(song.tempo)) · \(Format.count(song.patterns.count, "pattern")) · \(date)"
    }

    private func row(_ song: Song) -> some View {
        let isOpen = song.id == studio.song.id

        return Button {
            open(song)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.name)
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(detail(song))
                        .chipFont(11)
                        .foregroundStyle(Theme.dim)
                }
                Spacer()
                if isOpen {
                    Text("OPEN")
                        .chipFont(11, weight: .bold)
                        .foregroundStyle(Theme.accentGreen)
                }
            }
            .contentShape(Rectangle())
        }
        // Without this the List tints the whole label with the accent color and
        // every song title renders blue.
        .buttonStyle(.plain)
        // Drag a song out to Files or another app; the drag writes the same
        // `.chipsong` the share action does.
        .draggable(SongFile(song: song))
        .swipeActions(edge: .leading) {
            ForEach(SongRowActions.leadingSwipe, id: \.self) { swipeAction($0, song) }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Full swipe stays off: a song is not recoverable.
            ForEach(SongRowActions.trailingSwipe, id: \.self) { swipeAction($0, song) }
        }
        // The same actions again, for anyone who reaches for a long press
        // instead — and so rename is discoverable without swiping.
        .contextMenu {
            ForEach(SongRowActions.contextMenu, id: \.self) { action($0, song) }
        }
    }

    private func swipeAction(_ kind: SongRowAction, _ song: Song) -> some View {
        action(kind, song)
            // Without an explicit tint, the NavigationStack's `.tint(Theme.text)`
            // wins and the destructive swipe renders white instead of red.
            .tint(kind == .delete ? .red : Theme.panelHigh)
            // VoiceOver already gets these from the list cell; see
            // `SongRowActions.swipeButtonsHiddenFromAccessibility`.
            .accessibilityHidden(SongRowActions.swipeButtonsHiddenFromAccessibility)
    }

    @ViewBuilder
    private func action(_ kind: SongRowAction, _ song: Song) -> some View {
        switch kind {
        case .rename: renameAction(song)
        case .duplicate: duplicateAction(song)
        case .share: shareAction(song)
        case .delete: deleteAction(song)
        }
    }

    // One definition per action, shared by the swipes and the long-press menu
    // so the two entrances can't drift apart.

    private func renameAction(_ song: Song) -> some View {
        Button {
            guard song.id != studio.song.id || mayChangeSong() else { return }
            renameText = song.name
            renaming = song
        } label: {
            Label("Rename", systemImage: "pencil")
        }
    }

    private func duplicateAction(_ song: Song) -> some View {
        Button {
            studio.duplicate(song)
            claimStorageError()
            reload()
        } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }
    }

    private func shareAction(_ song: Song) -> some View {
        Button {
            studio.share(song)
            claimShareError()
        } label: {
            Label("Share song file", systemImage: "square.and.arrow.up")
        }
    }

    private func deleteAction(_ song: Song) -> some View {
        // Asks first rather than acting on the tap — a song is not recoverable.
        Button(role: .destructive) {
            guard song.id != studio.song.id || mayChangeSong() else { return }
            pendingDelete = song
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    private func detail(_ song: Song) -> String {
        // Monospace is wider than the proportional caption this used to be, so
        // the clock is dropped to keep the line from wrapping: with it, a
        // 16-pattern song wrapped onto a second line on a 375pt phone.
        return "\(Format.bpm(song.tempo)) · \(Format.count(song.patterns.count, "pattern")) · \(song.modified.formatted(date: .abbreviated, time: .omitted))"
    }
}
