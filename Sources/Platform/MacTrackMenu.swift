#if os(macOS)
import AppKit
import SwiftUI

/// Turns `TrackMenu`'s rows into the `NSMenu` a right-click on a track header
/// pops up.
enum MacTrackMenu {
    /// One item per row, a separator between sections. Enabled state comes
    /// from the rows alone: AppKit's auto-enabling is off, since these items
    /// answer to closures rather than to the responder chain.
    static func menu(_ sections: [[TrackMenu.Item]],
                     perform: @escaping (TrackMenu.Action) -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (number, section) in sections.enumerated() {
            if number > 0 { menu.addItem(.separator()) }
            for row in section {
                let target = ClosureTarget { perform(row.action) }
                let item = NSMenuItem(title: row.title, action: #selector(ClosureTarget.fire), keyEquivalent: "")
                item.target = target
                // `target` is weak; the item holds the only strong reference.
                item.representedObject = target
                item.isEnabled = row.isEnabled
                menu.addItem(item)
            }
        }
        return menu
    }

    private final class ClosureTarget: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func fire() { run() }
    }
}

/// A transparent layer over a track header that answers a right-click (or
/// Control-click) and nothing else: every other event falls through to the
/// SwiftUI buttons under it, so the name still selects, the speaker still
/// mutes, and a held press still starts reorder mode.
///
/// AppKit rather than SwiftUI's `.contextMenu`, which gives no word when it
/// opens, and the header has to select its track then, as a left click does,
/// so the sound column beside the grid shows the track the menu is about.
struct MacTrackMenuCatcher: NSViewRepresentable {
    var isEnabled: Bool
    /// Runs as the menu opens.
    var onOpen: () -> Void
    /// Read as the menu opens, after `onOpen`.
    var sections: () -> [[TrackMenu.Item]]
    var perform: (TrackMenu.Action) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        update(view)
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) { update(view) }

    private func update(_ view: CatcherView) {
        view.isEnabled = isEnabled
        view.onOpen = onOpen
        view.sections = sections
        view.perform = perform
    }

    final class CatcherView: NSView {
        var isEnabled = true
        var onOpen: () -> Void = {}
        var sections: () -> [[TrackMenu.Item]] = { [] }
        var perform: (TrackMenu.Action) -> Void = { _ in }

        /// Claims only the press that opens a context menu.
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard isEnabled, let event = NSApp.currentEvent,
                  Self.opensMenu(event) else { return nil }
            return super.hitTest(point)
        }

        static func opensMenu(_ event: NSEvent) -> Bool {
            switch event.type {
            case .rightMouseDown: return true
            case .leftMouseDown: return event.modifierFlags.contains(.control)
            default: return false
            }
        }

        /// A Control-click is a left-button press, which AppKit hands a
        /// window that isn't key only if the view accepts first mouse;
        /// without this the first one in the background just activated the
        /// window. A right-click doesn't ask.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
            event.map(Self.opensMenu) ?? false
        }

        override func rightMouseDown(with event: NSEvent) { popUp(event) }

        override func mouseDown(with event: NSEvent) {
            if Self.opensMenu(event) { popUp(event) } else { super.mouseDown(with: event) }
        }

        private func popUp(_ event: NSEvent) {
            onOpen()
            let rows = sections()
            guard !rows.isEmpty else { return }
            Self.present(MacTrackMenu.menu(rows, perform: perform), event, self)
        }

        /// Pops the menu. Swapped in tests, where a real context menu would
        /// block until someone dismissed it.
        static var present: (NSMenu, NSEvent, NSView) -> Void = { menu, event, view in
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
    }
}
#endif
