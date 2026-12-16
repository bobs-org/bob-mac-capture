import CaptureCore
import SwiftUI

/// Compact `%o:` TAGS menu (grammar 50). Every word, hue, accelerator, and
/// disabled reason comes from Bob via `CaptureTaskTagMenuPresentation`; this
/// view only paints them. The header and footer stay pinned while the rows
/// scroll inside their own bounded viewport, so a long catalog never pushes
/// the footer offscreen.
@available(macOS 26.0, *)
struct CaptureTaskTagMenuView: View {
    let presentation: CaptureTaskTagMenuPresentation
    let selectedIndex: Int?
    let onSelect: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CaptureTaskTagMenuHeader(presentation: presentation)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: CapturePanelLayout.taskTagRowSpacing) {
                        ForEach(Array(presentation.rows.enumerated()), id: \.offset) {
                            index, row in
                            CaptureTaskTagMenuRow(row: row, selected: index == selectedIndex)
                                .id(index)
                                .contentShape(Rectangle())
                                .onTapGesture { onSelect(index) }
                        }
                    }
                }
                .frame(height: CapturePanelLayout.taskTagRowsViewportHeight(rowCount: rowCount))
                .scrollIndicators(
                    CaptureTaskTagMenuLayout.scrolls(rowCount: rowCount)
                        ? ScrollIndicatorVisibility.automatic : ScrollIndicatorVisibility.hidden
                )
                .onAppear {
                    // A row selected before the menu appears may sit past
                    // the six visible rows.
                    if let selectedIndex {
                        proxy.scrollTo(selectedIndex, anchor: .center)
                    }
                }
                .onChange(of: selectedIndex) { _, index in
                    if let index {
                        proxy.scrollTo(index, anchor: .center)
                    }
                }
            }
            CaptureTaskTagMenuFooter(presentation: presentation)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, CapturePanelLayout.taskTagVerticalPadding / 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(presentation.listAccessibilityLabel)
    }

    private var rowCount: Int { presentation.rows.count }
}

/// `TAGS` title plus a quiet count once the rows outgrow the viewport.
@available(macOS 26.0, *)
struct CaptureTaskTagMenuHeader: View {
    let presentation: CaptureTaskTagMenuPresentation

    var body: some View {
        HStack(spacing: 8) {
            Text(presentation.title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Spacer(minLength: 8)
            if let caption = presentation.headerCaption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(height: CapturePanelLayout.taskTagHeaderHeight)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityLabel(
            [presentation.title, presentation.headerCaption].compactMap { $0 }
                .joined(separator: ", ")
        )
    }
}

/// One compact row: the hue-tinted `#name` pill with Bob's accelerator
/// underlined at its segment, then Bob's summary, or its disabled reason on
/// a greyed row.
@available(macOS 26.0, *)
struct CaptureTaskTagMenuRow: View {
    let row: CaptureTaskTagMenuPresentation.Row
    let selected: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                emphasizedCompletionName(
                    row.tag,
                    matchRange: row.queryMatchRange,
                    acceleratorRange: row.acceleratorRange
                )
                .font(.callout.weight(.semibold))
                .foregroundStyle(CaptureEditorPalette.taskTagColor(hue: row.hue))
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(pillTint, in: RoundedRectangle(cornerRadius: 4))
                .lineLimit(1)
                if row.isPersonal {
                    Text("personal")
                        .font(.caption2)
                        .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            if let secondary = row.secondaryText {
                Text(secondary)
                    .font(.caption)
                    .foregroundStyle(
                        row.isDisabled
                            ? HierarchicalShapeStyle.tertiary : HierarchicalShapeStyle.secondary
                    )
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, 6)
            }
        }
        .frame(
            maxWidth: .infinity,
            minHeight: CapturePanelLayout.taskTagRowHeight,
            maxHeight: CapturePanelLayout.taskTagRowHeight,
            alignment: .leading
        )
        .padding(.horizontal, 6)
        .background(
            selected
                ? Color.accentColor.opacity(colorSchemeContrast == .increased ? 0.32 : 0.18)
                : .clear
        )
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .opacity(row.isDisabled ? 0.55 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var pillTint: Color {
        guard row.hue?.slotName != nil else {
            return Color(nsColor: .quaternaryLabelColor).opacity(0.5)
        }
        let resting = colorScheme == .dark ? 0.24 : 0.14
        return PomodoroHomeColor.color(for: row.hue, scheme: colorScheme).opacity(resting)
    }
}

/// Bob's description of the selected row (or its disabled reason), else the
/// shared unselected hint.
@available(macOS 26.0, *)
struct CaptureTaskTagMenuFooter: View {
    let presentation: CaptureTaskTagMenuPresentation

    var body: some View {
        HStack(spacing: 8) {
            Text(presentation.footer)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
        }
        .frame(height: CapturePanelLayout.taskTagFooterHeight)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(presentation.footer)
    }
}
