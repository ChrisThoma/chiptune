import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The step grid: one column per track, one row per step.
///
/// A song can hold up to `Chip.maxTracks` tracks, so the columns keep a usable
/// tap width and the whole grid scrolls sideways once they stop fitting.
/// Keeps the step-number column at the leading edge of a grid that scrolls
/// sideways: each label is shifted by how far the grid has scrolled.
enum GridPinning {
    /// The rows' leading inset, before the step number.
    static let rowInset: CGFloat = 6
    /// The gap between the step number and the first column, and between columns.
    static let columnGap: CGFloat = 2

    /// The cursor ring's stroke, centred on the cell's edge.
    static let cursorRingWidth: CGFloat = 2

    static func labelOffset(scrollX: CGFloat) -> CGFloat { max(0, scrollX) }

    /// How much of the grid's leading edge the pinned step numbers hide once
    /// it scrolls: the inset, the gutter and the gap after it.
    static func stripWidth(gutterWidth: CGFloat) -> CGFloat {
        rowInset + gutterWidth + columnGap
    }

    /// How far left of a column an arrow-key reveal keeps clear: the strip
    /// plus the ring's outer half, so a column revealed from the left lands
    /// beside the backing with its whole cursor ring showing.
    static func revealClearance(gutterWidth: CGFloat) -> CGFloat {
        stripWidth(gutterWidth: gutterWidth) + cursorRingWidth / 2
    }

    /// The step label's opaque backing, in the label's own coordinates. Once
    /// the grid scrolls it spans the whole strip, so a column sliding under
    /// shows neither in the inset before the label nor in the gap after it.
    /// At rest it's the gutter alone: nothing is underneath, and the first
    /// column's edge stroke and cursor ring spill into the gap.
    static func backing(gutterWidth: CGFloat, scrollX: CGFloat) -> (leading: CGFloat, width: CGFloat) {
        guard scrollX > 0 else { return (leading: 0, width: gutterWidth) }
        return (leading: -rowInset, width: stripWidth(gutterWidth: gutterWidth))
    }

    /// Where the selection outline starts showing, in the rows' own space.
    /// Once the grid scrolls the pinned strip covers the columns up to here,
    /// and an outline drawn over the rows would otherwise cross the step
    /// numbers. At rest nothing is clipped: the outline may spill into the gap.
    static func outlineClipMinX(gutterWidth: CGFloat, scrollX: CGFloat) -> CGFloat {
        guard scrollX > 0 else { return 0 }
        return scrollX + stripWidth(gutterWidth: gutterWidth)
    }
}

/// Where the grid scrolls sideways when the song or its track count changes
/// under it: to the selected track, so the column notes go into is on screen.
/// An import, a song switch, an undone delete or a duplicate all select a
/// track that need not be the last one, and the grid used to be left at its
/// trailing edge with that header scrolled out of sight. An Undo or Redo that
/// hands the selection to another track is brought on screen the same way,
/// and a Left or Right arrow just far enough to show the cursor's column.
enum GridReveal {
    struct Trigger: Equatable {
        var songID: UUID
        var trackCount: Int
        var selectedTrack: Int
        var reveal: Studio.RevealRequest
    }

    enum Target: Equatable {
        /// The last track and the "+" beside it.
        case trailingEdge
        /// Centred in the row.
        case track(Int)
        /// Scrolled only as far as it takes to show the whole column, and not
        /// at all if it's already showing.
        case nearest(Int)
    }

    /// Nil leaves the scroll where the user put it: a delete or an edit that
    /// adds no column has nothing new to show, and a selection moved by a
    /// tap, a reorder drag or playback is scrolled by whatever moved it.
    static func target(from old: Trigger, to new: Trigger) -> Target? {
        let last = max(new.trackCount - 1, 0)
        let selected = min(max(new.selectedTrack, 0), last)
        let songOrCountChanged = new.songID != old.songID || new.trackCount > old.trackCount
        let requested = new.reveal != old.reveal
        if requested, new.reveal.reason == .cursor, !songOrCountChanged {
            return .nearest(selected)
        }
        let undoMovedSelection = requested && new.reveal.reason == .undoRedo
            && new.selectedTrack != old.selectedTrack
        guard songOrCountChanged || undoMovedSelection else { return nil }
        return selected == last ? .trailingEdge : .track(selected)
    }
}

/// What puts the step rows back at step 01 when it changes: another pattern,
/// or another song. Songs open on pattern 0, so a song opened from Songs, a
/// New song or the one after a delete left the pattern index where it was and
/// the grid where playback had scrolled it, with 01 out of sight.
struct GridTop: Equatable {
    var song: UUID
    var pattern: Int
}

/// Whether playback drags the step rows along with the playhead. Only when
/// the pattern's rows don't all fit: a 16-step pattern on an iPhone shows
/// about half its rows, and used to play off screen under a "more than 16
/// steps" rule, while one that fits (iPad) stays where the user left it. Even
/// then, only when the playing row leaves the view; see `anchor`.
enum GridFollow {
    /// The rows' gap and the stack's padding above and below, as `steps` lays them out.
    static let rowSpacing: CGFloat = 2
    static let verticalPadding: CGFloat = 4

    static func contentHeight(steps: Int, rowHeight: CGFloat) -> CGFloat {
        guard steps > 0 else { return verticalPadding * 2 }
        return CGFloat(steps) * rowHeight + CGFloat(steps - 1) * rowSpacing + verticalPadding * 2
    }

    static func follows(steps: Int, rowHeight: CGFloat, viewportHeight: CGFloat) -> Bool {
        contentHeight(steps: steps, rowHeight: rowHeight) > viewportHeight
    }

