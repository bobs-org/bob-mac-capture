import CaptureCore
import SwiftUI

/// Asks before a capture puts `#agent` on a task that still has TODOs. It
/// presents one Bob-reported `agent_todo` refusal: every string and row is
/// bob's, and `Y` resubmits once with `--agent-todos <digest>`.
@available(macOS 26.0, *)
struct CaptureAgentTodoCard: View {
    let report: CaptureAgentTodoReport
    let message: String?
    let onConfirm: () -> Void
    let onCancel: () -> Void

    private var content: CaptureAgentTodoPresentation {
        CaptureAgentTodoPresentation(report: report)
    }

    var body: some View {
        let content = content
        VStack(spacing: 0) {
            header
                .frame(minHeight: 48)
                .padding(.horizontal, 12)
                .padding(.top, 10)
            Divider()
                .padding(.top, 8)
            rows(content)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            Text(verbatim: report.consequence)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
            footer(content)
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
        }
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: CapturePanelLayout.pickerCornerRadius))
        .capturePanelWellHairline(
            cornerRadius: CapturePanelLayout.pickerCornerRadius, inset: true
        )
        .shadow(radius: 18, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("TODO card, \(report.title), \(report.subtitle)")
        .focusable()
        .focusEffectDisabled()
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 30, height: 30)
                .background(Color.orange.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: report.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: report.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .layoutPriority(1)
            Spacer(minLength: 6)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(report.title). \(report.subtitle)")
    }

    private func rows(_ content: CaptureAgentTodoPresentation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(content.rows.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 2) {
                    if let title = row.title {
                        Text(verbatim: title)
                            .font(.callout)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if let locator = row.locator {
                        Text(verbatim: locator)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    ForEach(Array(row.excerpts.enumerated()), id: \.offset) { _, excerpt in
                        Text(verbatim: excerpt)
                            .font(.callout)
                            .lineLimit(2)
                            .truncationMode(.tail)
                    }
                    if let more = row.more {
                        Text(verbatim: more)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 8)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color.orange.opacity(0.45))
                        .frame(width: 2)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(row.accessibilityLabel)
            }
            if let moreTasks = content.moreTasks {
                Text(verbatim: moreTasks)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func footer(_ content: CaptureAgentTodoPresentation) -> some View {
        VStack(spacing: 6) {
            Text(verbatim: message ?? "Y \(content.confirmLabel.lowercased()) · esc keep the draft")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HStack(spacing: 8) {
                Button(content.keepLabel, action: onCancel)
                    .buttonStyle(CapturePullInActionButtonStyle(prominent: false))
                    .accessibilityLabel("\(content.keepLabel), keeps the draft")
                Spacer(minLength: 4)
                Button(action: onConfirm) {
                    HStack(spacing: 4) {
                        Text(verbatim: content.confirmLabel)
                        Text("Y").opacity(0.7)
                    }
                }
                .buttonStyle(CapturePullInActionButtonStyle(prominent: true))
                .accessibilityLabel("\(content.confirmLabel), press Y to confirm")
            }
        }
        .frame(minHeight: 30)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Y confirms, Escape keeps the draft")
    }
}

/// The quiet live-preview row shown when a dry run would ask about TODOs.
@available(macOS 26.0, *)
struct CaptureAgentTodoBanner: View {
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(verbatim: title)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
            Spacer(minLength: 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }
}
