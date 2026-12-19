import Foundation

/// How the exported file should be shaped.
struct ExportOptions: Equatable, Sendable {
    enum TailMode: Equatable, Sendable {
        /// The file is exactly `loopCount` passes long and its final notes'
        /// ring-out is folded over its own start, so playing it on repeat is
        /// indistinguishable from the sequencer running on.
        case seamlessLoop
        /// The file runs `loopCount` passes and then keeps going in silence
        /// while the last notes decay, ending on nothing. What you want when
        /// the file is the finished thing rather than a loop to drop into
        /// something else.
        case ringOut
    }

    /// Which file the export writes. MIDI is the arrangement once, so
    /// `loopCount` and `tailMode` only shape a WAV. A video takes the repeats
    /// but always rings out (`effectiveTailMode`).
    enum Format: Equatable, Sendable, CaseIterable {
        case wav, midi, video

        /// What the sheet calls it: the picker's segment and the button's
        /// "Export WAV".
        var label: String {
            switch self {
            case .wav: return "WAV"
            case .midi: return "MIDI"
            case .video: return "Video"
            }
        }

        var fileExtension: String {
            switch self {
            case .wav: return "wav"
            case .midi: return "mid"
            case .video: return "mp4"
            }
        }

        /// What its file is called in an alert.
        var fileNoun: String {
            switch self {
            case .wav: return "WAV file"
            case .midi: return "MIDI file"
            case .video: return "video"
            }
        }

        /// The format a file of this extension was written as, ignoring
        /// case; nil for anything the exporters don't write.
        init?(fileExtension: String) {
            guard let format = Self.allCases.first(where: { $0.fileExtension == fileExtension.lowercased() }) else {
                return nil
            }
            self = format
        }
    }

    /// How a video draws the song. All are 1080×1920 with the same audio;
    /// only the picture differs.
    enum VideoStyle: Equatable, Sendable, CaseIterable {
        /// The pattern grid scrolling past a fixed playing row, as in the app.
        case grid
        /// A game cartridge whose label carries the title and a bar per
        /// track that pulses on each note. Shown as "Cartridge".
        case cover
        /// An oscilloscope per track, stacked, and nothing else.
        case scopes

        var label: String {
            switch self {
            case .grid: return "Grid"
            case .cover: return "Cartridge"
            case .scopes: return "Scopes"
            }
        }
    }

    var format: Format = .wav
    /// Passes of the whole arrangement.
    var loopCount: Int = 1
    var tailMode: TailMode = .seamlessLoop
    /// Only read by a video export; kept while another format is picked so
    /// switching back finds the style the user left.
    var videoStyle: VideoStyle = .grid
    /// Oscilloscopes added to a Grid or Cartridge video. Kept, like
    /// `videoStyle`, while something that doesn't read it is picked.
    var showsScopes = false
    /// A WAV per track in a folder, rather than the one mixed file. Kept
    /// while another format is picked, like `videoStyle`, but only a WAV
    /// reads it (`writesStems`).
    var separateChannels = false

    /// Whether this export is the stems folder. A video has one soundtrack
    /// and a MIDI file already keeps each track as its own part, so the
    /// switch only splits a WAV.
    var writesStems: Bool { format == .wav && separateChannels }

    /// Whether this export's picture has oscilloscopes in it, and so needs
    /// each track's audio as well as the mix.
    var drawsScopes: Bool { format == .video && (videoStyle == .scopes || showsScopes) }

    /// The ending the render actually uses. A video always rings out: a
    /// seamless loop folds the last notes over the first, which is right on
    /// repeat but puts the song's closing notes under a picture of its
    /// opening. Everything that sizes or renders the audio reads this rather
    /// than `tailMode`, so the readout and the file agree.
    var effectiveTailMode: TailMode {
        format == .video ? .ringOut : tailMode
    }

    static let maxLoopCount = 16

    /// The user set the repeat count themselves, even back to 1, so it is
    /// theirs and switching to Video leaves it alone.
    var loopCountChosen = false

    /// The count was raised by switching to Video, not set by the user, so
    /// it belongs to the video and leaving Video puts it back to 1.
    var loopCountPickedForVideo = false

