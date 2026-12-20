import XCTest
@testable import Chiptune

/// The oscilloscopes in an exported video: which options draw them, the audio
/// they read, how each trace is picked, and where they go.
final class ScopeTests: XCTestCase {

    private func options(_ style: ExportOptions.VideoStyle, scopes: Bool = false) -> ExportOptions {
        var options = ExportOptions()
        options.format = .video
        options.videoStyle = style
        options.showsScopes = scopes
        return options
    }

    // MARK: Options

    func testScopesAreOffUntilAskedFor() {
        XCTAssertFalse(ExportOptions().showsScopes)
        XCTAssertFalse(options(.grid).drawsScopes)
        XCTAssertFalse(options(.cover).drawsScopes)
    }

    func testTheSwitchAddsThemToGridAndCartridge() {
        XCTAssertTrue(options(.grid, scopes: true).drawsScopes)
        XCTAssertTrue(options(.cover, scopes: true).drawsScopes)
    }

    /// The Scopes style is nothing but scopes, so it ignores the switch and
    /// the sheet doesn't offer it.
    func testTheScopesStyleAlwaysDrawsThem() {
        XCTAssertTrue(options(.scopes).drawsScopes)
        XCTAssertFalse(ExportControls.showsScopesSwitch(options(.scopes)))
        XCTAssertTrue(ExportControls.showsScopesSwitch(options(.grid)))
        XCTAssertTrue(ExportControls.showsScopesSwitch(options(.cover)))
    }

    func testOnlyAVideoHasScopes() {
        for format in [ExportOptions.Format.wav, .midi] {
            var options = options(.scopes, scopes: true)
            options.format = format
            XCTAssertFalse(options.drawsScopes, "\(format)")
            XCTAssertFalse(ExportControls.showsScopesSwitch(options), "\(format)")
        }
    }

    // MARK: Audio

    /// The soundtrack is the same file with and without scopes, and the
    /// parts handed to them add up to it, sample for sample.
    func testThePartsAddUpToAnUnchangedSoundtrack() throws {
        var song = TestSongs.golden()
        song.tracks[1].muted = true
        let request = ExportRequest(song: song, options: options(.grid, scopes: true))
        let plain = FileManager.default.temporaryDirectory.appendingPathComponent("plain-\(UUID().uuidString).wav")
        let scoped = FileManager.default.temporaryDirectory.appendingPathComponent("scoped-\(UUID().uuidString).wav")
        defer {
            try? FileManager.default.removeItem(at: plain)
            try? FileManager.default.removeItem(at: scoped)
        }
        guard case .success = WavExport.render(request, to: plain) else { return XCTFail("plain render failed") }
        let (result, audio) = WavExport.renderWithScopes(request, to: scoped)
        guard case .success = result else { return XCTFail("scoped render failed: \(result)") }
        let scopes = try XCTUnwrap(audio)
        let data = try Data(contentsOf: plain)
        XCTAssertEqual(data, try Data(contentsOf: scoped))

        XCTAssertEqual(scopes.trackCount, song.tracks.count)
        XCTAssertEqual(scopes.reach(track: 1), 0, "a muted track has no wave")
        let pcm = data.subdata(in: 44..<data.count).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        let parts = song.tracks.indices.map { scopes.samples(track: $0, from: 0, count: pcm.count) }
        let peak = (0..<pcm.count).map { i in abs(parts.reduce(Float(0)) { $0 + $1[i] }) }.max() ?? 0
        let scale = peak > 1 ? 1 / peak : 1
        for i in stride(from: 0, to: pcm.count, by: 97) {
            let sum = parts.reduce(Float(0)) { $0 + $1[i] } * scale
            XCTAssertEqual(sum, Float(pcm[i]) / 32767, accuracy: 0.001, "sample \(i)")
        }
    }

    /// Ten minutes of one track's part is about 106 MB, so a track the
    /// arrangement never plays a note on doesn't get one.
    func testOnlyTracksThatPlayANoteGetAPart() {
        var song = Song(name: "One track")
        song.patterns[0].rows[0][0] = 60
        XCTAssertGreaterThan(song.tracks.count, 1)
        XCTAssertEqual(WavExport.scopeTracks(in: song), [0])
        song.tracks[0].muted = true
        XCTAssertEqual(WavExport.scopeTracks(in: song), [])
    }

