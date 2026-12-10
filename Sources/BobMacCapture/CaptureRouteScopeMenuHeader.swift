import CaptureCore
import SwiftUI

/// Header and empty state of a Bob-scoped `@<digit>` route menu, drawn in
/// the inline completion list from Bob's `route_scope`: the label as the
/// title, the description as a quiet subtitle, and a one-line digit legend
/// with the typed digit emphasized. With zero rows it keeps the list frame
/// open with the empty state and, when Bob names one, the broader digit.
/// An older Bob sends only the label, so only the title shows. Typography,
/// insets, and hierarchical styles match the list's other section headers.
@available(macOS 26.0, *)
struct CaptureRouteScopeMenuHeader: View {
    let scope: CaptureRouteScopeMenuPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            VStack(alignment: .leading, spacing: 1) {
                Text(scope.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                if let description = scope.description {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let legendLabel = scope.legendAccessibilityLabel {
                Text(legendLine)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .truncationMode(.tail)
                    .accessibilityLabel(legendLabel)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        if let empty = scope.emptyStateText {
            VStack(alignment: .leading, spacing: 2) {
                Text(empty)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let hint = scope.broaderHint {
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                [empty, scope.broaderHint].compactMap { $0 }.joined(separator: ", "))
        }
    }

    /// `1 Albums · … · 4 Leaf projects · …` with the typed digit's entry in
    /// the primary style and semibold, the rest secondary.
    private var legendLine: AttributedString {
        var line = AttributedString()
        for (index, item) in scope.legend.enumerated() {
            if index > 0 {
                var separator = AttributedString(CaptureRouteScopeMenuPresentation.legendSeparator)
                separator.foregroundColor = .secondary
                line.append(separator)
            }
            var entry = AttributedString(item.text)
            if item.isActive {
                entry.foregroundColor = .primary
                entry.font = .caption2.weight(.semibold)
            } else {
                entry.foregroundColor = .secondary
            }
            line.append(entry)
        }
        return line
    }
}
