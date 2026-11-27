import Foundation

/// What a note on from a MIDI keyboard does.
enum RecordMode: Equatable, CaseIterable {
    /// Picks the pitch and plays it, as clicking an on-screen key does.
    case off
    /// Writes the note at the cursor and moves down by `recordStepSize`, the
    /// way typing a note does. Played at any pace, it is how a part is
    /// entered from a keyboard one note at a time.
    case step
    /// While the sequencer plays, writes the note at the step nearest to when
    /// it was played. Stopped, it is step record: there is no playhead to
    /// place a note against.
    case live

    /// The next mode round: off, step, live, off.
    var next: RecordMode {
        let all = RecordMode.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

/// A live-recorded note written into the song but not yet into the core.
/// Its step is still ahead of the sequencer on this pass, and the note has
/// already been heard as it was played; mirrored now, the sequencer would
/// play it a second time a moment later.
struct DeferredLiveNote: Equatable {
    var patternID: UUID
    var track: Int
    var step: Int
    /// The `playPass` on which the sequencer reaches `step`.
    var pass: Int
}

extension Studio {

    /// For a menu item or a shortcut: off, step, live, off.
    func cycleRecordMode() {
        recordMode = recordMode.next
    }

    /// A key pressed on a MIDI keyboard. `note` is a pitch the grid can hold
    /// (`MidiNoteInput.pitch(forNote:)`). A key's release writes nothing in
    /// any mode, so there is no note off here: a cell holds a note, not how
    /// long a key was down.
    func midiNoteOn(_ note: Int8) {
        switch recordMode {
        case .off:
            // Exactly what a clicked on-screen key does.
            selectedNote = note
            audition(note)
        case .step:
            typeNote(note, advancingBy: recordStepSize)
        case .live:
            if isPlaying {
                recordLive(note)
            } else {
                typeNote(note, advancingBy: recordStepSize)
            }
        }
    }

    /// Seconds one step lasts at the song's tempo.
    var secondsPerStep: TimeInterval {
        60.0 / (song.tempo.clamped(to: Chip.tempoRange) * Double(Chip.stepsPerBeat))
    }

    /// Where a note played now belongs: the step under the playhead, or the
    /// next one when more than half of this one has gone by, since a note
    /// played just before a step is meant for it. Past the pattern's end it
    /// is the first step of whatever plays next: the same pattern looping in
    /// PATT, the next arrangement slot's in SONG.
    ///
    /// `ahead` is true when that step has not sounded yet on this pass.
    func liveRecordTarget() -> (pattern: Int, step: Int, pass: Int, ahead: Bool)? {
        guard song.patterns.indices.contains(playingPattern) else { return nil }
        let length = max(song.patterns[playingPattern].length, 1)
        let elapsed = max(clock() - stepStartedAt, 0)
        let offset = Int((elapsed / max(secondsPerStep, .ulpOfOne)).rounded())
        let step = playhead + offset
        if step < length {
            return (playingPattern, step, playPass, offset > 0)
        }
        let next: Int
        if songMode {
            let chain = song.chain
            next = chain.isEmpty ? playingPattern : chain[(playingChainSlot + 1) % chain.count]
        } else {
            // A PATT loop starts over on the pattern being edited, which is
            // what the core switches to at the end of a pass.
            next = selectedPattern
        }
        guard song.patterns.indices.contains(next) else { return nil }
        let nextLength = max(song.patterns[next].length, 1)
        return (next, min(step - length, nextLength - 1), playPass + 1, true)
    }

    /// Live record's write. Into the pattern sounding, which in SONG mode is
    /// not always the one on screen, and without pinning the grid there: a
    /// take played over the song must not stop the grid following it.
    private func recordLive(_ note: Int8) {
        clearSelection()
        guard !song.tracks.isEmpty else { return }
        clampCursor()
        let track = selectedTrack
        // Heard as played, now, whichever step it lands on.
        selectedNote = note
        audition(note, on: track)
        guard let target = liveRecordTarget() else { return }
        let id = song.patterns[target.pattern].id
        if song.patterns[target.pattern].rows[track][target.step] != note {
            checkpoint(run: .liveRecord(pattern: id, pass: target.pass))
            song.patterns[target.pattern].rows[track][target.step] = note
        }
        if target.ahead {
            // Even a cell that already held this note is emptied in the core
            // for now, or the sequencer would play it again on top of the one
            // just auditioned.
            engine.core.setNote(pattern: target.pattern, track: track, step: target.step,
                                note: Chip.emptyNote)
            deferredLiveNotes.removeAll { $0.patternID == id && $0.track == track && $0.step == target.step }
            deferredLiveNotes.append(DeferredLiveNote(patternID: id, track: track,
                                                      step: target.step, pass: target.pass))
        } else {
            // The step sounded already this pass; the next one plays it.
            engine.core.setNote(pattern: target.pattern, track: track, step: target.step, note: note)
        }
    }

    /// Hands the core each held-back note whose step the sequencer has gone
    /// past, so the next pass plays it. `all` hands over every one, for when
    /// playback stops.
    ///
    /// Reads the song's cell as it is now rather than the note as recorded:
    /// an undo or another edit since then is what the core must play.
    func flushDeferredLiveNotes(all: Bool = false) {
        guard !deferredLiveNotes.isEmpty else { return }
        deferredLiveNotes.removeAll { held in
            guard all || playPass > held.pass || (playPass == held.pass && playhead > held.step)
            else { return false }
            if let pattern = song.patterns.firstIndex(where: { $0.id == held.patternID }),
               let note = song.patterns[pattern].rows[safe: held.track]?[safe: held.step] {
                engine.core.setNote(pattern: pattern, track: held.track, step: held.step, note: note)
            }
            return true
        }
    }
}
