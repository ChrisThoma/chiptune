import SwiftUI

/// What the iOS share sheet is handed for an export.
enum ShareItems {
    /// A stems folder becomes the WAV files in it, by name; any other URL
    /// is itself. `UIActivityViewController` takes file URLs everywhere:
    /// Save to Files saves them all to the folder picked, AirDrop sends them
    /// all, Mail and Messages attach them. A folder URL is only understood
    /// by some of those, and Mail and Messages can't attach one at all. Each
    /// file is named "<song> - <track>.wav", so they stay identifiable
    /// without the folder around them. The Mac keeps the folder: its save
    /// panel and Finder copy a folder whole.
    static func expanding(_ url: URL) -> [URL] {
        guard ExportFiles.isStemsFolder(url) else { return [url] }
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension.lowercased() == ExportOptions.Format.wav.fileExtension }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

#if os(iOS)
import UIKit

/// UIActivityViewController wrapper for sharing the exported WAV or MIDI file.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    /// `completed` is false for both a user cancel and a genuine failure;
    /// `error` distinguishes the two — nil on cancel, set on failure.
    var onComplete: ((_ completed: Bool, _ error: Error?) -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        // A stems folder goes out as its files (`ShareItems`).
        let activityItems: [Any] = items.flatMap { item -> [Any] in
            guard let url = item as? URL else { return [item] }
            return ShareItems.expanding(url)
        }
        let controller = UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
        // UIKit-presented, so it doesn't inherit the app's forced dark scheme
        // and would otherwise flash white on a light-mode device.
        controller.overrideUserInterfaceStyle = .dark
        controller.completionWithItemsHandler = { _, completed, _, error in
            onComplete?(completed && error == nil, error)
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif
