import Foundation

/// Where a selection started and where it ends now, in the pattern it was
/// made in. Kept as two corners rather than a finished rectangle because
/// Shift+arrows move one corner and leave the other where it is.
struct CellSelectionState: Equatable {
    var anchor: CellPosition
    var head: CellPosition
    /// The pattern the corners belong to. `selectedPattern`'s observer clears
    /// the selection on every change already; the id is the backstop for an
    /// edit that swaps the pattern under an unchanged index (deleting the
    /// pattern before it, say).
    var patternID: UUID
    /// Set while a track move has split the selected tracks apart: the
    /// selection is not shown or acted on, but it remembers its tracks so a
    /// later move or Undo that puts them side by side again brings it back.
    /// Ending reorder mode with it still split clears it.
    var held: Studio.TrackSelectionMemory? = nil
}

/// Selecting a rectangle of cells, and the block edits that act on it.
///
/// Every edit here is exactly one undo step, and an edit that would change
/// nothing records none, so it never wipes Redo. Each writes the pattern in
/// one assignment rather than a cell at a time through `setNote`: the song's
/// observer compares the whole song on every write, and a 64-step paste
/// across eight tracks would otherwise run that comparison 512 times. The
/// audio core is still told about each cell, the way `setNote` tells it, so
/// the edit is heard on the next pass without restarting playback.
extension Studio {

    // MARK: The selection

    /// The selected rectangle, clipped to the pattern as it is now (a track
    /// deleted or the pattern shortened under it trims it), or nil when
    /// nothing is selected. What the grid draws and every block edit acts on.
    var selection: CellRange? {
        guard let state = selectionState, state.held == nil,
              state.patternID == selectedPatternIDForSelection else { return nil }
        return CellRange(anchor: state.anchor, head: state.head)
            .clipped(trackCount: song.tracks.count, length: patternLength)
    }

    var hasSelection: Bool { selection != nil }

    /// Whether Paste has anything to work with, for enabling its menu item.
    /// Asked of the pasteboard without reading it, so drawing a menu never
    /// raises iOS's paste-permission prompt.
    var canPaste: Bool { hasVisibleTarget && pasteboard.mayHaveCells }

    /// Whether there are cells on screen for Cut, Copy and Paste to act on: a
    /// selection, or the cursor, which the grid only draws once a key press
    /// has shown it (`cursorShown`). Without either, a touch-only iPad, or
    /// a pattern just switched to, would edit a cell nobody can see.
    var hasVisibleTarget: Bool {
        guard !song.tracks.isEmpty, !reorderingTracks else { return false }
        return selection != nil || cursorShown
    }

    /// A drag across the grid: `anchor` is where it started, `head` where the
    /// pointer is now. Both are pulled inside the pattern, and the cursor
    /// follows the head so the grid scrolls with the drag and Shift+arrows
    /// carry on from where the pointer let go.
    func select(from anchor: CellPosition, to head: CellPosition) {
        guard let id = selectedPatternIDForSelection, !song.tracks.isEmpty else { return }
        let anchor = clampedToPattern(anchor), head = clampedToPattern(head)
        // Selecting claims the pattern as much as editing it does: in SONG
        // mode the next boundary would otherwise move the grid and drop the
        // selection the person is in the middle of making.
        pinToSelectedPattern()
        selectionState = CellSelectionState(anchor: anchor, head: head, patternID: id)
        selectedTrack = head.track
        selectedStep = head.step
    }

    /// Shift+arrows: grows or shrinks the selection by moving its head, which
    /// starts at the cursor when nothing is selected yet. Stops at the edges,
    /// like the plain arrows.
    func extendSelection(track trackDelta: Int, step stepDelta: Int) {
        guard !reorderingTracks else { return }
        showCursor()
        clampCursor()
        let state = currentSelectionState()
        let from = state?.head ?? CellPosition(track: selectedTrack, step: selectedStep)
        let head = CellPosition(track: from.track + trackDelta, step: from.step + stepDelta)
        select(from: state?.anchor ?? from, to: head)
        if trackDelta != 0 { revealCursorColumn() }
    }

    /// Shift-click: from the existing selection's anchor, or from the cursor.
    func extendSelection(to head: CellPosition) {
        clampCursor()
        let anchor = currentSelectionState()?.anchor
            ?? CellPosition(track: selectedTrack, step: selectedStep)
        select(from: anchor, to: head)
    }

    /// ⌘A: every track and step of the pattern on screen. The cursor stays
    /// where it is, as a text editor's caret does.
    func selectAll() {
        guard !reorderingTracks else { return }
        guard let id = selectedPatternIDForSelection,
              let all = CellRange.whole(trackCount: song.tracks.count, length: patternLength) else { return }
        pinToSelectedPattern()
        selectionState = CellSelectionState(
            anchor: all.topLeft,
            head: CellPosition(track: all.tracks.upperBound, step: all.steps.upperBound),
            patternID: id)
    }

    func clearSelection() {
        if selectionState != nil { selectionState = nil }
    }

    /// Which tracks the selection covers, by id, taken before a change that
    /// can move columns (reorder, duplicate, remove, undo, redo).
    struct TrackSelectionMemory: Equatable {
        let ids: [UUID]
        let ascending: Bool
    }

    func rememberSelectedTracks() -> TrackSelectionMemory? {
        guard let state = selectionState, state.patternID == selectedPatternIDForSelection else { return nil }
        if let held = state.held { return held }
        let range = CellRange(anchor: state.anchor, head: state.head)
        let ids = range.tracks.compactMap { song.tracks[safe: $0]?.id }
        guard !ids.isEmpty else { return nil }
        return TrackSelectionMemory(ids: ids, ascending: state.anchor.track <= state.head.track)
    }

    /// After the columns moved: the selection goes with the tracks the person
    /// selected, keeping its steps. When those tracks no longer sit side by
    /// side (something was moved or duplicated into the middle) it is not
    /// guessed at: with `holdingWhenSplit` (a track move, Undo, Redo) it is
    /// held out of sight until a later move puts them back together, since
    /// moving a track several slots with the header arrows passes through
    /// such an order on the way; otherwise it is cleared. A selection
    /// spanning a track that is gone shrinks to the ones left unless
    /// `shrinking` is false, which clears it.
    func followSelectedTracks(_ memory: TrackSelectionMemory?, shrinking: Bool,
                              holdingWhenSplit: Bool = false) {
        guard let memory, let state = selectionState else { return }
        let now = memory.ids.compactMap { id in song.tracks.firstIndex { $0.id == id } }
        guard !now.isEmpty, shrinking || now.count == memory.ids.count,
              let low = now.min(), let high = now.max() else {
            clearSelection()
            return
        }
        guard high - low + 1 == now.count else {
            if holdingWhenSplit, now.count == memory.ids.count {
                var held = state
                held.held = memory
                selectionState = held
            } else {
                clearSelection()
            }
            return
        }
        let first = memory.ascending ? low : high, last = memory.ascending ? high : low
        selectionState = CellSelectionState(
            anchor: CellPosition(track: first, step: state.anchor.step),
            head: CellPosition(track: last, step: state.head.step),
            patternID: state.patternID)
    }

    /// After undo or redo: a selection reaching into a track or step the
    /// restored song no longer has would be clipped into a different shape
    /// from the one the person drew, so it goes instead.
    func dropSelectionIfItNoLongerFits() {
        guard let state = selectionState else { return }
        // A held selection is kept by track id, not by column; it is checked
        // again when it comes back.
        if state.held != nil {
            if state.patternID != selectedPatternIDForSelection { clearSelection() }
            return
        }
        let drawn = CellRange(anchor: state.anchor, head: state.head)
        if state.patternID != selectedPatternIDForSelection
            || drawn.clipped(trackCount: song.tracks.count, length: patternLength) != drawn {
            clearSelection()
        }
    }

    // MARK: Block edits

    /// Copies the selection, or the cell under the cursor when there is none
    /// (a spreadsheet's rule), to the pasteboard. Not an edit: the song and
    /// the undo history are untouched.
    func copySelection() {
        guard !reorderingTracks else { return }
        guard let range = editRange() else { return }
        pasteboard.write(CellBlock(pattern: pattern, range: range))
    }

    /// Copies, then empties what was copied, as one undo step. The copy
    /// happens even when every cell is already empty, since a block of rests
    /// is still what was asked for; the edit then records nothing.
    func cutSelection() {
        guard !reorderingTracks else { return }
        copySelection()
        deleteSelection()
    }

    /// Empties the selection (notes, note-offs and effects), or the cell
    /// under the cursor when there is none.
    func deleteSelection() {
        guard !reorderingTracks else { return }
        guard let range = editRange() else { return }
        rewrite(range) { _, _, _, _ in (Chip.emptyNote, .none) }
    }

    /// Writes the block on the pasteboard with its top-left corner on the
    /// selection's top-left, or on the cursor with nothing selected. Anything
    /// past the last track or the pattern's last step is dropped. Empty cells
    /// in the block are written too: a block paste replaces the rectangle,
    /// as a tracker's does.
    ///
    /// What was pasted ends up selected, so it can be transposed or copied on
    /// straight away.
    func paste() {
        guard hasVisibleTarget else { return }
        clampCursor()
        guard let block = pasteboard.read(), let id = selectedPatternIDForSelection else { return }
        let origin = selection?.topLeft ?? CellPosition(track: selectedTrack, step: selectedStep)
        let drawn = CellRange(
            anchor: origin,
            head: CellPosition(track: origin.track + block.width - 1, step: origin.step + block.height - 1))
        guard let range = drawn.clipped(trackCount: song.tracks.count, length: patternLength) else { return }
        rewrite(range) { track, step, _, _ in
            (block.note(track: track - origin.track, step: step - origin.step),
             block.effect(track: track - origin.track, step: step - origin.step))
        }
        selectionState = CellSelectionState(
            anchor: range.topLeft,
            head: CellPosition(track: range.tracks.upperBound, step: range.steps.upperBound),
            patternID: id)
    }