    /// Where a step's scroll lands, or nil to leave the grid where it is.
    ///
    /// Only a playing row that's clipped or off screen moves the grid, and
    /// then to the top, so the rows after it are in view for the rest of the
    /// page. Re-centring on every step nudged a 13-inch iPad in portrait, one
    /// row short of fitting, up and down all bar long; now it moves at the
    /// last row and at the wrap. `scrollY` is nil where the offset can't be
    /// read (iOS 17), which centres on every step as before.
    static func anchor(playhead: Int, steps: Int, rowHeight: CGFloat,
                       viewportHeight: CGFloat, scrollY: CGFloat?) -> UnitPoint? {
        guard follows(steps: steps, rowHeight: rowHeight, viewportHeight: viewportHeight)
        else { return nil }
        guard let scrollY else { return .center }
        return inView(playhead, rowHeight: rowHeight, viewportHeight: viewportHeight, scrollY: scrollY) ? nil : .top
    }

    private static func inView(_ step: Int, rowHeight: CGFloat, viewportHeight: CGFloat, scrollY: CGFloat) -> Bool {
        let top = verticalPadding + CGFloat(step) * (rowHeight + rowSpacing)
        // Half a point either way, for offsets that land a fraction off.
        return top >= scrollY - 0.5 && top + rowHeight <= scrollY + viewportHeight + 0.5
    }

    /// Whether a grid that went from one height to a shorter one cut off a
    /// step that was in view, as the oscilloscopes coming on can.
    static func cutsOff(step: Int, rowHeight: CGFloat, scrollY: CGFloat?,
                        from old: CGFloat, to new: CGFloat) -> Bool {
        guard new < old else { return false }
        guard let scrollY else { return true }
        return inView(step, rowHeight: rowHeight, viewportHeight: old, scrollY: scrollY)
            && !inView(step, rowHeight: rowHeight, viewportHeight: new, scrollY: scrollY)
    }

    /// How long a follow scroll animates: half a step, up to 0.15 s. One that
    /// outlasts its step is still moving when the next step asks for another,
    /// and SwiftUI drops that one — at 132 BPM the wrap back to 00 was lost
    /// every other bar, leaving the grid scrolled down with 00 out of sight.
    static func scrollDuration(tempo: Double) -> Double {
        let step = 60 / (max(tempo, 1) * Double(Chip.stepsPerBeat))
        return min(0.15, step / 2)
    }
}

/// Reports the horizontal scroll offset where the system can (iOS 18+); on
/// iOS 17 the step labels simply scroll with the grid as they always did.
private struct HorizontalOffsetReader: ViewModifier {
    @Binding var offset: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.x + geometry.contentInsets.leading
            } action: { _, new in
                offset = new
            }
        } else {
            content
        }
    }
}

/// The step rows' vertical scroll offset, where the system can report it
/// (iOS 18+). Left nil on iOS 17, where playback centres on every step.
private struct VerticalOffsetReader: ViewModifier {
    @Binding var offset: CGFloat?

    func body(content: Content) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, new in
                offset = new
            }
        } else {
            content
        }
    }
}

struct GridView: View {
    @Bindable var studio: Studio
    /// Row height, gutter and column floor all grow on iPad; see `ChipLayout`.
    @Environment(\.chipLayout) private var layout

    private var rowHeight: CGFloat { layout.gridRowHeight }
    private var gutterWidth: CGFloat { layout.gridGutterWidth }
    private let addColumnWidth: CGFloat = ChipLayout.addColumnWidth

    /// Reorder mode, entered by a long press on a track header. Held by the
    /// studio so a rebuilt grid (a Duo pose change) keeps it; switching songs
    /// ends it.
    private var reordering: Bool { studio.reorderingTracks }
    /// The header under the finger while a reorder drag is live.
    @State private var drag: HeaderDrag?
    /// How far the grid is scrolled sideways; the step labels counter it.
    @State private var scrollX: CGFloat = 0
    /// The step rows' visible height, for deciding whether playback scrolls.
    @State private var stepsViewportHeight: CGFloat = 0
    /// How far the step rows are scrolled, for whether the playing row is in view.
    @State private var stepsScrollY: CGFloat?

    private struct HeaderDrag: Equatable {
        var id: UUID
        var source: Int
        var translation: CGFloat
        /// The column the drag has reached. Stored rather than derived so a
        /// change of it, and only that, animates the neighbors aside.
        var destination: Int
    }

    /// Header and cell columns sit 2 pt apart, so one column over is this far.
    private func columnStep(_ columnWidth: CGFloat) -> CGFloat { columnWidth + 2 }

