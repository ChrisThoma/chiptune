import XCTest
import UniformTypeIdentifiers
@testable import Chiptune

/// "Separate channels": one WAV per track, in a folder named for the song,
/// so the parts can be mixed again in a DAW. The stems come out of the same
/// render as the mix (`ChipCore.render(frames:into:stems:)`), so they are
/// the mix taken apart, not each track played on its own: laid on top of
/// each other at unity gain they give back the mix.
final class StemExportTests: XCTestCase {

    private let fm = FileManager.default
    /// Songs whose export folders the test made, cleared in `tearDown`.
    private var madeSongIDs: [UUID] = []

    /// Four tracks at full volume so the soft clipper is really working:
    /// the stems only add up to the mix if each carries its share of the
    /// clipper's gain. Two tracks share a name, the triangle keeps its
    /// channel name, and the noise track is muted.
    private func makeSong(name: String = "Stem Song") -> Song {
        var song = TestSongs.empty(name: name, tempo: 240, length: 8)
        madeSongIDs.append(song.id)
        song.tracks[0].name = "Lead"
        song.tracks[1].name = "Lead"
        song.tracks[3].muted = true
        for t in song.tracks.indices {
            song.tracks[t].instrument.volume = 1.0
            song.tracks[t].instrument.decay = 0.6
        }
        let notes: [[Int8]] = [
            [72, -1, 76, -1, 79, -1, 76, -1],
            [64, -1, 67, -1, 64, -1, 67, -1],
            [48, -1, -1, -1, 43, -1, -1, -1],
            [60, -1, 60, -1, 60, -1, 60, -1],
        ]
        for (t, row) in notes.enumerated() {
            for (step, n) in row.enumerated() { song.patterns[0].rows[t][step] = n }
        }
        return song
    }

    private func renderStems(_ song: Song, _ options: ExportOptions) throws -> URL {
        var options = options
        options.separateChannels = true
        let result = WavExport.renderStems(ExportRequest(song: song, options: options))
        guard case .success(let url) = result else {
            XCTFail("stem export did not succeed: \(result)")
            throw CocoaError(.fileWriteUnknown)
        }
        return url
    }

    private func renderMix(_ song: Song, _ options: ExportOptions) throws -> URL {
        let result = WavExport.render(ExportRequest(song: song, options: options))
        guard case .success(let url) = result else {
            XCTFail("mix export did not succeed: \(result)")
            throw CocoaError(.fileWriteUnknown)
        }
        return url
    }

    /// The raw 16-bit samples. Read from the bytes rather than through
    /// AVAudioFile, whose float conversion would hide the integer rounding
    /// the summing tolerance is stated in.
    private func pcm(_ url: URL) throws -> [Int16] {
        let data = try Data(contentsOf: url)
        XCTAssertEqual(String(decoding: data[36..<40], as: UTF8.self), "data")
        let body = data.subdata(in: 44..<data.count)
        return body.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    }

