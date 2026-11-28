#if os(macOS)
import SwiftUI

/// The Mac's song arrangement, always in view between the pattern row and
/// the grid: one block per section with its pattern and repeat count, the
/// section being edited outlined, the one sounding in SONG playback marked
/// with a green ▶, a + block to add a section, and the song's length at the
/// trailing edge. Click a block to edit its pattern, drag it to reorder,
/// right-click it for the rest of what the Arrangement popover's row offers.
///
/// What it shows is `ArrangementStrip`'s; every change goes through the same
/// `Studio` calls the popover makes, so each is one undo step.
struct ArrangementStripView: View {
    @Bindable var studio: Studio
    /// The block last clicked, so a pattern used by two sections outlines
    /// the one that was clicked rather than always the first.
    @State private var clicked: UUID?
    @State private var targeted: UUID?
    @State private var addTargeted = false

    private var sounding: Int? {
        ArrangementStrip.soundingSection(isPlaying: studio.isPlaying, songMode: studio.songMode,
                                         playingSection: studio.playingSection,
                                         sectionCount: studio.song.arrangement.count)
    }

    var body: some View {
        let blocks = ArrangementStrip.blocks(song: studio.song, selectedPattern: studio.selectedPattern,
                                             sounding: sounding, clicked: clicked)
        let focus = blocks.first(where: \.sounding)?.id ?? blocks.first(where: \.editing)?.id
        HStack(spacing: 6) {
            Text("SONG")
                .font(.system(size: 9, weight: .semibold))
                .tracking(1)
                .foregroundStyle(Theme.dim)
                .fixedSize()
                .rotationEffect(.degrees(-90))
                .frame(width: 12)
                .accessibilityHidden(true)

            // The blocks and + sit together while they fit; past that the
            // blocks scroll sideways and + stays pinned beside them, as the
            // pattern row pins its +, so a long song can't scroll it away.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    blockRow(blocks)
                    addBlock
                }
                HStack(spacing: 6) {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            blockRow(blocks)
                        }
                        // Keep the block that matters (sounding, else edited)
                        // in view as playback moves on, and show a section
                        // just added.
                        .onChange(of: focus, initial: true) { _, id in
                            guard let id else { return }
                            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id) }
                        }
                        .onChange(of: studio.song.arrangement.count) { old, new in
                            guard new > old, let last = studio.song.arrangement.last?.id else { return }
                            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last) }
                        }
                    }
                    addBlock
                }
            }

            Spacer(minLength: 0)
            trailingSummary
        }
        .padding(6)
        .frame(height: MacWindow.arrangementStripHeight)
        .background(RoundedRectangle(cornerRadius: Theme.trayRadius).fill(Theme.panel))
        .padding(.horizontal, 12)
        .padding(.bottom, MacWindow.arrangementStripSpace - MacWindow.arrangementStripHeight)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Song arrangement")
    }

    private func blockRow(_ blocks: [ArrangementStrip.Block]) -> some View {
        HStack(spacing: 6) {
            ForEach(blocks) { block in
                blockView(block).id(block.id)
            }
        }
    }

    private var trailingSummary: some View {
        HStack(spacing: 4) {
            if studio.song.exceedsChainCapacity {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help("More than \(Chip.maxChain) plays. Sections past that won't sound.")
            }
            Text(ArrangementStrip.summary(song: studio.song))
                .foregroundStyle(Theme.dim)
        }
        .font(.system(size: 11))
        .fixedSize()
        .padding(.trailing, 6)
    }

    private func blockView(_ block: ArrangementStrip.Block) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.innerRadius)
        let outline: Color = block.editing ? Theme.text : (targeted == block.id ? Theme.dim : .clear)
        return VStack(alignment: .leading, spacing: 1) {
            Text(block.name)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            HStack(spacing: 3) {
                if block.sounding {
                    Image(systemName: "play.fill").font(.system(size: 7))
                }
                Text(block.repeats)
            }
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(block.sounding ? Theme.accentGreen : Theme.dim)
        }
        .padding(.horizontal, 10)
        .frame(minWidth: 40, maxHeight: .infinity, alignment: .leading)
        .background(shape.fill(Theme.panelHigh))
        .overlay(shape.strokeBorder(outline, lineWidth: 1.5))
        .contentShape(shape)
        .onTapGesture { select(block) }
        .help("Edit pattern \(block.name). Drag to reorder; right-click for repeats and more.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(block.accessibilityLabel)
        .accessibilityValue(block.accessibilityValue)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { select(block) }
        .contextMenu { menu(for: block) }
        .draggable(DraggedSection(id: block.id))
        .dropDestination(for: DraggedSection.self) { dragged, _ in
            drop(dragged, on: .block(block.position))
        } isTargeted: { over in
            if over { targeted = block.id } else if targeted == block.id { targeted = nil }
        }
    }

    /// The + block: a section of any pattern goes on the end. A block
    /// dropped here moves to the end.
    private var addBlock: some View {
        Menu {
            ForEach(studio.song.patterns) { pattern in
                Button("Pattern \(pattern.name)") { studio.addSection(patternID: pattern.id) }
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 15))
                .foregroundStyle(Theme.dim)
                .frame(width: 40)
                .frame(maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: Theme.innerRadius).fill(Theme.panelHigh))
                .overlay(RoundedRectangle(cornerRadius: Theme.innerRadius)
                    .strokeBorder(addTargeted ? Theme.dim : .clear, lineWidth: 1.5))
                .contentShape(Rectangle())
        }
        .chipMenuStyle()
        .help("Add a section")
        .accessibilityLabel("Add section")
        .dropDestination(for: DraggedSection.self) { dragged, _ in
            drop(dragged, on: .end(count: studio.song.arrangement.count))
        } isTargeted: { addTargeted = $0 }
    }

    /// The popover row's actions: its pattern picker, its repeat stepper,
    /// Edit mode's delete, and its drag as Move Left and Move Right.
    @ViewBuilder
    private func menu(for block: ArrangementStrip.Block) -> some View {
        let count = studio.song.arrangement.count
        Menu("Pattern") {
            Picker("Pattern", selection: Binding(
                get: { studio.song.arrangement[safe: block.position]?.patternID },
                set: { id in if let id { studio.setSection(block.id, patternID: id) } })
            ) {
                ForEach(studio.song.patterns) { pattern in
                    Text(pattern.name).tag(Optional(pattern.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
        Menu("Repeats") {
            Picker("Repeats", selection: Binding(
                get: { block.repeatCount },
                set: { studio.setSection(block.id, repeats: $0) })
            ) {
                ForEach(1...SongSection.maxRepeats, id: \.self) { n in
                    Text("×\(n)").tag(n)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
        Divider()
        Button("Move Left") { nudge(block, by: -1) }
            .disabled(ArrangementStrip.nudge(from: block.position, by: -1, count: count) == nil)
        Button("Move Right") { nudge(block, by: 1) }
            .disabled(ArrangementStrip.nudge(from: block.position, by: 1, count: count) == nil)
        Divider()
        // The last section can't go, as in the popover.
        Button("Remove Section", role: .destructive) {
            studio.removeSection(at: IndexSet(integer: block.position))
        }
        .disabled(count <= 1)
    }

    private func select(_ block: ArrangementStrip.Block) {
        clicked = block.id
        guard let index = block.patternIndex, index != studio.selectedPattern else { return }
        studio.selectPattern(index)
    }

    private func nudge(_ block: ArrangementStrip.Block, by delta: Int) {
        guard let destination = ArrangementStrip.nudge(from: block.position, by: delta,
                                                       count: studio.song.arrangement.count)
        else { return }
        studio.moveSection(from: IndexSet(integer: block.position), to: destination)
    }

    private func drop(_ dragged: [DraggedSection], on target: ArrangementStrip.DropTarget) -> Bool {
        targeted = nil
        addTargeted = false
        guard let dragged = dragged.first,
              let from = studio.song.arrangement.firstIndex(where: { $0.id == dragged.id })
        else { return false }
        let destination = ArrangementStrip.destination(draggedIndex: from, target: target)
        // Dropped where it already is: no move, so no empty undo step.
        guard destination != from, destination != from + 1 else { return true }
        studio.moveSection(from: IndexSet(integer: from), to: destination)
        return true
    }
}
#endif