    /// The format picker's way in. A short song's first video at 1x is
    /// mostly ring-out, so switching to Video with Repeats untouched at 1
    /// picks enough repeats for about ten seconds of song (see
    /// `ExportRepeats.forVideo`). Switching away again puts that picked
    /// count back to 1, so a look at Video doesn't turn a WAV into six
    /// passes. A count the user set is never changed.
    mutating func selectFormat(_ format: Format, for song: Song) {
        self.format = format
        if format == .video {
            if loopCount == 1, !loopCountChosen {
                loopCount = ExportRepeats.forVideo(song: song)
                loopCountPickedForVideo = loopCount != 1
            }
        } else if loopCountPickedForVideo {
            loopCount = 1
            loopCountPickedForVideo = false
        }
    }

    /// The Repeats stepper's way in.
    mutating func setLoopCount(_ count: Int) {
        loopCount = count
        loopCountChosen = true
        loopCountPickedForVideo = false
    }

    var clamped: ExportOptions {
        var copy = self
        copy.loopCount = min(max(loopCount, 1), ExportOptions.maxLoopCount)
        return copy
    }
}

/// The outcome of an export. Canceling is not failing: the UI must not show
/// an error for a file the user decided they didn't want.
enum ExportResult: Sendable {
    case success(URL)
    case canceled
    case tooLong
    /// Carries the write error so the alert can say whether it was a
    /// permission or a disk-space problem rather than guessing.
    case failed(Error)
}

/// Everything one export needs. Bundled into a struct so the injectable
/// renderer stays a one-argument function as it grows.
struct ExportRequest: Sendable {
    var song: Song
    var options: ExportOptions = ExportOptions()
    /// Called with 0...1 as the render proceeds, on the rendering thread.
    var progress: @Sendable (Double) -> Void = { _ in }
    /// Polled at chunk boundaries. Returning true abandons the render.
    var isCanceled: @Sendable () -> Bool = { false }
    /// The editor theme a video is drawn in, taken when the request is made
    /// so the export doesn't read the live choice from its rendering thread.
    var theme: EditorTheme = .current
}

/// Picks the writer for the format the export sheet chose. Studio's default
/// renderer, so the sheet's WAV / MIDI choice reaches the file without Studio
/// knowing either format. Clears the song's stale exports once the new file
/// is written, so neither writer has to.
enum Export {
    static func render(_ request: ExportRequest) async -> ExportResult {
        let result: ExportResult
        switch request.options.format {
        case .wav where request.options.writesStems: result = WavExport.renderStems(request)
        case .wav: result = WavExport.render(request)
        case .midi: result = MidiExport.render(request)
        case .video: result = await VideoExport.render(request)
        }
        if case .success(let url) = result {
            ExportFiles.pruneStale(keeping: url)
        }
        return result
    }
}

/// Where exports are written, shared by the WAV and MIDI writers.
enum ExportFiles {

    static func url(for song: Song, format: ExportOptions.Format) -> URL {
        let base = SongDocument.safeName(song)
        // A per-song directory keeps the shared file's display name clean while
        // stopping two same-named songs from overwriting each other's export.
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(song.id.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(base).\(format.fileExtension)")
    }

    /// Renaming a song leaves its old exports sitting in the same per-song
    /// temp directory as the new one — storage that accumulates silently since
    /// nothing else ever visits that directory. Any export, WAV, MIDI or
    /// video, under a name other than `url`'s goes, as does an older file of
    /// `url`'s own type; the other formats' files under the current name
    /// stay, since the song's WAV, MIDI file and video are each worth keeping
    /// while another is exported. Files the exporters don't write are left alone. Only run once
    /// the new file is safely written, so a later failure never costs the
    /// previous export. Best-effort: a cleanup failure doesn't fail the export
    /// that just succeeded.
    ///
    /// A stems folder is one more type: a new one replaces the old under any
    /// name, and a renamed song's old stems go when anything is exported
    /// under the new name, while a plain WAV beside stems of the same name
    /// keeps them.
    static func pruneStale(keeping url: URL) {
        let isStems = isStemsFolder(url)
        let dir = isStems
            ? url.deletingLastPathComponent().deletingLastPathComponent()
            : url.deletingLastPathComponent()
        let ext = isStems ? "" : url.pathExtension.lowercased()
        let base = isStems ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for entry in entries where entry.lastPathComponent != url.lastPathComponent {
            guard ExportOptions.Format(fileExtension: entry.pathExtension) != nil else { continue }
            let sameType = entry.pathExtension.lowercased() == ext
            if sameType || entry.deletingPathExtension().lastPathComponent != base {
                try? fm.removeItem(at: entry)
            }
        }
        let stems = dir.appendingPathComponent(stemsFolderName, isDirectory: true)
        for entry in (try? fm.contentsOfDirectory(at: stems, includingPropertiesForKeys: nil)) ?? []
        where entry.lastPathComponent != base {
            try? fm.removeItem(at: entry)
        }
    }

    /// The folder in a song's export folder that holds its stems folder.
    /// A folder of its own, so the sweeps can tell the exporters' folders
    /// from anything else and the one the user sees is named for the song.
    static let stemsFolderName = "stems"

    /// tmp/<song id>/stems/<song name>/, where "Separate tracks" writes.
    /// Not created here: the render clears and makes it.
    static func stemsFolder(for song: Song) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(song.id.uuidString, isDirectory: true)
            .appendingPathComponent(stemsFolderName, isDirectory: true)
            .appendingPathComponent(SongDocument.safeName(song), isDirectory: true)
    }

