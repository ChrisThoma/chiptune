import Foundation

/// Why a rename would be refused, so the Rename alert can say so instead of
/// only greying its button out. Built from the same rules as
/// `SongRename.isAllowed`, which the button and `Studio.rename` read.
extension SongRename {
    enum Refusal: Equatable {
        /// Nothing left once trimmed. The empty field says it.
        case blank
        /// Another song has this name, in any case, or the clipped name is
        /// one (`finalName`).
        case taken

        /// The line under the field, or nil when the field already shows it.
        var message: String? {
            switch self {
            case .blank: return nil
            case .taken: return SongRename.takenMessage
            }
        }
    }

    static let takenMessage = "Another song already has this name."

    /// nil when renaming `renaming` to `typed` would take effect.
    static func refusal(for typed: String, renaming: UUID?,
                        existing: [(id: UUID, name: String)]) -> Refusal? {
        if finalName(typed).isEmpty { return .blank }
        return isAllowed(typed, renaming: renaming, existing: existing) ? nil : .taken
    }
}
