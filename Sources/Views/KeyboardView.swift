import SwiftUI

/// Piano used to pick the note that taps write into the grid. One octave
/// everywhere except a window wide enough to dock two beside the grid.
struct KeyboardView: View {
    @Bindable var studio: Studio
    @Environment(\.chipLayout) private var layout
    /// Lives on the model rather than here, so the hardware note keys and
    /// these buttons can't end up an octave apart; see `NoteKeys`.
    private var octave: Int { studio.octave }

    /// Semitone offsets of one octave's white keys, C up to but not including
    /// the next C — that closing C belongs to the octave above, and is added
    /// once at the top so two octaves don't draw it twice in the middle.
    private let whiteOffsetsInOctave = [0, 2, 4, 5, 7, 9, 11]
    /// Black keys of one octave as (semitone offset, index of the white key it
    /// sits after).
    private let blackKeysInOctave: [(offset: Int, after: Int)] = [
        (1, 0), (3, 1), (6, 3), (8, 4), (10, 5)
    ]

    private var octaveCount: Int { max(1, layout.keyboardOctaves) }

    /// Each octave is the table again a twelfth up, which is what an octave
    /// is; the seven white keys per octave keep the black keys' `after`
    /// indices lining up across the join.
    private var whiteOffsets: [Int] {
        var offsets: [Int] = []
        for octave in 0..<octaveCount {
            offsets += whiteOffsetsInOctave.map { $0 + octave * 12 }
        }
        offsets.append(octaveCount * 12)
        return offsets
    }

    private var blackKeys: [(offset: Int, after: Int)] {
        var keys: [(offset: Int, after: Int)] = []
        for octave in 0..<octaveCount {
            keys += blackKeysInOctave.map {
                (offset: $0.offset + octave * 12,
                 after: $0.after + octave * whiteOffsetsInOctave.count)
            }
        }
        return keys
    }

    /// The octave buttons name the lowest octave on screen, whether that's
    /// the only one or the bottom of two.
    private var baseMidi: Int { octave * 12 }

    var body: some View {
        VStack(spacing: 8) {
            controls
            GeometryReader { geo in
                // The padding is outside this GeometryReader, so its width is
                // already the keyboard's inset width.
                let keys = ChipLayout.KeyboardGeometry(insetWidth: geo.size.width,
                                                       whiteKeys: whiteOffsets.count)
                ZStack(alignment: .topLeading) {
                    HStack(spacing: ChipLayout.whiteKeySpacing) {
                        ForEach(whiteOffsets, id: \.self) { offset in
                            key(midi: baseMidi + offset, black: false)
                        }
                    }
                    ForEach(blackKeys, id: \.offset) { black in
                        key(midi: baseMidi + black.offset, black: true)
                            .frame(width: keys.blackWidth, height: geo.size.height * 0.6)
                            .offset(x: keys.blackKeyOffset(after: black.after))
                    }
                }
            }
            .frame(height: layout.keyboardHeight)
            #if os(macOS)
            // The keys only; the control row above keeps the full width.
            .frame(maxWidth: layout.keysMaxWidth)
            #endif
        }
        // On an iPad the keys stop widening partway across the window and
        // center; eight white keys spread over the full width are wider than a
        // hand and stop looking like an instrument. The octave buttons and
        // REST come in with them, so they bracket the keys they act on rather
        // than sitting out at the window's edges.
        .frame(maxWidth: layout.keyboardMaxWidth)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, ChipLayout.keyboardHorizontalPadding)
        .padding(.bottom, 6)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            // Paired rather than bracketing a readout: every white key
            // already shows its own octave in its label ("C4"), and a
            // tester read the old "OCT 4" text between them as a date.
            // VoiceOver still gets the number, as each button's value.
            HStack(spacing: 4) {
                Button {
                    studio.shiftOctave(-1)
                } label: {
                    Image(systemName: "chevron.left").chipFont(13)
                }
                .buttonStyle(PadStyle())
                .disabled(octave <= Studio.octaveRange.lowerBound)
                .accessibilityLabel("Octave down")
                .chipHelp(.octaveDown)
                .accessibilityValue("\(octave - 1)")

                Button {
                    studio.shiftOctave(1)
                } label: {
                    Image(systemName: "chevron.right").chipFont(13)
                }
                .buttonStyle(PadStyle())
                .disabled(octave >= Studio.octaveRange.upperBound)
                .accessibilityLabel("Octave up")
                .chipHelp(.octaveUp)
                .accessibilityValue("\(octave - 1)")
            }

            keyMenu

            Spacer()

            // Which track a tap lands on matters more now that a song can hold
            // several of the same kind, so the target is named here.
            VStack(spacing: 1) {
                Text(NoteName.label(studio.selectedNote))
                    .chipFont(15, weight: .bold)
                    .foregroundStyle(Theme.color(for: studio.selectedKind))
                // The full label: this slot is flexible, and it's the readout
                // that says where a tap is about to land.
                //
                // Except while REST is armed, when the line above already reads
                // "REST" in the track's color and the track name is the least
                // useful thing on screen. A tester's "I don't understand what
                // the off button does" had nowhere to be answered — the only
                // prose about it in the app is buried in the sound editor — and
                // borrowing this line costs no height, so the keyboard can't
                // jump and the grid doesn't lose a row to it.
                Text(studio.noteOffArmed
                     ? "silence from here"
                     : studio.song.fullLabel(for: studio.selectedTrack))
                    .chipFont(9)
                    .lineLimit(1)
                    .foregroundStyle(Theme.dim)
            }
            .accessibilityElement(children: .combine)

