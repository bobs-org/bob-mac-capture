import CaptureCore
import SwiftUI

/// The recipe menu. Rows scroll in their own viewport, so the selected row's
/// documentation, the keys and the count stay put on a long list.
@available(macOS 26.0, *)
struct SaseCompletionMenuView: View {
    let menu: SaseCompletionMenuPresentation
    let onSelect: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(menu.rows.indices, id: \.self) { index in
                            CompletionRow(
                                content: menu.rows[index], selected: index == menu.selectedIndex
                            )
                            .id(index)
                            .onTapGesture { onSelect(index) }
                        }
                    }
                    .padding(4)
                }
                .frame(
                    height: CapturePanelLayout.saseRowsViewportHeight(rowCount: menu.rows.count)
                )
                .scrollIndicators(
                    menu.rows.count > CapturePanelLayout.saseVisibleRows
                        ? ScrollIndicatorVisibility.automatic : ScrollIndicatorVisibility.hidden
                )
                .onAppear { proxy.scrollTo(menu.selectedIndex) }
                // Without an anchor this scrolls only when the row is out of view.
                .onChange(of: [menu.selectedIndex, menu.rows.count]) { _, _ in
                    proxy.scrollTo(menu.selectedIndex)
                }
            }
            SaseCompletionMenuDetails(menu: menu)
        }
    }
}

/// Internal so design tests can draw it outside the scroll view.
@available(macOS 26.0, *)
struct SaseCompletionMenuDetails: View {
    let menu: SaseCompletionMenuPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let documentation = menu.documentation {
                Divider()
                Text(Self.styled(documentation))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(CapturePanelLayout.saseDocumentationLines)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack(spacing: 14) {
                Text("Tab accept")
                Text("⌃N ⌃P move")
                Text("Esc close")
                Spacer(minLength: 8)
                Text("\(menu.selectedIndex + 1) / \(menu.rows.count)")
                    .monospacedDigit()
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: CapturePanelLayout.saseFooterHeight)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "Row \(menu.selectedIndex + 1) of \(menu.rows.count). "
                    + "Tab accepts, Control N and Control P move, Escape closes.")
        }
    }

    /// The server sends Markdown. Its inline marks read as styles here, and
    /// anything unreadable stays as written.
    static func styled(_ documentation: String) -> AttributedString {
        let text = documentation.trimmingCharacters(in: .whitespacesAndNewlines)
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
