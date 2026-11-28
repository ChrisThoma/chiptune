#if os(macOS)
import SwiftUI

/// The Mac window's sizes, and the layout a size gets.
///
/// The iPad's metrics, arranged for a desk rather than a lap: the grid top
/// left, the selected track's sound controls in a column to its right, and a
/// piano across the whole bottom of the window with its octave, KEY, note
/// and REST row directly above the keys. A Mac window is wide and its keys
/// are clicked, not thumbed, so the keyboard can be the instrument-sized
/// strip a desktop music app has rather than a column's worth of keys.
enum MacWindow {
    /// The environment's size class is meaningless on a Mac window, so it
    /// isn't read; every Mac window is regular.
    static let sizeClass: UserInterfaceSizeClass = .regular

    /// White key height. 170pt reads as a keyboard (at the narrowest
    /// two-octave key it is 2.7 times as tall as it is wide, a desktop MIDI
    /// controller's proportion) and is the most the minimum window can spend
    /// on keys while keeping six grid rows within a 13-inch MacBook Air's
    /// usable height at its default resolution, about 900pt.
    static let keyHeight: CGFloat = 170

    /// The narrowest a white key gets in the two-octave keyboard. At 64pt the
    /// root key's double-size label ("C4") still fits with room either side,
    /// and a black key (0.58 of a white) is 37pt, a comfortable click. It is
    /// also what leaves a one-octave band at all: at 56 the threshold falls
    /// under the minimum window width, so every window would show two
    /// octaves of narrower keys.
    static let minimumWhiteKeyWidth: CGFloat = 64

    /// Fifteen white keys (C to C) at the minimum width, the fourteen gaps
    /// between them and the keyboard's inset: 1008pt.
    static var twoOctaveMinimumWidth: CGFloat {
        15 * minimumWhiteKeyWidth + 14 * ChipLayout.whiteKeySpacing
            + 2 * ChipLayout.keyboardHorizontalPadding
    }

    /// The sound controls' column beside the grid; the iPad's keyboard
    /// column width, which the controls were laid out for.
    static let soundColumnWidth: CGFloat = ChipLayout.sideKeyboardWidth

    /// Every track column's width, at any window size. The iPad's column
    /// floor (`ChipLayout.pad.gridMinColumnWidth`): the width an iPad grid
    /// already draws at once its tracks overflow, and half again the
    /// phone's 70, so the widest label (a sharp with an effect mark) fits at
    /// full size with room to spare. A wider window leaves background after
    /// the + column rather than stretching a part across it.
    static let trackColumnWidth: CGFloat = ChipLayout.pad.gridMinColumnWidth

    /// Everything the bottom keyboard takes: the rule above it (1), the gap
    /// (10), the control row (44), the gap to the keys (8), the keys, and
    /// the space under them (6 inside KeyboardView, 4 outside). Measured
    /// against the running app, like `ChipLayout.chromeHeight`.
    static var bottomKeysHeight: CGFloat { 1 + 10 + 44 + 8 + keyHeight + 6 + 4 }

    /// The arrangement strip between the pattern row and the grid
    /// (`ArrangementStripView`): blocks 40pt tall in 6pt of padding.
    static let arrangementStripHeight: CGFloat = 52

    /// What the strip takes from the grid: its height and the 8pt gap under
    /// it before the track headers.
    static var arrangementStripSpace: CGFloat { arrangementStripHeight + 8 }

    /// Wide enough for the grid beside the sound column
    /// (`ChipLayout.minimumSideBySideWidth` is 910), tall enough for six
    /// grid rows above the keyboard and under the arrangement strip. The
    /// strip raised it from 860: 44pt more than the 16pt the six rows had
    /// to spare.
    static let minimumSize = CGSize(width: 960, height: 904)

    /// Opens with two octaves, five tracks at the iPad's column width, and
    /// a row or so more than the minimum.
    static let defaultSize = CGSize(width: 1280, height: 950)

    /// The songs sidebar's width. Wide enough for a song name of about 24
    /// characters at the sidebar's 13pt monospaced title, and for its
    /// tempo-and-date line, without truncating either; Notes and Music
    /// open their sidebars at about the same width. Any wider and the
    /// minimum window with it open passes 1280pt.
    static let songsSidebarWidth: CGFloat = 240

    /// The window's minimum with the sidebar open or closed. The sidebar
    /// (and its 1pt rule) adds to the minimum rather than taking from the
    /// editor: below `minimumSize.width` the transport row and the grid's
    /// four starter tracks stop fitting beside the sound column.
    static func minimumSize(songsSidebar: Bool) -> CGSize {
        guard songsSidebar else { return minimumSize }
        return CGSize(width: minimumSize.width + songsSidebarWidth + 1, height: minimumSize.height)
    }

    /// What the grid, its chrome and the sound column share: the window,
    /// less the sidebar and its rule when it's open. The piano isn't in
    /// here; it runs under the sidebar too.
    static func editorWidth(in size: CGSize, songsSidebar: Bool) -> CGFloat {
        songsSidebar ? size.width - songsSidebarWidth - 1 : size.width
    }

    /// The window's content width after the sidebar is shown or hidden:
    /// widened to the sidebar's minimum if it was narrower, otherwise left
    /// alone. Hiding never shrinks a window someone sized.
    static func contentWidth(current: CGFloat, songsSidebar: Bool) -> CGFloat {
        max(current, minimumSize(songsSidebar: songsSidebar).width)
    }