    var body: some View {
        GeometryReader { geo in
            let columnWidth = columnWidth(forAvailable: geo.size.width)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(spacing: 0) {
                        header(columnWidth: columnWidth)
                        if studio.scopes.shown { scopeStrip(columnWidth: columnWidth) }
                        steps(columnWidth: columnWidth)
                    }
                }
                .modifier(HorizontalOffsetReader(offset: $scrollX))
                .onChange(of: studio.song.tracks.count) { _, _ in
                    if !studio.song.canReorderTracks { endReordering() }
                }
                // A new track lands selected at the trailing edge, past where
                // the row was clipped — without this the column (and the "+"
                // beside it) is off screen with nothing hinting that the
                // header scrolls. A song swap, an undone delete or an Undo
                // that moves the selection picks a column anywhere in the
                // row; that one is brought on screen. An arrow key nudges
                // the row only as far as the cursor's column needs.
                .onChange(of: revealTrigger) { old, new in
                    guard let target = GridReveal.target(from: old, to: new) else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        switch target {
                        case .trailingEdge:
                            proxy.scrollTo(GridView.trailingEdgeID, anchor: .trailing)
                        case .track(let index):
                            // Centred, so a column next to either end clamps
                            // to that end with the step numbers showing.
                            if let id = studio.song.tracks[safe: index]?.id {
                                proxy.scrollTo(id, anchor: .center)
                            }
                        case .nearest(let index):
                            // No anchor: the least scroll that shows the
                            // whole of the column's cursor frame.
                            if let id = studio.song.tracks[safe: index]?.id {
                                proxy.scrollTo(CursorFrameID(track: id), anchor: nil)
                            }
                        }
                    }
                }
            }
        }
        .task { await selectForScreenshotIfAsked() }
        // The header and step columns are fixed-width chrome: past this size
        // names truncate to "…" and step numbers to "•••".
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .background(Theme.background)
        .overlay(alignment: .bottom) {
            if reordering { reorderBar.transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        // A different song has different tracks.
        .onChange(of: studio.song.id) { _, _ in endReordering() }
    }

    private func beginReordering() {
        guard studio.song.canReorderTracks, !reordering else { return }
        Haptics.reorderBegan()
        withAnimation(.snappy(duration: 0.25)) { studio.beginReorderingTracks() }
    }

    private func endReordering() {
        guard reordering else { return }
        withAnimation(.snappy(duration: 0.25)) {
            studio.endReorderingTracks()
            drag = nil
        }
    }

    /// Says what the mode is for and how to leave it. Pinned to the bottom of
    /// the grid rather than scrolled with the header row, so Done is still on
    /// screen with eight tracks scrolled sideways.
    private var reorderBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.left.and.right")
                .symbolFont(14)
                .foregroundStyle(Theme.dim)
                .accessibilityHidden(true)
            Text("Drag a track's name to move it")
                .font(.subheadline)
                .foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            Button {
                endReordering()
            } label: {
                Text(ControlLabel.reorderDone)
                    .chipFont(14)
                    .foregroundStyle(Theme.onLight)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 36)
                    .background(Capsule().fill(Theme.text))
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: Theme.trayRadius)
                .fill(Theme.panelHigh)
                .shadow(color: .black.opacity(0.5), radius: 12, y: 4)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .accessibilityElement(children: .contain)
    }

    /// Scroll target for the header row's trailing edge.
    static let trailingEdgeID = "gridTrailingEdge"
    /// The step rows' stack, for scrolling back to its top.
    static let stepsTopID = "gridStepsTop"

    /// Scroll target for a column the arrow keys move the cursor onto.
    private struct CursorFrameID: Hashable { var track: UUID }

    private var revealTrigger: GridReveal.Trigger {
        GridReveal.Trigger(songID: studio.song.id, trackCount: studio.song.tracks.count,
                           selectedTrack: studio.selectedTrack,
                           reveal: studio.revealRequest)
    }

    /// Tracks share the width evenly while they fit; past that they take the
    /// minimum and the row overflows into the horizontal scroll.
    private func columnWidth(forAvailable width: CGFloat) -> CGFloat {
        layout.gridColumnWidth(available: width, tracks: studio.song.tracks.count,
                                canAddTrack: studio.song.canAddTrack)
    }

    private func header(columnWidth: CGFloat) -> some View {
        HStack(spacing: GridPinning.columnGap) {
            // Height-constrained so it doesn't stretch the header row.
            Color.clear.frame(width: gutterWidth, height: 1)
            ForEach(Array(studio.song.tracks.enumerated()), id: \.element.id) { index, track in
                let lifted = drag?.id == track.id
                TrackHeader(studio: studio, index: index, reordering: reordering, lifted: lifted,
                            move: { destination in move(index, to: destination) })
                    .frame(width: columnWidth)
                    // What an arrow key scrolls into view: the column plus
                    // the strip the pinned step numbers cover, so a column
                    // revealed from the left lands beside them, not under.
                    .background(alignment: .trailing) {
                        Color.clear
                            .frame(width: columnWidth + GridPinning.revealClearance(gutterWidth: gutterWidth),
                                   height: 1)
                            .id(CursorFrameID(track: track.id))
                    }
                    // The track's own identity, the same one the ForEach
                    // keys on, so a reorder doesn't rebuild the header.
                    .id(track.id)
                    .offset(x: columnOffset(index: index, id: track.id, columnWidth: columnWidth))
                    .zIndex(lifted ? 1 : 0)
                    // Simultaneous, so the name and mute buttons inside keep
                    // their taps; a short press never reaches the duration.
                    // Masked off in the mode, where it has nothing to start.
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.45)
                            .onEnded { _ in beginReordering() },
                        including: reordering ? .subviews : .all)
                    .gesture(reorderDrag(index: index, id: track.id, columnWidth: columnWidth),
                             including: reordering ? .all : .subviews)
            }
            if studio.song.canAddTrack {
                addTrackButton.frame(width: addColumnWidth)
                    // Kept in place rather than removed, so the columns don't
                    // resize under a drag; just out of play until Done.
                    .disabled(reordering)
                    .opacity(reordering ? 0.3 : 1)
            }
        }
        .id(GridView.trailingEdgeID)
        .padding(.horizontal, GridPinning.rowInset)
        .padding(.bottom, 4)
    }

    /// An oscilloscope over each column. Tapping any of them fills the screen.
    private func scopeStrip(columnWidth: CGFloat) -> some View {
        Button {
            // A name being typed gives up the keyboard before it's covered,
            // or it takes it back when the scopes close.
            HardwareKeyCapture.reclaimNow()
            withAnimation(.easeOut(duration: 0.2)) { studio.scopes.setFillsScreen(true) }
        } label: {
            LiveTraces(studio: studio, paused: studio.scopes.fillsScreen) { redraw in
                HStack(spacing: GridPinning.columnGap) {
                    Color.clear.frame(width: gutterWidth, height: 1)
                    ForEach(Array(studio.song.tracks.enumerated()), id: \.element.id) { index, track in
                        redraw.trace(track, at: index, window: ScopeWindow.strip, lineWidth: 1.5)
                            .padding(.horizontal, 3)
                            .frame(width: columnWidth)
                            .offset(x: columnOffset(index: index, id: track.id, columnWidth: columnWidth))
                    }
                    if studio.song.canAddTrack {
                        Color.clear.frame(width: addColumnWidth, height: 1)
                    }
                }
            }
            .frame(height: layout.scopeStripHeight)
            .padding(.horizontal, GridPinning.rowInset)
            .padding(.bottom, ChipLayout.scopeStripGap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(reordering)
        .accessibilityLabel("Oscilloscopes")
        .accessibilityHint("Fills the screen with them")
    }

    private var addTrackButton: some View {
        Menu {
            ForEach(ChannelKind.allCases, id: \.self) { kind in
                Button(kind.fullName) { studio.addTrack(kind: kind) }
            }
        } label: {
            Image(systemName: "plus")
                .chipFont(15)
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity)
                .frame(height: layout.trackHeaderHeight)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: Theme.panelRadius)
                        .fill(Theme.panel)
                )
        }
        .chipMenuStyle()
        .hoverEffect(.highlight)
        .accessibilityLabel("Add track")
        .chipHelp(.addTrack)
    }

    private func steps(columnWidth: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: GridFollow.rowSpacing) {
                    ForEach(0..<studio.patternLength, id: \.self) { step in
                        row(step: step, columnWidth: columnWidth)
                            .id(step)
                    }
                }
                .padding(.vertical, GridFollow.verticalPadding)
                // The rows with their top padding, so going back to the top
                // lands where a fresh grid starts; step 0's own top is the
                // padding further down.
                .id(GridView.stepsTopID)
                .coordinateSpace(.named(GridView.cellsSpace))
                .overlay(alignment: .topLeading) {
                    selectionOutline(columnWidth: columnWidth)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .mask(alignment: .topLeading) {
                            Rectangle().padding(.leading, GridPinning.outlineClipMinX(
                                gutterWidth: gutterWidth, scrollX: scrollX))
                        }
                }
                #if os(macOS)
                .simultaneousGesture(selectDrag(columnWidth: columnWidth))
                #endif
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                // The next note would land out of sight.
                if studio.cursorShown, !showsPlayhead,
                   GridFollow.cutsOff(step: studio.selectedStep, rowHeight: rowHeight, scrollY: stepsScrollY,
                                      from: stepsViewportHeight, to: height) {
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(studio.selectedStep, anchor: .center)
                    }
                }
                stepsViewportHeight = height
            }
            .modifier(VerticalOffsetReader(offset: $stepsScrollY))
            .onChange(of: studio.playhead) { _, step in
                guard showsPlayhead,
                      let anchor = GridFollow.anchor(playhead: step, steps: studio.patternLength,
                                                     rowHeight: rowHeight,
                                                     viewportHeight: stepsViewportHeight,
                                                     scrollY: stepsScrollY) else { return }
                withAnimation(.easeOut(duration: GridFollow.scrollDuration(tempo: studio.song.tempo))) {
                    proxy.scrollTo(step, anchor: anchor)
                }
            }
            // A pattern switch (yours, or the arrangement's) should put you at
            // the top of the new block rather than wherever you last scrolled,
            // and so should a different song: see `GridTop`.
            .onChange(of: GridTop(song: studio.song.id, pattern: studio.selectedPattern)) { _, _ in
                proxy.scrollTo(GridView.stepsTopID, anchor: .top)
            }
            // An arrow key that walks the cursor off the bottom of the visible
            // rows has to bring the grid with it. Yields to the playhead while
            // that's running rather than the two fighting over the offset.
            .onChange(of: studio.selectedStep) { _, step in
                guard studio.cursorShown, !showsPlayhead else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(step, anchor: .center)
                }
            }
        }
        // In reorder mode the notes are along for the ride, not for editing:
        // dimmed, and a tap anywhere on them means "done" rather than writing
        // a note the user can't see they were about to write.
        .opacity(reordering ? 0.4 : 1)
        .overlay {
            if reordering {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { endReordering() }
                    .accessibilityHidden(true)
            }
        }
    }

    // MARK: Selection

    /// The step rows' own space, which `GridSelectionGeometry` measures in.
    private static let cellsSpace = "GridCells"

    private func selectionGeometry(columnWidth: CGFloat) -> GridSelectionGeometry {
        GridSelectionGeometry(columnWidth: columnWidth, rowHeight: rowHeight, gutterWidth: gutterWidth,
                              trackCount: studio.song.tracks.count, stepCount: studio.patternLength)
    }

    /// A 2pt white dashed line round the selected cells. Drawn over them and
    /// never hit, so the cells under it still take clicks.
    @ViewBuilder
    private func selectionOutline(columnWidth: CGFloat) -> some View {
        if let range = studio.selection, !reordering {
            let frame = selectionGeometry(columnWidth: columnWidth).outline(of: range)
            RoundedRectangle(cornerRadius: Theme.cellRadius + GridSelectionGeometry.outlineOutset)
                .stroke(Theme.text, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    #if os(macOS)
    /// Dragging across cells selects the rectangle from where the drag began
    /// to where the pointer is. A Mac only: on a touch screen the same drag
    /// scrolls the rows. Started inside one cell and let go there it is a
    /// click, which the cell itself answers.
    private func selectDrag(columnWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(GridView.cellsSpace))
            .onChanged { value in
                guard !reordering else { return }
                let geometry = selectionGeometry(columnWidth: columnWidth)
                guard let anchor = geometry.cell(at: value.startLocation),
                      let head = geometry.cell(at: value.location) else { return }
                studio.select(from: anchor, to: head)
            }
    }
    #endif

    /// `-shotSelection YES`: the Mac screenshot opens with two tracks by four
    /// steps selected, as a drag would leave them.
    private func selectForScreenshotIfAsked() async {
        guard ScreenshotMode.flag("shotSelection") else { return }
        // After the launch's song has opened and laid out.
        try? await Task.sleep(for: .seconds(1))
        studio.select(from: CellPosition(track: 0, step: 4), to: CellPosition(track: 1, step: 7))
    }

    // MARK: Reordering

    /// Where column `index` draws while a drag is live: the dragged one under
    /// the finger, the ones it has passed slid over to make room.
    private func columnOffset(index: Int, id: UUID, columnWidth: CGFloat) -> CGFloat {
        guard let drag else { return 0 }
        if drag.id == id { return drag.translation }
        return TrackReorder.offset(for: index, dragging: drag.source, to: drag.destination,
                                   columnStep: columnStep(columnWidth))
    }

    /// Global space: the header moves by `.offset` as it's dragged, so a
    /// local translation would chase its own tail.
    private func reorderDrag(index: Int, id: UUID, columnWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                let destination = TrackReorder.destination(
                    from: index, translation: value.translation.width,
                    columnStep: columnStep(columnWidth), count: studio.song.tracks.count)
                let next = HeaderDrag(id: id, source: index,
                                      translation: value.translation.width,
                                      destination: destination)
                if let drag, drag.destination != destination {
                    Haptics.reorderStep()
                    withAnimation(.snappy(duration: 0.2)) { self.drag = next }
                } else {
                    drag = next
                }
            }
            .onEnded { _ in
                guard let drag else { return }
                move(drag.source, to: drag.destination)
            }
    }

    /// One `moveTrack` per drop. Animated together with clearing the drag, so
    /// the dropped column settles from under the finger into its new slot
    /// instead of jumping there.
    private func move(_ source: Int, to destination: Int) {
        withAnimation(.snappy(duration: 0.25)) {
            studio.moveTrack(from: source, to: destination)
            drag = nil
        }
    }

    /// In SONG mode the sequencer can be somewhere else entirely, so the
    /// highlight only runs when the pattern on screen is the one sounding.
    private var showsPlayhead: Bool {
        studio.isPlaying && studio.playingPattern == studio.selectedPattern
    }

    private func row(step: Int, columnWidth: CGFloat) -> some View {
        let backing = GridPinning.backing(gutterWidth: gutterWidth, scrollX: scrollX)
        return HStack(spacing: GridPinning.columnGap) {
            Text(StepLabel.text(step))
                .chipFont(11)
                .foregroundStyle(step % 4 == 0 ? Theme.text : Theme.dim)
                .frame(width: gutterWidth, height: rowHeight)
                // Pinned: counter the horizontal scroll, over an opaque
                // backing so cells slide underneath instead of through. It
                // carries the playhead highlight, so the playing row stays
                // lit across the strip rather than going dark under it.
                .background(alignment: .leading) {
                    rowHighlight(step: step)
                        .background(Theme.background)
                        .frame(width: backing.width)
                        .offset(x: backing.leading)
                }
                .offset(x: GridPinning.labelOffset(scrollX: scrollX))
                .zIndex(2)

            ForEach(Array(studio.song.tracks.enumerated()), id: \.element.id) { index, track in
                GridCell(studio: studio, track: index, step: step, width: columnWidth)
                    .frame(width: columnWidth)
                    // The notes travel with the header, so it's plain the
                    // whole part is moving and not just its name.
                    .offset(x: columnOffset(index: index, id: track.id, columnWidth: columnWidth))
                    .zIndex(drag?.id == track.id ? 1 : 0)
            }
            if studio.song.canAddTrack {
                Color.clear.frame(width: addColumnWidth, height: 1)
            }
        }
        .padding(.horizontal, GridPinning.rowInset)
        .frame(height: rowHeight)
        .background(rowHighlight(step: step))
    }

    private func rowHighlight(step: Int) -> Color {
        showsPlayhead && studio.playhead == step ? Color.white.opacity(0.14) : Color.clear
    }

}