            Spacer()

            // Writes a note-off into the grid instead of a pitch, for cutting
            // sustained notes on a channel that holds. Tapping it again puts
            // the previous pitch back, so it can be undone where it was armed
            // rather than by hunting for a key on the keyboard below.
            let armed = studio.noteOffArmed
            Button {
                studio.toggleNoteOff()
            } label: {
                Text(ControlLabel.rest).chipFont(12)
                    .lineLimit(1)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            .buttonStyle(PadStyle(active: armed))
            .accessibilityLabel("Rest")
            .chipHelp(armed ? .restDisarm : .restArm)
            .accessibilityAddTraits(SelectionAccessibility.traits(selected: armed))
            .accessibilityHint(armed ? "Disarms, back to the note you had" : "Writes a rest")
        }
    }

    /// Picks the song's key, which only marks the piano; see `MusicalKey`.
    private var keyMenu: some View {
        let current = studio.song.key
        return Menu {
            Button {
                studio.setKey(nil)
            } label: {
                if current == nil { Label("No key", systemImage: "checkmark") } else { Text("No key") }
            }
            ForEach(MusicalKey.Scale.allCases, id: \.self) { scale in
                Menu(scale == .major ? "Major" : "Minor") {
                    ForEach(0..<12, id: \.self) { root in
                        let choice = MusicalKey(root: root, scale: scale)
                        Button {
                            studio.setKey(choice)
                        } label: {
                            if current == choice {
                                Label(NoteName.names[root], systemImage: "checkmark")
                            } else {
                                Text(NoteName.names[root])
                            }
                        }
                    }
                }
            }
        } label: {
            Text(KeyMark.buttonLabel(current)).chipFont(12)
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        // The button menu style hands the label to the environment's button
        // style, so the KEY pad matches REST and the octave chevrons.
        .menuStyle(.button)
        .buttonStyle(PadStyle())
        // The menu opens upward from the bottom of the screen, which iOS
        // answers by reversing the list: B above C, "No key" at the bottom.
        .menuOrder(.fixed)
        .accessibilityLabel("Key")
        .chipHelp(.key)
        .accessibilityValue(KeyMark.buttonValue(current))
    }

    /// The scale degree, so a key's notes read at a glance without
    /// recolouring any key. The root takes the track's colour, except on the
    /// lit key, where it would vanish into the fill.
    private func degreeLabel(_ degree: Int, black: Bool, selected: Bool, accent: Color) -> some View {
        let root = degree == 1
        return Text("\(degree)")
            .chipFont(layout.keyLabelSize * (root ? 2.2 : 1.8), weight: .black)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .foregroundStyle(selected ? Theme.onLight
                             : root ? accent
                             : black ? Theme.text : Theme.onLight)
            .padding(.horizontal, 2)
            .allowsHitTesting(false)
    }

    private func key(midi: Int, black: Bool) -> some View {
        let note = Int8(clamping: midi)
        let selected = studio.selectedNote == note
        let accent = Theme.color(for: studio.selectedKind)
        let songKey = studio.song.key
        let degree = songKey?.degree(midi)

        return RoundedRectangle(cornerRadius: Theme.cellRadius)
            .fill(selected ? accent : (black ? Color(white: 0.13) : Color(white: 0.88)))
            .overlay(alignment: .bottom) {
                // Stacked with the note label rather than offset from it, so
                // the two can't collide when Dynamic Type grows the label.
                VStack(spacing: 1) {
                    if let degree {
                        degreeLabel(degree, black: black, selected: selected, accent: accent)
                    }
                    if !black {
                        Text(NoteName.label(note))
                            .chipFont(layout.keyLabelSize)
                            // 0.45 over an 0.88 key cap only reaches 3.2:1 at 9pt.
                            .foregroundStyle(selected ? Theme.onLight.opacity(0.7) : Theme.onLight.opacity(0.62))
                    }
                }
                // Black keys have no label, so their number sits a little
                // higher off the bottom edge on its own.
                .padding(.bottom, black ? 6 : 5)
            }
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cellRadius)
                    .stroke(Color.black.opacity(0.35), lineWidth: 1)
            )
            .contentShape(Rectangle())
            // A key that doesn't light up under a pointer reads as a picture
            // of a keyboard rather than one.
            .hoverEffect(.lift)
            .onTapGesture {
                studio.selectedNote = note
                studio.audition(note)
            }
            .accessibilityLabel("Note \(NoteName.label(note))")
            // A shape with a tap gesture exposes as plain text/container;
            // VoiceOver needs the trait to announce the key as tappable, and
            // the lit key as the current one.
            .accessibilityAddTraits(SelectionAccessibility.traits(selected: selected))
            .accessibilityValue(KeyMark.accessibilityValue(key: songKey, midi: midi) ?? "")
    }
}

/// A bare glyph button that dims while it's held, the press feedback
/// `PadStyle` and the grid cells give. `.plain` alone shows nothing on touch
/// down, so a title-bar icon felt dead until whatever it opened appeared.
struct PressDimStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Small dark control button used across the transport and keyboard rows.
struct PadStyle: ButtonStyle {
    var active: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(active ? Theme.onLight : Theme.text)
            .padding(.horizontal, 14)
            // Meets the 44pt minimum touch target on its own.
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .hoverEffect(.highlight)
            .background(
                RoundedRectangle(cornerRadius: Theme.innerRadius)
                    .fill(active ? Theme.text : Theme.panelHigh)
            )
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