    func testReadingPastEitherEndGivesSilence() {
        let audio = ScopeAudio(tracks: [[0.5, 0.25]])
        XCTAssertEqual(audio.samples(track: 0, from: -1, count: 4), [0, 0.5, 0.25, 0])
        XCTAssertEqual(audio.samples(track: 0, from: 90, count: 2), [0, 0])
        XCTAssertEqual(audio.samples(track: 7, from: 0, count: 2), [0, 0])
    }

    // MARK: Trace

    private func square(hz: Double, seconds: Double = 1) -> [Float] {
        (0..<Int(44100 * seconds)).map { (Double($0) * hz / 44100).truncatingRemainder(dividingBy: 1) < 0.5 ? 0.5 : -0.5 }
    }

    private let window = ScopeTrace.Window(cycles: 4, shortest: 0.003, longest: 0.012)

    /// Every frame starts at the same point in the wave, so a held note
    /// stands still instead of sliding about.
    func testAHeldNoteStandsStill() {
        let audio = ScopeAudio(tracks: [square(hz: 441)])
        let first = ScopeTrace.points(audio, track: 0, sample: 1470, window: window, pitched: true)
        XCTAssertFalse(first.isEmpty)
        for frame in 2..<20 {
            XCTAssertEqual(ScopeTrace.points(audio, track: 0, sample: frame * 1470, window: window, pitched: true),
                           first, "frame \(frame)")
        }
    }

    /// 441 Hz is 100 samples a cycle, so four are 400; a low note's four
    /// would run long and stop at the longest window, 12 ms.
    func testTheWindowShowsAFewCyclesWithinItsLimits() {
        let mid = ScopeAudio(tracks: [square(hz: 441)])
        XCTAssertEqual(ScopeTrace.points(mid, track: 0, sample: 0, window: window, pitched: true).count, 400)
        let low = ScopeAudio(tracks: [square(hz: 55)])
        XCTAssertEqual(ScopeTrace.points(low, track: 0, sample: 0, window: window, pitched: true).count, 529)
        // Noise has no cycle to count.
        XCTAssertEqual(ScopeTrace.points(mid, track: 0, sample: 0, window: window, pitched: false).count, 529)
    }

    /// Scaled by the track's own loudest moment: full height there, less as
    /// the note fades, never outside.
    func testATraceFillsItsHeightAndStaysInside() {
        let loud = square(hz: 441, seconds: 0.5)
        let audio = ScopeAudio(tracks: [loud + loud.map { $0 / 4 }])
        let full = ScopeTrace.points(audio, track: 0, sample: 0, window: window, pitched: true).map(abs).max() ?? 0
        let faded = ScopeTrace.points(audio, track: 0, sample: 30000, window: window, pitched: true).map(abs).max() ?? 0
        XCTAssertEqual(full, 1, accuracy: 0.001)
        XCTAssertEqual(faded, 0.5, accuracy: 0.001, "a quarter the level is half the height")
    }

    func testASilentTrackIsAFlatLine() {
        let audio = ScopeAudio(tracks: [[Float](repeating: 0, count: 5000)])
        let points = ScopeTrace.points(audio, track: 0, sample: 0, window: window, pitched: true)
        XCTAssertTrue(points.allSatisfy { $0 == 0 })
    }

    /// The search for the wave's rise runs past the frame, and used to find
    /// the next note while this frame was still silent.
    func testANoteIsNotDrawnBeforeTheFrameItSoundsIn() {
        let silence = [Float](repeating: 0, count: 2205)
        let audio = ScopeAudio(tracks: [silence + square(hz: 441)])
        for pitched in [true, false] {
            let before = ScopeTrace.points(audio, track: 0, sample: 0, window: window, pitched: pitched)
            XCTAssertGreaterThan(before.count, 1)
            XCTAssertTrue(before.allSatisfy { $0 == 0 }, "pitched \(pitched)")
            let during = ScopeTrace.points(audio, track: 0, sample: 1470, window: window, pitched: pitched)
            XCTAssertEqual(during.map(abs).max() ?? 0, 1, accuracy: 0.001, "pitched \(pitched)")
        }
    }

    // MARK: Layout

