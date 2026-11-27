import Foundation
@testable import Chiptune

/// A pasteboard that lives in memory, so the copy and paste tests neither
/// read nor clobber whatever the person running them has copied.
final class FakeCellPasteboard: CellPasteboard {
    var data: Data?
    var text: String?

    func setContents(cells: Data, text: String) {
        data = cells
        self.text = text
    }

    func cellsData() -> Data? { data }
    func string() -> String? { text }
    var hasCells: Bool { data != nil }
    var hasText: Bool { text != nil }
}
