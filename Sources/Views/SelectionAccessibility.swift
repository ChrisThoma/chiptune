import SwiftUI

/// VoiceOver's half of the highlight on the selected track header, the current
/// piano key and an armed REST. The fill alone told a sighted user which one
/// was picked; without the trait VoiceOver read every header and every key
/// the same.
enum SelectionAccessibility {
    static func traits(selected: Bool) -> AccessibilityTraits {
        selected ? [.isButton, .isSelected] : .isButton
    }

    /// A grid cell inside the cell selection (Shift+arrows, a Mac drag) reads
    /// as selected; the dashed outline round them is hidden from VoiceOver.
    static func gridCellTraits(selection: CellRange?, track: Int, step: Int) -> AccessibilityTraits {
        traits(selected: selection?.contains(track: track, step: step) ?? false)
    }
}