/// One step on one track.
///
/// Not a `Button` on an empty or REST step, which it was until a beta tester
/// pointed out that the only way to hear what was in a cell was to tap it,
/// and tapping it wrote over it. A long press previews instead, and a `Button`
/// can't carry one: the two fire together, so telling them apart needs a
/// did-long-press flag checked and cleared in the button's own action. A shape
/// with both gestures on it arbitrates properly (the long press cancels the
/// tap rather than racing it) at the cost of putting back the press feedback
/// and the button trait that `.buttonStyle(.plain)` was giving away for free.
///
/// A note is a `Button` with a context menu instead: holding it opens the
/// native menu of pitch effects and Play. The system arbitrates a button and
/// its context menu itself, so the tap never fires when the menu opens, and
/// the button's own press state gives the touch-down feedback.
private struct GridCell: View {
    @Bindable var studio: Studio
    let track: Int
    let step: Int
    /// The column's width, which a marked note shrinks to fit.
    let width: CGFloat

    @State private var pressed = false
    /// `chipFont(12)`'s size, for laying out a name and its mark by hand.
    @ScaledMetric(relativeTo: .body) private var noteSize: CGFloat = 12

    var body: some View {
        // `track` is an index captured when this cell's `ForEach` last ran.
        // If `studio.song.tracks` shrinks — a song switch swaps the whole
        // array while an old cell is still finishing a removal-transition
        // frame — that capture can outlive the array it indexed into, so
        // every read here has to tolerate a now out-of-range index.
        guard let trackModel = studio.song.tracks[safe: track] else {
            return AnyView(Color.clear)
        }
        let note = studio.note(track: track, step: step)
        let effect = studio.effect(track: track, step: step)
        let filled = note != Chip.emptyNote
        let isOff = note == Chip.noteOff
        let muted = trackModel.muted
        // Only once a key press has shown it (`Studio.cursorShown`). On a
        // touch-only session there's nothing moving it, and a ringed cell
        // would read as a selection the user didn't make.
        let atCursor = studio.cursorShown
            && studio.selectedTrack == track
            && studio.selectedStep == step

        // Every ternary lands in an explicitly typed `let`: as one chained
        // expression this body blows Xcode 16.4's type-check budget (CI's
        // compiler), which 26.5 only happens to tolerate.
        let title: String = GridCellText.title(note: note, effect: effect)
        // Muting fades the fill to 35% over near-black, so the dark
        // note text has to flip light or it scores under 2.6:1.
        let titleColor: Color = filled
            ? (muted ? Theme.text.opacity(0.85) : Theme.onLight.opacity(0.85))
            : Theme.dim.opacity(0.6)
        let accent: Color = Theme.color(for: trackModel.kind)
        let fill: Color = filled
            ? (isOff ? Theme.dim : accent).opacity(muted ? 0.35 : 1.0)
            : Theme.rowTint(step: step)
        // White rather than the channel accent: the cursor has to
        // stand out against a cell already filled with that accent.
        let cursorRing: Color = atCursor ? Theme.text : Color.clear

        let face = cellText(title: title, mark: GridCellText.mark(note: note, effect: effect),
                            size: filled ? 12 : 14, color: titleColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: Theme.cellRadius)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cellRadius)
                    .stroke(Theme.grid.opacity(0.6), lineWidth: filled ? 0 : 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cellRadius)
                    .stroke(cursorRing, lineWidth: GridPinning.cursorRingWidth)
            )
            .contentShape(Rectangle())

        let label = "\(studio.song.fullLabel(for: track)) step \(step + 1)"
        let value = GridCellText.accessibilityValue(note: note, effect: effect, muted: muted)
        let traits = SelectionAccessibility.gridCellTraits(selection: studio.selection,
                                                           track: track, step: step)

        if GridCellText.offersEffects(note: note) {
            return AnyView(Button(action: tap) { face }
                .buttonStyle(GridCellPressStyle())
                .hoverEffect(.highlight)
                .contextMenu { effectMenu(current: effect) }
                .accessibilityLabel(label)
                .accessibilityValue(value)
                .accessibilityAddTraits(traits)
                // The menu is out of VoiceOver's reach as a gesture, so each
                // effect is an action of its own, next to Preview.
                .accessibilityActions {
                    Button("Preview") { studio.previewCell(track: track, step: step) }
                    ForEach(NoteEffect.allCases, id: \.self) { option in
                        Button(GridCellText.actionName(option)) { choose(option) }
                    }
                })
        }

        return AnyView(face
            // What `.buttonStyle(.plain)` used to do. Without it a tap has no
            // touch-down feedback at all and the grid reads as a picture.
            .opacity(pressed ? 0.6 : 1)
            .hoverEffect(.highlight)
            // Tap first, long press second. In this order the long press
            // cancels the tap rather than both firing on release.
            .onTapGesture(perform: tap)
            .onLongPressGesture {
                studio.previewCell(track: track, step: step)
            } onPressingChanged: { pressing in
                pressed = pressing
            }
            .accessibilityLabel(label)
            .accessibilityValue(value)
            // A shape with gestures on it exposes as plain text, and there is
            // no reaching a long press with VoiceOver — so the trait and the
            // preview both have to be spelled out.
            .accessibilityAddTraits(traits)
            .accessibilityAction(named: "Preview") {
                studio.previewCell(track: track, step: step)
            })
    }

    /// The name, and after it the effect's mark: a square as tall as the
    /// capitals, sitting on the baseline. A marked note fits the narrowest
    /// phone column; at the largest text sizes name and mark shrink together
    /// rather than losing the mark to an ellipsis. The geometry is
    /// `EffectMark`'s, shared with the video.
    @ViewBuilder
    private func cellText(title: String, mark: NoteEffect?, size: CGFloat, color: Color) -> some View {
        if let mark {
            let scale = EffectMark.fitScale(name: title, effect: mark, fontSize: noteSize,
                                            available: width - EffectMark.cellPadding)
            let fontSize = noteSize * scale
            let side = EffectMark.side(fontSize: fontSize)
            HStack(alignment: .firstTextBaseline, spacing: EffectMark.gap(fontSize: fontSize)) {
                Text(title)
                    .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .fixedSize()
                EffectMarkShape(effect: mark)
                    .stroke(color, style: StrokeStyle(lineWidth: side * EffectMark.lineWidthRatio,
                                                      lineCap: .round, lineJoin: .round))
                    .frame(width: side, height: side)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
            }
            .foregroundStyle(color)
        } else {
            Text(title)
                .chipFont(size)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(color)
                .padding(.horizontal, 2)
        }
    }

    private func tap() {
        #if os(macOS)
        // Shift-click grows the selection from its anchor, or from the
        // cursor, to this cell, and writes nothing.
        if NSEvent.modifierFlags.contains(.shift) {
            studio.extendSelection(to: CellPosition(track: track, step: step))
            return
        }
        #endif
        Haptics.gridCell()
        studio.placeCursor(track: track, step: step)
        studio.toggleCell(track: track, step: step)
    }

    /// Sets the effect and plays the note with it, so the choice is heard.
    private func choose(_ effect: NoteEffect) {
        studio.setEffect(track: track, step: step, effect: effect)
        studio.previewCell(track: track, step: step)
    }

    /// No effect, each effect with its mark, then Play. The current choice
    /// carries the menu's checkmark.
    @ViewBuilder
    private func effectMenu(current: NoteEffect) -> some View {
        Picker("Effect", selection: Binding(get: { current }, set: { choose($0) })) {
            ForEach(NoteEffect.allCases, id: \.self) { option in
                if option == .none {
                    Text(option.name).tag(option)
                } else {
                    Label {
                        Text(option.name)
                    } icon: {
                        EffectMark.image(option)
                    }
                    .tag(option)
                }
            }
        }
        .pickerStyle(.inline)
        Divider()
        Button {
            studio.previewCell(track: track, step: step)
        } label: {
            Label("Play", systemImage: "play.fill")
        }
    }
}

