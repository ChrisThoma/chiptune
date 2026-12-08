import AVFoundation
import Foundation

/// Words for an alert when a song or its file can't be written: Share failed,
/// Save failed, Export failed. The system's own text names the internal file
/// (a UUID) and its folder, and can repeat a long song name, so it is never
/// pasted; only a permission or disk-space cause is kept, as one short
/// sentence, so the three alerts give the same reason for the same cause.
/// "Try again." follows every cause but permission, which retrying can't fix.
enum WriteFailureMessage {
    static let nameLimit = 30

    /// "Couldn't save “Name”. <reason>[ Try again.]"
    static func save(name: String, error: Error) -> String {
        "Couldn't save \(shown(name)). \(reasonAndAdvice(for: error, file: "song file"))"
    }

    /// "Couldn't export “Name”. <reason>[ Try again.]"
    /// The two-argument form is the WAV wrapper: it keeps the shape the three
    /// alert builders share (`(String, Error) -> String`).
    static func export(name: String, error: Error) -> String {
        export(name: name, error: error, file: ExportOptions.Format.wav.fileNoun)
    }

    static func export(name: String, error: Error, file: String) -> String {
        "Couldn't export \(shown(name)). \(reasonAndAdvice(for: error, file: file))"
    }

    /// What a file of this extension is called in an alert: an export is
    /// its format's file, and anything else is a song file, the one other
    /// kind of file the app hands over. Android's `fileNoun` is the same rule.
    static func fileNoun(forExtension ext: String) -> String {
        ExportOptions.Format(fileExtension: ext)?.fileNoun ?? "song file"
    }

    /// Named from the file that was offered rather than the sheet's current
    /// format, which may have been switched since the export finished.
    /// A stems folder is "WAV files", the files the share sheet was given.
    static func fileNoun(for url: URL) -> String {
        if ExportFiles.isStemsFolder(url) { return "WAV files" }
        return fileNoun(forExtension: url.pathExtension)
    }

    /// The song's name in quotes, clipped with an ellipsis past `nameLimit`
    /// characters, or "this song" when it's blank.
    static func shown(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "this song"
        } else if trimmed.count > nameLimit {
            return "“" + NameCap.clip(trimmed, to: nameLimit).trimmingCharacters(in: .whitespaces) + "…”"
        } else {
            return "“" + trimmed + "”"
        }
    }

    static func reason(for error: Error, file: String) -> String {
        switch cause(of: error as NSError) {
        case .permission: return "The app doesn't have permission to write the \(file)."
        case .space: return "There isn't enough free space to write the \(file)."
        case .other: return "The \(file) couldn't be written."
        }
    }

    /// The reason, then "Try again." unless the cause is permission.
    static func reasonAndAdvice(for error: Error, file: String) -> String {
        let reason = reason(for: error, file: file)
        return cause(of: error as NSError) == .permission ? reason : reason + " Try again."
    }

    enum Cause { case permission, space, other }

    /// A failed `FileHandle` write wraps its POSIX cause in a generic Cocoa
    /// write error, so an unrecognized error is looked under before giving up.
    static func cause(of ns: NSError) -> Cause {
        switch (ns.domain, ns.code) {
        case (NSCocoaErrorDomain, NSFileWriteNoPermissionError),
             (NSCocoaErrorDomain, NSFileReadNoPermissionError),
             (NSPOSIXErrorDomain, Int(EACCES)), (NSPOSIXErrorDomain, Int(EPERM)):
            return .permission
        case (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError),
             (NSPOSIXErrorDomain, Int(ENOSPC)),
             // The video writer's own word for it.
             (AVFoundationErrorDomain, AVError.diskFull.rawValue):
            return .space
        default:
            return (ns.userInfo[NSUnderlyingErrorKey] as? NSError).map(cause(of:)) ?? .other
        }
    }
}

extension WriteFailureMessage {
    /// "Couldn't export “Name”. <reason>", knowing whether the app left the
    /// screen while it rendered. A video is encoded on the GPU's media
    /// engine, which iOS takes away from an app in the background, so a
    /// video whose writer was interrupted, or that failed for no named reason
    /// after the app left the screen, says to stay in the app: trying again
    /// the same way would fail the same way. A named cause (permission,
    /// space) is still named. A WAV renders on the CPU and isn't affected.
    static func export(name: String, error: Error, format: ExportOptions.Format,
                       leftForeground: Bool, stems: Bool = false) -> String {
        let ns = error as NSError
        if format == .video, cause(of: ns) == .other, leftForeground || wasInterrupted(ns) {
            return "Couldn't export \(shown(name)). Keep Chiptune open while the video renders."
        }
        // Stems are several files, named as the share sheet's failure names them.
        return export(name: name, error: error, file: stems ? "WAV files" : format.fileNoun)
    }

    static func wasInterrupted(_ ns: NSError) -> Bool {
        // The interruption is iOS's taking VideoToolbox from an app in the
        // background; AppKit has no such code.
        #if os(iOS)
        if ns.domain == AVFoundationErrorDomain, ns.code == AVError.operationInterrupted.rawValue { return true }
        #endif
        return (ns.userInfo[NSUnderlyingErrorKey] as? NSError).map(wasInterrupted) ?? false
    }
}

