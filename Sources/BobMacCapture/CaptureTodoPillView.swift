import AppKit
import CaptureCore
import SwiftUI

/// SwiftUI colors for `TodoMarkTone`.
@available(macOS 26.0, *)
enum TodoMarkPalette {
    static let background = Color(pomodoroHomeHex: TodoMarkTone.backgroundHex) ?? .yellow
    static let ink = Color(pomodoroHomeHex: TodoMarkTone.inkHex) ?? .primary
    /// The warm ink after a header, resolved in the current appearance.
    static let body = Color(
        nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = dark ? TodoMarkTone.darkBodyHex : TodoMarkTone.lightBodyHex
            return NSColor(pomodoroHomeHex: hex) ?? .labelColor
        })
}

/// Obsidian's count pill behind a task's title: `TODO 2`, or `⚠ TODO 2` with
/// a ring on an open `#agent` task. It keeps its full width, so a long title
/// wraps or truncates first. The ring is an overlay and adds no height.
@available(macOS 26.0, *)
struct CaptureTodoPillView: View {
    let pill: CaptureTodoPill
    /// Space before the pill, on top of its row's own spacing.
    var gap: CGFloat = 6

    var body: some View {
        Text(pill.text)
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(TodoMarkPalette.ink)
            .padding(.horizontal, 5)
            .background(TodoMarkPalette.background, in: Capsule())
            .overlay {
                if pill.armed {
                    Capsule()
                        .stroke(.orange, lineWidth: 1.5)
                        .padding(-2)
                }
            }
            .padding(.leading, gap + (pill.armed ? 3 : 0))
            .padding(.trailing, pill.armed ? 3 : 0)
            .fixedSize()
            .layoutPriority(1)
            .accessibilityHidden(true)
    }
}
