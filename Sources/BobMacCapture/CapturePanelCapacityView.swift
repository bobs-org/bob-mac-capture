import AppKit
import CaptureCore
import SwiftUI

/// The fleet's used capacity: a badge that fills from the left by the share in use, and
/// at most one note before it.
@available(macOS 26.0, *)
struct CapturePanelCapacityView: View {
    let load: MachineFleetLoad
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        HStack(alignment: .center, spacing: CapturePanelLayout.titleNoteSpacing) {
            if let note = Self.fittingNote(load) {
                Text(note)
                    .font(.system(size: CapturePanelLayout.titleNoteFontSize, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(contrast == .increased ? 1 : 0.75))
                    .contentTransition(.numericText())
            }
            if let gauge = load.ink.gauge(dark: colorScheme == .dark), let share = load.share {
                knownBadge(gauge, share: share)
            } else {
                unknownBadge
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(load.spoken)
        .accessibilityIdentifier("capture-panel-capacity")
    }

    /// The same text twice: on the track, and over it on the fill, which is cut off at
    /// the share in use. A digit on that edge changes color partway through.
    private func knownBadge(_ gauge: MachineCapacityInk.Gauge, share: Double) -> some View {
        badgeText(color: Self.color(gauge.onTrack))
            .background(Self.color(gauge.fill).opacity(gauge.trackOpacity))
            .overlay {
                badgeText(color: Self.color(gauge.onFill))
                    .background(Self.color(gauge.fill))
                    .mask(alignment: .leading) {
                        GeometryReader { geo in
                            Rectangle()
                                .frame(width: fillWidth(share, of: geo.size.width))
                        }
                    }
            }
            .clipShape(Capsule())
            .overlay {
                if contrast == .increased {
                    Capsule().strokeBorder(
                        load.ink == .exhausted
                            ? Self.color(gauge.onFill) : Self.color(gauge.onTrack).opacity(0.6),
                        lineWidth: 1)
                }
            }
            // An inactive panel fades the badge as a whole. Otherwise the covered text
            // would show through the fill.
            .compositingGroup()
    }

    private var unknownBadge: some View {
        badgeText(color: .secondary, labelOpacity: 1)
            .overlay {
                Capsule().strokeBorder(
                    .secondary, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
    }

    private func badgeText(
        color: Color, labelOpacity: Double = MachineCapacityInk.Gauge.labelOpacity
    ) -> some View {
        let font = Font.system(size: CapturePanelLayout.titleGaugeFontSize).monospacedDigit()
        return HStack(alignment: .center, spacing: CapturePanelLayout.titleGaugeSpacing) {
            Text("CAP")
                .font(.system(size: CapturePanelLayout.titleGaugeLabelFontSize, weight: .bold))
                .tracking(CapturePanelLayout.titleGaugeLabelTracking)
                .opacity(labelOpacity)
            Text(load.fraction)
                .font(font.weight(.semibold))
                .contentTransition(.numericText())
            if let percentage = load.percentage {
                Text(percentage)
                    .font(font.weight(.medium))
                    .contentTransition(.numericText())
            }
        }
        .foregroundStyle(color)
        .padding(.horizontal, CapturePanelLayout.titleGaugePadding)
        .frame(height: CapturePanelLayout.titleGaugeHeight)
    }

    /// Ends on a whole pixel, which keeps the edge sharp.
    private func fillWidth(_ share: Double, of width: CGFloat) -> CGFloat {
        (width * share * displayScale).rounded() / displayScale
    }

    private static func color(_ hex: String) -> Color {
        Color(nsColor: NSColor(srgbHex: hex))
    }

    /// The load's note, without the machine's name when that name is too wide.
    static func fittingNote(_ load: MachineFleetLoad) -> String? {
        guard let note = load.note else {
            return nil
        }
        let font = NSFont.systemFont(
            ofSize: CapturePanelLayout.titleNoteFontSize, weight: .semibold)
        let width = (note as NSString).size(withAttributes: [.font: font]).width
        return width <= CapturePanelLayout.titleNoteMaximumWidth ? note : load.compactNote
    }
}
