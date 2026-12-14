import AppKit
import CaptureCore
import SwiftUI

/// Mouse-transparent AppKit anchor matching the title's frame so hosted
/// tests can measure alignment against the traffic lights.
final class CapturePanelTitleAnchorView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

private struct CapturePanelTitleAnchor: NSViewRepresentable {
    func makeNSView(context: Context) -> CapturePanelTitleAnchorView {
        CapturePanelTitleAnchorView()
    }

    func updateNSView(_ nsView: CapturePanelTitleAnchorView, context: Context) {}
}

@available(macOS 26.0, *)
struct CapturePanelTitleView: View {
    @ObservedObject var store: BobVersionStore
    /// Design fixtures pass false: the anchor is transparent in production,
    /// but `ImageRenderer` paints AppKit-backed views as an opaque badge.
    var showsAnchor = true
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var presentation: CapturePanelTitlePresentation {
        store.presentation
    }

    private var glyphState: StatusItemGlyph.State {
        presentation.glyph == .unresolved ? .bobUnresolved : .ready
    }

    private var versionAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.18)
    }

    private var versionFont: Font {
        .system(size: CapturePanelLayout.titleFontSize, weight: .medium)
            .monospacedDigit()
    }

    private var updatedVersionFont: Font {
        .system(size: CapturePanelLayout.titleFontSize, weight: .semibold)
            .monospacedDigit()
    }

    private var labelFont: Font {
        .system(size: CapturePanelLayout.titleLabelFontSize)
    }

    var body: some View {
        // Bounded by the overlay's width: the compact row drops the commit
        // counts only when the full row does not fit. Never truncated and
        // never without a SHA.
        ViewThatFits(in: .horizontal) {
            titleRow(compactCounts: false)
            titleRow(compactCounts: true)
        }
        .lineLimit(1)
        .opacity(controlActiveState == .key ? 1 : 0.5)
        .animation(versionAnimation, value: presentation.cli)
        .animation(versionAnimation, value: presentation.app)
        .background {
            if showsAnchor {
                CapturePanelTitleAnchor()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("capture-panel-title")
    }

    private func titleRow(compactCounts: Bool) -> some View {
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
                titleLabel("CLI")
                    .padding(.trailing, CapturePanelLayout.titleLabelSpacing)
                titleHalf(presentation.cli, compactCounts: compactCounts)
                Text("·")
                    .font(labelFont)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, CapturePanelLayout.titleSeparatorSpacing)
                    .accessibilityHidden(true)
                titleLabel("APP")
                    .padding(.trailing, CapturePanelLayout.titleLabelSpacing)
                titleHalf(presentation.app, compactCounts: compactCounts)
            }
        }
    }

    private func titleLabel(_ text: String) -> some View {
        Text(text)
            .font(labelFont)
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func titleHalf(
        _ half: CapturePanelTitlePresentation.Half,
        compactCounts: Bool
    ) -> some View {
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
                Text(compactCounts ? half.compactMainText : half.mainText)
                    .foregroundStyle(
                        half.updated
                            ? AnyShapeStyle(Color.accentColor)
                            : AnyShapeStyle(.secondary)
                    )
                if let token = half.warningToken {
                    Text(token)
                        .foregroundStyle(.orange)
                }
            }
            .font(half.updated ? updatedVersionFont : versionFont)
        }
    }
}
