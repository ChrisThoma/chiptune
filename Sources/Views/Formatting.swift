import Foundation

/// Tiny display formatters shared by the export sheet, the library rows, and
/// the arrangement summary — three screens that must describe a song the same
/// way, and used to do it with three copies of the same `String(format:)`.
enum Format {
    /// `1:07` — minutes and zero-padded seconds, rounded, at every length,
    /// so a short song's `0:02` sits beside a long one's `0:33` in the same
    /// format (it kept a tenth under ten seconds, `0:01.8`, until 12-10).
    /// Anything that lasts at all reads at least `0:01`, never `0:00`.
    static func clock(_ seconds: TimeInterval) -> String {
        let seconds = max(seconds, 0)
        let whole = seconds > 0 ? max(Int(seconds.rounded()), 1) : 0
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    /// How many times the arrangement plays: `once`, `2 times`. The export
    /// footers and the Repeats stepper all say it this way.
    static func times(_ n: Int) -> String {
        n == 1 ? "once" : "\(n) times"
    }

    /// `3 patterns`, `1 pattern`. English-only, like the rest of the UI.
    static func count(_ n: Int, _ noun: String) -> String {
        "\(n) \(noun)\(n == 1 ? "" : "s")"
    }

    /// `57%` for a 0...1 level. Rounded, not truncated: `0.57 * 100` lands a
    /// hair under 57, and `Int` of it read a level set to 57 back as 56.
    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    /// `120 BPM`.
    static func bpm(_ tempo: Double) -> String {
        "\(Int(tempo)) BPM"
    }
}
