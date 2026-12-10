import SwiftUI
#if os(iOS)
import UIKit

/// The spoken name for the tempo alert's field. It opens holding the current
/// tempo, so its "BPM" placeholder never shows and VoiceOver read a bare
/// number with nothing saying what it was. "BPM" matches the stepper the
/// alert opens from.
enum TempoFieldAccessibility {
    static let label = "BPM"

    static func apply(to field: UITextField) {
        field.accessibilityLabel = label
    }
}
#endif

/// What the tempo alert's field may commit. Set used to clamp whatever was
/// typed, so 1280 quietly became 300; now only a tempo in range counts, and
/// the alert leaves Set off until the field holds one.
enum TempoEntry {
    static func bpm(from text: String, locale: Locale = .current) -> Double? {
        guard let bpm = Double(ascii(text, locale: locale)),
              Chip.tempoRange.contains(bpm) else { return nil }
        return bpm
    }

    /// The field takes numbers as the device's locale writes them: Arabic-Indic
    /// or Persian digits, a comma or Arabic decimal separator. Latin digits and
    /// a point still work, so the prefilled current tempo always parses.
    static func ascii(_ text: String, locale: Locale) -> String {
        var out = ""
        for ch in text.trimmingCharacters(in: .whitespacesAndNewlines) {
            if let digit = ch.wholeNumberValue, ch.isNumber, ch.unicodeScalars.count == 1,
               ch.unicodeScalars.first?.properties.numericType == .decimal {
                out += String(digit)
            } else if ch == "\u{066B}" || String(ch) == locale.decimalSeparator {
                out += "."
            } else {
                out.append(ch)
            }
        }
        return out
    }
}

#if os(iOS)
extension TempoEntry {
    /// Opens the field with the keyboard up, and reports each edit: SwiftUI's
    /// alert doesn't write the field back to its binding until the alert
    /// closes, and Set has to follow what's typed.
    ///
    /// Runs again on every redraw of the transport while the alert is up, so
    /// it is idempotent: the handler has a fixed identifier, and adding an
    /// action with one already on the field replaces it rather than stacking
    /// another.
    static func configure(_ field: UITextField, onChange: @escaping (String) -> Void) {
        TempoFieldAccessibility.apply(to: field)
        field.addAction(UIAction(identifier: editingChangedAction) { action in
            onChange((action.sender as? UITextField)?.text ?? "")
        }, for: .editingChanged)
        // SwiftUI's alert doesn't raise the keyboard itself the way a UIKit
        // alert does.
        if !field.isFirstResponder { field.becomeFirstResponder() }
    }

    static let editingChangedAction = UIAction.Identifier("TempoEntry.editingChanged")
}
#endif

/// Where the arrangement popover points. ARR is drawn in whichever of the
/// transport's forms fits, so the popover can't live on the button itself:
/// each form built its own copy, and crossing a form boundary with it open
/// swapped the anchor out and dismissed it. The transport presents it once
/// and aims it at ARR's last laid-out frame, or at the whole bar before
/// there is one.
enum ArrangementPopoverAnchor {
    static func rect(arrFrame: CGRect?) -> CGRect? {
        guard let arrFrame, !arrFrame.isEmpty else { return nil }
        return arrFrame
    }
}

/// Play's shape. Its height grows with the tray for Dynamic Type, so a fixed
/// 56pt width under a fixed 18pt glyph made it a tall thin pill with a speck
/// in it at accessibility sizes. Where Play has a row to itself (the stacked
/// form) it takes the whole row, and the glyph grows with the text. The
/// default-size glyph and the row forms' 56pt width are unchanged.
enum TransportPlayShape {
    /// The fixed width, or nil to fill the row.
    static func width(fillsRow: Bool) -> CGFloat? {
        fillsRow ? nil : ChipLayout.playButtonWidth
    }

    static func glyphSize(scale: CGFloat) -> CGFloat {
        18 * scale
    }
}