    /// Whether `url` is a stems folder rather than a single export file. Read
    /// from where it sits, not from the disk, so it holds for a folder the
    /// share sheet is still offering after a delete took it.
    static func isStemsFolder(_ url: URL) -> Bool {
        url.deletingLastPathComponent().lastPathComponent == stemsFolderName
            && UUID(uuidString: url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent) != nil
    }
}

extension ExportFiles {
    /// The scratch folders the WAV and video renders work in, by name under
    /// the temp folder.
    static var scratchFolderNames: [String] {
        [WavExport.scratchDirectory.lastPathComponent, VideoExport.scratchDirectory.lastPathComponent]
    }

    /// Run at launch, before anything can be rendering. `pruneStale` only
    /// tidies the folder of the song just exported, so every other song kept
    /// its last export (a video runs to about 60 MB a minute) until iOS got
    /// round to clearing tmp. This clears every song's exports, the folders
    /// they leave empty, and the scratch a killed render left behind. Only
    /// what the exporters write: a folder named for a song id, the files in
    /// it with an export's extension, its stems folder, the two scratch folders, and a stray
    /// `.raw` from builds before the WAV scratch folder. Everything else in
    /// tmp, the song-file share folders included, is left alone.
    /// Best-effort, like `pruneStale`.
    static func sweep(root: URL = FileManager.default.temporaryDirectory) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for entry in entries {
            let name = entry.lastPathComponent
            if scratchFolderNames.contains(name) {
                try? fm.removeItem(at: entry)
            } else if entry.pathExtension == "raw" {
                try? fm.removeItem(at: entry)
            } else if let id = UUID(uuidString: name) {
                removeExports(forSongID: id, root: root)
            }
        }
    }

    /// Whether deleting a song takes its exports now. An iPad's windows share
    /// one Studio, so the song deleted in one window can be the one whose
    /// export another is offering to share (`exportURL` in that song's
    /// folder) or rendering. That folder is left for the share sheet, and
    /// the next launch's `sweep` clears it.
    static func removesExportsOnDelete(songID: UUID, exportURL: URL?, exportingSongID: UUID?) -> Bool {
        if exportingSongID == songID { return false }
        if let exportURL {
            // A stems folder sits one level further down.
            let songFolder = isStemsFolder(exportURL)
                ? exportURL.deletingLastPathComponent().deletingLastPathComponent()
                : exportURL.deletingLastPathComponent()
            if songFolder.lastPathComponent == songID.uuidString { return false }
        }
        return true
    }

    /// A deleted song's exports, and its folder once nothing else is in it.
    static func removeExports(forSongID id: UUID, root: URL = FileManager.default.temporaryDirectory) {
        let fm = FileManager.default
        let dir = root.appendingPathComponent(id.uuidString, isDirectory: true)
        guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return
        }
        for entry in entries where ExportOptions.Format(fileExtension: entry.pathExtension) != nil {
            let isDirectory = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard !isDirectory else { continue }
            try? fm.removeItem(at: entry)
        }
        // Only the stem export writes in here, so all of it goes.
        try? fm.removeItem(at: dir.appendingPathComponent(stemsFolderName, isDirectory: true))
        if (try? fm.contentsOfDirectory(atPath: dir.path))?.isEmpty == true {
            try? fm.removeItem(at: dir)
        }
    }
}

