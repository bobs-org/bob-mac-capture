import CaptureCore
import SwiftUI

/// Read-only card for a resolved `@route+id` target's existing Zone 3 sase
/// block, shown above the task blocks of a single-target preview. The text
/// is exactly what Bob reported: highlighting only tints, and rows wrap
/// instead of truncating. A present block carries the quiet preload hint;
/// an invalid block shows Bob's diagnostics and offers no preload.
@available(macOS 26.0, *)
struct SaseExistingBlockView: View {
    let presentation: SaseExistingBlockPresentation
    let machineHue: PomodoroHomeHue?
    let hint: String?
    let project: String?
    @ObservedObject var store: SaseLspStore

    private var blockText: String {
        presentation.lines.joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            captionRow
            if presentation.isPresent {
                // A block that only names a machine has no recipe to show.
                if !presentation.lines.isEmpty {
                    blockCard
                }
            } else {
                diagnosticsCard
            }
            if let hint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Preload hint: \(hint)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
        .onAppear {
            store.syncPreview(text: blockText, project: project)
        }
        .onChange(of: blockText) { _, _ in
            store.syncPreview(text: blockText, project: project)
        }
        .onDisappear {
            store.clearPreview()
        }
    }

    private var captionRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "square.stack.3d.up")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(presentation.captionText)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            if let machine = presentation.machine {
                Text("\u{00B7}")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                SaseMachineLabel(name: machine, hue: machineHue)
                    .font(.caption.weight(.semibold))
            }
        }
    }

    /// The settled recipe: highlighted spans while the preview document is
    /// warm, neutral monospace otherwise. Last-good spans hold through
    /// edits; a new text resets to monospace until fresh tokens arrive.
    private var blockCard: some View {
        Group {
            if store.previewHighlightText == blockText, !store.previewSpans.isEmpty {
                Text(highlightedText())
            } else {
                Text(blockText)
            }
        }
        .font(.system(.callout, design: .monospaced))
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(.quinary)
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(.separator.opacity(0.5), lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func highlightedText() -> AttributedString {
        var result = AttributedString(blockText)
        for (range, token) in store.previewSpans {
            guard let source = Range(range, in: blockText),
                let target = Range(source, in: result)
            else { continue }
            result[target].foregroundColor = CaptureEditorPalette.saseColor(
                for: token, palette: store.palette)
        }
        return result
    }

    private var diagnosticsCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(presentation.diagnostics.enumerated()), id: \.offset) { _, diagnostic in
                Text(diagnostic.message)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel(
            "Invalid sase block: "
                + presentation.diagnostics.map(\.message).joined(separator: "; "))
    }

    private var accessibilitySummary: String {
        if presentation.isPresent {
            var summary = presentation.spokenCaption
            if !blockText.isEmpty {
                summary += ": \(blockText)"
            }
            if let hint {
                summary += ". \(hint)"
            }
            return summary
        }
        return "\(presentation.spokenCaption), invalid: "
            + presentation.diagnostics.map(\.message).joined(separator: "; ")
    }
}