    static func layout(for size: CGSize) -> ChipLayout {
        var layout = ChipLayout.pad
        layout.usesSideKeyboard = true
        layout.keysAlongBottom = true
        layout.recordButtonShown = true
        layout.sideColumnWidth = soundColumnWidth
        layout.keyboardMaxWidth = .infinity
        layout.keyboardHeight = keyHeight
        layout.keyboardOctaves = size.width >= twoOctaveMinimumWidth ? 2 : 1
        layout.keysMaxWidth = layout.keyboardOctaves >= 2 ? .infinity : oneOctaveKeysWidth
        layout.gridMinColumnWidth = trackColumnWidth
        layout.fixedColumnWidth = trackColumnWidth
        return layout
    }

    /// Where the keyboard sits in a window of this size: the full width,
    /// flush with the bottom.
    static func keyboardFrame(in size: CGSize) -> CGRect {
        CGRect(x: 0, y: size.height - bottomKeysHeight, width: size.width, height: bottomKeysHeight)
    }

    /// One octave's keys (eight white) at `minimumWhiteKeyWidth`: 526pt.
    /// Below the two-octave threshold the keys stop here and centre, rather
    /// than stretching eight white keys to nearly twice the width they had
    /// a few points wider, where the second octave appears.
    static var oneOctaveKeysWidth: CGFloat {
        8 * minimumWhiteKeyWidth + 7 * ChipLayout.whiteKeySpacing
    }

    /// The keys themselves within the window: the keyboard's inset width
    /// with two octaves, `oneOctaveKeysWidth` centred with one, and 10pt
    /// above the window's bottom edge (6 inside KeyboardView, 4 outside).
    static func keysFrame(in size: CGSize) -> CGRect {
        let inset = size.width - 2 * ChipLayout.keyboardHorizontalPadding
        let width = layout(for: size).keyboardOctaves >= 2 ? inset : min(inset, oneOctaveKeysWidth)
        return CGRect(x: (size.width - width) / 2, y: size.height - 10 - keyHeight,
                      width: width, height: keyHeight)
    }

    /// Grid rows that fit above the keyboard: what's left after the chrome,
    /// the arrangement strip, the track headers (and the gap under them) and
    /// the keyboard, in rows with their 2pt gap.
    static func gridRows(in size: CGSize) -> CGFloat {
        let layout = layout(for: size)
        let fixed = layout.chromeHeight + arrangementStripSpace + layout.trackHeaderHeight + 7
            + bottomKeysHeight
        return (size.height - fixed) / (layout.gridRowHeight + 2)
    }
}

/// Holds the editor window to `MacWindow.minimumSize(songsSidebar:)`.
///
/// The scene's own minimum (`.contentMinSize` from the root frame) is the
/// sidebar-closed one; this raises it while the sidebar is open, and widens
/// a window that is narrower than that: one restored from its frame
/// autosave at the closed minimum, or one the sidebar is shown in.
struct MacWindowWidth: NSViewRepresentable {
    let songsSidebar: Bool

    func makeNSView(context: Context) -> NSView { Probe() }

    func updateNSView(_ view: NSView, context: Context) {
        guard let probe = view as? Probe else { return }
        probe.songsSidebar = songsSidebar
    }

    /// Widens the editor window ahead of the sidebar appearing, so the
    /// first layout with it already has the room.
    @MainActor
    static func ensure(songsSidebar: Bool) {
        guard let window = NSApp.windows.first(where: { $0.frameAutosaveName == WindowFrameKeeper.autosaveName })
        else { return }
        fit(window, songsSidebar: songsSidebar)
    }

    @MainActor
    fileprivate static func fit(_ window: NSWindow, songsSidebar: Bool) {
        let minimum = MacWindow.minimumSize(songsSidebar: songsSidebar)
        if window.contentMinSize != minimum { window.contentMinSize = minimum }
        guard !window.styleMask.contains(.fullScreen) else { return }
        let content = window.contentRect(forFrameRect: window.frame)
        let width = MacWindow.contentWidth(current: content.width, songsSidebar: songsSidebar)
        guard width > content.width else { return }
        var frame = window.frameRect(forContentRect: NSRect(x: content.minX, y: content.minY,
                                                            width: width, height: content.height))
        // Grows to the right, unless that would run off the screen.
        if let visible = window.screen?.visibleFrame, frame.maxX > visible.maxX {
            frame.origin.x = max(visible.minX, visible.maxX - frame.width)
        }
        window.setFrame(frame, display: true)
    }

    private final class Probe: NSView {
        var songsSidebar = false {
            didSet { if songsSidebar != oldValue { apply() } }
        }
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { return }
            // A resize from anywhere (the frame autosave restoring a
            // narrower size, SwiftUI re-applying its minimum) is checked.
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.apply() }
                }
            DispatchQueue.main.async { [weak self] in self?.apply() }
        }

        private func apply() {
            guard let window else { return }
            MacWindowWidth.fit(window, songsSidebar: songsSidebar)
        }
    }
}

/// The window's title: the song being edited, or the app's name before a
/// studio has opened one.
enum MacWindowTitle {
    static let appName = "Chiptune"

    static func title(songName: String?) -> String {
        let trimmed = songName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? appName : trimmed
    }
}

/// Puts the window back where it was and at the size it was. SwiftUI's own
/// window restoration is part of macOS state restoration, which the default
/// "Close windows when quitting an application" setting turns off, so the
/// window opened at `defaultSize` in the corner after every quit. An AppKit
/// frame autosave doesn't depend on that setting.
struct WindowFrameKeeper: NSViewRepresentable {
    static let autosaveName = "ChiptuneEditorWindow"

    func makeNSView(context: Context) -> NSView { KeeperView() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class KeeperView: NSView {
        private var attached = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, !attached else { return }
            attached = true
            // After SwiftUI has applied its default size, or it would win.
            DispatchQueue.main.async {
                window.setFrameUsingName(WindowFrameKeeper.autosaveName)
                window.setFrameAutosaveName(WindowFrameKeeper.autosaveName)
            }
        }
    }
}
#endif
