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

    private let trackY: CGFloat = 4

    var body: some View {
        GeometryReader { geometry in
            if let plan = layout(width: geometry.size.width) {
                Canvas { context, size in
                    draw(plan, in: &context, size: size)
                }
                // A Canvas redraw cannot interpolate the path's position or size.
                if let ghost = plan.ghost {
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(
                            PomodoroHomeColor.color(for: input.hue?.hue, scheme: colorScheme),
                            style: StrokeStyle(
                                lineWidth: colorContrast == .increased ? 2 : 1.5,
                                dash: ghost.isOffClock ? [4, 2] : []
                            )
                        )
                        .frame(width: ghost.width, height: CaptureTookRibbonLayout.trackHeight)
                        .offset(x: ghost.x, y: trackY)
                        .animation(ghostAnimation, value: ghost)
                }
            }
        }
        .frame(height: CGFloat(CaptureTookRibbonLayout.trackHeight + 16))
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

    private func draw(
        _ layout: CaptureTookRibbonLayout, in context: inout GraphicsContext, size: CGSize
    ) {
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

        for bead in layout.beads {
            let rect = CGRect(
                x: bead.x, y: Double(trackY + 1), width: bead.width, height: Double(trackHeight - 2)
            )
            let color = PomodoroHomeColor.color(for: bead.hue, scheme: colorScheme).opacity(0.35)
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
