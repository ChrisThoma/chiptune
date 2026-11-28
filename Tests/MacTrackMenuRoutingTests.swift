#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import Chiptune

/// Whether clicks on a track header in the real editor reach what they
/// should: a right-click or Control-click the menu catcher laid over the
/// header, anything else the SwiftUI controls under it.
///
/// Events go the way AppKit delivers real ones: posted to the app's queue,
/// taken off it with `nextEvent` (which makes them `NSApp.currentEvent`, the
/// catcher's cue) and dispatched with `NSApp.sendEvent`. A bare
/// `window.sendEvent` skips that and leaves `currentEvent` nil. Nothing
/// moves the pointer. The menu itself is swapped for a recorder, since a
/// real one would wait for someone to dismiss it.
@MainActor
final class MacTrackMenuRoutingTests: XCTestCase {

    private var temp: TempStore!
    private var studio: Studio!
    private var window: NSWindow!
    private var hosting: NSView!
    private var popped: [[String]] = []
    private var savedPresent: ((NSMenu, NSEvent, NSView) -> Void)!

    override func setUp() {
        super.setUp()
        temp = makeTempStore()
        studio = Studio(store: temp.store, autosaveEnabled: false)
        studio.open(Song(name: "Routing"))
        savedPresent = MacTrackMenuCatcher.CatcherView.present
        MacTrackMenuCatcher.CatcherView.present = { [weak self] menu, _, _ in
            self?.popped.append(menu.items.map { $0.isSeparatorItem ? "-" : $0.title })
        }
        // A plain window, not the test host's scene window, whose frame
        // autosave would write this size into the app's saved frame.
        let hosting = NSHostingView(rootView: ContentView(studio: studio).frame(width: 1280, height: 900))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 900),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.orderFrontRegardless()
        hosting.layoutSubtreeIfNeeded()
        self.window = window
        self.hosting = hosting
        pump(0.5)
    }

    override func tearDown() {
        MacTrackMenuCatcher.CatcherView.present = savedPresent
        window?.orderOut(nil)
        window = nil
        hosting = nil
        studio?.invalidateTimers()
        studio = nil
        temp = nil
        super.tearDown()
    }

    /// Runs the app's event loop the way `NSApplication.run` does.
    private func pump(_ seconds: TimeInterval) {
        let until = Date().addingTimeInterval(seconds)
        while let event = NSApp.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true) {
            NSApp.sendEvent(event)
        }
    }

    /// The header for `track`, in window coordinates.
    private func headerFrame(_ track: Int) throws -> NSRect {
        var catchers: [NSView] = []
        func walk(_ view: NSView) {
            if view is MacTrackMenuCatcher.CatcherView { catchers.append(view) }
            view.subviews.forEach(walk)
        }
        walk(try XCTUnwrap(hosting))
        let frames = catchers.map { $0.convert($0.bounds, to: nil) }.sorted { $0.minX < $1.minX }
        XCTAssertEqual(frames.count, studio.song.tracks.count, "one catcher per header")
        return try XCTUnwrap(frames.dropFirst(track).first)
    }

    private func post(_ type: NSEvent.EventType, at point: NSPoint, flags: NSEvent.ModifierFlags = []) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        NSApp.postEvent(event, atStart: false)
    }

    private func click(_ down: NSEvent.EventType, _ up: NSEvent.EventType, at point: NSPoint,
                       flags: NSEvent.ModifierFlags = [], hold: TimeInterval = 0) throws {
        try post(down, at: point, flags: flags)
        pump(hold)
        try post(up, at: point, flags: flags)
        pump(0.3)
    }

    /// The name row is the header's top half (window y runs upward).
    private func nameRow(_ frame: NSRect) -> NSPoint { NSPoint(x: frame.midX, y: frame.maxY - frame.height * 0.3) }
    private func muteRow(_ frame: NSRect) -> NSPoint { NSPoint(x: frame.midX, y: frame.minY + frame.height * 0.25) }

    func testRightClickSelectsTheTrackAndOpensItsMenu() throws {
        let frame = try headerFrame(2)
        try click(.rightMouseDown, .rightMouseUp, at: nameRow(frame))
        XCTAssertEqual(studio.selectedTrack, 2)
        XCTAssertEqual(popped.first?.first, "Duplicate Track")
        XCTAssertEqual(popped.count, 1)
    }

    func testRightClickOnTheSpeakerRowOpensTheMenuWithoutMuting() throws {
        let frame = try headerFrame(1)
        try click(.rightMouseDown, .rightMouseUp, at: muteRow(frame))
        XCTAssertEqual(popped.count, 1)
        XCTAssertEqual(studio.song.tracks.first(where: \.muted) == nil, true)
    }

    func testControlClickOpensTheMenuToo() throws {
        let frame = try headerFrame(3)
        try click(.leftMouseDown, .leftMouseUp, at: nameRow(frame), flags: .control)
        XCTAssertEqual(studio.selectedTrack, 3)
        XCTAssertEqual(popped.count, 1)
    }

    /// A plain click still reaches the name button under the catcher.
    func testLeftClickOnTheNameSelectsWithoutAMenu() throws {
        let frame = try headerFrame(2)
        try click(.leftMouseDown, .leftMouseUp, at: nameRow(frame))
        XCTAssertEqual(studio.selectedTrack, 2)
        XCTAssertTrue(popped.isEmpty)
    }

    func testLeftClickOnTheSpeakerStillMutes() throws {
        let frame = try headerFrame(1)
        try click(.leftMouseDown, .leftMouseUp, at: muteRow(frame))
        XCTAssertEqual(studio.song.tracks.dropFirst().first?.muted, true)
        XCTAssertTrue(popped.isEmpty)
    }

    func testAHeldPressStillStartsReorderMode() throws {
        let frame = try headerFrame(1)
        try click(.leftMouseDown, .leftMouseUp, at: nameRow(frame), hold: 0.8)
        XCTAssertTrue(studio.reorderingTracks)
        XCTAssertTrue(popped.isEmpty)
    }

    func testNoMenuInReorderMode() throws {
        studio.beginReorderingTracks()
        pump(0.3)
        let frame = try headerFrame(1)
        try click(.rightMouseDown, .rightMouseUp, at: nameRow(frame))
        XCTAssertTrue(popped.isEmpty)
    }
}
#endif
