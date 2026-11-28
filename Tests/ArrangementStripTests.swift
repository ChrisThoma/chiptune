import XCTest
@testable import Chiptune

/// The Mac's always-visible arrangement strip: which block is outlined, which
/// one shows the green ▶, what each block and the trailing summary say, and
/// where a dropped block lands. The view only draws what these return.
final class ArrangementStripTests: XCTestCase {

    /// A(16) ×2, B(32) ×1, A ×1, C(64) ×4 at 120 BPM.
    private func song() -> Song {
        var song = Song()
        song.tempo = 120
        let trackCount = song.tracks.count
        var a = song.patterns[0]
        a.name = "A"
        let b = Pattern(name: "B", length: 32, trackCount: trackCount)
        let c = Pattern(name: "C", length: 64, trackCount: trackCount)
        song.patterns = [a, b, c]
        song.arrangement = [
            SongSection(patternID: a.id, repeats: 2),
            SongSection(patternID: b.id, repeats: 1),
            SongSection(patternID: a.id, repeats: 1),
            SongSection(patternID: c.id, repeats: 4),
        ]
        return song
    }

    // MARK: Sounding

    func testOnlySongPlaybackHasASoundingSection() {
        XCTAssertEqual(ArrangementStrip.soundingSection(isPlaying: true, songMode: true,
                                                        playingSection: 2, sectionCount: 4), 2)
        XCTAssertNil(ArrangementStrip.soundingSection(isPlaying: true, songMode: false,
                                                      playingSection: 2, sectionCount: 4))
        XCTAssertNil(ArrangementStrip.soundingSection(isPlaying: false, songMode: true,
                                                      playingSection: 2, sectionCount: 4))
    }

    func testAStalePlayingSectionPastTheEndSoundsNothing() {
        XCTAssertNil(ArrangementStrip.soundingSection(isPlaying: true, songMode: true,
                                                      playingSection: 4, sectionCount: 4))
        XCTAssertNil(ArrangementStrip.soundingSection(isPlaying: true, songMode: true,
                                                      playingSection: -1, sectionCount: 4))
    }

    // MARK: Editing outline

    /// One outline even when the edited pattern is used by several sections.
    func testTheFirstSectionWithTheEditedPatternIsOutlinedByDefault() {
        let song = song()
        XCTAssertEqual(ArrangementStrip.editedSection(song.arrangement, selectedPatternID: song.patterns[0].id,
                                                      sounding: nil, clicked: nil), 0)
        XCTAssertEqual(ArrangementStrip.editedSection(song.arrangement, selectedPatternID: song.patterns[2].id,
                                                      sounding: nil, clicked: nil), 3)
    }

    /// Clicking the second A block outlines that block, not the first A.
    func testTheClickedSectionWinsWhileItStillPlaysTheEditedPattern() {
        let song = song()
        let secondA = song.arrangement[2].id
        XCTAssertEqual(ArrangementStrip.editedSection(song.arrangement, selectedPatternID: song.patterns[0].id,
                                                      sounding: nil, clicked: secondA), 2)
        // Once another pattern is selected some other way, the click is stale.
        XCTAssertEqual(ArrangementStrip.editedSection(song.arrangement, selectedPatternID: song.patterns[1].id,
                                                      sounding: nil, clicked: secondA), 1)
    }

    /// While SONG playback follows the arrangement, the sounding A is the one
    /// being shown in the grid.
    func testTheSoundingSectionWinsWhenItPlaysTheEditedPattern() {
        let song = song()
        XCTAssertEqual(ArrangementStrip.editedSection(song.arrangement, selectedPatternID: song.patterns[0].id,
                                                      sounding: 2, clicked: song.arrangement[0].id), 2)
        // Sounding B while A is edited: the outline stays on an A.
        XCTAssertEqual(ArrangementStrip.editedSection(song.arrangement, selectedPatternID: song.patterns[0].id,
                                                      sounding: 1, clicked: nil), 0)
    }

    func testAPatternNoSectionPlaysOutlinesNothing() {
        let song = song()
        XCTAssertNil(ArrangementStrip.editedSection(song.arrangement, selectedPatternID: UUID(),
                                                    sounding: nil, clicked: nil))
        XCTAssertNil(ArrangementStrip.editedSection(song.arrangement, selectedPatternID: nil,
                                                    sounding: nil, clicked: nil))
    }

    // MARK: Blocks

    func testBlocksShowThePatternNameAndRepeatCount() {
        let song = song()
        let blocks = ArrangementStrip.blocks(song: song, selectedPattern: 1, sounding: 3, clicked: nil)
        XCTAssertEqual(blocks.map(\.name), ["A", "B", "A", "C"])
        XCTAssertEqual(blocks.map(\.repeats), ["×2", "×1", "×1", "×4"])
        XCTAssertEqual(blocks.map(\.editing), [false, true, false, false])
        XCTAssertEqual(blocks.map(\.sounding), [false, false, false, true])
        XCTAssertEqual(blocks.map(\.patternIndex), [0, 1, 0, 2])
        XCTAssertEqual(blocks.map(\.id), song.arrangement.map(\.id))
    }

