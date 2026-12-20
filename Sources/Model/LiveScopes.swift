import Foundation
import Observation

/// The editor's oscilloscopes: whether they're shown, and what each one
/// draws right now.
@Observable
final class LiveScopes {
    static let key = "showsScopes"

    /// A strip above the grid. Kept between launches.
    private(set) var shown: Bool
    /// The whole editor under the transport, opened by tapping the strip.
    private(set) var fillsScreen = false
    /// Nothing has sounded for a while, so the traces are flat and needn't
    /// be redrawn until `wake()`.
    private(set) var resting = true

    @ObservationIgnored private let ring: ScopeRing
    @ObservationIgnored private let defaults: UserDefaults
    /// The widest each track has swung since it was first drawn, by the
    /// track's own id so a reorder or an undone delete keeps its scale.
    @ObservationIgnored private var reaches: [UUID: Float] = [:]
    /// Which track each place in the ring was last drawn for, and when that
    /// changed: until the old one's sound has passed, it isn't this track's.
    @ObservationIgnored private var occupants: [Int: UUID] = [:]
    @ObservationIgnored private var movedAt: [Int: Date] = [:]
    @ObservationIgnored private var wokeAt = Date.distantPast

    init(ring: ScopeRing, defaults: UserDefaults) {
        self.ring = ring
        self.defaults = defaults
        shown = defaults.bool(forKey: Self.key)
        ring.isOn = shown
    }

    func setShown(_ on: Bool) {
        guard on != shown else { return }
        shown = on
        ring.isOn = on
        defaults.set(on, forKey: Self.key)
        if on { wake() } else { fillsScreen = false }
    }

    func setFillsScreen(_ full: Bool) {
        fillsScreen = full && shown
    }

    // MARK: Resting

    /// Something is about to sound.
    func wake(now: Date = Date()) {
        wokeAt = now
        if resting { resting = false }
    }

    /// Quieter than this is drawn as flat: 80 dB below full scale.
    private static let quiet: Float = 0.0001

    /// As far back as any trace reads.
    private static let drawable = ScopeTrace.length(for: ScopeWindow.lane)

    /// Rests once playback is over and the last note has died away, out of
    /// everything a trace could still draw. Waits a second after waking, since
    /// a note takes a buffer or two to arrive.
    func settle(isPlaying: Bool, now: Date = Date()) {
        guard !resting, !isPlaying, now.timeIntervalSince(wokeAt) > 1 else { return }
        for track in 0..<Chip.maxTracks
        where ScopeTrace.reach(of: ring.latest(track: track, count: Self.drawable)[...]) > Self.quiet {
            return
        }
        resting = true
    }

    // MARK: Traces

    /// Heights left to right, -1...1, of what `track` is sounding now.
    func points(track index: Int, id: UUID, window: ScopeTrace.Window, pitched: Bool, now: Date = Date()) -> [Float] {
        let near = ring.latest(track: index, count: ScopeTrace.length(for: window))
        var reach = reaches[id] ?? 0
        if settledIn(index, id: id, now: now) {
            reach = max(reach, ScopeTrace.reach(of: near.suffix(ScopeTrace.reachLength)))
            reaches[id] = reach
        }
        return ScopeTrace.points(near, reach: reach > Self.quiet ? reach : 0, window: window,
                                 pitched: pitched, newest: true)
    }

    /// Long enough for a reorder to reach the audio thread and the sound
    /// before it to leave the stretch a scale is measured over.
    private static let movedSeconds = 0.25

    private func settledIn(_ index: Int, id: UUID, now: Date) -> Bool {
        if let before = occupants[index], before != id { movedAt[index] = now }
        occupants[index] = id
        guard let moved = movedAt[index] else { return true }
        return now.timeIntervalSince(moved) > Self.movedSeconds
    }
}
