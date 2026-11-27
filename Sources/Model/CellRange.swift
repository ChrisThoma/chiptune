import Foundation

/// One cell of the grid: a track (column) and a step (row) of the pattern
/// being edited.
struct CellPosition: Hashable, Codable {
    var track: Int
    var step: Int
}

/// A rectangle of cells in one pattern, the shape a selection takes.
///
/// Always stored normalized, lowest track and step first, so a drag that ran
/// up and to the left names the same rectangle as one that ran down and to
/// the right, and nothing that reads a selection has to care which way the
/// pointer went.
struct CellRange: Equatable {
    let tracks: ClosedRange<Int>
    let steps: ClosedRange<Int>

    init(tracks: ClosedRange<Int>, steps: ClosedRange<Int>) {
        self.tracks = tracks
        self.steps = steps
    }

    /// The rectangle spanned by where a selection started and where it ends
    /// now, in either order.
    init(anchor: CellPosition, head: CellPosition) {
        tracks = min(anchor.track, head.track)...max(anchor.track, head.track)
        steps = min(anchor.step, head.step)...max(anchor.step, head.step)
    }

    /// Every cell of a pattern, or nil for a song with no tracks.
    static func whole(trackCount: Int, length: Int) -> CellRange? {
        guard trackCount > 0, length > 0 else { return nil }
        return CellRange(tracks: 0...(trackCount - 1), steps: 0...(length - 1))
    }

    var width: Int { tracks.count }
    var height: Int { steps.count }
    var cellCount: Int { width * height }
    /// Where a paste into this range starts.
    var topLeft: CellPosition { CellPosition(track: tracks.lowerBound, step: steps.lowerBound) }

    func contains(track: Int, step: Int) -> Bool {
        tracks.contains(track) && steps.contains(step)
    }

    /// The part of the rectangle that lies inside a pattern this wide and
    /// this long, or nil if none of it does.
    ///
    /// A selection outlives the shape it was drawn on: a track can be deleted
    /// or the pattern shortened under it. Clipping rather than discarding
    /// keeps what is still there selected, and nil (not an empty range) is
    /// what "nothing left" looks like, so nobody draws or edits a range with
    /// no cells in it.
    func clipped(trackCount: Int, length: Int) -> CellRange? {
        let lowTrack = max(tracks.lowerBound, 0), highTrack = min(tracks.upperBound, trackCount - 1)
        let lowStep = max(steps.lowerBound, 0), highStep = min(steps.upperBound, length - 1)
        guard lowTrack <= highTrack, lowStep <= highStep else { return nil }
        return CellRange(tracks: lowTrack...highTrack, steps: lowStep...highStep)
    }
}
