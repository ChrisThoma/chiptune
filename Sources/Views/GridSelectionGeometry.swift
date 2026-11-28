import CoreGraphics

/// The step rows' layout as arithmetic: which cell a point on them is over,
/// and where a selection's outline goes. `GridView` lays each row out as the
/// inset, the step number, then the columns `GridPinning.columnGap` apart,
/// and stacks the rows `GridFollow.rowSpacing` apart under
/// `GridFollow.verticalPadding`; points here are in that stack's own space
/// (the rows' content, scrolled with them).
struct GridSelectionGeometry: Equatable {
    var columnWidth: CGFloat
    var rowHeight: CGFloat
    var gutterWidth: CGFloat
    var trackCount: Int
    var stepCount: Int

    /// How far the dashed outline sits outside the selected cells: the 2pt
    /// line clears the cursor ring and the gap between neighbours.
    static let outlineOutset: CGFloat = 2

    private var firstColumnX: CGFloat { GridPinning.rowInset + gutterWidth + GridPinning.columnGap }
    private var columnStep: CGFloat { columnWidth + GridPinning.columnGap }
    private var rowStep: CGFloat { rowHeight + GridFollow.rowSpacing }

    /// The cell under `point`, or the nearest one when the point is off the
    /// cells: over the step numbers is the first track, past the last row
    /// the last step, so a drag that runs off an edge selects up to it. A gap
    /// between cells counts as the cell before it. Nil only with no cells.
    func cell(at point: CGPoint) -> CellPosition? {
        guard trackCount > 0, stepCount > 0 else { return nil }
        let track = Int(((point.x - firstColumnX) / columnStep).rounded(.down))
        let step = Int(((point.y - GridFollow.verticalPadding) / rowStep).rounded(.down))
        return CellPosition(track: min(max(track, 0), trackCount - 1),
                            step: min(max(step, 0), stepCount - 1))
    }

    /// The selection's outline: from the top-left cell's corner to the
    /// bottom-right cell's, grown by `outlineOutset` all round.
    func outline(of range: CellRange) -> CGRect {
        let minX = firstColumnX + CGFloat(range.tracks.lowerBound) * columnStep
        let minY = GridFollow.verticalPadding + CGFloat(range.steps.lowerBound) * rowStep
        let width = CGFloat(range.width) * columnStep - GridPinning.columnGap
        let height = CGFloat(range.height) * rowStep - GridFollow.rowSpacing
        return CGRect(x: minX, y: minY, width: width, height: height)
            .insetBy(dx: -Self.outlineOutset, dy: -Self.outlineOutset)
    }
}
