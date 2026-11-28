import Foundation

/// What the Mac's arrangement strip shows: one block per section, which
/// block is outlined as the one being edited, which shows the green ▶ in
/// SONG playback, the trailing "N sections · m:ss" summary, and where a
/// dropped block lands. Pure, so `ArrangementStripTests` pins it; the view
/// (`ArrangementStripView`) only draws it.
enum ArrangementStrip {
    struct Block: Equatable, Identifiable {
        let id: UUID
        let position: Int
        let name: String
        let repeats: String
        let repeatCount: Int
        /// The pattern this section plays, or nil when it names one the
        /// song no longer has.
        let patternIndex: Int?
        let editing: Bool
        let sounding: Bool

        var accessibilityLabel: String {
            let times = repeatCount == 1 ? "plays once" : "plays \(repeatCount) times"
            return "Section \(position + 1), pattern \(name), \(times)"
        }

        var accessibilityValue: String {
            sounding ? "Playing" : (editing ? "Editing" : "")
        }
    }

    /// The section sounding now, keyed on the section (as the popover's
    /// marker is), so a pattern used twice lights only the one playing.
    static func soundingSection(isPlaying: Bool, songMode: Bool,
                                playingSection: Int, sectionCount: Int) -> Int? {
        guard isPlaying, songMode, (0..<sectionCount).contains(playingSection) else { return nil }
        return playingSection
    }

    /// The one section outlined as being edited. The grid shows a pattern,
    /// not a section, so when several sections play it this picks the one
    /// the person is looking at: the sounding one if it plays that pattern,
    /// then the block they last clicked, then the first that plays it.
    static func editedSection(_ arrangement: [SongSection], selectedPatternID: UUID?,
                              sounding: Int?, clicked: UUID?) -> Int? {
        guard let selectedPatternID else { return nil }
        if let sounding, arrangement.indices.contains(sounding),
           arrangement[sounding].patternID == selectedPatternID {
            return sounding
        }
        if let clicked, let index = arrangement.firstIndex(where: { $0.id == clicked }),
           arrangement[index].patternID == selectedPatternID {
            return index
        }
        return arrangement.firstIndex { $0.patternID == selectedPatternID }
    }

    static func blocks(song: Song, selectedPattern: Int, sounding: Int?, clicked: UUID?) -> [Block] {
        let selectedID = song.patterns.indices.contains(selectedPattern) ? song.patterns[selectedPattern].id : nil
        let edited = editedSection(song.arrangement, selectedPatternID: selectedID,
                                   sounding: sounding, clicked: clicked)
        return song.arrangement.enumerated().map { position, section in
            let index = song.patternIndex(id: section.patternID)
            return Block(id: section.id,
                         position: position,
                         name: index.map { song.patterns[$0].name } ?? "?",
                         repeats: "×\(section.repeats)",
                         repeatCount: section.repeats,
                         patternIndex: index,
                         editing: position == edited,
                         sounding: position == sounding)
        }
    }

    static func summary(song: Song) -> String {
        "\(Format.count(song.arrangement.count, "section")) · \(clock(song.arrangementDuration))"
    }

    /// Whole minutes and seconds, rounded: the strip is too narrow for the
    /// popover's tenths.
    static func clock(_ seconds: TimeInterval) -> String {
        let whole = Int(max(seconds, 0).rounded())
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    enum DropTarget: Equatable {
        /// Dropped on the block at this position.
        case block(Int)
        /// Dropped on the + block or the empty strip after the last block.
        case end(count: Int)
    }

    /// The `Studio.moveSection(from:to:)` destination for a drop.
    static func destination(draggedIndex: Int, target: DropTarget) -> Int {
        switch target {
        case .block(let over):
            return ArrangementReorder.destination(draggedIndex: draggedIndex, overIndex: over)
        case .end(let count):
            return count
        }
    }

    /// The `moveSection` destination for Move Left (-1) or Move Right (+1),
    /// or nil at that end of the strip.
    static func nudge(from index: Int, by delta: Int, count: Int) -> Int? {
        let target = index + delta
        guard (0..<count).contains(index), (0..<count).contains(target), delta != 0 else { return nil }
        return ArrangementReorder.destination(draggedIndex: index, overIndex: target)
    }
}