/// The press feedback the shape-with-gestures cells draw by hand, for the
/// note cells that are real buttons.
private struct GridCellPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Track name and mute toggle.
///
/// These were three overlapping tap targets in one thumb-width box, which made
/// them almost impossible to hit. Now there are exactly two, stacked and
/// full-width: the name selects the track (and reopens its sound editor once
/// selected), and the speaker row below it mutes.
///
/// A long press (handled by `GridView`, which owns the mode) switches every
/// header into reorder mode: the name stops being a button so a drag anywhere
/// on the header picks the track up, and the mute row becomes a grip between
/// two arrows for moving one column at a time.
private struct TrackHeader: View {
    @Bindable var studio: Studio
    let index: Int
    var reordering = false
    /// Under the finger in a reorder drag.
    var lifted = false
    /// Moves this track to the given column.
    var move: (Int) -> Void = { _ in }
    @Environment(\.chipLayout) private var layout
    @State private var showingEditor = false
    #if os(macOS)
    /// The right-click menu's Clear and Delete confirmations, kept apart
    /// from the sound column's own so neither clears the other's report.
    @State private var pendingClear: TrackClearTarget?
    @State private var pendingDelete: Int?
    #endif

    /// The two stacked buttons share the header box, keeping the name row a
    /// little taller than the mute row at any size.
    private var nameHeight: CGFloat { (layout.trackHeaderHeight - 14) * 0.53 }
    private var muteHeight: CGFloat { (layout.trackHeaderHeight - 14) * 0.47 }

