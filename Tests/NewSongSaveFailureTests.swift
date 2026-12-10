import XCTest
@testable import Chiptune

/// New song with a Songs folder the app can't write to (the round-8 hunt's
/// probe: `chmod 555` on Documents/Songs). The person is told the song can't
/// be saved, in the Save failed alert's usual words, wherever New song was
/// chosen from.
@MainActor
final class NewSongSaveFailureTests: XCTestCase {

    /// The open song can't be written, so New song doesn't go ahead: the
    /// song on screen stays, and the alert says it couldn't be saved.
    func testANewSongInAReadOnlyFolderSaysTheSongCantBeSaved() throws {
        let temp = makeTempStore()
        let studio = Studio(store: temp.store, autosaveEnabled: false)
        addTeardownBlock { @MainActor in studio.invalidateTimers() }
        studio.open(Song(name: "Kept"))
        let kept = studio.song.id

        let fm = FileManager.default
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: temp.directory.path)
        addTeardownBlock {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: temp.directory.path)
        }

        studio.newSong()

        XCTAssertEqual(studio.song.id, kept, "no unsaved Untitled replaces it")
        XCTAssertEqual(studio.storageError,
                       "Couldn't save “Kept”. The app doesn't have permission to write the song file.")
    }

    /// The Songs list's New song closes the list only once the new song is
    /// open. When nothing changed the list stays up, so its own Save failed
    /// alert can say why, as its other failures do (`claimStorageError`).
    func testTheSongsListClosesOnlyWhenTheNewSongOpened() {
        let a = UUID(), b = UUID()
        XCTAssertEqual(NewSongFromLibrary.after(previousSongID: a, currentSongID: b), .close)
        XCTAssertEqual(NewSongFromLibrary.after(previousSongID: a, currentSongID: a), .showSaveFailure)
    }
}
