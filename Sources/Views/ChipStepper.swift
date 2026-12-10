import SwiftUI

/// −/value/+ control. The value is tappable when `onTapValue` is supplied.
///
/// Draws no background of its own so it can sit inside a shared `chipTray`
/// alongside other controls; standalone uses apply `.chipTray()` themselves.
struct ChipStepper: View {
    let label: String
    let value: Int
    let range: ClosedRange<Int>
    let onChange: (Int) -> Void
    var onTapValue: (() -> Void)?
    /// Hover tooltips for the ends and the tappable value (Mac only).
    var help: Help?

    struct Help {
        var decrease: ControlHelp.Control
        var increase: ControlHelp.Control
        var value: ControlHelp.Control? = nil
    }
    @Environment(\.chipLayout) private var layout
    // See TransportBar's `trayHeight`: the ratio scales for Dynamic Type,
    // the layout supplies the phone/pad base.
    @ScaledMetric(relativeTo: .body) private var trayHeightScale: CGFloat = 1
    @ScaledMetric(relativeTo: .body) private var buttonWidthScale: CGFloat = 1
    private var trayHeight: CGFloat { layout.trayHeight * trayHeightScale }
    private var buttonWidth: CGFloat { layout.stepperEndWidth * buttonWidthScale }

    /// The readout is read as one element, which drops the Button's own
    /// trait; a tappable one (BPM, "Double tap to edit") puts it back so
    /// VoiceOver announces a button.
    static func readoutTraits(tappable: Bool) -> AccessibilityTraits {
        tappable ? .isButton : []
    }

    var canDecrease: Bool { value > range.lowerBound }
    var canIncrease: Bool { value < range.upperBound }

    var body: some View {
        HStack(spacing: 0) {
            Button { onChange(-1) } label: {
                Image(systemName: "minus").chipFont(13)
                    .frame(width: buttonWidth, height: trayHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(canDecrease ? Theme.text : Theme.dim.opacity(0.4))
            .hoverEffect(.highlight)
            // A grayed-out end shouldn't glow as if it still had somewhere to go.
            .hoverEffectDisabled(!canDecrease)
            .accessibilityLabel("Decrease \(label)")
            .accessibilityValue("Current value \(value)")
            .disabled(!canDecrease)
            .chipHelp(help.map { ControlHelp.text($0.decrease) } ?? "")

            Group {
                if let onTapValue {
                    Button(action: onTapValue) { readout }
                        .buttonStyle(.plain)
                        .hoverEffect(.highlight)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(label)
                        .accessibilityValue("\(value)")
                        .accessibilityHint("Double tap to edit")
                        .accessibilityAddTraits(Self.readoutTraits(tappable: true))
                        .chipHelp(help?.value.map { ControlHelp.text($0) } ?? "")
                } else {
                    readout
                        .allowsHitTesting(false)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(label)
                        .accessibilityValue("\(value)")
                }
            }

            Button { onChange(1) } label: {
                Image(systemName: "plus").chipFont(13)
                    .frame(width: buttonWidth, height: trayHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(canIncrease ? Theme.text : Theme.dim.opacity(0.4))
            .hoverEffect(.highlight)
            .hoverEffectDisabled(!canIncrease)
            .accessibilityLabel("Increase \(label)")
            .accessibilityValue("Current value \(value)")
            .disabled(!canIncrease)
            .chipHelp(help.map { ControlHelp.text($0.increase) } ?? "")
        }
    }

    private var readout: some View {
        VStack(spacing: 0) {
            // The number is what the user actually needs to verify (tempo,
            // step count); it must never be the part that truncates. Under
            // width pressure the label below gives way instead, matching the
            // titleBar's TextField/button tradeoff.
            Text("\(value)")
                .chipFont(15, weight: .bold)
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .fixedSize()
                .layoutPriority(1)
            Text(label)
                .chipFont(8)
                .foregroundStyle(Theme.dim)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(minWidth: ChipLayout.stepperReadoutMinWidth)
        .frame(height: trayHeight)
        .contentShape(Rectangle())
    }
}
