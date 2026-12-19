import Foundation

/// Each track's own part of a video's soundtrack, for its oscilloscope to
/// read. Sample `s` here is sample `s` of the soundtrack, so a frame's trace
/// is the sound it plays over.
///
/// Read through a file mapping: eight tracks of a ten-minute video are about
/// 850 MB of floats, and a frame needs a few milliseconds of them.
final class ScopeAudio: @unchecked Sendable {
    /// Raw floats per track; nil for one that makes no sound.
    private let parts: [Data?]
    private let reaches: [Float]

    init(parts: [Data?]) {
        self.parts = parts
        reaches = parts.map { $0.map(Self.reach) ?? 0 }
    }

    /// Half the tallest swing, low to high, within any one frame's length.
    /// Not the loudest sample: a note's attack starts off centre, which
    /// would set the scale nearly twice too large for the wave itself.
    private static func reach(of part: Data) -> Float {
        part.withUnsafeBytes { raw in
            let samples = raw.bindMemory(to: Float.self)
            var widest: Float = 0
            for start in stride(from: 0, to: samples.count, by: VideoTimeline.samplesPerFrame) {
                var low = samples[start], high = low
                for i in start..<min(start + VideoTimeline.samplesPerFrame, samples.count) {
                    low = min(low, samples[i])
                    high = max(high, samples[i])
                }
                widest = max(widest, (high - low) / 2)
            }
            return widest
        }
    }

    convenience init(tracks: [[Float]]) {
        self.init(parts: tracks.map { track in track.withUnsafeBufferPointer { Data(buffer: $0) } })
    }

    var trackCount: Int { parts.count }

    /// How far the track's wave swings either side of its middle at the
    /// loudest point of the song; 0 for one that never sounds.
    func reach(track: Int) -> Float { reaches[safe: track] ?? 0 }

    /// `count` samples from `start`, silent before the song and after it.
    func samples(track: Int, from start: Int, count: Int) -> [Float] {
        var out = [Float](repeating: 0, count: max(count, 0))
        guard let part = parts[safe: track] ?? nil else { return out }
        let size = MemoryLayout<Float>.size
        let lower = max(start, 0), upper = min(start + out.count, part.count / size)
        guard lower < upper else { return out }
        part.withUnsafeBytes { raw in
            for i in lower..<upper { out[i - start] = raw.load(fromByteOffset: i * size, as: Float.self) }
        }
        return out
    }
}

/// What one oscilloscope draws on one frame.
enum ScopeTrace {
    /// How much sound fits across a scope: about `cycles` of the note, held
    /// between two lengths in seconds so a high note isn't a solid block
    /// and a low one isn't a single edge.
    struct Window {
        var cycles: Double
        var shortest: Double
        var longest: Double
    }

    /// A frame that swings less than this much of the track's loudest moment,
    /// 60 dB down, is silent. Not zero: the filters trail off after a note.
    private static let silence: Float = 0.001

    /// Heights left to right, -1...1, for the frame that starts at `sample`.
    ///
    /// The trace starts where the wave first rises through zero, so a held
    /// note is drawn from the same point in its cycle on every frame and
    /// stands still. It is centred on its own middle, as the mix's is only on
    /// average. `pitched` false (noise has no cycle) always shows the
    /// longest window. Scaled by the track's loudest moment, so a quiet
    /// track is as easy to see as a loud one and a fading note shrinks. It
    /// shrinks by the square root of its level: a plucked note is down to a
    /// tenth within five frames, and drawn to scale was a flat line for most
    /// of its step.
    static func points(_ audio: ScopeAudio, track: Int, sample: Int, window: Window, pitched: Bool) -> [Float] {
        let near = audio.samples(track: track, from: sample - 1, count: length(for: window))
        let loudest = audio.reach(track: track)
        // Nothing sounds during this frame: flat, or the search would find
        // the next note and draw it before it plays.
        guard reach(of: near[1...reachLength]) > loudest * silence else {
            return [Float](repeating: 0, count: Int(WavExport.sampleRate * window.longest))
        }
        return points(near, reach: loudest, window: window, pitched: pitched)
    }

    /// How far in to look for the wave's rise. Two frames: the lowest notes
    /// take longer than one to come round.
    private static let search = 2 * VideoTimeline.samplesPerFrame

    /// How many samples a trace is picked from: the search, the longest
    /// window, and one before to see the first rise.
    static func length(for window: Window) -> Int {
        search + Int(WavExport.sampleRate * window.longest) + 1
    }

    /// How much sound a track's loudness is measured over.
    static let reachLength = VideoTimeline.samplesPerFrame

    /// Half the swing from the lowest sample to the highest.
    static func reach(of samples: ArraySlice<Float>) -> Float {
        guard let low = samples.min(), let high = samples.max() else { return 0 }
        return (high - low) / 2
    }

    /// The trace within `near`, which is `length(for:)` samples long.
    ///
    /// `newest` takes the last rise with a whole window after it rather than
    /// the first. The editor's scopes read sound that has already been
    /// rendered, and starting from the far end would run them a tenth of a
    /// second behind it.
    static func points(_ near: [Float], reach: Float, window: Window, pitched: Bool,
                       newest: Bool = false) -> [Float] {
        let rate = WavExport.sampleRate
        let longest = Int(rate * window.longest)
        let search = newest ? near.count - 1 : Self.search
        var rises: [Int] = []
        for i in 1...search where near[i - 1] <= 0 && near[i] > 0 { rises.append(i) }

        var count = longest
        if pitched, rises.count > 1 {
            let gaps = zip(rises.dropFirst(), rises).map { $0 - $1 }.sorted()
            let cycle = Double(gaps[gaps.count / 2])
            count = Int(min(max(cycle * window.cycles, rate * window.shortest), rate * window.longest))
        }
        let latest = near.count - count
        let start = newest ? (rises.last { $0 <= latest } ?? latest) : (rises.first ?? 1)
        let shown = near[start..<(start + count)]
        guard reach > 0, let low = shown.min(), let high = shown.max() else {
            return [Float](repeating: 0, count: count)
        }
        let middle = (low + high) / 2, swing = (high - low) / 2
        guard swing > 0 else { return [Float](repeating: 0, count: count) }
        let height = min(1, swing / reach).squareRoot()
        return shown.map { max(-1, min(1, ($0 - middle) / swing * height)) }
    }
}
