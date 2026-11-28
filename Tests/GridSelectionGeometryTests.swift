import XCTest
@testable import Chiptune

/// Where a pointer on the step rows lands, and where a selection's outline
/// is drawn. The grid lays its rows out by hand (inset, step numbers, then
/// columns 2pt apart; rows 2pt apart under 4pt of padding), so the drag and
/// the outline both come from that arithmetic, tested here rather than
/// through the view.
final class GridSelectionGeometryTests: XCTestCase {

    /// Phone-sized numbers: 28pt step numbers, 60pt columns, 30pt rows.
    private let grid = GridSelectionGeometry(columnWidth: 60, rowHeight: 30, gutterWidth: 28,
                                             trackCount: 4, stepCount: 16)

    /// The first column starts after the inset, the step numbers and a gap.
    private var firstColumnX: CGFloat { GridPinning.rowInset + 28 + GridPinning.columnGap }

    func testTheFirstCellsCorners() {
        let top = GridFollow.verticalPadding
        XCTAssertEqual(grid.cell(at: CGPoint(x: firstColumnX + 1, y: top + 1)),
                       CellPosition(track: 0, step: 0))
        XCTAssertEqual(grid.cell(at: CGPoint(x: firstColumnX + 59, y: top + 29)),
                       CellPosition(track: 0, step: 0))
    }

    func testColumnsAndRowsStepByTheirSizePlusTheGap() {
        let x = firstColumnX + 2 * 62 + 10
        let y = GridFollow.verticalPadding + 5 * 32 + 10
        XCTAssertEqual(grid.cell(at: CGPoint(x: x, y: y)), CellPosition(track: 2, step: 5))
    }

    /// The 2pt gaps belong to the cell before them, so a drag across a seam
    /// never flickers to nothing.
    func testAGapCountsAsTheCellBeforeIt() {
        let x = firstColumnX + 61
        let y = GridFollow.verticalPadding + 31
        XCTAssertEqual(grid.cell(at: CGPoint(x: x, y: y)), CellPosition(track: 0, step: 0))
    }

    /// A drag that runs off any edge keeps selecting up to that edge: over
    /// the step numbers is the first track, below the last row the last step.
    func testPointsOutsideTheCellsClampToTheNearestEdge() {
        XCTAssertEqual(grid.cell(at: CGPoint(x: 0, y: -50)), CellPosition(track: 0, step: 0))
        XCTAssertEqual(grid.cell(at: CGPoint(x: 5000, y: 5000)), CellPosition(track: 3, step: 15))
    }

    func testNoCellsMeansNoCell() {
        let empty = GridSelectionGeometry(columnWidth: 60, rowHeight: 30, gutterWidth: 28,
                                          trackCount: 0, stepCount: 16)
        XCTAssertNil(empty.cell(at: CGPoint(x: 50, y: 50)))
    }

    /// The outline sits just outside the selected cells: from the first
    /// cell's top left to the last cell's bottom right, grown by the inset.
    func testTheOutlineWrapsTheSelectedCells() {
        let range = CellRange(tracks: 1...2, steps: 4...7)
        let frame = grid.outline(of: range)
        let inset = GridSelectionGeometry.outlineOutset
        XCTAssertEqual(frame.minX, firstColumnX + 62 - inset)
        XCTAssertEqual(frame.minY, GridFollow.verticalPadding + 4 * 32 - inset)
        XCTAssertEqual(frame.width, 60 * 2 + 2 + inset * 2)
        XCTAssertEqual(frame.height, 30 * 4 + 2 * 3 + inset * 2)
    }

    /// Round trip: the middle of any outlined cell hits that cell.
    func testTheOutlinesCellsAreTheOnesHit() {
        let range = CellRange(tracks: 3...3, steps: 15...15)
        let frame = grid.outline(of: range)
        XCTAssertEqual(grid.cell(at: CGPoint(x: frame.midX, y: frame.midY)),
                       CellPosition(track: 3, step: 15))
    }
}
