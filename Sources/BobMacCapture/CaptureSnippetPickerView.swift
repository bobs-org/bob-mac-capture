import AppKit
import CaptureCore
import SwiftUI

extension CapturePanelLayout {
    static let snippetPickerFilterBarHeight: CGFloat = 42
    static let snippetPickerRowContentMinimumHeight: CGFloat = 44
    static let snippetPickerRowVerticalPadding: CGFloat = 6
    static let snippetPickerRowHorizontalPadding: CGFloat = 8
    static let snippetPickerRowHeight =
        snippetPickerRowContentMinimumHeight + snippetPickerRowVerticalPadding * 2
    static let snippetPickerListPadding: CGFloat = 6
    static let snippetPickerRowSpacing: CGFloat = 2
    static let snippetPickerVisibleRows = 5
    static let snippetPickerMinVisibleRows = 1
    static let snippetPickerFooterHeight: CGFloat = 28
    static let snippetPickerPadding: CGFloat = 6
}

/// Fixed-height sizing policy for the `Ctrl-G S` searchable snippet picker card.
/// Bounds the visible row viewport up to 5 rows from the catalog's unfiltered
/// canonical count so filtering never resizes the panel or shifts the draft's eye line.
struct CaptureSnippetPickerHeightPolicy: Equatable {
    var entryCount: Int
    var visibleRowLimit: Int = CapturePanelLayout.snippetPickerVisibleRows
    var displayScale: CGFloat = 1

    var visibleRowCount: Int {
        min(max(entryCount, 1), max(visibleRowLimit, 1))
    }

    var minimumRowCount: Int {
        min(CapturePanelLayout.snippetPickerMinVisibleRows, visibleRowCount)
    }

    func rowViewportHeight(forRowCount rows: Int) -> CGFloat {
        let clampedRows = max(rows, 1)
        let rowHeight = CapturePanelLayout.snippetPickerRowHeight * CGFloat(clampedRows)
        let spacingHeight =
            CapturePanelLayout.snippetPickerRowSpacing * CGFloat(max(clampedRows - 1, 0))
        return roundedToPixel(
            CapturePanelLayout.snippetPickerListPadding * 2 + rowHeight + spacingHeight
        )
    }

    var rowViewportHeight: CGFloat {
        rowViewportHeight(forRowCount: visibleRowCount)
    }

    var chromeHeight: CGFloat {
        roundedToPixel(
            CapturePanelLayout.snippetPickerPadding * 2
                + CapturePanelLayout.snippetPickerFilterBarHeight
                + 1
                + 1
                + CapturePanelLayout.snippetPickerFooterHeight
        )
    }

    var idealHeight: CGFloat {
        roundedToPixel(chromeHeight + rowViewportHeight)
    }

    var minimumVisibleHeight: CGFloat {
        roundedToPixel(chromeHeight + rowViewportHeight(forRowCount: minimumRowCount))
    }

    var auxiliaryHeight: CapturePanelAuxiliaryHeight {
        CapturePanelAuxiliaryHeight(
            idealHeight: idealHeight,
            minimumVisibleHeight: minimumVisibleHeight
        )
    }

    private func roundedToPixel(_ value: CGFloat) -> CGFloat {
        let scale = max(displayScale, 1)
        return (value * scale).rounded(.up) / scale
    }
}

/// Pure display presentation for one `Ctrl-G S` snippet picker row.
struct CaptureSnippetPickerRowPresentation: Equatable {
    let canonical: String
    let trigger: String
    let capitalizedBadge: String?
    let previewText: String
    let descriptionText: String?
    let fieldCount: Int
    let fieldBadgeText: String?
    let accessibilityLabel: String

    init(row: CaptureSnippetPickerRankedRow, query: String) {
        let displayEntry = row.displayEntry(for: query)
        canonical = row.entry.canonical
        trigger = displayEntry.trigger
        if let capitalizedTrigger = row.capitalizedTrigger {
            capitalizedBadge =
                displayEntry.trigger == row.entry.trigger
                ? capitalizedTrigger
                : row.entry.trigger
        } else {
            capitalizedBadge = nil
        }
        previewText = Self.singleLinePreview(displayEntry.text)
        let trimmedDescription = displayEntry.description?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        descriptionText = trimmedDescription?.isEmpty == false ? trimmedDescription : nil
        let positiveFields = displayEntry.stopsUTF16.filter { $0.index >= 1 }.count
        fieldCount = positiveFields
        fieldBadgeText = positiveFields > 0 ? "⇥ \(positiveFields)" : nil

        var parts = [trigger]
        if let capitalizedBadge {
            parts.append("variant \(capitalizedBadge)")
        }
        if !previewText.isEmpty {
            parts.append(previewText)
        }
        if let descriptionText {
            parts.append(descriptionText)
        }
        if positiveFields > 0 {
            parts.append(positiveFields == 1 ? "1 field" : "\(positiveFields) fields")
        }
        accessibilityLabel = parts.joined(separator: ", ")
    }

