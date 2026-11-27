#if os(macOS)
import AppKit
import CoreMIDI
import SwiftUI

extension View {
    /// Every MIDI keyboard connected to the Mac (USB, Bluetooth once paired
    /// in Audio MIDI Setup, or a virtual source), now or later, presses the
    /// on-screen piano's keys.
    func midiKeyboard(studio: Studio) -> some View {
        background(MIDIKeyboard(studio: studio).frame(width: 0, height: 0))
    }
}

/// Listens while its view is in the editor's window, and hands each note on
/// to the piano the way a click on a key does: that pitch becomes the one
/// the grid writes, and it plays; with record armed it is also written
/// (`Studio.recordMode`). A note off does nothing, because a clicked key has
/// no release; the preview lasts the sound's own length.
struct MIDIKeyboard: NSViewRepresentable {
    @Bindable var studio: Studio

    func makeNSView(context: Context) -> ListenerView {
        let view = ListenerView()
        view.studio = studio
        return view
    }

    func updateNSView(_ view: ListenerView, context: Context) {
        view.studio = studio
    }

    /// A note on goes to `Studio.midiNoteOn`, which with record off does
    /// what a clicked on-screen key does (`KeyboardView.key(midi:black:)`)
    /// and with it armed writes the note. A note off is dropped in every
    /// mode: a cell holds a note, not how long a key was held.
    @MainActor
    static func press(_ event: MidiNoteEvent, studio: Studio) {
        guard case .on(let note) = event, let pitch = MidiNoteInput.pitch(forNote: note) else { return }
        studio.midiNoteOn(pitch)
    }

    /// Gives way where `KeyCatcher` does: a text field being typed into, a
    /// sheet, or another of the app's windows (a popover) holding the keys.
    /// With the app in the background the keyboard still plays, as any
    /// instrument would.
    @MainActor
    static func takesNotes(in window: NSWindow?, keyWindow: NSWindow?) -> Bool {
        guard let window else { return false }
        if window.firstResponder is NSText { return false }
        if window.attachedSheet != nil { return false }
        if let keyWindow, keyWindow !== window { return false }
        // A popover's window is a child of the editor's, and isn't always
        // made key.
        if window.childWindows?.contains(where: { $0.isVisible }) == true { return false }
        return true
    }

    final class ListenerView: NSView {
        weak var studio: Studio?
        private var input: MacMIDIInput?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            input?.stop()
            input = nil
            guard window != nil else { return }
            input = MacMIDIInput { [weak self] event in
                guard let self, let studio = self.studio,
                      MIDIKeyboard.takesNotes(in: self.window, keyWindow: NSApp.keyWindow) else { return }
                MIDIKeyboard.press(event, studio: studio)
            }
        }

        deinit { input?.stop() }
    }
}

/// One CoreMIDI client with an input port connected to every source, kept
/// connected as sources come and go. Note events reach `handler` on the main
/// thread, in the order they were played.
///
/// No entitlement is needed for this under the App Sandbox: CoreMIDI talks
/// to the system's MIDI server, which owns the USB and Bluetooth devices.
final class MacMIDIInput {
    private let handler: (MidiNoteEvent) -> Void
    private var client = MIDIClientRef()
    private var port = MIDIPortRef()
    /// Main thread only.
    private var connected: Set<MIDIEndpointRef> = []

    init?(handler: @escaping (MidiNoteEvent) -> Void) {
        self.handler = handler
        let created = MIDIClientCreateWithBlock("Chiptune" as CFString, &client) { [weak self] notification in
            guard notification.pointee.messageID == .msgSetupChanged else { return }
            DispatchQueue.main.async { self?.connectSources() }
        }
        guard created == noErr else { return nil }
        // Asking for MIDI 1.0 has CoreMIDI translate every source, old or
        // MIDI 2.0, into one-word channel voice messages.
        let opened = MIDIInputPortCreateWithProtocol(client, "Chiptune Keys" as CFString, ._1_0, &port) { list, _ in
            let events = MacMIDIInput.events(in: list)
            guard !events.isEmpty else { return }
            DispatchQueue.main.async { events.forEach(handler) }
        }
        guard opened == noErr else {
            MIDIClientDispose(client)
            return nil
        }
        connectSources()
    }

    func isConnected(to source: MIDIEndpointRef) -> Bool {
        connected.contains(source)
    }

    func stop() {
        if port != 0 { MIDIPortDispose(port) }
        if client != 0 { MIDIClientDispose(client) }
        port = 0
        client = 0
        connected = []
    }

    /// Connects sources that appeared since the last look, and forgets the
    /// ones that went away.
    private func connectSources() {
        guard port != 0 else { return }
        let current = Set((0..<MIDIGetNumberOfSources()).map(MIDIGetSource).filter { $0 != 0 })
        for source in current.subtracting(connected) where MIDIPortConnectSource(port, source, nil) == noErr {
            connected.insert(source)
        }
        for gone in connected.subtracting(current) {
            MIDIPortDisconnectSource(port, gone)
            connected.remove(gone)
        }
    }

    /// The words of each packet, read in place: packets in an event list are
    /// only as long as their word count, so copying one out as a whole
    /// `MIDIEventPacket` could read past the end of the list.
    private static func events(in list: UnsafePointer<MIDIEventList>) -> [MidiNoteEvent] {
        var events: [MidiNoteEvent] = []
        let wordsOffset = MemoryLayout<MIDIEventPacket>.offset(of: \MIDIEventPacket.words)!
        for packet in list.unsafeSequence() {
            let count = Int(packet.pointee.wordCount)
            let start = UnsafeRawPointer(packet).advanced(by: wordsOffset).assumingMemoryBound(to: UInt32.self)
            events += MidiNoteInput.events(fromUMP: UnsafeBufferPointer(start: start, count: count))
        }
        return events
    }
}
#endif