    var body: some View {
        let track = studio.song.tracks[safe: index]
        let accent = Theme.color(for: track?.kind ?? .pulse1)
        let muted = track?.muted ?? false
        let selected = studio.selectedTrack == index
        let name = studio.song.fullLabel(for: index)

        VStack(spacing: 4) {
            Button {
                // The long press that starts reorder mode lets go on this
                // button, and a plain `Button` fires on release however long
                // it was held. By then the mode is on, so this is where that
                // stray tap is dropped rather than selecting or opening.
                guard !reordering else { return }
                // Every tap demos the sound, whichever of the two things below
                // it also does. A tester tapped along this row expecting to
                // hear what each channel sounded like and got silence.
                studio.previewTrack(index)
                // Already selected? The second tap opens the sound editor —
                // unless the editor is docked in the side column, where it's
                // already on screen showing this track and there's nothing for
                // a second tap to open.
                if selected && !layout.docksInstrumentEditor {
                    showingEditor = true
                } else {
                    studio.selectedTrack = index
                }
            } label: {
                HStack(spacing: 4) {
                    // A column is ~7 characters wide on a four-track phone, so
                    // a name that doesn't fit truncates rather than shrinking
                    // the header out of step with its neighbors.
                    Text(studio.song.label(for: index))
                        .chipFont(13)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if selected && !reordering {
                        Image(systemName: "slider.horizontal.3").symbolFont(9)
                    }
                }
                .foregroundStyle(muted ? Theme.dim : accent)
                .frame(maxWidth: .infinity)
                .frame(height: nameHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            // Out of the way in the mode, so a drag that starts on the name
            // reaches the header's drag gesture instead of a dead button.
            .allowsHitTesting(!reordering)
            .accessibilityLabel(name)
            .chipHelp(ControlHelp.track(name))
            .accessibilityAddTraits(SelectionAccessibility.traits(selected: selected))
            .accessibilityHint(selected && !layout.docksInstrumentEditor
                               ? "Opens sound settings"
                               : "Selects this track")

            if reordering {
                reorderRow
            } else {
                muteButton(muted: muted, name: name)
            }
        }
        .padding(5)
        // A rotation into the side arrangement docks the editor; leaving the
        // popover up as well would show the same controls twice.
        // A different song opening (import by URL) must not leave this
        // editing a track of the song that was replaced.
        .onChange(of: studio.song.id) { _, _ in showingEditor = false }
        .onChange(of: layout.docksInstrumentEditor) { _, docks in
            if docks { showingEditor = false }
        }
        // Escape or Cmd+. from the key catcher. `ContentView` answers the same
        // request for the screens it owns; this one is the header's, so the
        // header closes it, the way Done does.
        .onChange(of: studio.dismissRequests) { _, _ in showingEditor = false }
        // The screenshot shoot opens this from a launch argument. Driven from
        // here rather than from `ContentView` so the shot shows the real
        // presentation for the window it was taken in; see `ScreenshotMode`.
        .task {
            guard index == 0, ScreenshotMode.requested == .instrument,
                  !layout.docksInstrumentEditor else { return }
            showingEditor = true
        }
        .background(
            RoundedRectangle(cornerRadius: Theme.panelRadius)
                .fill(selected ? accent.opacity(0.18) : Theme.panel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.panelRadius)
                .stroke(selected ? accent : Color.clear, lineWidth: 1.5)
        )
        // The mode's outline: every header gets one, in its own color, so the
        // whole row reads as picked up rather than just the selected track.
        .overlay(
            RoundedRectangle(cornerRadius: Theme.panelRadius)
                .strokeBorder(accent.opacity(reordering && !selected ? 0.7 : 0),
                              style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        )
        // The whole box is the drag target in the mode, gaps included.
        .contentShape(RoundedRectangle(cornerRadius: Theme.panelRadius))
        .scaleEffect(lifted ? 1.06 : 1)
        .shadow(color: .black.opacity(lifted ? 0.6 : 0), radius: 10, y: 4)
        // Duplicate and delete used to sit in a long-press menu here; they
        // live in the sound settings now, and the long press reorders. (The
        // Mac offers them again on a right-click, below.) The
        // move is offered to VoiceOver directly, since a drag isn't reachable.
        .accessibilityActions {
            if index > 0 {
                Button("Move left") { move(index - 1) }
            }
            if index < studio.song.tracks.count - 1 {
                Button("Move right") { move(index + 1) }
            }
        }
        #if os(macOS)
        // A right-click gives the sound column's track actions, the mute and
        // the one-column moves. Nothing in reorder mode, where a long press
        // has nothing to offer either.
        .overlay {
            MacTrackMenuCatcher(isEnabled: !reordering,
                                onOpen: { studio.selectedTrack = index },
                                sections: { menuSections },
                                perform: performMenuAction)
        }
        .trackConfirmations(studio: studio, pendingClear: $pendingClear,
                            pendingDelete: $pendingDelete,
                            clearSurface: .trackMenuClear, deleteSurface: .trackMenuDelete)
        // A song opened from Finder while a confirmation is up has other
        // tracks; the question was about the old one.
        .onChange(of: studio.song.id) { _, _ in
            pendingClear = nil
            pendingDelete = nil
        }
        #endif
        .reportsPresentation(.trackSound, isPresented: showingEditor, studio: studio)
        // A popover at regular width, anchored here so the controls sit beside
        // the track they change and the grid stays visible behind them. On a
        // phone this adapts back to the sheet it has always been.
        .popover(isPresented: editorPresented(asSheet: false), attachmentAnchor: .rect(.bounds),
                 arrowEdge: .top) {
            InstrumentEditor(studio: studio, index: index,
                             popover: layout.presentsInstrumentAsPopover)
                .presentationCompactAdaptation(.sheet)
        }
        // The scrolling editor can put this header near the bottom of the
        // window, where a popover hung under it showed only its title strip,
        // so there it is a sheet. A binding each: two presenters on one flag
        // fight over it.
        .sheet(isPresented: editorPresented(asSheet: true)) {
            InstrumentEditor(studio: studio, index: index, popover: false)
        }
    }

    #if os(macOS)
    /// The menu bar's rule: nothing changes the song while a dialog holds
    /// state read from it. Read live, as the menu opens and again as a row
    /// is chosen.
    private var canChangeSongNow: Bool {
        EditorPresentation.canChangeSong(songBoundPresented: studio.songBoundPresenters.isPresented)
    }

    private var menuSections: [[TrackMenu.Item]] {
        TrackMenu.sections(track: index, song: studio.song, pattern: studio.selectedPattern,
                           canChangeSong: canChangeSongNow)
    }

    private func performMenuAction(_ action: TrackMenu.Action) {
        guard TrackMenu.allows(action, track: index, song: studio.song,
                               pattern: studio.selectedPattern,
                               canChangeSong: canChangeSongNow) else { return }
        switch action {
        case .duplicate: studio.duplicateTrack(at: index)
        case .clear(let pattern): pendingClear = TrackClearTarget(track: index, pattern: pattern)
        case .delete: pendingDelete = index
        case .toggleMute: studio.toggleMute(track: index)
        case .move(let destination): move(destination)
        }
    }
    #endif

    /// `showingEditor` seen by one presenter only: the sheet in the
    /// scrolling editor, the popover (a sheet at compact width) elsewhere.
    private func editorPresented(asSheet: Bool) -> Binding<Bool> {
        let mine = layout.presentsOverlaysAsSheets == asSheet
        return Binding(get: { mine && showingEditor },
                       set: { showingEditor = $0 })
    }

    private func muteButton(muted: Bool, name: String) -> some View {
        Button {
            studio.toggleMute(track: index)
        } label: {
            Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .symbolFont(13)
                .foregroundStyle(muted ? Theme.dim : Theme.text)
                .frame(maxWidth: .infinity)
                .frame(height: muteHeight)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: Theme.cellRadius)
                        .fill(muted ? Color.black.opacity(0.35) : Theme.panelHigh)
                )
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        // A label that flips between Mute/Unmute isn't announced after
        // activation; a value change is, so the label stays put and the
        // state moves into a toggle value instead.
        .accessibilityLabel("Mute \(name)")
        .chipHelp(ControlHelp.mute(name, muted: muted))
        .accessibilityValue(muted ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }

    /// Stands in for the mute row in reorder mode. The grip says "drag me";
    /// the arrows are there for a one-column nudge, and for anyone who finds
    /// a sideways drag across a scrolling grid awkward.
    private var reorderRow: some View {
        HStack(spacing: 0) {
            nudge("chevron.left", to: index - 1, enabled: index > 0)
            Image(systemName: "line.3.horizontal")
                .symbolFont(13, weight: .semibold)
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            nudge("chevron.right", to: index + 1,
                  enabled: index < studio.song.tracks.count - 1)
        }
        .frame(height: muteHeight)
        .background(
            RoundedRectangle(cornerRadius: Theme.cellRadius)
                .fill(Theme.panelHigh)
        )
    }

    private func nudge(_ symbol: String, to destination: Int, enabled: Bool) -> some View {
        Button {
            move(destination)
        } label: {
            Image(systemName: symbol)
                .symbolFont(12, weight: .bold)
                .foregroundStyle(enabled ? Theme.text : Theme.dim.opacity(0.4))
                .frame(width: 26)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .disabled(!enabled)
        .chipHelp(destination < index ? .moveLeft : .moveRight)
        // The header already offers these as actions; two copies of each
        // would only lengthen the swipe through the row.
        .accessibilityHidden(true)
    }
}