    private static func singleLinePreview(_ text: String) -> String {
        let normalizedNewlines =
            text
            .replacingOccurrences(of: "\r\n", with: " ↵ ")
            .replacingOccurrences(of: "\n", with: " ↵ ")
            .replacingOccurrences(of: "\r", with: " ↵ ")
            .replacingOccurrences(of: "\t", with: " ")
        return normalizedNewlines.trimmingCharacters(in: .whitespaces)
    }
}

@available(macOS 26.0, *)
struct CaptureSnippetPickerView: View {
    @ObservedObject var model: CapturePanelModel
    @Environment(\.displayScale) private var displayScale

    static let footerHintText = "↩/⇥ insert · ↑↓ move · ⌘N new · esc cancel"
    static let newSnippetFooterHintText = "↩ new snippet · esc cancel"

    private var rows: [CaptureSnippetPickerRankedRow] {
        model.snippetPickerRows
    }

    private var sizing: CaptureSnippetPickerHeightPolicy {
        CaptureSnippetPickerHeightPolicy(
            entryCount: model.snippetPickerRowBudget,
            displayScale: displayScale
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            filterBar
                .frame(height: CapturePanelLayout.snippetPickerFilterBarHeight)

            Divider()

            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(
                        alignment: .leading,
                        spacing: CapturePanelLayout.snippetPickerRowSpacing
                    ) {
                        if let trigger = model.snippetPickerNewTrigger {
                            newSnippetRow(trigger)
                        } else if rows.isEmpty {
                            emptyState
                        } else {
                            ForEach(Array(rows.enumerated()), id: \.element.entry.canonical) {
                                index, row in
                                CaptureSnippetPickerRowView(
                                    presentation: CaptureSnippetPickerRowPresentation(
                                        row: row,
                                        query: model.snippetPickerQuery
                                    ),
                                    selected: index == model.selectedSnippetPickerIndex,
                                    onAccept: {
                                        model.acceptSnippetPickerRow(
                                            canonical: row.entry.canonical
                                        )
                                    }
                                )
                                .id(row.entry.canonical)
                            }
                        }
                    }
                    .padding(CapturePanelLayout.snippetPickerListPadding)
                }
                .frame(
                    minHeight: 0,
                    idealHeight: sizing.rowViewportHeight,
                    maxHeight: sizing.rowViewportHeight,
                    alignment: .top
                )
                .layoutPriority(0)
                .onAppear {
                    scrollSelectionIntoView(proxy)
                }
                .onChange(of: model.selectedSnippetPickerIndex) { _, _ in
                    scrollSelectionIntoView(proxy)
                }
                .onChange(of: model.snippetPickerQuery) { _, _ in
                    scrollSelectionIntoView(proxy)
                }
            }

            Divider()

