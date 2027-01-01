import CaptureCore
import SwiftUI

/// `● apollo` in Bob's machine hue. The MACHINE menu, the preview line, and
/// the stored-recipe caption share it so one machine always looks the same.
/// The dot stays neutral until Bob has sent the machine's hue.
@available(macOS 26.0, *)
struct SaseMachineLabel: View {
    let name: String
    let hue: PomodoroHomeHue?
    var matchRange: Range<Int>? = nil
    var acceleratorRange: Range<Int>? = nil

    var body: some View {
        let ink = CaptureEditorPalette.taskTagColor(hue: hue)
        HStack(spacing: 5) {
            Circle()
                .fill(ink)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            emphasizedCompletionName(
                name, matchRange: matchRange, acceleratorRange: acceleratorRange
            )
            .foregroundStyle(ink)
            .lineLimit(1)
        }
    }
}

/// `runs on ● apollo` or `stays on ● apollo` under a previewed item, then
/// Bob's words when `%sase:auto` let it pick: `· auto · 40% free`.
@available(macOS 26.0, *)
struct SaseMachinePreviewLineView: View {
    let line: SaseMachinePreviewLine

    var body: some View {
        HStack(spacing: 5) {
            Text(line.verb.rawValue)
                .foregroundStyle(.secondary)
            SaseMachineLabel(name: line.machine, hue: line.hue)
                .fontWeight(.semibold)
            if let pick = line.pickSummary {
                Text("· \(pick)")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .font(.caption)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.accessibilityLabel)
    }
}
