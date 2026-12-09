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

    var body: some View {
        HStack(spacing: 0) {
            Image(nsImage: StatusItemGlyph.image(for: glyphState))
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .frame(
                    width: CapturePanelLayout.titleGlyphPointSize,
                    height: CapturePanelLayout.titleGlyphPointSize
                )
                .foregroundStyle(.secondary)
                .padding(.trailing, CapturePanelLayout.titleMarkSpacing)
                .accessibilityHidden(true)

            Text(presentation.wordmark)
                .font(
                    .system(size: CapturePanelLayout.titleFontSize, weight: .bold)
                        .smallCaps()
                        .uppercaseSmallCaps()
                )
                .tracking(CapturePanelLayout.titleWordmarkTracking)
                .padding(.trailing, -CapturePanelLayout.titleWordmarkTracking)
                .foregroundStyle(.secondary)

            if let versionText = presentation.versionText {
                Text(versionText)
                    .font(
                        .system(
                            size: CapturePanelLayout.titleFontSize,
                            weight: presentation.emphasis == .updated ? .semibold : .medium
                        )
                        .monospacedDigit()
                    )
                    .foregroundStyle(
                        presentation.emphasis == .updated
                            ? AnyShapeStyle(Color.accentColor)
                            : AnyShapeStyle(.tertiary)
                    )
                    .padding(.leading, CapturePanelLayout.titleVersionSpacing)
                    .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .opacity(controlActiveState == .key ? 1 : 0.5)
        .animation(versionAnimation, value: presentation.versionText)
        .animation(versionAnimation, value: presentation.emphasis)
        .background(CapturePanelTitleAnchor())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("capture-panel-title")
    }
}