    func testASectionWhosePatternIsGoneShowsAQuestionMark() {
        var song = song()
        song.arrangement.append(SongSection(patternID: UUID()))
        let last = ArrangementStrip.blocks(song: song, selectedPattern: 0, sounding: nil, clicked: nil).last
        XCTAssertEqual(last?.name, "?")
        XCTAssertNil(last?.patternIndex)
    }

    func testTheBlockReadsAsOneVoiceOverLabel() {
        let song = song()
        let blocks = ArrangementStrip.blocks(song: song, selectedPattern: 0, sounding: 3, clicked: nil)
        XCTAssertEqual(blocks[0].accessibilityLabel, "Section 1, pattern A, plays 2 times")
        XCTAssertEqual(blocks[1].accessibilityLabel, "Section 2, pattern B, plays once")
        XCTAssertEqual(blocks[0].accessibilityValue, "Editing")
        XCTAssertEqual(blocks[3].accessibilityValue, "Playing")
        XCTAssertEqual(blocks[1].accessibilityValue, "")
    }

    // MARK: Summary

    /// 16·2 + 32 + 16 + 64·4 = 336 steps; at 120 BPM a step is 1/8 s: 42 s.
    func testTheSummaryCountsSectionsAndTimesTheWholeSong() {
        XCTAssertEqual(ArrangementStrip.summary(song: song()), "4 sections · 0:42")
    }

    func testOneSectionIsSingular() {
        XCTAssertEqual(ArrangementStrip.summary(song: Song()), "1 section · 0:02")
    }

    func testTheClockIsAlwaysMinutesAndSeconds() {
        XCTAssertEqual(ArrangementStrip.clock(0), "0:00")
        XCTAssertEqual(ArrangementStrip.clock(5.2), "0:05")
        XCTAssertEqual(ArrangementStrip.clock(59.6), "1:00")
        XCTAssertEqual(ArrangementStrip.clock(102), "1:42")
        XCTAssertEqual(ArrangementStrip.clock(3725), "62:05")
        XCTAssertEqual(ArrangementStrip.clock(-3), "0:00")
    }

    func testTheSummaryFollowsTheTempo() {
        var song = song()
        song.tempo = 60 // a step is 1/4 s: 336 steps, 84 s
        XCTAssertEqual(ArrangementStrip.summary(song: song), "4 sections · 1:24")
    }

    // MARK: Drops

    private func moved(_ dragged: Int, _ target: ArrangementStrip.DropTarget) -> [Int] {
        var sections = [0, 1, 2, 3]
        let destination = ArrangementStrip.destination(draggedIndex: dragged, target: target)
        sections.move(fromOffsets: IndexSet(integer: dragged), toOffset: destination)
        return sections
    }

    func testDroppingOnABlockMatchesThePopoversReorder() {
        XCTAssertEqual(moved(0, .block(2)), [1, 2, 0, 3])
        XCTAssertEqual(moved(3, .block(1)), [0, 3, 1, 2])
        XCTAssertEqual(moved(2, .block(2)), [0, 1, 2, 3])
    }

    /// The + block and the empty strip after it take a section to the end.
    func testDroppingOnTheAddBlockMovesToTheEnd() {
        XCTAssertEqual(moved(0, .end(count: 4)), [1, 2, 3, 0])
        XCTAssertEqual(moved(3, .end(count: 4)), [0, 1, 2, 3])
    }

    /// Move left / Move right in the block's menu.
    func testNudgesStepOnePlaceAndStopAtTheEnds() {
        XCTAssertEqual(ArrangementStrip.nudge(from: 1, by: -1, count: 4), 0)
        XCTAssertEqual(ArrangementStrip.nudge(from: 1, by: 1, count: 4), 3)
        XCTAssertNil(ArrangementStrip.nudge(from: 0, by: -1, count: 4))
        XCTAssertNil(ArrangementStrip.nudge(from: 3, by: 1, count: 4))
        var sections = [0, 1, 2, 3]
        sections.move(fromOffsets: IndexSet(integer: 1), toOffset: ArrangementStrip.nudge(from: 1, by: 1, count: 4)!)
        XCTAssertEqual(sections, [0, 2, 1, 3])
        sections = [0, 1, 2, 3]
        sections.move(fromOffsets: IndexSet(integer: 1), toOffset: ArrangementStrip.nudge(from: 1, by: -1, count: 4)!)
        XCTAssertEqual(sections, [1, 0, 2, 3])
    }
}
