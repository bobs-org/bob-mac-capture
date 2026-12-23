import CaptureCore
import SwiftUI

/// The one red row above the idle agenda while sync needs an answer. A click
/// anywhere on it opens Obsidian's Conflict Card, as the key does. It is drawn
/// hollow while the last check failed, because it may be old.
@available(macOS 26.0, *)
struct CaptureConflictBandView: View {
    let alarm: ConflictAlarm
    var onReview: () -> Void = {}
    var onOpenRunbook: () -> Void = {}
    @Environment(\.colorScheme) private var colorScheme
    @State private var hovered = false

    private static let shape = RoundedRectangle(cornerRadius: 6)

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onReview) {
                HStack(spacing: 8) {
                    Image(systemName: icon)
                        .accessibilityHidden(true)
                    // The middle gives way first, so the note's name stays visible.
                    Text(verbatim: alarm.headline)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    HStack(spacing: 6) {
                        Text("Review")
                        // On solid red the light keycap would be white on pink.
                        CaptureKeycap(keys: ConflictAlarm.reviewKeys)
                            .environment(\.colorScheme, alarm.isStale ? colorScheme : .dark)
                        Text("or run \(ConflictAlarm.command)")
                            .font(.caption)
                    }
                    .fixedSize()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .accessibilityLabel(Text(verbatim: alarm.headline))
            .accessibilityHint(
                "Opens the conflict in Obsidian. Shift-Command-C does the same. "
                    + "Without the plugin, run \(ConflictAlarm.command) in a terminal."
            )
            if alarm.runbook != nil {
                Button("Runbook", action: onOpenRunbook)
                    .buttonStyle(.plain)
                    .focusable(false)
                    .underline()
                    .fixedSize()
                    .accessibilityLabel("Open the sync runbook in the browser")
            }
        }
        .font(.callout)
        .foregroundStyle(ink)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(fill, in: Self.shape)
        .overlay {
            if alarm.isStale {
                Self.shape.strokeBorder(ink, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            } else if hovered {
                Self.shape.strokeBorder(.white.opacity(0.6), lineWidth: 1)
            }
        }
        .onHover { hovered = $0 }
        .help(Text(verbatim: alarm.detail))
    }

    private var icon: String {
        switch alarm.kind {
        case .open:
            return "exclamationmark.triangle.fill"
        case .stopped:
            return "exclamationmark.octagon.fill"
        case .unknown:
            return "questionmark.circle.fill"
        }
    }

    private var fill: Color {
        let red = Color(conflictHex: ConflictTone.fillHex)
        return alarm.isStale ? red.opacity(0.12) : red
    }

    private var ink: Color {
        guard alarm.isStale else {
            return .white
        }
        return Color(
            conflictHex: colorScheme == .dark
                ? ConflictTone.darkInkHex : ConflictTone.lightInkHex)
    }
}

extension Color {
    fileprivate init(conflictHex hex: String) {
        self.init(nsColor: NSColor(conflictHex: hex))
    }
}

extension NSColor {
    /// One of `ConflictTone`'s `#rrggbb` reds, in sRGB.
    convenience init(conflictHex hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0xff0000
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xff) / 255,
            green: CGFloat((value >> 8) & 0xff) / 255,
            blue: CGFloat(value & 0xff) / 255,
            alpha: 1
        )
    }
}