    private func wavs(in folder: URL) throws -> [URL] {
        try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "wav" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    override func tearDown() {
        for id in madeSongIDs {
            try? fm.removeItem(at: fm.temporaryDirectory.appendingPathComponent(id.uuidString, isDirectory: true))
        }
        super.tearDown()
    }

    // MARK: Files

    /// The mix leaves a muted track out, so the stems do too: a muted
    /// track's file would be all silence.
    func testOneFilePerUnmutedTrackAndNoneForTheMutedOne() throws {
        let folder = try renderStems(makeSong(), ExportOptions())
        let names = try wavs(in: folder).map(\.lastPathComponent)
        XCTAssertEqual(names, ["Stem Song - Lead 2.wav", "Stem Song - Lead.wav", "Stem Song - Triangle.wav"])
        XCTAssertFalse(names.contains { $0.contains("Noise") }, "the muted noise track has no stem")
    }

    /// The folder is what gets shared or saved, so it carries the song's
    /// name; it sits in the song's own export folder so the sweeps find it.
    func testTheFolderIsNamedForTheSongInsideItsExportFolder() throws {
        let song = makeSong()
        let folder = try renderStems(song, ExportOptions())
        XCTAssertEqual(folder.lastPathComponent, "Stem Song")
        XCTAssertEqual(folder, ExportFiles.stemsFolder(for: song))
        XCTAssertTrue(ExportFiles.isStemsFolder(folder))
        var isDirectory: ObjCBool = false
        XCTAssertTrue(fm.fileExists(atPath: folder.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
    }

    func testFileNamesUseTheTrackLabelSanitizedAndNumberDuplicates() {
        var song = TestSongs.empty(name: "My Song / v2")
        song.tracks[0].name = "Lead!"
        song.tracks[1].name = "lead?"        // same file name as "Lead" on a case-blind disk
        song.tracks[2].name = "★★"            // nothing left after sanitizing
        let names = StemExport.fileNames(for: song).map(\.name)
        XCTAssertEqual(names, [
            "My Song v2 - Lead.wav",
            "My Song v2 - lead 2.wav",
            "My Song v2 - Triangle.wav",
            "My Song v2 - Noise.wav",
        ])
    }

    func testUnnamedTracksOfOneKindGetTheirLetteredLabels() {
        var song = TestSongs.empty(name: "Two Pulses")
        song.tracks[1] = Track(kind: .pulse1)
        let names = StemExport.fileNames(for: song).map(\.name)
        XCTAssertEqual(names[0], "Two Pulses - Pulse 1 A.wav")
        XCTAssertEqual(names[1], "Two Pulses - Pulse 1 B.wav")
    }

    func testMutedTracksAreLeftOutOfTheNames() {
        var song = TestSongs.empty(name: "Quiet")
        song.tracks[1].muted = true
        XCTAssertEqual(StemExport.fileNames(for: song).map(\.track), [0, 2, 3])
    }

    /// Nothing to write: the Export button is off for this, and the
    /// renderer refuses rather than sharing an empty folder.
    func testEveryTrackMutedWritesNothing() {
        var song = makeSong()
        for t in song.tracks.indices { song.tracks[t].muted = true }
        var options = ExportOptions()
        options.separateChannels = true
        XCTAssertTrue(ExportControls.blocksExport(song: song, options: options))
        guard case .failed = WavExport.renderStems(ExportRequest(song: song, options: options)) else {
            return XCTFail("an all-muted stem export should fail")
        }
        XCTAssertFalse(fm.fileExists(atPath: ExportFiles.stemsFolder(for: song).path))
    }

    // MARK: Length and sum

    /// Every stem lines up with the mix sample for sample, whatever the
    /// repeats and ending, so they drop into a DAW at 0:00 and stay in step.
    func testEachStemIsTheMixsLength() throws {
        let song = makeSong()
        for tail in [ExportOptions.TailMode.seamlessLoop, .ringOut] {
            var options = ExportOptions()
            options.loopCount = 2
            options.tailMode = tail
            let mix = try pcm(renderMix(song, options))
            let folder = try renderStems(song, options)
            let stems = try wavs(in: folder)
            XCTAssertEqual(stems.count, 3)
            for stem in stems {
                XCTAssertEqual(try pcm(stem).count, mix.count, "\(stem.lastPathComponent), \(tail)")
            }
        }
    }

    /// The stems laid on top of each other are the mix.
    ///
    /// Tolerance: (stems + 1) steps of 16-bit, sample by sample. The
    /// floating-point sum of the stems equals the mix to about 1e-12 (the
    /// per-track filters are the mix's filters run on each part, and each
    /// part takes the clipper's gain for that sample), so all that is left
    /// is the 16-bit write: each file truncates toward zero, an error under
    /// one step per file, so N stems and the mix can disagree by under
    /// N + 1 steps. A stem rendered on its own through the clipper would
    /// miss by thousands of steps on this song's loud chords.
    func testTheStemsSumToTheMixWithinRounding() throws {
        let song = makeSong()
        for tail in [ExportOptions.TailMode.seamlessLoop, .ringOut] {
            var options = ExportOptions()
            options.tailMode = tail
            let mix = try pcm(renderMix(song, options))
            let stems = try wavs(in: renderStems(song, options)).map { try pcm($0) }
            let tolerance = stems.count + 1
            var worst = 0
            for i in mix.indices {
                let sum = stems.reduce(0) { $0 + Int($1[i]) }
                worst = max(worst, abs(sum - Int(mix[i])))
            }
            XCTAssertLessThanOrEqual(worst, tolerance, "\(tail)")
            // Not a vacuous pass: the mix is loud, and every stem has sound.
            XCTAssertGreaterThan(mix.map { abs(Int($0)) }.max() ?? 0, 16000)
            for stem in stems { XCTAssertGreaterThan(stem.map { abs(Int($0)) }.max() ?? 0, 1000) }
        }
    }

    /// Asking the core for the parts leaves the mix it writes untouched, bit
    /// for bit, so a stem export and a WAV export hear the same song.
    func testTheCoresMixIsTheSameWithOrWithoutParts() {
        let song = makeSong()
        let frames = 4096
        func run(parts: Bool) -> [Float] {
            let core = ChipCore(sampleRate: WavExport.sampleRate)
            core.load(song: song)
            core.setSongMode(true)
            core.start()
            var out = [Float](repeating: 0, count: frames)
            var stems = [Float](repeating: 0, count: frames * song.tracks.count)
            var all: [Float] = []
            for _ in 0..<8 {
                out.withUnsafeMutableBufferPointer { o in
                    stems.withUnsafeMutableBufferPointer { s in
                        core.render(frames: frames, into: o.baseAddress!, stems: parts ? s.baseAddress : nil)
                    }
                }
                all += out
            }
            return all
        }
        XCTAssertEqual(run(parts: true), run(parts: false))
    }

    // MARK: Cleanup

    /// The launch sweep and a deleted song take the stem folder like any
    /// other export.
    func testTheSweepTakesStemFolders() throws {
        let root = fm.temporaryDirectory.appendingPathComponent("stem-sweep-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let id = UUID().uuidString
        let folder = root.appendingPathComponent("\(id)/\(ExportFiles.stemsFolderName)/Song", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appendingPathComponent("Song - Lead.wav"))
        try Data("x".utf8).write(to: root.appendingPathComponent("\(id)/Song.wav"))

        ExportFiles.sweep(root: root)

        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent(id).path),
                       "the stems and the song folder they leave empty go")
    }

    func testDeletingASongTakesItsStems() throws {
        let root = fm.temporaryDirectory.appendingPathComponent("stem-delete-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let id = UUID()
        let folder = root.appendingPathComponent("\(id.uuidString)/\(ExportFiles.stemsFolderName)/Song", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appendingPathComponent("Song - Lead.wav"))

        ExportFiles.removeExports(forSongID: id, root: root)

        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent(id.uuidString).path))
    }

    /// A share sheet still offering the stems keeps them through a delete,
    /// as it does a single file.
    func testADeleteLeavesStemsTheShareSheetIsOffering() {
        let song = makeSong()
        XCTAssertFalse(ExportFiles.removesExportsOnDelete(songID: song.id,
                                                          exportURL: ExportFiles.stemsFolder(for: song),
                                                          exportingSongID: nil))
    }

    /// Renaming the song and exporting again leaves one stem folder, under
    /// the new name, and an ordinary WAV beside it is kept.
    func testAReExportAfterARenameReplacesTheOldStemFolder() throws {
        var song = makeSong()
        let mix = try renderMix(song, ExportOptions())
        let old = try renderStems(song, ExportOptions())
        ExportFiles.pruneStale(keeping: old)
        song.name = "Renamed"
        let new = try renderStems(song, ExportOptions())
        ExportFiles.pruneStale(keeping: new)

        XCTAssertFalse(fm.fileExists(atPath: old.path))
        XCTAssertTrue(fm.fileExists(atPath: new.path))
        XCTAssertEqual(try wavs(in: new).count, 3)
        // The plain WAV is under the old name, so a rename prunes it, as it
        // would for any export.
        XCTAssertFalse(fm.fileExists(atPath: mix.path))
    }

    func testAPlainWavExportKeepsTheStemsOfTheSameName() throws {
        let song = makeSong()
        let stems = try renderStems(song, ExportOptions())
        let mix = try renderMix(song, ExportOptions())
        ExportFiles.pruneStale(keeping: mix)
        XCTAssertTrue(fm.fileExists(atPath: stems.path))
        XCTAssertEqual(try wavs(in: stems).count, 3)
    }

    // MARK: Hand-off

    /// `Export.render` is what Studio calls: the option reaches the stems.
    func testExportRenderWithSeparateChannelsReturnsTheFolder() async throws {
        let song = makeSong()
        var options = ExportOptions()
        options.separateChannels = true
        guard case .success(let url) = await Export.render(ExportRequest(song: song, options: options)) else {
            return XCTFail("stem export failed")
        }
        XCTAssertEqual(url, ExportFiles.stemsFolder(for: song))
    }

    /// The option only means something for a WAV; a MIDI file left with it
    /// on is still one MIDI file.
    func testSeparateChannelsIsIgnoredForMidi() async throws {
        var options = ExportOptions()
        options.separateChannels = true
        options.format = .midi
        XCTAssertFalse(options.writesStems)
        guard case .success(let url) = await Export.render(ExportRequest(song: makeSong(), options: options)) else {
            return XCTFail("MIDI export failed")
        }
        XCTAssertEqual(url.pathExtension, "mid")
    }

    /// iOS hands the share sheet the files rather than the folder: Save to
    /// Files, AirDrop, Mail and Messages all take file URLs, and a folder
    /// URL is only understood by some of them.
    func testTheShareSheetIsGivenTheStemFilesInsteadOfTheFolder() throws {
        let folder = try renderStems(makeSong(), ExportOptions())
        let items = ShareItems.expanding(folder)
        XCTAssertEqual(items.map(\.lastPathComponent),
                       ["Stem Song - Lead 2.wav", "Stem Song - Lead.wav", "Stem Song - Triangle.wav"])
        let file = folder.appendingPathComponent("Stem Song - Lead.wav")
        XCTAssertEqual(ShareItems.expanding(file), [file])
    }

    func testTheMacSavesStemsToMusic() {
        let folder = ExportFiles.stemsFolder(for: makeSong())
        XCTAssertEqual(ExportDestination.directory(for: folder, home: URL(fileURLWithPath: "/Users/x")).path,
                       "/Users/x/Music")
        XCTAssertEqual(ExportDestination.suggestedName(for: folder), "Stem Song")
    }

    #if os(macOS)
    /// Dragging the finished export out hands Finder or a DAW its file URL.
    func testTheDragCarriesTheExportsFileURL() {
        let folder = ExportFiles.stemsFolder(for: makeSong())
        let provider = ExportDrag.itemProvider(for: folder)
        XCTAssertTrue(provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))
        XCTAssertEqual(provider.suggestedName, "Stem Song")
        XCTAssertTrue(ExportDrag.itemProvider(for: nil).registeredTypeIdentifiers.isEmpty)
    }
    #endif

    func testAShareFailureCallsThemWavFiles() {
        XCTAssertEqual(WriteFailureMessage.fileNoun(for: ExportFiles.stemsFolder(for: makeSong())), "WAV files")
    }
}
