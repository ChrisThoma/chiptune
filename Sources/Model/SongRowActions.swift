import Foundation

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

    /// SwiftUI's List on iOS 27 publishes each swipe button to accessibility
    /// twice: once from the button itself and once from the list cell's swipe
    /// configuration, so VoiceOver listed every action two times (seen on
    /// iOS 27.0, 2026-12-08). Hiding the swipe buttons from accessibility
    /// leaves the cell's copy, one per action. Earlier iOS versions were not
    /// seen doubling, so they keep the buttons. The Mac hides them as it did
    /// when this was added. The swipe itself looks and works the same, and
    /// the long-press menu adds no custom actions.
    static func hidesSwipeButtonsFromAccessibility(isMac: Bool, iOSMajorVersion: Int) -> Bool {
        isMac || iOSMajorVersion >= 27
    }

    /// The custom actions VoiceOver offers on a row, given the above. Where
    /// the List doubles the swipes, the hidden buttons leave one copy; where
    /// it doesn't, the visible buttons are the only copy.
    static func accessibilityActions(isMac: Bool, iOSMajorVersion: Int) -> [SongRowAction] {
        leadingSwipe + trailingSwipe
    }

    static var swipeButtonsHiddenFromAccessibility: Bool {
        hidesSwipeButtonsFromAccessibility(isMac: runningOnMac, iOSMajorVersion: iOSMajorVersion)
    }

    static var accessibilityActions: [SongRowAction] {
        accessibilityActions(isMac: runningOnMac, iOSMajorVersion: iOSMajorVersion)
    }

    private static var runningOnMac: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    private static var iOSMajorVersion: Int {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    }
}
