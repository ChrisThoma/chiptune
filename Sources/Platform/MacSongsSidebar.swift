#if os(macOS)
import Foundation

/// Whether the Mac's songs sidebar is open, kept across launches. Open until
/// it's closed, so a first launch finds the library without looking for it.
/// A launch argument (`-songsSidebarVisible NO`) overrides it for one launch.
enum MacSongsSidebar {
    static let defaultsKey = "songsSidebarVisible"

    static func isVisible(in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: defaultsKey) == nil ? true : defaults.bool(forKey: defaultsKey)
    }

    static func setVisible(_ visible: Bool, in defaults: UserDefaults) {
        defaults.set(visible, forKey: defaultsKey)
    }
}
#endif