/// The record button beside Play: off, step record, live record, round
/// again. Pure, so the words and the armed look are tested without a view.
enum TransportRecordButton {
    static let width = ChipLayout.playButtonWidth

    static func label(_ mode: RecordMode) -> String {
        switch mode {
        case .off: return "REC"
        case .step: return "STEP"
        case .live: return "LIVE"
        }
    }

    static func isArmed(_ mode: RecordMode) -> Bool { mode != .off }

    static func accessibilityValue(_ mode: RecordMode) -> String {
        switch mode {
        case .off: return "Off"
        case .step: return "Step record"
        case .live: return "Live record"
        }
    }
}

/// Play/stop, tempo, and the pattern/song mode switch.
struct TransportBar: View {
    @Bindable var studio: Studio
    @Binding var showingArrangement: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.chipLayout) private var layout
    // Dynamic Type still has to scale the tray up: this scales as a ratio
    // against a fixed 1pt base, then multiplies the layout's own tray height
    // by it, rather than baking a phone-only literal into the ScaledMetric
    // the way `Theme.trayHeight` used to.
    @ScaledMetric(relativeTo: .body) private var trayHeightScale: CGFloat = 1
    private var trayHeight: CGFloat { layout.trayHeight * trayHeightScale }
    @State private var editingTempo = false
    @State private var tempoText = ""
    /// ARR's frame in the bar's own space, for the popover's arrow.
    @State private var arrFrame: CGRect?
    private static let space = "TransportBar"

    var body: some View {
        // Every width in the row is fixed but the spacer's, so it can't
        // compress: drawn wider than the window, it widened the whole
        // stacked editor and pushed the grid and keys off the right edge (a
        // 375pt SE at extra-extra-extra-large, a 320pt Slide Over window at
        // any size). When it doesn't fit, drop BPM to a row of its own, and
        // stack all three only when play and the mode tray don't fit side by
        // side either. The order matches `ChipLayout.transportForm`, which is
        // the same sums. Accessibility sizes go through the same choice: the
        // chrome stops growing at the first of them (`ChromeTypeCap`), where
        // two rows fit a phone, and stacking all three there pushed the grid
        // off the first screen.
        ViewThatFits(in: .horizontal) {
            row
            twoRows
            stacked
        }
        .padding(.horizontal, ChipLayout.chromeRowPadding)
        .padding(.bottom, 8)
        .coordinateSpace(.named(Self.space))
        // Declared once, outside the `ViewThatFits`, so a form change while
        // it's open moves the arrow rather than replacing the presentation.
        // Anchored to ARR so the play order sits beside the transport that
        // plays it and the grid stays visible behind; a phone gets the sheet
        // it has always had.
        .popover(isPresented: arrangementPresented(asSheet: false),
                 attachmentAnchor: arrangementAnchor, arrowEdge: .top) {
            // `isRegularWidth` comes from the presenting side: a popover's
            // content is handed a compact size class whatever the window
            // is, so the view inside can't ask for itself.
            ArrangementView(studio: studio, regularWidth: layout.presentsArrangementAsPopover)
                .presentationCompactAdaptation(.sheet)
        }
        // The scrolling editor can put ARR near the bottom of the window,
        // where a popover hung under it lost its Edit/Done header, so there
        // it is a sheet. Each presenter gets a binding of its own: two on
        // one flag fight over it.
        .sheet(isPresented: arrangementPresented(asSheet: true)) {
            ArrangementView(studio: studio, regularWidth: false)
        }
        // Edit mode outlives the sheet/popover swap of a pose change, which
        // leaves this flag set, but not Arrangement being closed.
        .onChange(of: showingArrangement) { _, showing in
            if !showing { studio.setEditingArrangement(false) }
        }
        .reportsPresentation(.tempoAlert, isPresented: editingTempo, studio: studio)
        // The alert shows the old song's BPM; a song opened from a file closes it.
        .onChange(of: studio.song.id) { old, new in
            editingTempo = SongChangeDismissal.keep(editingTempo, previousSongID: old, currentSongID: new)
        }
        #if os(iOS)
        .background {
            AlertTextFieldBridge(isPresented: editingTempo,
                                 configure: { TempoEntry.configure($0) { tempoText = $0 } })
        }
        #endif
        .alert("Tempo", isPresented: $editingTempo) {
            TextField("BPM", text: $tempoText)
                .keyboardType(.numberPad)
            Button("Cancel", role: .cancel) {}
            Button("Set") {
                if let bpm = TempoEntry.bpm(from: tempoText) {
                    studio.setTempo(bpm)
                }
            }
            .disabled(TempoEntry.bpm(from: tempoText) == nil)
        } message: {
            Text("40 to 300 BPM")
        }
    }

    /// Play, the mode tray and BPM side by side, BPM pushed to the far end.
    private var row: some View {
        HStack(spacing: ChipLayout.chromeRowSpacing) {
            playButton()
            recordButton
            modeTray(stretched: false)
            Spacer(minLength: ChipLayout.transportTrayGap)
            tempoStepper(stretched: false)
        }
    }

    /// Play and the mode tray at their row widths, then BPM full width under
    /// them: a row of chrome less than `stacked`, which the grid gets back.
    private var twoRows: some View {
        VStack(spacing: 8) {
            HStack(spacing: ChipLayout.chromeRowSpacing) {
                playButton()
                recordButton
                // At accessibility sizes the words fill the fixed segments
                // edge to edge, so the tray takes the rest of the row.
                if dynamicTypeSize.isAccessibilitySize {
                    modeTray(stretched: true)
                } else {
                    modeTray(stretched: false)
                    Spacer(minLength: 0)
                }
            }
            tempoStepper(stretched: true)
        }
    }

    /// Play, the mode tray and BPM, each full width on a row of its own.
    private var stacked: some View {
        VStack(spacing: 8) {
            HStack(spacing: ChipLayout.chromeRowSpacing) {
                playButton(fillsRow: true)
                recordButton
            }
            modeTray(stretched: true).frame(maxWidth: .infinity)
            tempoStepper(stretched: true)
        }
    }

    /// `showingArrangement` seen by one presenter only: the sheet in the
    /// scrolling editor, the popover everywhere else.
    private func arrangementPresented(asSheet: Bool) -> Binding<Bool> {
        let mine = layout.presentsOverlaysAsSheets == asSheet
        return Binding(get: { mine && showingArrangement },
                       set: { showingArrangement = $0 })
    }

    private var arrangementAnchor: PopoverAttachmentAnchor {
        if let rect = ArrangementPopoverAnchor.rect(arrFrame: arrFrame) {
            return .rect(.rect(rect))
        }
        return .rect(.bounds)
    }

    /// The only saturated fill in the chrome, and the biggest target, so the
    /// eye lands here first.
    private func playButton(fillsRow: Bool = false) -> some View {
        Button {
            Haptics.transport()
            studio.togglePlay()
        } label: {
            Image(systemName: studio.isPlaying ? "stop.fill" : "play.fill")
                .symbolFont(TransportPlayShape.glyphSize(scale: trayHeightScale))
                .foregroundStyle(Theme.onLight)
                .frame(width: TransportPlayShape.width(fillsRow: fillsRow), height: trayHeight)
                .frame(maxWidth: fillsRow ? .infinity : nil)
                .background(
                    RoundedRectangle(cornerRadius: Theme.trayRadius)
                        .fill(studio.isPlaying ? Theme.accentRed : Theme.accentGreen)
                )
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        // Matches the fill's own corners so the glow doesn't spill past it.
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: Theme.trayRadius))
        .accessibilityLabel(studio.isPlaying ? "Stop" : "Play")
        .chipHelp(studio.isPlaying ? .stop : .play)
    }

    /// REC, STEP or LIVE: cycles the record mode a MIDI keyboard writes in.
    /// Outlined in the stop red while armed, plain tray otherwise; no fill
    /// behind the word either way, so it never reads as a second Play.
    @ViewBuilder
    private var recordButton: some View {
        if layout.recordButtonShown {
            let mode = studio.recordMode
            let armed = TransportRecordButton.isArmed(mode)
            Button {
                studio.cycleRecordMode()
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(armed ? Theme.accentRed : Theme.dim)
                        .frame(width: 6, height: 6)
                    Text(TransportRecordButton.label(mode))
                        .chipFont(11, weight: .bold)
                        .foregroundStyle(armed ? Theme.accentRed : Theme.dim)
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(width: TransportRecordButton.width, height: trayHeight)
                .background(
                    RoundedRectangle(cornerRadius: Theme.trayRadius)
                        .fill(Theme.panel)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.trayRadius)
                        .strokeBorder(armed ? Theme.accentRed : Color.clear, lineWidth: 1.5)
                )
                .contentShape(RoundedRectangle(cornerRadius: Theme.trayRadius))
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .accessibilityLabel("Record")
            .accessibilityValue(TransportRecordButton.accessibilityValue(mode))
            .chipHelp(ControlHelp.record(mode))
            .onAppear {
                // `-shotRecord YES`: the Mac screenshot shows the button armed.
                if ScreenshotMode.flag("shotRecord"), studio.recordMode == .off {
                    studio.recordMode = .step
                }
            }
        }
    }

    /// `stretched` drops the fixed segment widths so the tray fills the
    /// stacked layout's full row.
    private func modeTray(stretched: Bool) -> some View {
        HStack(spacing: 0) {
            modeToggle(stretched: stretched)
            TrayDivider()
            Button { showingArrangement = true } label: {
                Text(ControlLabel.arrangement)
                    .chipFont(11, weight: .semibold)
                    .foregroundStyle(Theme.text)
                    .frame(width: stretched ? nil : layout.arrButtonWidth,
                           height: trayHeight)
                    .frame(maxWidth: stretched ? .infinity : nil)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .accessibilityLabel("Arrangement")
            .chipHelp(.arrangement)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: {
                arrFrame = $0
            }
        }
        .chipTray()
    }

    /// The value is a button as well as a readout — nudging from 120 to 174
    /// four BPM at a time is nobody's idea of a good afternoon.
    private func tempoStepper(stretched: Bool) -> some View {
        ChipStepper(label: "BPM",
                    value: Int(studio.song.tempo),
                    range: Int(Chip.tempoRange.lowerBound)...Int(Chip.tempoRange.upperBound),
                    onChange: { studio.setTempo(studio.song.tempo + Double($0) * 4) },
                    onTapValue: {
                        tempoText = String(Int(studio.song.tempo))
                        editingTempo = true
                    },
                    help: .init(decrease: .tempoDown, increase: .tempoUp, value: .tempoValue))
            .frame(maxWidth: stretched ? .infinity : nil)
            .chipTray()
    }

    /// PATT loops the pattern you're editing so you can work on it; SONG plays
    /// the arrangement from the top.
    private func modeToggle(stretched: Bool) -> some View {
        HStack(spacing: 0) {
            segment(ControlLabel.patt, on: !studio.songMode, stretched: stretched) { studio.setSongMode(false) }
            segment(ControlLabel.song, on: studio.songMode, stretched: stretched) { studio.setSongMode(true) }
        }
        .frame(maxWidth: stretched ? .infinity : nil)
    }

    private func segment(_ title: String, on: Bool, stretched: Bool,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .chipFont(11, weight: on ? .bold : .semibold)
                .foregroundStyle(on ? Theme.onLight : Theme.dim)
                .frame(width: stretched ? nil : layout.patternSegmentWidth,
                       height: trayHeight)
                .frame(maxWidth: stretched ? .infinity : nil)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: Theme.innerRadius)
                        .fill(on ? Theme.text : Color.clear)
                        .padding(4)
                )
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(title == ControlLabel.patt ? "Pattern" : "Song")
        .chipHelp(title == ControlLabel.patt ? .patternMode : .songMode)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}
