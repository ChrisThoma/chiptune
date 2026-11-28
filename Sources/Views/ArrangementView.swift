import SwiftUI
#if os(iOS)
import UIKit
#endif
import UniformTypeIdentifiers

enum ArrangementCapacityAnnouncement {
    static func shouldAnnounce(previouslyExceeded: Bool, nowExceeds: Bool) -> Bool {
        !previouslyExceeded && nowExceeds
    }
}

/// The Edit pill's decisions, kept apart from the view so the label can only
/// ever be derived from the same `EditMode` value that drives the rows.
enum ArrangementEditToggle {
    static func toggled(_ mode: EditMode) -> EditMode {
        mode == .inactive ? .active : .inactive
    }

    static func isEditing(_ mode: EditMode) -> Bool { mode == .active }

    static func title(_ mode: EditMode) -> String {
        isEditing(mode) ? "Done editing" : "Edit"
    }
}

/// Identifies a dragged section row for pointer/trackpad reorder outside of
/// Edit mode. `EditButton` + `.onMove` still handle touch reordering; this is
/// the trackpad/mouse path HIG 4.6 asks for. The UTType is created on the fly
/// rather than declared in Info.plist: the drag never leaves this app, so
/// nothing outside this process needs to resolve the identifier. The Mac's
/// arrangement strip (`ArrangementStripView`) drags the same payload.
struct DraggedSection: Codable, Transferable {
    let id: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .chiptuneArrangementSection)
    }
}

extension UTType {
    static var chiptuneArrangementSection: UTType {
        UTType(exportedAs: "dev.individuation.chiptune.arrangement-section")
    }
}

/// The song's play order: a list of sections, each naming a pattern and how
/// many times it repeats. SONG mode walks this list from the top and loops.
struct ArrangementView: View {
    @Bindable var studio: Studio
    /// Presented in an iPad-shaped window, where this arrives as a popover
    /// over the ARR button rather than as a sheet. Passed in rather than read
    /// from the environment, which reports a popover's or a sheet's contents
    /// as compact whatever the window behind it is.
    var regularWidth = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showingGuide = false
    /// The one source of truth for edit mode. The system `EditButton` read its
    /// own copy of the environment, which went stale after a reorder rebuilt
    /// the rows, so the pill and the rows disagreed.
    private var editMode: EditMode {
        get { studio.editingArrangement ? .active : .inactive }
        nonmutating set { studio.setEditingArrangement(ArrangementEditToggle.isEditing(newValue)) }
    }
    private var editModeBinding: Binding<EditMode> {
        Binding(get: { editMode }, set: { editMode = $0 })
    }
    private var capacityWarning: String {
        "More than \(Chip.maxChain) plays — sections past that won't sound."
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(studio.song.arrangement.enumerated()), id: \.element.id) { position, section in
                        row(position: position, section: section)
                            // A song needs at least one section, and the model
                            // refuses to remove the last one — it just puts a
                            // fresh one back. Don't offer a delete that would
                            // silently do nothing.
                            .deleteDisabled(studio.song.arrangement.count <= 1)
                    }
                    .onDelete { studio.removeSection(at: $0) }
                    .onMove { studio.moveSection(from: $0, to: $1) }

                    Menu {
                        ForEach(studio.song.patterns) { pattern in
                            Button("Pattern \(pattern.name)") {
                                studio.addSection(patternID: pattern.id)
                            }
                        }
                    } label: {
                        // The row's own content inset, not the label, was the
                        // last dead strip: a full-width label still stops 16pt
                        // short of the cell's trailing edge. Zero the row insets
                        // and re-apply the 16pt as padding inside the tappable
                        // shape, so the shape reaches the real edge while the
                        // text stays aligned with the section rows above.
                        Label("Add section", systemImage: "plus")
                            .padding(.horizontal, 16)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .chipMenuStyle()
                    .listRowInsets(EdgeInsets())
                } header: {
                    Text("Play order")
                } footer: {
                    Text(summary)
                }

