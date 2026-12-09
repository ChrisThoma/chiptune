import SwiftUI
import Observation

/// One plain sRGB colour, kept as numbers so the palette table can be
/// compared and its contrast measured without going through a `Color`.
struct ThemeRGB: Equatable, Sendable {
    let r: Double, g: Double, b: Double
    let color: Color

    init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r; self.g = g; self.b = b
        color = Color(red: r, green: g, blue: b)
    }

    init(hex: UInt32) {
        self.init(Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }

    static func == (lhs: ThemeRGB, rhs: ThemeRGB) -> Bool {
        lhs.r == rhs.r && lhs.g == rhs.g && lhs.b == rhs.b
    }

    /// WCAG relative luminance.
    var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// WCAG contrast ratio, 1...21, whichever way round the two are given.
    static func contrast(_ a: ThemeRGB, _ b: ThemeRGB) -> Double {
        let (hi, lo) = (max(a.luminance, b.luminance), min(a.luminance, b.luminance))
        return (hi + 0.05) / (lo + 0.05)
    }
}

/// An editor colour theme: the four channel colours and the chrome behind
/// them. Play green, Stop red, the text colours and the key caps are not
/// part of a theme and never change (see `Theme`).
struct EditorTheme: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    /// Pulse 1, pulse 2, triangle, noise — `ChannelKind` order.
    let channels: [ThemeRGB]
    let background: ThemeRGB
    let panel: ThemeRGB
    let panelHigh: ThemeRGB
    let grid: ThemeRGB

    private init(_ id: String, _ name: String, _ channels: [UInt32],
                 background: UInt32, panel: UInt32, panelHigh: UInt32, grid: UInt32) {
        self.init(id: id, name: name, channels: channels.map { ThemeRGB(hex: $0) },
                  background: ThemeRGB(hex: background), panel: ThemeRGB(hex: panel),
                  panelHigh: ThemeRGB(hex: panelHigh), grid: ThemeRGB(hex: grid))
    }

    private init(id: String, name: String, channels: [ThemeRGB],
                 background: ThemeRGB, panel: ThemeRGB, panelHigh: ThemeRGB, grid: ThemeRGB) {
        self.id = id; self.name = name; self.channels = channels
        self.background = background; self.panel = panel; self.panelHigh = panelHigh; self.grid = grid
    }

    /// The colours the app shipped with, at their original components rather
    /// than the rounded hex, so nothing shifts for anyone who never picks.
    static let classic = EditorTheme(
        id: "classic", name: "Classic",
        channels: [
            ThemeRGB(1.00, 0.35, 0.45),   // pulse 1 — red
            ThemeRGB(1.00, 0.78, 0.25),   // pulse 2 — amber
            ThemeRGB(0.30, 0.85, 1.00),   // triangle — cyan
            ThemeRGB(0.70, 0.55, 1.00),   // noise — violet
        ],
        background: ThemeRGB(0.05, 0.05, 0.09),
        panel: ThemeRGB(0.10, 0.10, 0.16),
        panelHigh: ThemeRGB(0.15, 0.15, 0.23),
        grid: ThemeRGB(0.20, 0.20, 0.30))

    /// Menu order.
    static let all: [EditorTheme] = [
        classic,
        EditorTheme("daybreak", "Daybreak", [0xD9D9D9, 0xEF8A6C, 0x1E92FF, 0xB8DCFE],
                    background: 0x090E13, panel: 0x11181F, panelHigh: 0x1B242C, grid: 0x28333E),
        EditorTheme("candy", "Candy", [0x7FDCC0, 0xF6B86F, 0xEA587F, 0x957EF3],
                    background: 0x0C0F11, panel: 0x15191C, panelHigh: 0x1F2528, grid: 0x2D3539),
        EditorTheme("fairy", "Fairy", [0xEB84F8, 0x9B76DE, 0x59D07F, 0xA5FAD6],
                    background: 0x0B120D, panel: 0x131D17, panelHigh: 0x1D2A23, grid: 0x2B3B32),
        EditorTheme("peach", "Peach", [0xFF9B9A, 0xFFDECC, 0xFEF597, 0xD898CA],
                    background: 0x110D0B, panel: 0x1C1714, panelHigh: 0x29221E, grid: 0x3A302C),
        EditorTheme("prism", "Prism", [0xFF9B9A, 0xF6C46B, 0xB88DEB, 0x8CB2F8],
                    background: 0x0D0E0F, panel: 0x171819, panelHigh: 0x222325, grid: 0x313235),
        EditorTheme("arcade", "Arcade", [0x9A9AFF, 0xDF0FFF, 0xFF3EA8, 0xEBF88C],
                    background: 0x0E0E0E, panel: 0x181818, panelHigh: 0x242424, grid: 0x333333),
        EditorTheme("lava", "Lava", [0x8682CE, 0xEE5A3C, 0xFFA040, 0xFFE38F],
                    background: 0x110D0C, panel: 0x1C1715, panelHigh: 0x28231F, grid: 0x39322D),
        EditorTheme("cosmos", "Cosmos", [0xFFCA7C, 0x8381FF, 0xFA3953, 0x4583FF],
                    background: 0x080C14, panel: 0x101520, panelHigh: 0x1A202E, grid: 0x272E3F),
        EditorTheme("lagoon", "Lagoon", [0xFFF2DF, 0xFBFF81, 0x3EFFF9, 0x757AFF],
                    background: 0x081413, panel: 0x10201F, panelHigh: 0x1A2E2D, grid: 0x273F3E),
        EditorTheme("dusk", "Dusk", [0xE26C29, 0xF2A97E, 0x7289C6, 0xB8C8F0],
                    background: 0x0A0E12, panel: 0x13181E, panelHigh: 0x1D232B, grid: 0x2A323C),
    ]

    /// The theme with this id; Classic for a missing or unknown one.
    static func named(_ id: String?) -> EditorTheme {
        all.first { $0.id == id } ?? classic
    }

    /// The theme the editor is drawn in right now. An export reads this when
    /// it starts (`ExportRequest.theme`), so a video matches the editor.
    static var current: EditorTheme { ThemeSelection.shared.theme }

    func channel(_ kind: ChannelKind) -> ThemeRGB {
        channels[kind.rawValue.clamped(to: 0...(channels.count - 1))]
    }
}

/// Where the chosen theme is kept between launches.
enum ThemeStore {
    static let key = "editorTheme"

    static func load(from defaults: UserDefaults) -> EditorTheme {
        EditorTheme.named(defaults.string(forKey: key))
    }

    static func save(_ theme: EditorTheme, to defaults: UserDefaults) {
        defaults.set(theme.id, forKey: key)
    }
}

/// The chosen theme, observed. Every `Theme` colour that follows the theme
/// reads `theme` through here, so any view body that draws one is redrawn
/// when the choice changes — no view has to pass the theme down.
@Observable
final class ThemeSelection {
    static let shared = ThemeSelection(defaults: .standard)

    private(set) var theme: EditorTheme
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        theme = ThemeStore.load(from: defaults)
    }

    func select(_ theme: EditorTheme) {
        guard theme != self.theme else { return }
        self.theme = theme
        ThemeStore.save(theme, to: defaults)
    }
}