/// Renders a song offline and writes it out as a 16-bit mono WAV.
enum WavExport {
    static let sampleRate = 44100.0
    private static let chunk = 4096

    /// Where the raw float stream lives while a render runs. Its own folder,
    /// apart from `VideoExport.scratchDirectory`, so the video's sweep and
    /// this one never take each other's files: the video's soundtrack is
    /// rendered by this code into that folder.
    static var scratchDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("wav-scratch", isDirectory: true)
    }

    /// A render killed mid-way (the app force-quit, or terminated in the
    /// background) never reached its cleanup, and a ten-minute song's raw
    /// stream is about 100 MB. Only one export runs at a time —
    /// `Studio.export` refuses a second while `isExporting` — so whatever is
    /// in the scratch folder belongs to a dead render. Builds before the
    /// folder wrote the stream to the top of the temp folder, so a `.raw`
    /// there is swept too.
    ///
    /// Removing and recreating the folder throws, rather than shrugging, so a
    /// read-only temp folder fails here with the permission error the alert
    /// names, as the raw file's own write used to.
    private static func resetScratch() throws {
        let fm = FileManager.default
        let top = fm.temporaryDirectory
        for entry in (try? fm.contentsOfDirectory(at: top, includingPropertiesForKeys: nil)) ?? []
        where entry.pathExtension == "raw" {
            try? fm.removeItem(at: entry)
        }
        if fm.fileExists(atPath: scratchDirectory.path) {
            try fm.removeItem(at: scratchDirectory)
        }
        try fm.createDirectory(at: scratchDirectory, withIntermediateDirectories: true)
    }
    /// How long the last notes are given to decay past the end.
    ///
    /// The envelope hits -60dB at `decay` seconds and is culled to exact zero
    /// at 4/3 × decay; 1.5× covers that with room to spare. Floor of 1.0 keeps
    /// today's behavior for short decays; ceiling of 6.0 is 1.5 × the decay
    /// slider's max (4.0s).
    static func tailSeconds(for song: Song) -> Double {
        min(max(1.5 * (song.maxAudibleDecay ?? 0), 1.0), 6.0)
    }

    /// Why a render stopped early. Thrown out of the streaming loops so a
    /// cancel unwinds in one hop rather than threading an optional result out
    /// of a pointer closure. A failed write throws its own error instead, so
    /// the alert can name the cause.
    private enum RenderAbort: Error {
        case canceled, failed
    }

    /// The simple entry point: one pass, seamless loop, no progress, no cancel.
    /// The app itself now exports through `Studio.export(options:)`; this
    /// overload survives as the tests' one-line way to render a song.
    static func render(song: Song) -> URL? {
        guard case .success(let url) = render(ExportRequest(song: song)) else { return nil }
        return url
    }

    /// Renders `request` and writes the WAV.
    ///
    /// The render is memory-bounded: a max-length arrangement at low BPM runs to
    /// hundreds of MB of floats, so everything past the first second streams
    /// through a raw temp file instead of living in one giant buffer. Only the
    /// opening stretch stays resident, and only when the tail folds over it.
    ///
    /// `destination` defaults to the song's WAV export. The video export
    /// passes a scratch file instead, so rendering its soundtrack never
    /// replaces the WAV the user last exported.
    static func render(_ request: ExportRequest, to destination: URL? = nil) -> ExportResult {
        var song = request.song
        song.normalize()
        switch renderStreams(request, song: song, stemTracks: nil) {
        case .ended(let result): return result
        case .done(let rendered):
            defer { rendered.removeScratch() }
            return writeMix(rendered, request: request, song: song, to: destination)
        }
    }

    /// `render(_:to:)` for a video with oscilloscopes: the same file, and
    /// each sounding track's part of it from the same pass. The parts are
    /// nil when the render didn't succeed.
    ///
    /// Their raw files are deleted before this returns. The mapping keeps
    /// their contents readable until the `ScopeAudio` goes, so a render that
    /// is canceled or killed later has nothing to clean up.
    static func renderWithScopes(_ request: ExportRequest, to destination: URL) -> (ExportResult, ScopeAudio?) {
        var song = request.song
        song.normalize()
        precondition(request.options.effectiveTailMode == .ringOut, "a folded head isn't in the raw files")
        let tracks = scopeTracks(in: song)
        switch renderStreams(request, song: song, stemTracks: tracks, writesMix: true) {
        case .ended(let result): return (result, nil)
        case .done(let rendered):
            defer { rendered.removeScratch() }
            let result = writeMix(rendered, request: request, song: song, to: destination)
            guard case .success = result else { return (result, nil) }
            var parts = [Data?](repeating: nil, count: song.tracks.count)
            do {
                for (track, stem) in zip(tracks, rendered.stems) {
                    parts[track] = try Data(contentsOf: stem.rawURL, options: .alwaysMapped)
                }
            } catch {
                return (.failed(error), nil)
            }
            return (result, ScopeAudio(parts: parts))
        }
    }

    /// The tracks with a wave to draw. A muted one, or one with no note in
    /// the arrangement, has a flat line without a file of zeros behind it.
    static func scopeTracks(in song: Song) -> [Int] {
        song.tracks.indices.prefix(Chip.maxTracks).filter {
            !MidiExport.isSilent(song.tracks[$0]) && MidiExport.reaches($0, of: song, chain: song.chain)
        }
    }

    private static func writeMix(_ rendered: Rendered, request: ExportRequest, song: Song,
                                 to destination: URL?) -> ExportResult {
        let mix = rendered.mix
        let result = writeWav(head: mix.head,
                              bodyURL: mix.rawURL,
                              bodySamples: rendered.streamed,
                              scale: mix.peak > 1 ? 1 / mix.peak : 1,
                              isCanceled: request.isCanceled,
                              to: destination ?? filename(for: song))
        if case .success = result {
            request.progress(1)
        }
        return result
    }

    /// Renders `request` as one WAV per unmuted track (`StemExport.fileNames`)
    /// into `ExportFiles.stemsFolder`, and returns that folder.
    ///
    /// The same render as `render(_:to:)`, sample for sample, with the core
    /// also handing out each track's part of the mix
    /// (`ChipCore.render(frames:into:stems:)`). One pass for every track
    /// rather than a pass per track with the others muted: it is no slower
    /// than the mix alone apart from the extra writes, and the parts carry
    /// the soft clipper's gain, so they add back up to the mix.
    ///
    /// Each stem is the mix's length, with the mix's repeats, tail and fold,
    /// and is scaled by the mix's own scale, so laid together at unity gain
    /// they are the mix. Two loud tracks out of phase can each be louder than
    /// the mix; only then are all the stems turned down a little further,
    /// together, so none clips and they still sum to (a quieter) mix.
    ///
    /// A muted track has no file, as it has no sound in the mix. A song with
    /// every track muted fails rather than sharing an empty folder; the
    /// Export button is off for it (`ExportControls.blocksExport`).
    static func renderStems(_ request: ExportRequest) -> ExportResult {
        var song = request.song
        song.normalize()
        let names = StemExport.fileNames(for: song)
        guard !names.isEmpty else { return .failed(CocoaError(.fileWriteUnknown)) }

        let rendered: Rendered
        switch renderStreams(request, song: song, stemTracks: names.map(\.track)) {
        case .ended(let result): return result
        case .done(let done): rendered = done
        }
        defer { rendered.removeScratch() }

        let mixScale: Float = rendered.mix.peak > 1 ? 1 / rendered.mix.peak : 1
        let loudestStem = rendered.stems.map(\.peak).max() ?? 0
        let scale = loudestStem * mixScale > 1 ? 1 / loudestStem : mixScale

        let fm = FileManager.default
        let folder = ExportFiles.stemsFolder(for: song)
        do {
            if fm.fileExists(atPath: folder.path) { try fm.removeItem(at: folder) }
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            return .failed(error)
        }
        for (stem, name) in zip(rendered.stems, names) {
            let result = writeWav(head: stem.head,
                                  bodyURL: stem.rawURL,
                                  bodySamples: rendered.streamed,
                                  scale: scale,
                                  isCanceled: request.isCanceled,
                                  to: folder.appendingPathComponent(name.name))
            guard case .success = result else {
                // Some of the parts is no use to anyone; leave none.
                try? fm.removeItem(at: folder)
                return result
            }
        }
        request.progress(1)
        return .success(folder)
    }

    /// One output of a render: the stretch the tail folds over, kept in
    /// memory, and the rest streamed to a raw float file.
    private struct Stream {
        var head: [Float]
        /// Of the whole output, head and body.
        var peak: Float = 0
        let rawURL: URL
        let raw: FileHandle?
    }

    private struct Rendered {
        var mix: Stream
        /// One per track asked for, in that order.
        var stems: [Stream]
        /// Samples in each raw file.
        let streamed: Int

        func removeScratch() {
            for stream in [mix] + stems { try? FileManager.default.removeItem(at: stream.rawURL) }
        }
    }

    private enum RenderOutcome {
        case done(Rendered)
        case ended(ExportResult)
    }

    /// The render both exports share: the mix, and with `stemTracks` the
    /// parts of those tracks too. A stem render keeps only the mix's peak
    /// and fold, which set the stems' level, and writes no raw file for it
    /// unless `writesMix`.
    private static func renderStreams(_ request: ExportRequest, song: Song,
                                      stemTracks: [Int]?, writesMix: Bool = false) -> RenderOutcome {
        let options = request.options.clamped
        let folding = options.effectiveTailMode == .seamlessLoop

        let samplesPerStep = Chip.samplesPerStep(tempo: song.tempo, sampleRate: sampleRate)
        let onePass = samplesPerStep * max(song.arrangementSteps, 1)
        // The chain wraps on its own, so N passes are just a longer render.
        let bodySamples = onePass * options.loopCount
        let tail = Int(sampleRate * tailSeconds(for: song))

        // Reject an invalid RIFF size before rendering. The scratch stream is
        // 32-bit float — twice the eventual WAV's size — so discovering this
        // after the render can burn minutes and many gigabytes only to report
        // a predictable format limit.
        let outputSamples = bodySamples + (folding ? 0 : tail)
        guard fitsInWav(sampleCount: outputSamples) else { return .ended(.tooLong) }

        let core = ChipCore(sampleRate: sampleRate)
        core.load(song: song)
        core.setSongMode(true)
        core.start()
        let trackCount = min(max(song.tracks.count, 1), Chip.maxTracks)

        // Progress covers the body and the tail, which is the whole render.
        let totalFrames = bodySamples + tail
        var reported = -1.0
        func report(_ done: Int) {
            let fraction = min(Double(done) / Double(max(totalFrames, 1)), 1.0)
            // At most a hundred hops to the main actor, rather than one per
            // 4096 samples.
            guard fraction - reported >= 0.01 || fraction >= 1.0 else { return }
            reported = fraction
            request.progress(fraction)
        }

        // The stretch the tail folds over. Kept in memory; everything after it
        // goes straight to the raw file. Wraps in case a very short song runs
        // shorter than the tail itself. Ring-out folds nothing, so it keeps
        // nothing resident.
        let headLen = folding ? min(tail, bodySamples) : 0

        // `Data().write` rather than `createFile`, which only returns false:
        // the thrown error is what tells a read-only folder from a full disk.
        func makeStream(writing: Bool) throws -> Stream {
            let url = scratchDirectory.appendingPathComponent(UUID().uuidString + ".raw")
            var handle: FileHandle?
            if writing {
                try Data().write(to: url)
                handle = try FileHandle(forWritingTo: url)
            }
            return Stream(head: [Float](repeating: 0, count: headLen), rawURL: url, raw: handle)
        }

        var mix: Stream
        var stems: [Stream] = []
        do {
            try resetScratch()
            mix = try makeStream(writing: stemTracks == nil || writesMix)
            for _ in stemTracks ?? [] { stems.append(try makeStream(writing: true)) }
        } catch {
            for stream in stems { try? stream.raw?.close() }
            return .ended(.failed(error))
        }
        func closeAll() {
            try? mix.raw?.close()
            for stream in stems { try? stream.raw?.close() }
        }
        func removeAll() {
            try? FileManager.default.removeItem(at: mix.rawURL)
            for stream in stems { try? FileManager.default.removeItem(at: stream.rawURL) }
        }

        /// Takes in `n` samples of the body that start `written` samples in.
        func absorbBody(_ stream: inout Stream, _ base: UnsafePointer<Float>, _ n: Int, _ written: Int) throws {
            let inHead = max(0, min(n, headLen - written))
            for i in 0..<inHead { stream.head[written + i] = base[i] }
            guard n > inHead else { return }
            for i in inHead..<n { stream.peak = max(stream.peak, abs(base[i])) }
            try stream.raw?.write(contentsOf: Data(bytes: base + inHead,
                                                   count: (n - inHead) * MemoryLayout<Float>.size))
        }

        /// Takes in `n` samples of the tail that start `done` samples in.
        func absorbTail(_ stream: inout Stream, _ base: UnsafePointer<Float>, _ n: Int, _ done: Int) throws {
            if folding {
                // Fold over the start: played on repeat, the file's last
                // notes ring on into its beginning exactly as they would
                // have if the sequencer had kept running — a seamless loop
                // with no trailing dead air.
                if headLen > 0 {
                    for i in 0..<n { stream.head[(done + i) % headLen] += base[i] }
                }
            } else {
                for i in 0..<n { stream.peak = max(stream.peak, abs(base[i])) }
                try stream.raw?.write(contentsOf: Data(bytes: base, count: n * MemoryLayout<Float>.size))
            }
        }

        var scratch = [Float](repeating: 0, count: chunk)
        // Every track's part, `chunk` frames each, laid out track after
        // track at the stride of the frames rendered (see `ChipCore.render`).
        var parts = [Float](repeating: 0, count: stemTracks == nil ? 0 : chunk * trackCount)

        do {
            try scratch.withUnsafeMutableBufferPointer { buf in
                try parts.withUnsafeMutableBufferPointer { partsBuf in
                    guard let base = buf.baseAddress else { throw RenderAbort.failed }
                    let partsBase = stemTracks == nil ? nil : partsBuf.baseAddress

                    var written = 0
                    while written < bodySamples {
                        if request.isCanceled() { throw RenderAbort.canceled }
                        let n = min(chunk, bodySamples - written)
                        core.render(frames: n, into: base, stems: partsBase)
                        try absorbBody(&mix, base, n, written)
                        if let partsBase, let stemTracks {
                            for (s, track) in stemTracks.enumerated() {
                                try absorbBody(&stems[s], partsBase + track * n, n, written)
                            }
                        }
                        written += n
                        report(written)
                    }

                    // The tail runs with the sequencer stopped so nothing new
                    // is triggered while the envelopes ring out.
                    core.finish()
                    var done = 0
                    while done < tail {
                        if request.isCanceled() { throw RenderAbort.canceled }
                        let n = min(chunk, tail - done)
                        core.render(frames: n, into: base, stems: partsBase)
                        try absorbTail(&mix, base, n, done)
                        if let partsBase, let stemTracks {
                            for (s, track) in stemTracks.enumerated() {
                                try absorbTail(&stems[s], partsBase + track * n, n, done)
                            }
                        }
                        done += n
                        report(bodySamples + done)
                    }
                }
            }
            closeAll()
        } catch {
            closeAll()
            removeAll()
            return .ended((error as? RenderAbort) == .canceled ? .canceled : .failed(error))
        }

        // Summing the overlap can push it past full scale. The writer scales
        // the whole file rather than letting the write clamp it: clamping
        // would distort only the overlap, which is precisely the seam the
        // fold exists to hide.
        mix.peak = max(mix.peak, mix.head.map(abs).max() ?? 0)
        for s in stems.indices { stems[s].peak = max(stems[s].peak, stems[s].head.map(abs).max() ?? 0) }

        // Ring-out keeps the tail as trailing audio; the seamless loop folded
        // it into the head and the file stops at the end of the last pass.
        let streamed = (bodySamples - headLen) + (folding ? 0 : tail)
        return .done(Rendered(mix: mix, stems: stems, streamed: streamed))
    }

    static func filename(for song: Song) -> URL {
        ExportFiles.url(for: song, format: .wav)
    }

    /// Streams the folded head plus the raw body file out as a WAV, converting
    /// to 16-bit in chunks so the whole song is never in memory twice.
    private static func writeWav(head: [Float], bodyURL: URL, bodySamples: Int,
                                 scale: Float,
                                 isCanceled: @Sendable () -> Bool,
                                 to url: URL) -> ExportResult {
        let totalSamples = head.count + bodySamples
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = UInt32(sampleRate) * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)

        // WAV's RIFF header caps a chunk at 32 bits; a render big enough to
        // overflow it can't be written as a valid WAV at all, so fail the
        // export instead of trapping the UInt32 conversion.
        guard fitsInWav(sampleCount: totalSamples) else {
            return .tooLong
        }
        let dataByteCount = totalSamples * 2
        let dataSize = UInt32(dataByteCount)

        var header = Data()
        func append<T>(_ value: T) {
            var v = value
            withUnsafeBytes(of: &v) { header.append(contentsOf: $0) }
        }

        header.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + dataSize))
        header.append(contentsOf: Array("WAVE".utf8))

        header.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16))            // PCM chunk size
        append(UInt16(1))             // PCM format
        append(channels)
        append(UInt32(sampleRate))
        append(byteRate)
        append(blockAlign)
        append(bitsPerSample)

        header.append(contentsOf: Array("data".utf8))
        append(dataSize)

        let fm = FileManager.default
        try? fm.removeItem(at: url)
        let out: FileHandle
        do {
            try Data().write(to: url)
            out = try FileHandle(forWritingTo: url)
        } catch {
            return .failed(error)
        }

        /// A half-written WAV left on disk is worse than no file — it would
        /// show up in the share sheet and play as noise.
        func discard() {
            try? out.close()
            try? fm.removeItem(at: url)
        }

        do {
            try out.write(contentsOf: header)
            try out.write(contentsOf: pcm16(head, scale: scale))

            if bodySamples > 0 {
                let body = try FileHandle(forReadingFrom: bodyURL)
                defer { try? body.close() }
                var remaining = bodySamples
                while remaining > 0 {
                    if isCanceled() {
                        discard()
                        return .canceled
                    }
                    let n = min(1 << 16, remaining)
                    guard let bytes = try body.read(upToCount: n * MemoryLayout<Float>.size),
                          !bytes.isEmpty, bytes.count % MemoryLayout<Float>.size == 0 else {
                        // A short raw file means the render was cut off; a
                        // truncated WAV with a full-length header is worse
                        // than no file.
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    let count = bytes.count / MemoryLayout<Float>.size
                    var floats = [Float](repeating: 0, count: count)
                    floats.withUnsafeMutableBytes { _ = bytes.copyBytes(to: $0) }
                    try out.write(contentsOf: pcm16(floats, scale: scale))
                    remaining -= count
                }
            }
            try out.close()
            return .success(url)
        } catch {
            discard()
            return .failed(error)
        }
    }

    /// RIFF stores its whole chunk size, including the 36 bytes around sample
    /// data, in one UInt32. Division avoids overflowing while checking.
    private static func fitsInWav(sampleCount: Int) -> Bool {
        sampleCount >= 0 && sampleCount <= (Int(UInt32.max) - 36) / 2
    }

    private static func pcm16(_ samples: [Float], scale: Float) -> Data {
        var ints = [Int16](repeating: 0, count: samples.count)
        for i in samples.indices {
            let clamped = max(-1.0, min(1.0, samples[i] * scale))
            ints[i] = Int16(clamped * 32767.0)
        }
        return ints.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}