                if studio.song.exceedsChainCapacity {
                    Section {
                        Label(capacityWarning, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                Section {
                    Text("Each section plays one pattern. Repeat it to hold a section for longer, and drag to reorder. Switch the transport to SONG to hear the whole thing; PATT keeps looping just the pattern you're editing.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            #if os(iOS)
            .environment(\.editMode, editModeBinding)
            #endif
            .onChange(of: studio.song.exceedsChainCapacity) { exceeded, nowExceeds in
                guard ArrangementCapacityAnnouncement.shouldAnnounce(
                    previouslyExceeded: exceeded,
                    nowExceeds: nowExceeds
                ) else { return }
                #if os(iOS)
                UIAccessibility.post(notification: .announcement,
                                     argument: capacityWarning)
                #else
                AccessibilityNotification.Announcement(capacityWarning).post()
                #endif
            }
            // Without these the List keeps its translucent system background
            // and the grid shows through the sheet. SongListView does the same.
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            #if os(iOS)
            .navigationTitle("Arrangement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: Self.editPlacement) { editPill }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 0) {
                        Text("Arrangement").font(.headline).lineLimit(1)
                        HelpGuideButton { showingGuide = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            #else
            // A Mac popover draws no navigation toolbar, which took Edit (the
            // only way to delete a section here) and the guide with it. The
            // same three items as a header row instead.
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: 0) {
                    editPill
                    Spacer(minLength: 8)
                    Text("Arrangement").font(.headline).lineLimit(1)
                    HelpGuideButton { showingGuide = true }
                    Spacer(minLength: 8)
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background(Theme.background)
            }
            #endif
            .helpGuide(isPresented: $showingGuide, start: .arrangement, studio: studio)
        }
        .compactSheetDetents(!regularWidth)
        // Regular width means this arrived as a popover, which has no detents
        // and takes whatever size its content states. Taller than the default
        // because the play order is a list that grows.
        .popoverSized(regularWidth, idealHeight: 560)
        .preferredColorScheme(.dark)
    }

    #if os(iOS)
    private static let editPlacement = ToolbarItemPlacement.navigationBarLeading
    #endif

    private var editPill: some View {
        Button {
            editMode = ArrangementEditToggle.toggled(editMode)
        } label: {
            if ArrangementEditToggle.isEditing(editMode) {
                Image(systemName: "checkmark")
            } else {
                Text("Edit")
            }
        }
        .accessibilityLabel(ArrangementEditToggle.title(editMode))
    }

    private var summary: String {
        let song = studio.song
        return "\(Format.count(Set(song.chain).count, "pattern")) · \(song.arrangementSteps) steps · \(Format.clock(song.arrangementDuration)) at \(Format.bpm(song.tempo))"
    }

    private func row(position: Int, section: SongSection) -> some View {
        let index = studio.song.patternIndex(id: section.patternID)
        let pattern = index.flatMap { studio.song.patterns[safe: $0] }
        // Keyed on the section, not the pattern: a pattern used by two sections
        // lit both of them at once, which read as playback never leaving the
        // first one.
        let playing = studio.isPlaying && studio.songMode && studio.playingSection == position

        // Width budget: on a 375 pt iPhone SE in edit mode the delete circle
        // and drag handle leave roughly 50 pt less than a Pro Max row. The
        // marker sharing the number slot, the tight spacing, the gapless
        // Spacer and the compact repeat label recover that without touching
        // the Menu's or Stepper's tappable size; the name scales before it
        // would ever truncate.
        #if os(macOS)
        let leadingView = HStack(spacing: 6) {
            // A Mac List has no edit-mode delete circle, so Edit shows this
            // in its place; the last section can't go, as on iOS.
            if studio.editingArrangement {
                Button {
                    studio.removeSection(at: IndexSet(integer: position))
                } label: {
                    Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .disabled(studio.song.arrangement.count <= 1)
                .accessibilityLabel("Delete section \(position + 1)")
            }
            leading(ArrangementRowLeading.content(position: position, playing: playing))
        }
        #else
        let leadingView = leading(ArrangementRowLeading.content(position: position, playing: playing))
        #endif
        // The Spacer shares the Menu's slot so it costs no HStack gap of
        // its own, without widening the Menu's tappable label.
        let menuView = HStack(spacing: 0) {
            patternMenu(position: position, section: section, pattern: pattern, playing: playing)
            Spacer(minLength: 0)
        }
        .layoutPriority(1)
        let repeatsText = Text("×\(section.repeats)")
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
            .fixedSize()
            .accessibilityHidden(true)
        let stepper = PlainStepper(value: Binding(get: { section.repeats },
                                                  set: { studio.setSection(section.id, repeats: $0) }),
                                   range: 1...SongSection.maxRepeats,
                                   accessibilityLabel: RepeatsAccessibility.label(position: position),
                                   accessibilityValue: RepeatsAccessibility.value(section.repeats))
        return Group {
            switch ArrangementRowLayout.choose(for: dynamicTypeSize) {
            case .oneLine:
                HStack(spacing: 6) {
                    leadingView
                    menuView
                    repeatsText
                    stepper
                }
            case .twoLines:
                // Accessibility sizes: the pattern letter, number and count
                // each get a full line's width instead of sharing one.
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        leadingView
                        menuView
                    }
                    HStack(spacing: 6) {
                        Spacer(minLength: 0)
                        repeatsText
                        stepper
                    }
                }
            }
        }
        .contentShape(Rectangle())
        // Attached to the row container, not the Menu or Stepper, so tapping
        // either still opens the picker / steps the count instead of starting
        // a drag.
        .draggable(DraggedSection(id: section.id))
        .dropDestination(for: DraggedSection.self) { dragged, _ in
            guard let dragged = dragged.first,
                  let draggedIndex = studio.song.arrangement.firstIndex(where: { $0.id == dragged.id })
            else { return false }
            let destination = ArrangementReorder.destination(draggedIndex: draggedIndex, overIndex: position)
            studio.moveSection(from: IndexSet(integer: draggedIndex), to: destination)
            return true
        }
    }

    private func patternMenu(position: Int, section: SongSection, pattern: Pattern?, playing: Bool) -> some View {
        Menu {
            ForEach(studio.song.patterns) { candidate in
                Button(candidate.name) { studio.setSection(section.id, patternID: candidate.id) }
            }
        } label: {
            HStack(spacing: 5) {
                Text(pattern?.name ?? "?")
                    .font(.system(.body, design: .monospaced).bold())
                    // Names are capped at 6 characters, so they must never
                    // wrap; edit mode's delete/drag controls squeeze the row.
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: Theme.innerRadius).fill(Color.secondary.opacity(0.18)))
        }
        .chipMenuStyle()
        .accessibilityLabel("Section \(position + 1), pattern \(pattern?.name ?? "none")")
        .accessibilityValue(PatternChipAccessibility.value(playing: playing, isEmpty: pattern?.isEmpty ?? true) ?? "")
    }

    /// The section number, or the green playing marker in its place.
    @ViewBuilder
    private func leading(_ content: ArrangementRowLeading) -> some View {
        Group {
            switch content {
            case .number(let number):
                Text(number)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            case .playingMarker:
                Image(systemName: "speaker.wave.2.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
            }
        }
        .frame(minWidth: 18, alignment: .trailing)
        .fixedSize()
    }
}