    /// Moves every note in the selection (or under the cursor) by `semitones`.
    /// Rests and note-offs have no pitch to move and are skipped; effects stay
    /// on their notes. The noise channel's notes move like any other: they set
    /// its clock rate, so transposing a drum part retunes it the same way it
    /// retunes a melody.
    ///
    /// If any note would leave MIDI 0-127 the whole transpose is refused:
    /// nothing moves and no undo step is recorded. Clipping each note on its
    /// own changed the gaps between them, so Up then Down didn't come back.
    func transposeSelection(by semitones: Int) {
        guard semitones != 0, !reorderingTracks, let range = editRange(),
              canTranspose(range, by: semitones) else { return }
        rewrite(range) { _, _, note, effect in
            guard note >= 0 else { return (note, effect) }
            return (Int8(Int(note) + semitones), effect)
        }
    }

    /// Whether every pitch in `range` stays inside MIDI 0-127 moved by `semitones`.
    private func canTranspose(_ range: CellRange, by semitones: Int) -> Bool {
        guard let rows = song.patterns[safe: selectedPattern]?.rows else { return false }
        for track in range.tracks where rows.indices.contains(track) {
            for step in range.steps where rows[track].indices.contains(step) {
                let note = rows[track][step]
                guard note >= 0 else { continue }
                if !(0...127).contains(Int(note) + semitones) { return false }
            }
        }
        return true
    }

    // MARK: Plumbing

    /// The id of the pattern on screen. Studio's own `selectedPatternID` is
    /// private to its file.
    private var selectedPatternIDForSelection: UUID? {
        song.patterns[safe: selectedPattern]?.id
    }

    /// The stored selection, if it still belongs to the pattern on screen.
    private func currentSelectionState() -> CellSelectionState? {
        guard let state = selectionState, state.held == nil, state.patternID == selectedPatternIDForSelection else { return nil }
        return state
    }

    private func clampedToPattern(_ position: CellPosition) -> CellPosition {
        CellPosition(track: position.track.clamped(to: 0...max(song.tracks.count - 1, 0)),
                     step: position.step.clamped(to: 0...max(patternLength - 1, 0)))
    }

    /// What a block edit acts on: the selection, or the cursor's cell while
    /// the grid shows it.
    private func editRange() -> CellRange? {
        if let selection { return selection }
        guard cursorShown else { return nil }
        clampCursor()
        guard !song.tracks.isEmpty, patternLength > 0 else { return nil }
        let here = CellPosition(track: selectedTrack, step: selectedStep)
        return CellRange(anchor: here, head: here)
    }

    /// Rewrites each cell of `range` in the pattern on screen as `transform`
    /// says (given track, step, note and effect, returning the new note and
    /// effect). One undo step if any cell changes, none if nothing does.
    private func rewrite(_ range: CellRange,
                         _ transform: (Int, Int, Int8, NoteEffect) -> (Int8, NoteEffect)) {
        guard song.patterns.indices.contains(selectedPattern) else { return }
        var edited = song.patterns[selectedPattern]
        var changed: [(track: Int, step: Int, note: Int8, effect: NoteEffect)] = []
        for track in range.tracks where edited.rows.indices.contains(track) {
            for step in range.steps where edited.rows[track].indices.contains(step) {
                let note = edited.rows[track][step]
                let effect = edited.effect(track: track, step: step)
                var (newNote, newEffect) = transform(track, step, note, effect)
                // An effect belongs to a note, as `setNote` has it.
                if newNote < 0 { newEffect = .none }
                guard newNote != note || newEffect != effect else { continue }
                edited.rows[track][step] = newNote
                edited.setEffect(newEffect, track: track, step: step)
                changed.append((track, step, newNote, newEffect))
            }
        }
        guard !changed.isEmpty else { return }
        checkpoint()
        pinToSelectedPattern()
        song.patterns[selectedPattern] = edited
        for cell in changed {
            engine.core.setNote(pattern: selectedPattern, track: cell.track, step: cell.step, note: cell.note)
            engine.core.setEffect(pattern: selectedPattern, track: cell.track, step: cell.step,
                                  effect: cell.effect)
        }
        reconcileRingingVoices()
    }
}

/// The Edit menu's four cell commands, named once so the iPad's responder
/// actions and the Mac's menu items enable and run them the same way.
enum CellEditCommand: CaseIterable {
    case cut, copy, paste, selectAll

    /// Whether the command would do anything. Cut and Copy work on the
    /// selection, or on the cell under the cursor once the grid shows one;
    /// Paste also needs something on the pasteboard.
    func isAvailable(in studio: Studio) -> Bool {
        guard !studio.song.tracks.isEmpty else { return false }
        switch self {
        case .selectAll: return !studio.reorderingTracks
        case .cut, .copy: return studio.hasVisibleTarget
        case .paste: return studio.canPaste
        }
    }

    func perform(on studio: Studio) {
        switch self {
        case .cut: studio.cutSelection()
        case .copy: studio.copySelection()
        case .paste: studio.paste()
        case .selectAll: studio.selectAll()
        }
    }
}