/// What the stem files are called, and which tracks get one.
enum StemExport {
    /// "<song> - <track>.wav" for each unmuted track, in track order. The
    /// track part is its label as the grid shows it in full ("Triangle",
    /// "Pulse 1 B", or the name the user gave it), cleaned like the song's
    /// name. Two that come out the same, ignoring case because the Mac's
    /// and iOS's disks do, get " 2", " 3" so neither overwrites the other.
    /// A muted track has no file: it has no sound in the mix either.
    static func fileNames(for song: Song) -> [(track: Int, name: String)] {
        let songPart = SongDocument.safeName(song)
        var taken = Set<String>()
        var names: [(track: Int, name: String)] = []
        for index in song.tracks.indices.prefix(Chip.maxTracks) where !song.tracks[index].muted {
            var trackPart = SongDocument.sanitizedForFileName(song.fullLabel(for: index))
            if trackPart.isEmpty {
                trackPart = song.tracks[index].kind.fullName
            }
            var candidate = trackPart
            var number = 1
            while taken.contains(candidate.lowercased()) {
                number += 1
                candidate = "\(trackPart) \(number)"
            }
            taken.insert(candidate.lowercased())
            // The song's part gives way so the whole name, track and
            // extension included, stays inside the file-name budget.
            let room = SongDocument.maxFileNameBytes - " - ".utf8.count - candidate.utf8.count
            let base = "\(SongDocument.truncated(songPart, toBytes: max(room, 1))) - \(candidate)"
            names.append((index, "\(base).\(ExportOptions.Format.wav.fileExtension)"))
        }
        return names
    }
}
