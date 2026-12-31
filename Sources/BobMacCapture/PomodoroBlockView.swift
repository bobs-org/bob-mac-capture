import CaptureCore
import SwiftUI

private func pomodoroStatusTint(
    isRemoved: Bool,
    status: CapturePomodoroBlockStatus
) -> Color {
    if isRemoved {
        return .red
    }
    switch status {
    case .running:
        return CaptureEditorPalette.color(for: .pomodoroStart)
    case .completed:
        return .green
    case .queued, .other:
        return .secondary
    }
}

/// One batch-level Pomodoro block in the preview pane: a status caption row
/// above the shared diff card. Every line is exactly what Bob will write —
/// tinting never adds, drops, or reorders characters — and rows wrap instead
/// of truncating. No animation; the pane updates on every keystroke.
struct PomodoroBlockView: View {
    let presentation: CapturePomodoroBlockPresentation

    init(
        block: CapturePomodoroBlock,
        dryRun: Bool,
        keepMovingRows: [TaskCompleteUnblocked] = [],
        now: Date? = nil
    ) {
        presentation = CapturePomodoroBlockPresentation(
            block: block,
            dryRun: dryRun,
            keepMovingRows: keepMovingRows,
            now: now
        )
    }

    private var statusTint: Color {
        pomodoroStatusTint(isRemoved: presentation.isRemoved, status: presentation.status)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            captionRow
            BlockDiffCard(
                railTint: statusTint,
                rows: presentation.rows,
                headlineEmphasis: false
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(presentation.accessibilitySummary)
    }

    private var captionRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: presentation.statusSymbolName)
                .foregroundStyle(statusTint)
                .accessibilityHidden(true)
            Text(presentation.captionText)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            // A created block carries the start card's pink New/Created
            // capsule so the fresh entry reads at a glance.
            if let badge = presentation.badgeText {
                Text(badge)
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .foregroundStyle(.pink)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.pink.opacity(0.15), in: Capsule())
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Placeholder card for a mixed-batch Pomodoro block whose cumulative diff
/// touches both another item and an unresolved Took close. Defers final line
/// rendering until the user answers Took without parsing Markdown.
struct DeferredTookPomodoroBlockView: View {
    let presentation: CaptureTookDeferredBlockPresentation

    @Environment(\.colorSchemeContrast) private var contrast

    init(block: CapturePomodoroBlock) {
        presentation = CaptureTookDeferredBlockPresentation(block: block)
    }

    private var statusTint: Color {
        pomodoroStatusTint(isRemoved: presentation.isRemoved, status: presentation.status)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: presentation.statusSymbolName)
                    .foregroundStyle(statusTint)
                    .accessibilityHidden(true)
                Text(presentation.captionText)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                Text(presentation.badgeText)
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.secondary.opacity(0.14), in: Capsule())
                    .accessibilityHidden(true)
            }
            HStack(spacing: 0) {
                statusTint
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 3) {
                    Text(presentation.headlineText)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                    Text(presentation.explanationText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 8)
                Spacer(minLength: 0)
            }
            .background(.quinary)
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        BlockDiffCard.hairlineColor(contrast: contrast),
                        lineWidth: 0.5
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(presentation.accessibilitySummary)
    }
}
