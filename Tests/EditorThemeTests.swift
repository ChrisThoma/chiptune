import XCTest
import SwiftUI
import CoreGraphics
@testable import Chiptune

/// The editor's colour themes: the palette table, the stored choice, the
/// channel colours' contrast, and the video export following the theme.
final class EditorThemeTests: XCTestCase {

    // MARK: Palette table

    func testElevenThemesInMenuOrder() {
        XCTAssertEqual(EditorTheme.all.map(\.id),
                       ["classic", "daybreak", "candy", "fairy", "peach", "prism",
                        "arcade", "lava", "cosmos", "lagoon", "dusk"])
        XCTAssertEqual(EditorTheme.all.map(\.name),
                       ["Classic", "Daybreak", "Candy", "Fairy", "Peach", "Prism",
                        "Arcade", "Lava", "Cosmos", "Lagoon", "Dusk"])
    }

    func testIDsAreUnique() {
        let ids = EditorTheme.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testEveryThemeHasFourChannelColours() {
        for theme in EditorTheme.all {
            XCTAssertEqual(theme.channels.count, ChannelKind.allCases.count, theme.id)
        }
    }

    /// Classic keeps the exact components the app shipped with, so nothing
    /// shifts for people who never open the menu.
    func testClassicIsTodaysColours() {
        let classic = EditorTheme.classic
        XCTAssertEqual(classic.background, ThemeRGB(0.05, 0.05, 0.09))
        XCTAssertEqual(classic.panel, ThemeRGB(0.10, 0.10, 0.16))
        XCTAssertEqual(classic.panelHigh, ThemeRGB(0.15, 0.15, 0.23))
        XCTAssertEqual(classic.grid, ThemeRGB(0.20, 0.20, 0.30))
        XCTAssertEqual(classic.channels, [
            ThemeRGB(1.00, 0.35, 0.45),
            ThemeRGB(1.00, 0.78, 0.25),
            ThemeRGB(0.30, 0.85, 1.00),
            ThemeRGB(0.70, 0.55, 1.00),
        ])
        XCTAssertEqual(classic.background.color, Color(red: 0.05, green: 0.05, blue: 0.09))
        XCTAssertEqual(classic.channels[0].color, Color(red: 1.00, green: 0.35, blue: 0.45))
        XCTAssertEqual(EditorTheme.all.first, classic)
    }

    /// Spot-checks the hex table against the spec, one theme in full.
    func testLavaMatchesTheSpecHex() throws {
        let lava = try XCTUnwrap(EditorTheme.all.first { $0.id == "lava" })
        // Red, orange and gold rather than three near-identical oranges (12-09).
        XCTAssertEqual(lava.channels, [ThemeRGB(hex: 0x8682CE), ThemeRGB(hex: 0xEE5A3C),
                                       ThemeRGB(hex: 0xFFA040), ThemeRGB(hex: 0xFFE38F)])
        XCTAssertEqual(lava.background, ThemeRGB(hex: 0x110D0C))
        XCTAssertEqual(lava.panel, ThemeRGB(hex: 0x1C1715))
        XCTAssertEqual(lava.panelHigh, ThemeRGB(hex: 0x28231F))
        XCTAssertEqual(lava.grid, ThemeRGB(hex: 0x39322D))
        XCTAssertEqual(ThemeRGB(hex: 0x8682CE), ThemeRGB(134 / 255.0, 130 / 255.0, 206 / 255.0))
    }

    /// No theme sits on the indigo base every theme once shared: a dark
    /// purple reads as a stock look, so each base takes its theme's subject
    /// (basalt for Lava, slate for Candy) and Classic keeps its blue-grey (12-09).
    func testNoThemeBaseIsPurple() {
        for theme in EditorTheme.all where theme.id != "classic" {
            for (name, rgb) in [("background", theme.background), ("panel", theme.panel),
                                ("panelHigh", theme.panelHigh), ("grid", theme.grid)] {
                // Indigo to purple: blue well above green, and red level
                // with green or above it. Navy and slate keep green over red.
                let purple = rgb.b > rgb.g + 0.04 && rgb.r >= rgb.g
                XCTAssertFalse(purple, "\(theme.id) \(name) is purple")
            }
        }
    }

    /// Pulse 1 is mint so Candy no longer has two pinks (12-09).
    func testCandyHasOnePink() throws {
        let candy = try XCTUnwrap(EditorTheme.all.first { $0.id == "candy" })
        XCTAssertEqual(candy.channels, [ThemeRGB(hex: 0x7FDCC0), ThemeRGB(hex: 0xF6B86F),
                                        ThemeRGB(hex: 0xEA587F), ThemeRGB(hex: 0x957EF3)])
    }

    // MARK: Contrast

    func testEveryChannelColourHasFourToOneContrastOnItsBackground() {
        for theme in EditorTheme.all {
            for (index, channel) in theme.channels.enumerated() {
                let ratio = ThemeRGB.contrast(channel, theme.background)
                XCTAssertGreaterThanOrEqual(ratio, 4.0, "\(theme.id) channel \(index): \(ratio)")
            }
        }
    }

    /// The grid writes note names in Theme.onLight at 85% over the channel
    /// colour (GridView, VideoFrameRenderer), so each fill has to carry it.
    func testNoteNamesHaveFourAndAHalfToOneContrastOnEveryChannelColour() {
        let ink = ThemeRGB(0.06, 0.06, 0.10)
        for theme in EditorTheme.all {
            for (index, fill) in theme.channels.enumerated() {
                let text = ThemeRGB(ink.r * 0.85 + fill.r * 0.15,
                                    ink.g * 0.85 + fill.g * 0.15,
                                    ink.b * 0.85 + fill.b * 0.15)
                let ratio = ThemeRGB.contrast(text, fill)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(theme.id) channel \(index): \(ratio)")
            }
        }
    }

    func testContrastFormulaMatchesWCAG() {
        XCTAssertEqual(ThemeRGB.contrast(ThemeRGB(1, 1, 1), ThemeRGB(0, 0, 0)), 21, accuracy: 0.001)
        XCTAssertEqual(ThemeRGB.contrast(ThemeRGB(0, 0, 0), ThemeRGB(0, 0, 0)), 1, accuracy: 0.001)
    }

    // MARK: Persistence

    private func freshDefaults() -> UserDefaults {
        let name = "EditorThemeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testMissingStoredThemeIsClassic() {
        XCTAssertEqual(ThemeStore.load(from: freshDefaults()), .classic)
    }

    func testUnknownStoredThemeIsClassic() {
        let defaults = freshDefaults()
        defaults.set("neon-nonsense", forKey: ThemeStore.key)
        XCTAssertEqual(ThemeStore.load(from: defaults), .classic)
    }

    func testStoredThemeRoundTrips() {
        let defaults = freshDefaults()
        for theme in EditorTheme.all {
            ThemeStore.save(theme, to: defaults)
            XCTAssertEqual(ThemeStore.load(from: defaults), theme)
        }
    }

    func testSelectionPersistsAcrossLaunches() throws {
        let defaults = freshDefaults()
        let first = ThemeSelection(defaults: defaults)
        XCTAssertEqual(first.theme, .classic)
        let cosmos = try XCTUnwrap(EditorTheme.all.first { $0.id == "cosmos" })
        first.select(cosmos)
        XCTAssertEqual(first.theme, cosmos)
        XCTAssertEqual(ThemeSelection(defaults: defaults).theme, cosmos)
    }

    // MARK: Video export

    func testRendererPaletteComesFromTheTheme() throws {
        let lava = try XCTUnwrap(EditorTheme.all.first { $0.id == "lava" })
        let palette = Palette(lava)
        XCTAssertEqual(palette.background, RGBA(lava.background.color))
        XCTAssertEqual(palette.panel, RGBA(lava.panel.color))
        XCTAssertEqual(palette.panelHigh, RGBA(lava.panelHigh.color))
        XCTAssertEqual(palette.grid, RGBA(lava.grid.color))
        for kind in ChannelKind.allCases {
            XCTAssertEqual(palette.channel(kind), RGBA(lava.channels[kind.rawValue].color))
        }
        // Never themed.
        XCTAssertEqual(palette.text, RGBA(Theme.text))
        XCTAssertEqual(palette.dim, RGBA(Theme.dim))
    }

    /// The top-left pixel of a Grid frame is bare background.
    private func cornerPixel(theme: EditorTheme) -> (r: UInt8, g: UInt8, b: UInt8) {
        var song = TestSongs.empty(name: "Corner", tempo: 240, length: 8)
        song.patterns[0].rows[0][0] = 60
        var options = ExportOptions()
        options.format = .video
        options.videoStyle = .grid
        let timeline = VideoTimeline(song: song, options: options)
        let renderer = VideoFrameRenderer(song: song, options: options, timeline: timeline, theme: theme)
        let width = Int(VideoLayout.size.width), height = Int(VideoLayout.size.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: Palette.colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                              | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            renderer.draw(frame: 0, in: context)
        }
        // BGRA in memory.
        return (bytes[2], bytes[1], bytes[0])
    }

    func testExportedFrameUsesTheChosenThemesBackground() throws {
        let lava = try XCTUnwrap(EditorTheme.all.first { $0.id == "lava" })
        let pixel = cornerPixel(theme: lava)
        XCTAssertEqual(Int(pixel.r), 0x11, accuracy: 1)
        XCTAssertEqual(Int(pixel.g), 0x0D, accuracy: 1)
        XCTAssertEqual(Int(pixel.b), 0x0C, accuracy: 1)

        let classic = cornerPixel(theme: .classic)
        XCTAssertNotEqual(classic.b, pixel.b, "Classic and Lava drew the same background")
    }

    func testExportRequestCarriesTheThemeItWasMadeWith() throws {
        let dusk = try XCTUnwrap(EditorTheme.all.first { $0.id == "dusk" })
        var request = ExportRequest(song: TestSongs.empty(name: "x", tempo: 120, length: 8))
        request.theme = dusk
        XCTAssertEqual(request.theme, dusk)
    }
}
