import Foundation
#if os(iOS)
import UIKit
import UniformTypeIdentifiers
#elseif os(macOS)
import AppKit
#endif

/// A copied rectangle of cells: notes, note-offs and effects, but no
/// instruments. A paste lands on whatever tracks are under it and takes
/// their sounds, the way a tracker's does, so a bass line copied from the
/// triangle can be pasted onto a pulse channel to double it.
///
/// Indexed `[track][step]`, the same way round as `Pattern.rows`, so copying
/// out of a pattern and writing back into one are the same loop.
struct CellBlock: Equatable {
    /// One array per track, every one `height` long.
    let notes: [[Int8]]
    /// `NoteEffect` raw values, the same shape as `notes`, and none on every
    /// cell that isn't a pitch.
    let effects: [[Int8]]

    var width: Int { notes.count }
    var height: Int { notes.first?.count ?? 0 }

    /// Nil for a block no grid could hold: empty, ragged, or larger than any
    /// pattern. Notes are trusted to be in the app's range (callers coming
    /// from outside fold them through `Chip.clampNote` first); effects are
    /// optional, and are cleared wherever the cell has no pitch, as
    /// `Pattern.normalize` does.
    init?(notes: [[Int8]], effects: [[Int8]]?) {
        guard let height = notes.first?.count, height > 0, height <= Chip.maxSteps,
              notes.count <= Chip.maxTracks,
              notes.allSatisfy({ $0.count == height }) else { return nil }
        self.notes = notes
        self.effects = notes.indices.map { track in
            (0..<height).map { step in
                guard notes[track][step] >= 0, let raw = effects?[safe: track]?[safe: step] else {
                    return NoteEffect.none.rawValue
                }
                return NoteEffect.decode(Int(raw)).rawValue
            }
        }
    }

    /// The cells of `range` in `pattern`. The range is assumed to be inside
    /// the pattern already (a clipped selection is); anything outside reads
    /// as empty.
    init(pattern: Pattern, range: CellRange) {
        let notes = range.tracks.map { track in
            range.steps.map { step in pattern.rows[safe: track]?[safe: step] ?? Chip.emptyNote }
        }
        let effects = range.tracks.map { track in
            range.steps.map { step in pattern.effect(track: track, step: step).rawValue }
        }
        // A range always has at least one cell and is never wider than the
        // song, so the failable init can't fail here.
        self.init(notes: notes, effects: effects)!
    }

    func note(track: Int, step: Int) -> Int8 {
        notes[safe: track]?[safe: step] ?? Chip.emptyNote
    }

    func effect(track: Int, step: Int) -> NoteEffect {
        NoteEffect.decode(Int(effects[safe: track]?[safe: step] ?? 0))
    }
}

// MARK: - Plain text

extension CellBlock {
    /// What a text editor or a message gets: one line per step, the tracks
    /// across it separated by tabs (so it pastes into a spreadsheet as a
    /// grid), each cell the name the grid shows. "OFF" for a note-off, as the
    /// keyboard's button names it, and "." for an empty cell, the tracker
    /// convention, because an empty string between two tabs is invisible.
    var plainText: String {
        (0..<height).map { step in
            (0..<width).map { track in
                CellBlock.text(note: note(track: track, step: step),
                               effect: effect(track: track, step: step))
            }.joined(separator: "\t")
        }.joined(separator: "\n")
    }

    /// Reads `plainText` back, so notes typed or edited as text paste in.
    /// Nil unless every cell reads as a note, OFF or ".": ordinary text
    /// copied from somewhere else must not paste as a column of rests.
    init?(plainText: String) {
        var lines = plainText.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: .newlines)
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        guard !lines.isEmpty, lines.count <= Chip.maxSteps else { return nil }
        let rows = lines.map { $0.components(separatedBy: "\t") }
        let width = rows.map(\.count).max() ?? 0
        guard width <= Chip.maxTracks else { return nil }
        var notes = Array(repeating: Array(repeating: Chip.emptyNote, count: rows.count), count: width)
        var effects = Array(repeating: Array(repeating: NoteEffect.none.rawValue, count: rows.count),
                            count: width)
        for (step, row) in rows.enumerated() {
            for (track, cell) in row.enumerated() {
                guard let (note, effect) = CellBlock.parse(cell) else { return nil }
                notes[track][step] = note
                effects[track][step] = effect.rawValue
            }
        }
        self.init(notes: notes, effects: effects)
    }

    private static func text(note: Int8, effect: NoteEffect) -> String {
        switch note {
        case Chip.noteOff: return "OFF"
        case ..<0: return "."
        default: return NoteName.label(note, effect: effect)
        }
    }

    /// One cell's text to a note and effect. Accepts any case ("c#5"), since
    /// someone typing notes by hand won't match the grid's capitals.
    private static func parse(_ raw: String) -> (Int8, NoteEffect)? {
        var cell = raw.trimmingCharacters(in: .whitespaces)
        if cell == "." || cell.isEmpty { return (Chip.emptyNote, .none) }
        if cell.uppercased() == "OFF" { return (Chip.noteOff, .none) }
        var effect = NoteEffect.none
        if let marked = NoteEffect.allCases.first(where: { !$0.symbol.isEmpty && cell.hasSuffix($0.symbol) }) {
            effect = marked
            cell.removeLast(marked.symbol.count)
        }
        let upper = cell.uppercased()
        // Longest name first, so "C#4" isn't read as "C" followed by "#4".
        guard let name = NoteName.names.sorted(by: { $0.count > $1.count })
                .first(where: { upper.hasPrefix($0) }),
              let octave = Int(upper.dropFirst(name.count)),
              let semitone = NoteName.names.firstIndex(of: name) else { return nil }
        // Bounds first: a pasted octave of any size is untrusted, and the
        // arithmetic below would trap on overflow.
        guard (-1...9).contains(octave) else { return nil }
        let midi = (octave + 1) * 12 + semitone
        guard (0...127).contains(midi) else { return nil }
        return (Int8(midi), effect)
    }
}

// MARK: - Pasteboard form

/// The block's pasteboard type, and its JSON.
enum CellClipboard {
    /// Declared in both targets' `UTExportedTypeDeclarations`. Exported
    /// rather than private to the process so a copy in one song pastes into
    /// another, and Universal Clipboard carries it between a Mac and an
    /// iPhone signed in to the same account.
    static let typeIdentifier = "dev.individuation.chiptune.cells"

    /// The wire form. Versioned so a later build that adds something to a
    /// cell can still tell an older block from garbage.
    private struct Payload: Codable {
        var version = 1
        var notes: [[Int]]
        var effects: [[Int]]?
    }

    static func encode(_ block: CellBlock) throws -> Data {
        // Effects only when there are some, as a pattern saves them.
        let hasEffects = block.effects.contains { $0.contains { $0 != NoteEffect.none.rawValue } }
        return try JSONEncoder().encode(Payload(
            notes: block.notes.map { $0.map(Int.init) },
            effects: hasEffects ? block.effects.map { $0.map(Int.init) } : nil))
    }

    /// Nil for anything that isn't a block. Out-of-range notes and unknown
    /// effects fold the way a song file's do, so a block from a newer build
    /// pastes what this one understands.
    static func decode(_ data: Data) -> CellBlock? {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        return CellBlock(notes: payload.notes.map { $0.map(Chip.clampNote) },
                         effects: payload.effects?.map { $0.map { NoteEffect.decode($0).rawValue } })
    }
}

/// Where copied cells go. A protocol so the tests can use one in memory
/// rather than the system's, which they would otherwise read from and
/// overwrite on the machine running them.
protocol CellPasteboard: AnyObject {
    /// Replaces the pasteboard's contents with both forms of one block.
    func setContents(cells: Data, text: String)
    func cellsData() -> Data?
    func string() -> String?
    /// Whether a block of cells is on the pasteboard. Asked without reading
    /// it, so the iOS paste-permission prompt doesn't fire just because a
    /// menu was drawn.
    var hasCells: Bool { get }
    var hasText: Bool { get }
}

extension CellPasteboard {
    func write(_ block: CellBlock) {
        guard let data = try? CellClipboard.encode(block) else { return }
        setContents(cells: data, text: block.plainText)
    }

    /// The block on the pasteboard: the app's own type when it's there, else
    /// text that reads as notes.
    func read() -> CellBlock? {
        if let data = cellsData(), let block = CellClipboard.decode(data) { return block }
        return string().flatMap(CellBlock.init(plainText:))
    }

    /// Whether Paste has anything it might use, for enabling a menu item.
    var mayHaveCells: Bool { hasCells || hasText }
}

#if os(iOS)
/// `UIPasteboard.general`, holding both forms as one item so a receiver
/// takes whichever it understands.
final class SystemCellPasteboard: CellPasteboard {
    private var board: UIPasteboard { .general }

    func setContents(cells: Data, text: String) {
        board.setItems([[CellClipboard.typeIdentifier: cells,
                         UTType.utf8PlainText.identifier: text]])
    }

    func cellsData() -> Data? { board.data(forPasteboardType: CellClipboard.typeIdentifier) }
    func string() -> String? { board.string }
    var hasCells: Bool { board.contains(pasteboardTypes: [CellClipboard.typeIdentifier]) }
    var hasText: Bool { board.hasStrings }
}
#elseif os(macOS)
/// `NSPasteboard.general`, holding both forms as one item so a receiver
/// takes whichever it understands.
final class SystemCellPasteboard: CellPasteboard {
    private var board: NSPasteboard { .general }
    private let cellsType = NSPasteboard.PasteboardType(CellClipboard.typeIdentifier)

    func setContents(cells: Data, text: String) {
        board.clearContents()
        board.declareTypes([cellsType, .string], owner: nil)
        board.setData(cells, forType: cellsType)
        board.setString(text, forType: .string)
    }

    func cellsData() -> Data? { board.data(forType: cellsType) }
    func string() -> String? { board.string(forType: .string) }
    var hasCells: Bool { board.availableType(from: [cellsType]) != nil }
    var hasText: Bool { board.availableType(from: [.string]) != nil }
}
#endif
