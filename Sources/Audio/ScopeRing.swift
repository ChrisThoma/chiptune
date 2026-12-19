import Foundation

/// The last moments of each track's own sound, for the editor's oscilloscopes.
///
/// Written by the audio thread and read by the main one under the same
/// contract as `ChipCore`: plain word-sized memory, allocated once, never a
/// lock. A read that races a write gets a sample or two from a buffer later,
/// which a trace redrawn 60 times a second can't show.
final class ScopeRing: @unchecked Sendable {
    /// Frames kept per track, a power of two. About 0.37 s, several times what
    /// one trace reads, so the writer never laps a reader mid-copy.
    static let capacity = 16384

    /// `capacity` samples per track, tracks one after another.
    private let samples: UnsafeMutablePointer<Float>
    /// Frames written since launch. Only the audio thread advances it.
    private let written: UnsafeMutablePointer<Int>
    private let on: UnsafeMutablePointer<Int32>
    /// Where the core renders the parts before they're copied in.
    private let stems: UnsafeMutablePointer<Float>
    private let sliceLength: Int

    init(sliceLength: Int) {
        self.sliceLength = sliceLength
        samples = .allocate(capacity: Chip.maxTracks * ScopeRing.capacity)
        samples.initialize(repeating: 0, count: Chip.maxTracks * ScopeRing.capacity)
        written = .allocate(capacity: 1)
        written.initialize(to: 0)
        on = .allocate(capacity: 1)
        on.initialize(to: 0)
        stems = .allocate(capacity: Chip.maxTracks * sliceLength)
        stems.initialize(repeating: 0, count: Chip.maxTracks * sliceLength)
    }

    deinit {
        samples.deallocate()
        written.deallocate()
        on.deallocate()
        stems.deallocate()
    }

    /// Off, the core renders exactly as it does without scopes and nothing
    /// is written here.
    var isOn: Bool {
        get { on.pointee != 0 }
        set { on.pointee = newValue ? 1 : 0 }
    }

    /// Renders `frames` of the mix into `out`, keeping each track's part.
    /// Runs on the audio thread. `frames` is at most `sliceLength`.
    func render(_ core: ChipCore, frames: Int, into out: UnsafeMutablePointer<Float>) {
        guard isOn, frames <= sliceLength else { return core.render(frames: frames, into: out) }
        // The core writes only the song's own tracks; the rest stay silent,
        // so a track added later doesn't start on a deleted one's sound.
        stems.update(repeating: 0, count: Chip.maxTracks * frames)
        core.render(frames: frames, into: out, stems: stems)
        let start = written.pointee
        let mask = ScopeRing.capacity - 1
        for track in 0..<Chip.maxTracks {
            let part = stems + track * frames
            let lane = samples + track * ScopeRing.capacity
            for i in 0..<frames { lane[(start + i) & mask] = part[i] }
        }
        written.pointee = start + frames
    }

    /// The newest `count` samples of a track, oldest first.
    func latest(track: Int, count: Int) -> [Float] {
        let count = min(max(count, 0), ScopeRing.capacity / 2)
        guard (0..<Chip.maxTracks).contains(track) else { return [Float](repeating: 0, count: count) }
        let mask = ScopeRing.capacity - 1
        let lane = samples + track * ScopeRing.capacity
        let start = written.pointee - count
        // `&` on a negative start still lands in range, on samples that are
        // zero until the first lap.
        return (0..<count).map { lane[(start + $0) & mask] }
    }

    /// Flattens every trace. Only while the audio engine is stopped.
    func clear() {
        samples.update(repeating: 0, count: Chip.maxTracks * ScopeRing.capacity)
    }
}
