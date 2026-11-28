import SwiftUI

/// The track a Clear confirmation was raised for, and the pattern it will
/// empty, both taken when it was raised rather than read again when it
/// resolves.
///
/// The track, because the docked sound column stays alive while the grid's
/// headers keep changing `studio.selectedTrack` underneath it, so a live read
/// at confirm time could act on whatever track got selected while the dialog
/// was still up. The pattern, for the same reason one dimension up: in SONG
/// mode the playhead moves `studio.selectedPattern` at every arrangement
/// boundary, so a live read would empty the track in whichever pattern
/// happened to be sounding at confirm time.
struct TrackClearTarget: Equatable {
    let track: Int
    let pattern: Int
}

extension View {
    /// The Clear and Delete track confirmations, shared by the sound column
    /// and the Mac's right-click menu on a track header so both ask the same
    /// question and act the same way. Each host owns its own pending state
    /// and reports it under its own surfaces, so one closing never clears
    /// the other's report.
    ///
    /// `beforeDelete` runs before the track goes; the sound sheet dismisses
    /// itself there.
    func trackConfirmations(studio: Studio,
                            pendingClear: Binding<TrackClearTarget?>,
                            pendingDelete: Binding<Int?>,
                            clearSurface: SongBoundPresenters.Surface = .trackClear,
                            deleteSurface: SongBoundPresenters.Surface = .trackDelete,
                            beforeDelete: @escaping () -> Void = {}) -> some View {
        self
            .reportsPresentation(clearSurface, isPresented: pendingClear.wrappedValue != nil, studio: studio)
            .reportsPresentation(deleteSurface, isPresented: pendingDelete.wrappedValue != nil, studio: studio)
            .alert(
                pendingClear.wrappedValue.map { "Clear this track in pattern \(studio.song.patterns[safe: $0.pattern]?.name ?? "")?" } ?? "",
                isPresented: Binding(isPresenting: pendingClear)) {
                if let target = pendingClear.wrappedValue {
                    Button("Clear track", role: .destructive) {
                        studio.clearTrack(target.track, in: target.pattern)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(ConfirmationCopy.clearTrack)
            }
            .alert(
                pendingDelete.wrappedValue.map { ConfirmationCopy.deleteTrackTitle(studio.song.fullLabel(for: $0)) } ?? "",
                isPresented: Binding(isPresenting: pendingDelete)) {
                if let target = pendingDelete.wrappedValue {
                    Button("Delete track", role: .destructive) {
                        // Dismiss first and remove on the next main-actor turn, so
                        // SwiftUI never re-renders a sheet's bindings against
                        // the deleted index.
                        beforeDelete()
                        DispatchQueue.main.async { studio.removeTrack(at: target) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(ConfirmationCopy.deleteTrack)
            }
    }
}