    private func assertStacked(_ rects: [CGRect], inside area: CGRect, _ what: String) {
        for (index, rect) in rects.enumerated() {
            XCTAssertTrue(area.contains(rect), "\(what) / \(index) inside")
            XCTAssertGreaterThan(rect.height, 24, "\(what) / \(index)")
            if index > 0 { XCTAssertLessThanOrEqual(rects[index - 1].maxY, rect.minY, "\(what) / \(index)") }
        }
    }

    func testScopesFitForOneToEightTracks() {
        for count in 1...8 {
            let layout = VideoLayout(trackCount: count, showsScopes: true)
            for track in 0..<count {
                let scope = layout.gridScopeRect(track: track)
                let cell = layout.cellRect(track: track, centerY: 0)
                XCTAssertEqual(scope.midX, cell.midX)
                XCTAssertLessThan(scope.width, cell.width)
                XCTAssertGreaterThanOrEqual(scope.minY, layout.columnHeaderRect(track: track).maxY)
                XCTAssertLessThan(scope.maxY, layout.gridRect.minY)
            }
            let content = CGRect(x: VideoLayout.safeRect.minX, y: layout.headerRect.maxY, width: VideoLayout.safeRect.width,
                                 height: VideoLayout.contentBottom - layout.headerRect.maxY)
            assertStacked((0..<count).map { layout.laneRect(track: $0) }, inside: content, "lanes \(count)")
            let label = CGRect(x: layout.labelRect.minX, y: layout.coverMetaRect.maxY, width: layout.labelRect.width,
                               height: layout.coverProgressRect.minY - layout.coverMetaRect.maxY)
            assertStacked((0..<count).map { layout.coverLaneRect(track: $0) }, inside: label, "cartridge \(count)")
        }
    }

    // MARK: Lane names

    private let nameLane = CGRect(x: 100, y: 0, width: 840, height: 100)

    /// Default names keep the slot they were designed with.
    func testShortNamesKeepTheirSlot() {
        XCTAssertEqual(VideoLayout.laneParts(nameLane, fontSize: 28, widestName: 87).name.width, 112)
    }

    /// Sixteen characters, the longest a name can be, fit in both styles,
    /// clear of the trace.
    func testALongNameGetsTheRoomItNeeds() {
        for (width, size) in [(VideoLayout.safeRect.width, CGFloat(28)), (VideoLayout(trackCount: 4).coverTitleRect.width, 24)] {
            let font = PlatformFont.monospacedSystemFont(ofSize: size, weight: .bold)
            let widest = ("Harmony Lead Two" as NSString).size(withAttributes: [.font: font]).width
            let parts = VideoLayout.laneParts(CGRect(x: 0, y: 0, width: width, height: 100), fontSize: size, widestName: widest)
            XCTAssertGreaterThan(parts.name.width, widest)
            XCTAssertEqual(parts.scope.minX, parts.name.maxX)
            XCTAssertGreaterThanOrEqual(parts.scope.width, width / 2)
        }
    }

    /// Wider than that, as in Japanese, a name is cut short before the trace is.
    func testANameNeverTakesMoreThanNearlyHalfItsLane() {
        XCTAssertEqual(VideoLayout.laneParts(nameLane, fontSize: 28, widestName: 900).name.width, 378)
    }

    /// Off, the Grid is exactly where it has always been.
    func testWithoutScopesTheGridIsUnmoved() {
        XCTAssertEqual(VideoLayout(trackCount: 4).gridRect, CGRect(x: 120, y: 470, width: 840, height: 906))
        XCTAssertLessThan(VideoLayout(trackCount: 4, showsScopes: true).gridRect.height, 906)
    }

    // MARK: Words

    func testTheFootersSayWhatTheScopesShow() {
        XCTAssertEqual(ExportOptions.VideoStyle.scopes.label, "Scopes")
        XCTAssertEqual(ExportStyleFooter.text(for: .scopes), "A moving line for each track that draws the shape of its sound.")
        XCTAssertEqual(ExportStyleFooter.text(for: .cover, scopes: true),
                       "A game cartridge with the song's title and a moving line for each track that draws the shape of its sound.")
        XCTAssertEqual(ExportStyleFooter.scopesSwitch(for: .grid),
                       "Adds a moving line above each track that draws the shape of its sound.")
        XCTAssertEqual(ExportStyleFooter.scopesSwitch(for: .cover), "Swaps the bars for moving lines that draw the shape of each track's sound.")
    }
}
