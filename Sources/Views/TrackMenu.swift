import Foundation

/// The Mac's right-click menu on a track header: the sound column's Duplicate,
/// Clear and Delete, the speaker button's Mute, and a one-column move.
///
/// Only the list and its rules live here, so they can be tested without
/// opening a menu; `MacTrackMenu` turns them into an `NSMenu`. The labels are
/// the sound column's, in the title case Mac menus use, with "…" on the two
/// rows that ask before acting.
enum TrackMenu {
    enum Action: Equatable {
        case duplicate
        /// Names its pattern when the menu opens, for the reason
        /// `Studio.clearTrack(_:in:)` gives: the confirmation resolves later,
        /// and in SONG mode the playhead moves the selection meanwhile.
        case clear(pattern: Int)
        case delete
        case toggleMute
        /// The final index, as `Studio.moveTrack(from:to:)` takes it.
        case move(to: Int)
    }

    struct Item: Equatable {
        let action: Action
        let title: String
        let isEnabled: Bool
        let isDestructive: Bool
    }

    /// The rows for `track`, in sections a divider separates. Empty for a
    /// track that isn't there. `canChangeSong` is the menu bar's rule
    /// (`EditorPresentation.canChangeSong`): false dims every row.
    static func sections(track: Int, song: Song, pattern: Int, canChangeSong: Bool) -> [[Item]] {
        guard song.tracks.indices.contains(track) else { return [] }
        let patternName = song.patterns[safe: pattern]?.name ?? ""
        let muted = song.tracks[track].muted
        let lastTrack = song.tracks.count - 1

        func item(_ action: Action, _ title: String, enabled: Bool = true,
                  destructive: Bool = false) -> Item {
            Item(action: action, title: title, isEnabled: canChangeSong && enabled,
                 isDestructive: destructive)
        }

        return [
            [
                item(.duplicate, "Duplicate Track", enabled: song.canAddTrack),
                item(.clear(pattern: pattern), "Clear Track in Pattern \(patternName)…",
                     enabled: song.patterns.indices.contains(pattern), destructive: true),
                item(.delete, "Delete Track…", enabled: song.tracks.count > 1, destructive: true),
            ],
            [
                item(.toggleMute, muted ? "Unmute" : "Mute"),
            ],
            [
                item(.move(to: track - 1), "Move Left",
                     enabled: song.canReorderTracks && track > 0),
                item(.move(to: track + 1), "Move Right",
                     enabled: song.canReorderTracks && track < lastTrack),
            ],
        ]
    }

    /// Whether a chosen row may still act: checked again when it's picked,
    /// against the song as it is then, the way the menu bar's commands guard
    /// on `canChangeSongNow` as well as dimming. A clear keeps the pattern it
    /// was raised for, so it's matched by that pattern, not the one on screen.
    static func allows(_ action: Action, track: Int, song: Song, pattern: Int, canChangeSong: Bool) -> Bool {
        let shownPattern: Int
        if case .clear(let raisedFor) = action { shownPattern = raisedFor } else { shownPattern = pattern }
        return sections(track: track, song: song, pattern: shownPattern, canChangeSong: canChangeSong)
            .joined()
            .contains { $0.action == action && $0.isEnabled }
    }
}
