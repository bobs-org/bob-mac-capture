import AppKit
import CaptureCore
import SwiftUI

/// The bullet-b glyph and bob's version, in the center of the capture panel's title bar.
/// In a narrow space only the middle of the version is shortened: its warning stays.
@available(macOS 26.0, *)
struct CapturePanelTitleView: View {
    let presentation: CapturePanelTitlePresentation

    private var glyphState: StatusItemGlyph.State {
        presentation.glyph == .unresolved ? .bobUnresolved : .ready
    }

    private var versionFont: Font {
        .system(size: CapturePanelLayout.titleFontSize, weight: .medium)
            .monospacedDigit()
    }

    private var updatedVersionFont: Font {
        .system(size: CapturePanelLayout.titleFontSize, weight: .semibold)
            .monospacedDigit()
    }

    var body: some View {
        titleRow
            .lineLimit(1)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(presentation.accessibilityLabel)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("capture-panel-title")
    }

    private var titleRow: some View {
        HStack(alignment: .center, spacing: 0) {
            Image(nsImage: StatusItemGlyph.image(for: glyphState))
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .frame(
                    width: CapturePanelLayout.titleGlyphPointSize,
                    height: CapturePanelLayout.titleGlyphPointSize
                )
                .foregroundStyle(.secondary)
                .padding(.trailing, CapturePanelLayout.titleGlyphSpacing)
                .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("CLI")
                    .font(.system(size: CapturePanelLayout.titleLabelFontSize))
                    .foregroundStyle(.tertiary)
                    .fixedSize()
                    .padding(.trailing, CapturePanelLayout.titleLabelSpacing)
                titleHalf(presentation.cli)
            }
        }
    }

    @ViewBuilder
    private func titleHalf(_ half: CapturePanelTitlePresentation.Half) -> some View {
        if half.warnsWholeText {
            Text(half.fullText)
                .font(versionFont)
                .foregroundStyle(.orange)
        } else if half.state == .pending {
            Text(half.fullText)
                .font(versionFont)
                .foregroundStyle(.tertiary)
        } else {
            Group {
                Text(half.mainText)
                    .truncationMode(.middle)
                    .foregroundStyle(
                        half.updated
                            ? AnyShapeStyle(Color.accentColor)
                            : AnyShapeStyle(.secondary)
                    )
                if let token = half.warningToken {
                    Text(token)
                        .fixedSize()
                        .foregroundStyle(.orange)
                }
            }
            .font(half.updated ? updatedVersionFont : versionFont)
        }
    }
}