/// The "Share failed" alert's words when a song file can't be prepared.
enum ShareFailureMessage {
    static func songFile(name: String, error: Error) -> String {
        let shown = WriteFailureMessage.shown(name)
        return "Couldn't prepare \(shown) to share. \(WriteFailureMessage.reasonAndAdvice(for: error, file: "song file"))"
    }

    /// The share sheet itself reported a failure. Its error comes from
    /// whichever app or service the user picked, so no cause is named.
    static func sheet(file: String) -> String {
        "Couldn't share the \(file). Try again."
    }

    /// What the share sheet's failure puts up.
    enum SheetFailure: Equatable {
        /// Photos access was turned down for Save Video: `PhotosDeniedAlert`.
        case photosDenied
        /// Anything else: the "Share failed" alert with this message.
        case message(String)
    }

    /// Retrying can't fix a Photos refusal until access is given, so that
    /// one gets its own alert, with a way to Settings.
    static func sheetFailure(file: String, error: Error) -> SheetFailure {
        photosAccessDenied(error as NSError) ? .photosDenied : .message(sheet(file: file))
    }

    /// Save Video after Don't Allow reports an "unknown" assets-library
    /// error (-1) wrapping Photos' access-denied code, so the chain is
    /// searched. The codes are written out rather than imported: Photos is
    /// otherwise unused here.
    static func photosAccessDenied(_ ns: NSError) -> Bool {
        switch (ns.domain, ns.code) {
        case ("PHPhotosErrorDomain", 3311), // PHPhotosError.accessUserDenied
             ("ALAssetsLibraryErrorDomain", -3311): // ALAssetsLibraryAccessUserDeniedError
            return true
        default:
            return (ns.userInfo[NSUnderlyingErrorKey] as? NSError).map(photosAccessDenied) ?? false
        }
    }
}

/// Save Video after Don't Allow. Its own alert rather than "Share failed":
/// nothing failed that trying again would fix, and the one fix is in
/// Settings, so the alert has a button that goes there. App Review walks
/// this path.
enum PhotosDeniedAlert {
    static let title = "Chiptune can't save to Photos"
    static let message = "Allow Chiptune to add videos to Photos in Settings, then try again."
    static let openSettings = "Open Settings"
}

/// The video that Photos turned down, held while the user is in Settings.
/// Coming back puts the share sheet up again with the same file, so giving
/// access doesn't cost another render.
struct PhotosRetry: Equatable {
    var url: URL
    var songID: UUID

    /// What a Photos denial puts up: the alert with Open Settings and a
    /// retry for the song the share sheet was offering, or, when that song
    /// isn't known any more (the app already took the sheet down because
    /// another song opened), only what to do in Settings, under Share
    /// failed. Crediting it to the song now open would offer that song a
    /// retry of a file it never made.
    enum Denial: Equatable {
        case retry(PhotosRetry)
        case message(String)
    }

    static func afterDenial(url: URL, sharedSongID: UUID?) -> Denial {
        guard let sharedSongID else { return .message(PhotosDeniedAlert.message) }
        return .retry(PhotosRetry(url: url, songID: sharedSongID))
    }

    /// Only for the video still on offer, from the song still open, with
    /// nothing else on screen to present over.
    func reshares(exportURL: URL?, currentSongID: UUID, fileExists: Bool, anyPresented: Bool) -> Bool {
        exportURL == url && currentSongID == songID && fileExists && !anyPresented
    }
}

/// The "Delete failed" alert's words. Built like Save failed, but only
/// permission is worth naming: running out of space doesn't stop a delete.
enum DeleteFailureMessage {
    static func song(name: String, error: Error) -> String {
        let shown = WriteFailureMessage.shown(name)
        switch WriteFailureMessage.cause(of: error as NSError) {
        case .permission:
            return "Couldn't delete \(shown). The app doesn't have permission to change that file."
        case .space, .other:
            return "Couldn't delete \(shown). Try again."
        }
    }
}

/// The "Import failed" alert's words. Reading a file in can fail because it
/// isn't a song (or is damaged), can't be read, or the app doesn't have permission to
/// read it; saving the imported song can fail the way any save can.
enum ImportFailureMessage {
    /// The picked or opened file didn't become a song.
    static func file(error: Error) -> String {
        let lead = "Couldn't import the file."
        if case SongDocument.ImportError.notASong = error {
            return "\(lead) It isn't a Chiptune song, or it's damaged."
        }
        if WriteFailureMessage.cause(of: error as NSError) == .permission {
            return "\(lead) The app doesn't have permission to read it."
        }
        return "\(lead) Something went wrong reading it. Try again."
    }

    /// The song was read but couldn't be written into the library.
    static func save(name: String, error: Error) -> String {
        "Couldn't import \(WriteFailureMessage.shown(name)). \(WriteFailureMessage.reasonAndAdvice(for: error, file: "song file"))"
    }
}
