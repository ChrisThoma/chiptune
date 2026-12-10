import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// Reading and writing `.chipsong` files — the format songs are shared in.
///
/// The on-disk library format is already this JSON, so sharing is a matter of
/// handing over the bytes. Importing is the interesting direction: the file
/// came from wherever the user got it, and nothing about it can be assumed.
enum SongDocument {

    static let fileExtension = "chipsong"

    /// Declared in `project.yml` as an exported type conforming to `public.json`.
    static let contentType = UTType(exportedAs: "dev.individuation.chiptune.song",
                                    conformingTo: .json)

    enum ImportError: LocalizedError {
        case unreadable
        case notASong

        var errorDescription: String? {
            switch self {
            case .unreadable:
                return "That file couldn't be opened."
            case .notASong:
                return "That doesn't look like a Chiptune song."
            }
        }
    }

    // MARK: Export

    /// Writes `song` to a temp file named after it, ready to hand to a share
    /// sheet. Same per-song directory trick the WAV export uses, so two songs
    /// with the same name don't overwrite each other.
    static func write(_ song: Song) throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        let data = try encoder.encode(song)

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("share-\(song.id.uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let url = directory.appendingPathComponent("\(safeName(song)).\(fileExtension)")
        try? FileManager.default.removeItem(at: url)
        try data.write(to: url, options: .atomic)
        return url
    }

    /// The one file-name base both the song-file and WAV exports use.
    static func safeName(_ song: Song) -> String {
        let base = truncatedForFileName(sanitizedForFileName(song.name))
        return base.isEmpty ? "chiptune" : base
    }

    /// `text` with only letters, digits, spaces, hyphens and underscores
    /// left, untruncated; "" when nothing is. Shared with the stem export's
    /// track names, so a song and its tracks are cleaned the same way.
    static func sanitizedForFileName(_ text: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        // Stripping a character out of the middle of a name leaves the spaces
        // that were around it, so "My Song / v2" would become "My Song  v2".
        let stripped = text.components(separatedBy: allowed.inverted).joined()
        return stripped
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Longest file-name base we will use. File systems cap a name at 255 bytes
    /// including the extension; 200 UTF-8 bytes leaves ample room and keeps
    /// the shared name readable.
    static let maxFileNameBytes = 200

    /// Cuts `base` to at most `maxFileNameBytes` UTF-8 bytes on a character
    /// boundary (so CJK names are never split mid-scalar), then drops any
    /// space the cut left at the end. The song's own name is never touched.
    static func truncatedForFileName(_ base: String) -> String {
        truncated(base, toBytes: maxFileNameBytes)
    }

    /// `truncatedForFileName` with another budget, for a name built from
    /// more than one part (a stem's "<song> - <track>").
    static func truncated(_ base: String, toBytes limit: Int) -> String {
        guard base.utf8.count > limit else { return base }
        var out = ""
        var bytes = 0
        for ch in base {
            let n = String(ch).utf8.count
            if bytes + n > limit { break }
            out.append(ch)
            bytes += n
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    // MARK: Import

    /// Decodes a song from raw file contents.
    ///
    /// Always normalizes. This is the only path by which values the UI cannot
    /// produce reach the synth — an arpeggio offset big enough to make a voice's
    /// phase increment infinite, a NaN tempo that traps on conversion to a
    /// sample count — so it is also the only place they can be stopped.
    static func decode(_ data: Data) throws -> Song {
        guard var song = try? JSONDecoder().decode(Song.self, from: data) else {
            throw ImportError.notASong
        }
        song.normalize()
        return song
    }

    /// Reads a song from a URL that may live outside the app's sandbox — a file
    /// picked in Files, or one another app handed over.
    static func read(contentsOf url: URL) throws -> Song {
        // Documents from outside the sandbox need this bracket, and the
        // matching `stopAccessing` only when `start` actually granted access.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else { throw ImportError.unreadable }
        return try decode(data)
    }

    /// Prepares a decoded song to join the library.
    ///
    /// A song shared between two people who both started from the same file
    /// carries the same id, and saving it as-is would silently overwrite the
    /// copy already there. So a collision gets a new identity and a name that
    /// says where it came from: "X (imported)", or "X (imported 2)" and up
    /// when `takenNames` (the library's, compared without case) already
    /// holds that. A song whose name alone matches a library song's (the
    /// comparison Rename uses) keeps its id but gets the same numbered name,
    /// so two songs never read the same in the list.
    static func resolvingCollision(_ song: Song, against existing: [UUID],
                                   takenNames: [String] = []) -> Song {
        var song = song
        let idTaken = existing.contains(song.id)
        let nameTaken = takenNames.contains { NameNumbering.same($0, song.name) }
        guard idTaken || nameTaken else { return song }
        if idTaken { song.id = UUID() }
        song.name = NameNumbering.imported(song.name, taken: takenNames)
        return song
    }
}

/// A song being dragged out of the library onto anything that takes a file.
/// Drops coming in are `SongDrop`.
struct SongFile: Transferable {
    let song: Song

    init(song: Song) {
        self.song = song
    }

    /// Writes the song out for a drag that leaves the app.
    func exportedFile() throws -> URL {
        try SongDocument.write(song)
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: SongDocument.contentType) { file in
            SentTransferredFile(try file.exportedFile())
        }
    }
}

/// A file dropped into the app from Files or another app, decoded or not.
///
/// Drops arrive as data rather than as a URL: a dropped file's URL is only
/// valid inside the callback that receives it, and the import work (save,
/// open, alert on failure) outlives that. So the bytes are taken and decoded
/// here.
///
/// Decoding never throws. A throw from an import representation makes
/// SwiftUI discard the item, so the drop's action got nothing and the drop
/// was ignored without a word; carrying the failure lets it say what the
/// Import picker says about the same file.
struct SongDrop: Transferable {
    let result: Result<Song, Error>

    /// Goes through `SongDocument`, so a drop gets the same normalization —
    /// and the same rejection of anything that isn't a song — as a file
    /// opened from the importer.
    init(data: Data) {
        result = Result { try SongDocument.decode(data) }
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: SongDocument.contentType) { data in
            SongDrop(data: data)
        }
        // Songs shared through apps that don't know the `.chipsong` type
        // arrive as the JSON the format conforms to; the importer accepts
        // those too, and `decode` is what tells a song from any other JSON.
        DataRepresentation(importedContentType: .json) { data in
            SongDrop(data: data)
        }
    }
}
