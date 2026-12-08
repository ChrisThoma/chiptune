import SwiftUI

enum Theme {
    /// The chosen editor theme (`EditorTheme`). The chrome and channel colours
    /// below follow it; the rest are fixed. Read through `ThemeSelection`, so a
    /// view that draws one redraws when the choice changes.
    static var current: EditorTheme { EditorTheme.current }

    static var background: Color { current.background.color }
    static var panel: Color { current.panel.color }
    static var panelHigh: Color { current.panelHigh.color }
    static var grid: Color { current.grid.color }
    static let text = Color(red: 0.88, green: 0.90, blue: 0.96)
    static let dim = Color(red: 0.50, green: 0.52, blue: 0.62)
    static var divider: Color { grid.opacity(0.8) }

    /// Selected states fill with `text`, so anything drawn on top of them needs
    /// a dark foreground rather than the usual light-on-near-black pair.
    static let onLight = Color(red: 0.06, green: 0.06, blue: 0.10)
    /// `accentGreen` scores 1.1:1 on a `text` fill — invisible. This is the
    /// version for a playing dot sitting on a selected chip.
    static let onLightGreen = Color(red: 0.05, green: 0.45, blue: 0.25)

    static let accentGreen = Color(red: 0.40, green: 0.95, blue: 0.60)
    static let accentRed = Color(red: 1.00, green: 0.40, blue: 0.45)

    /// One height and radius rhythm for the chrome above the grid.
    static let trayRadius: CGFloat = 10
    static let innerRadius: CGFloat = 7
    static let trayHeight: CGFloat = 44
    /// Grid cells, keyboard keys — the small squares.
    static let cellRadius: CGFloat = 5
    /// The panels those squares sit on.
    static let panelRadius: CGFloat = 8

    /// One accent per channel kind. Tracks are colored by the sound they make,
    /// so two triangle tracks share a color and are told apart by their number.
    static var channelColors: [Color] { current.channels.map(\.color) }

    static func color(for kind: ChannelKind) -> Color {
        current.channel(kind).color
    }

    /// Every 4th step is a beat, so it gets a brighter lane.
    static func rowTint(step: Int) -> Color {
        step % 4 == 0 ? panelHigh : panel
    }
}

extension View {
    func chipFont(_ size: CGFloat, weight: Font.Weight = .semibold) -> some View {
        modifier(ChipFont(size: size, weight: weight))
    }

    /// `chipFont`'s companion for SF Symbols, which take no monospaced design.
    /// One place to look when the icon sizes need retuning together.
    func symbolFont(_ size: CGFloat, weight: Font.Weight = .regular) -> some View {
        font(.system(size: size, weight: weight))
    }

    /// Groups related controls onto one panel so a row of them reads as a
    /// single object rather than a scatter of identical pills.
    func chipTray() -> some View {
        modifier(ChipTray())
    }
}

private struct ChipTray: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var height = Theme.trayHeight

    func body(content: Content) -> some View {
        content
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: Theme.trayRadius).fill(Theme.panel))
            // Clipping matters for the scrolling pattern strip: without it the
            // chips slide out over the tray's rounded corners.
            .clipShape(RoundedRectangle(cornerRadius: Theme.trayRadius))
    }
}

/// Keeps the compact monospaced tracker face while respecting Dynamic Type.
private struct ChipFont: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var scaledSize: CGFloat = 0
    let weight: Font.Weight

    init(size: CGFloat, weight: Font.Weight) {
        _scaledSize = ScaledMetric(wrappedValue: size, relativeTo: .body)
        self.weight = weight
    }

    func body(content: Content) -> some View {
        content.font(.system(size: scaledSize, weight: weight, design: .monospaced))
    }
}

/// Hairline between segments inside a `chipTray`.
struct TrayDivider: View {
    static let width: CGFloat = 1

    var body: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(width: Self.width)
            .padding(.vertical, 8)
    }
}
