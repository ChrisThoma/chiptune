import Foundation

/// The number a step shows down the grid's side and in the Grid video:
/// counted from 01, two digits, so it matches VoiceOver's "step 1" for the
/// first row. Steps stay 0-based everywhere else in the app.
enum StepLabel {
    static func text(_ step: Int) -> String {
        String(format: "%02d", step + 1)
    }
}