            footerHint
                .frame(height: CapturePanelLayout.snippetPickerFooterHeight)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(2)
        }
        .padding(CapturePanelLayout.snippetPickerPadding)
        .frame(
            minHeight: sizing.minimumVisibleHeight,
            idealHeight: sizing.idealHeight,
            maxHeight: sizing.idealHeight,
            alignment: .topLeading
        )
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .capturePanelWellHairline(cornerRadius: 8)
        .shadow(radius: 12, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(listAccessibilityLabel)
        .accessibilityHint(
            "Filter snippets, use arrows or Control-N and Control-P to choose, "
                + "Return or Tab to insert, Command-N to write a new one, Escape to cancel."
        )
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            CapturePickerFilterField(
                text: model.snippetPickerQuery,
                placeholder: "Insert snippet…",
                accessibilityLabel: "Filter snippets",
                focusRequest: model.focusRequest,
                onTextChange: { model.updateSnippetPickerQuery($0) },
                fieldIdentifier: snippetPickerFilterFieldAccessibilityIdentifier,
                focusTarget: .snippetPickerFilter,
                makeField: { CaptureCaretAtEndNSTextField() }
            )
            .frame(maxWidth: .infinity)
            Text(countLabel)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .padding(.horizontal, 10)
    }

    /// Takes the place of no match, and only that: it never sits beside a real one.
    private func newSnippetRow(_ trigger: String) -> some View {
        CaptureSnippetPickerRowButton(
            selected: true,
            accessibilityLabel: "New snippet \(trigger). No snippet matches",
            accessibilityHint: "Press Return to write its text.",
            onAccept: openSnippetCard
        ) {
            Text("＋ New snippet \"\(Text(verbatim: trigger).monospaced())\"")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text("No matching snippets")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func openSnippetCard() {
        model.openSnippetCard()
    }

    private var keyHint: String {
        model.snippetPickerNewTrigger == nil
            ? Self.footerHintText : Self.newSnippetFooterHintText
    }

    private var emptyState: some View {
        Text("No matching snippets")
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(
                maxWidth: .infinity,
                minHeight: CapturePanelLayout.snippetPickerRowHeight,
                alignment: .center
            )
            .accessibilityLabel("No matching snippets")
    }

    private var footerHint: some View {
        HStack(spacing: 8) {
            Text(model.snippetPickerNotice ?? keyHint)
                .font(.caption)
                .foregroundStyle(
                    model.snippetPickerNotice == nil ? Color.secondary : Color.orange)
                .lineLimit(1)
            Spacer(minLength: 4)
        }
        .padding(.horizontal, CapturePanelLayout.snippetPickerRowHorizontalPadding)
    }

    private var countLabel: String {
        let total = model.snippetPickerRowBudget
        if model.snippetPickerQuery.isEmpty {
            return "\(rows.count)"
        }
        return "\(rows.count) of \(total)"
    }

    private var listAccessibilityLabel: String {
        let count = rows.count
        return "Snippet picker, \(count) \(count == 1 ? "snippet" : "snippets")"
    }

    private func scrollSelectionIntoView(_ proxy: ScrollViewProxy) {
        guard let canonical = model.selectedSnippetPickerCanonicalID else {
            return
        }
        proxy.scrollTo(canonical, anchor: nil)
    }
}

@available(macOS 26.0, *)
private struct CaptureSnippetPickerRowView: View {
    let presentation: CaptureSnippetPickerRowPresentation
    let selected: Bool
    let onAccept: () -> Void

    var body: some View {
        CaptureSnippetPickerRowButton(
            selected: selected,
            accessibilityLabel: presentation.accessibilityLabel,
            accessibilityHint: "Press Return or Tab to insert this snippet.",
            onAccept: onAccept
        ) {
            HStack(spacing: 6) {
                Text(presentation.trigger)
                    .font(.system(.callout, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let badge = presentation.capitalizedBadge {
                    Text(badge)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.secondary.opacity(0.12), in: Capsule())
                }
                if let description = presentation.descriptionText {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 6)
                if let fieldBadge = presentation.fieldBadgeText {
                    Text(fieldBadge)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.secondary.opacity(0.12), in: Capsule())
                }
            }
            Text(presentation.previewText)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The two-line row every entry of the picker shares.
@available(macOS 26.0, *)
private struct CaptureSnippetPickerRowButton<Content: View>: View {
    let selected: Bool
    let accessibilityLabel: String
    let accessibilityHint: String
    let onAccept: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var isHovered = false

    var body: some View {
        Button(action: onAccept) {
            VStack(alignment: .leading, spacing: 3) {
                content
            }
            .frame(
                minHeight: CapturePanelLayout.snippetPickerRowContentMinimumHeight,
                alignment: .topLeading
            )
            .padding(.horizontal, CapturePanelLayout.snippetPickerRowHorizontalPadding)
            .padding(.vertical, CapturePanelLayout.snippetPickerRowVerticalPadding)
            .background(rowFill)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(accessibilityHint)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction {
            onAccept()
        }
    }

    private var rowFill: Color {
        if selected {
            return Color.accentColor.opacity(colorSchemeContrast == .increased ? 0.32 : 0.18)
        }
        if isHovered {
            return Color.primary.opacity(0.06)
        }
        return .clear
    }
}
