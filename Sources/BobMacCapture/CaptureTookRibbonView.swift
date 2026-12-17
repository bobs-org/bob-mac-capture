import CaptureCore
import SwiftUI

/// Reusable Took ribbon: muted neighbours, selected gap, and a moving outlined
/// ghost. Solid for Worked, dashed for off-clock. Preview and the card share it.
@available(macOS 26.0, *)
struct CaptureTookRibbonView: View {
    let input: CaptureTookRibbonInput
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
        .frame(height: CGFloat(CaptureTookRibbonLayout.trackHeight + 16))
        .animation(ghostAnimation, value: input.window)
        .transaction { transaction in
            if reduceMotion {
                transaction.disablesAnimations = true
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(layout(width: 240)?.accessibilityLabel ?? "Took ribbon")
    }

    private var ghostAnimation: Animation? {
        CaptureTookRibbonMotion.animation(reduceMotion: reduceMotion)
            ? .easeInOut(duration: CaptureTookRibbonMotion.ghostDuration)
            : nil
    }

    private func layout(width: Double) -> CaptureTookRibbonLayout? {
        CaptureTookRibbonLayout.plan(input: input, width: width)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height > 0,
            let layout = layout(width: Double(size.width))
        else {
            return
        }
        let trackY: CGFloat = 4
        let trackHeight = CGFloat(CaptureTookRibbonLayout.trackHeight)
        let track = CGRect(x: 0, y: trackY, width: size.width, height: trackHeight)
        let trackPath = Path(roundedRect: track, cornerRadius: 3.5)
        let baseOpacity = colorScheme == .dark ? 0.12 : 0.07
        context.fill(trackPath, with: .color(Color.primary.opacity(baseOpacity)))

        if let gap = layout.gap {
            let rect = CGRect(
                x: gap.x, y: Double(trackY), width: gap.width, height: Double(trackHeight))
            context.fill(
                Path(roundedRect: rect, cornerRadius: 2),
                with: .color(Color.primary.opacity(0.05))
            )
        }

        let hue = PomodoroHomeColor.color(for: input.hue?.hue, scheme: colorScheme)
        for bead in layout.beads {
            let rect = CGRect(
                x: bead.x, y: Double(trackY + 1), width: bead.width, height: Double(trackHeight - 2)
            )
            let color = hue.opacity(0.35)
            if bead.isOffClock {
                context.fill(Path(rect), with: .color(color.opacity(0.45)))
                context.stroke(
                    Path(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 2),
                    with: .color(color.opacity(0.9)),
                    style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                )
            } else {
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
            }
        }

        if let ghost = layout.ghost {
            let rect = CGRect(
                x: ghost.x, y: Double(trackY), width: ghost.width, height: Double(trackHeight))
            let stroke = hue.opacity(colorContrast == .increased ? 1 : 0.95)
            let style = StrokeStyle(
                lineWidth: 1.5,
                dash: ghost.isOffClock ? [4, 2] : []
            )
            context.stroke(
                Path(roundedRect: rect, cornerRadius: 3),
                with: .color(stroke),
                style: style
            )
        }

        if let start = layout.startLabel {
            let text = Text(start).font(.caption2.monospacedDigit()).foregroundColor(.secondary)
            context.draw(
                context.resolve(text),
                at: CGPoint(x: 0, y: trackY + trackHeight + 2),
                anchor: .topLeading
            )
        }
        if let end = layout.endLabel {
            let text = Text(end).font(.caption2.monospacedDigit()).foregroundColor(.secondary)
            context.draw(
                context.resolve(text),
                at: CGPoint(x: size.width, y: trackY + trackHeight + 2),
                anchor: .topTrailing
            )
        }
    }
}
