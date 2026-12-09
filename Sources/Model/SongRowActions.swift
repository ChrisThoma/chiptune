/// The actions on a row of the Songs list, and which surface offers each.
/// The swipes and the long-press menu share one definition per action in
/// SongListView; this says where each one appears.
enum SongRowAction: CaseIterable, Equatable {
    case rename, duplicate, share, delete
}

enum SongRowActions {
    static let leadingSwipe: [SongRowAction] = [.duplicate, .rename]
    static let trailingSwipe: [SongRowAction] = [.delete, .share]
    static let contextMenu: [SongRowAction] = [.rename, .duplicate, .share, .delete]

    /// SwiftUI's List on iOS publishes each swipe button to accessibility
    /// twice: once from the button itself and once from the list cell's swipe
    /// configuration, so VoiceOver listed every action two times (seen on
    /// iOS 27.0, 2026-12-08). Hiding the swipe buttons from accessibility
    /// leaves the cell's copy, one per action. The swipe itself looks and
    /// works the same, and the long-press menu adds no custom actions.
    static let swipeButtonsHiddenFromAccessibility = true

    /// The custom actions VoiceOver offers on a row, given the above.
    static var accessibilityActions: [SongRowAction] {
        let swipes = leadingSwipe + trailingSwipe
        return swipeButtonsHiddenFromAccessibility ? swipes : swipes + swipes
    }
}
