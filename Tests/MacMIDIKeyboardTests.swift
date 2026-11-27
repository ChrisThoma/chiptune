#if os(macOS)
import AppKit
import CoreMIDI
import XCTest
@testable import Chiptune

/// A MIDI keyboard on the Mac presses the on-screen piano's keys: a note on
/// picks that pitch and plays it, and gives way where the computer keyboard
/// does (a text field being typed into, a sheet, a popover).
@MainActor
final class MacMIDIKeyboardTests: XCTestCase {

    private var temp: TempStore!
    private var studio: Studio!

    override func setUp() {
        super.setUp()
        temp = makeTempStore()
        studio = Studio(store: temp.store, autosaveEnabled: false)
        studio.open(Song(name: "MIDI"))
    }

    override func tearDown() {
        studio.invalidateTimers()
        studio = nil
        temp = nil
        super.tearDown()
    }

    // MARK: Pressing a key

    func testNoteOnPicksThatPitchLikeAClickedKey() {
        studio.selectedNote = 60
        MIDIKeyboard.press(.on(note: 67), studio: studio)
        XCTAssertEqual(studio.selectedNote, 67)
    }

    func testNoteOnDisarmsOffLikeAClickedKey() {
        studio.toggleNoteOff()
        XCTAssertTrue(studio.noteOffArmed)
        MIDIKeyboard.press(.on(note: 50), studio: studio)
        XCTAssertEqual(studio.selectedNote, 50)
    }

    /// The on-screen key has no release (a click previews for the sound's
    /// own length), so letting go of a MIDI key changes nothing either.
    func testNoteOffChangesNothing() {
        studio.selectedNote = 62
        MIDIKeyboard.press(.off(note: 62), studio: studio)
        XCTAssertEqual(studio.selectedNote, 62)
    }

    /// Pressing a MIDI key picks a pitch; it doesn't move the on-screen
    /// octave, as clicking a key doesn't.
    func testOctaveStaysPut() {
        let octave = studio.octave
        MIDIKeyboard.press(.on(note: 100), studio: studio)
        XCTAssertEqual(studio.octave, octave)
        XCTAssertEqual(studio.selectedNote, 100)
    }

    func testNotesStayOutOfTheSong() {
        let before = studio.song
        MIDIKeyboard.press(.on(note: 72), studio: studio)
        XCTAssertEqual(studio.song, before)
    }

    // MARK: Giving way

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let field = NSTextField(frame: NSRect(x: 10, y: 10, width: 200, height: 24))
        window.contentView?.addSubview(field)
        return window
    }

    func testPlainEditorWindowTakesNotes() {
        let window = makeWindow()
        XCTAssertTrue(MIDIKeyboard.takesNotes(in: window, keyWindow: window))
        // The app in the background still plays, as an instrument would.
        XCTAssertTrue(MIDIKeyboard.takesNotes(in: window, keyWindow: nil))
    }

    func testGivesWayToATextFieldBeingEdited() throws {
        let window = makeWindow()
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        let field = try XCTUnwrap(window.contentView?.subviews.first as? NSTextField)
        XCTAssertTrue(window.makeFirstResponder(field))
        XCTAssertTrue(window.firstResponder is NSText, "the field editor should be first responder")
        XCTAssertFalse(MIDIKeyboard.takesNotes(in: window, keyWindow: window))
    }

    func testGivesWayToAnotherKeyWindow() {
        let window = makeWindow()
        let other = makeWindow()
        XCTAssertFalse(MIDIKeyboard.takesNotes(in: window, keyWindow: other))
    }

    func testGivesWayToAPopover() throws {
        let window = makeWindow()
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        let popover = NSPopover()
        popover.contentViewController = NSViewController()
        popover.contentViewController?.view = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 60))
        popover.animates = false
        let anchor = try XCTUnwrap(window.contentView)
        popover.show(relativeTo: NSRect(x: 100, y: 100, width: 10, height: 10), of: anchor, preferredEdge: .maxY)
        defer { popover.close() }
        XCTAssertTrue(popover.isShown)
        XCTAssertFalse(MIDIKeyboard.takesNotes(in: window, keyWindow: window))
    }

    func testGivesWayToASheet() {
        let window = makeWindow()
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
                             styleMask: [.titled], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        window.beginSheet(sheet)
        defer { window.endSheet(sheet) }
        XCTAssertNotNil(window.attachedSheet)
        XCTAssertFalse(MIDIKeyboard.takesNotes(in: window, keyWindow: window))
    }

    func testNoWindowTakesNothing() {
        XCTAssertFalse(MIDIKeyboard.takesNotes(in: nil, keyWindow: nil))
    }

    // MARK: CoreMIDI, end to end

    /// A source that appears after the input started (a keyboard plugged in
    /// later) is connected, and its note on and velocity-0 note off arrive on
    /// the main thread. This also shows the sandboxed app can reach CoreMIDI
    /// with no extra entitlement: the test host is the sandboxed app.
    func testAVirtualSourceAddedLaterIsHeard() throws {
        var received: [MidiNoteEvent] = []
        let arrived = expectation(description: "two notes")
        arrived.expectedFulfillmentCount = 2
        let input = try XCTUnwrap(MacMIDIInput { event in
            XCTAssertTrue(Thread.isMainThread)
            received.append(event)
            arrived.fulfill()
        })
        defer { input.stop() }

        var client = MIDIClientRef()
        XCTAssertEqual(MIDIClientCreateWithBlock("MIDIKeyboardTests" as CFString, &client, nil), noErr)
        defer { MIDIClientDispose(client) }
        var source = MIDIEndpointRef()
        XCTAssertEqual(MIDISourceCreateWithProtocol(client, "Test Keys" as CFString, ._1_0, &source), noErr)
        defer { MIDIEndpointDispose(source) }

        // The setup-changed notification arrives on the main run loop.
        let connected = expectation(description: "source connected")
        func waitForConnection() {
            if input.isConnected(to: source) { connected.fulfill(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { waitForConnection() }
        }
        waitForConnection()
        wait(for: [connected], timeout: 5)

        send([0x2090_4064, 0x2090_4000], from: source)   // E4 on, E4 velocity 0
        wait(for: [arrived], timeout: 5)
        XCTAssertEqual(received, [.on(note: 64), .off(note: 64)])
    }

    private func send(_ words: [UInt32], from source: MIDIEndpointRef) {
        var list = MIDIEventList()
        let packet = MIDIEventListInit(&list, ._1_0)
        var cursor: UnsafeMutablePointer<MIDIEventPacket>? = packet
        for word in words {
            var w = word
            cursor = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, cursor!, 0, 1, &w)
            XCTAssertNotNil(cursor)
        }
        XCTAssertEqual(MIDIReceivedEventList(source, &list), noErr)
    }
}
#endif
