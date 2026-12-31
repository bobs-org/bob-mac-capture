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
    @ObservedObject var capacityStore: MachineCapacityStore
    /// Design fixtures pass false: the anchor is transparent in production,
    /// but `ImageRenderer` paints AppKit-backed views as an opaque badge.
    var showsAnchor = true
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var presentation: CapturePanelTitlePresentation {
        store.presentation
    }

    private var glyphState: StatusItemGlyph.State {
        presentation.glyph == .unresolved ? .bobUnresolved : .ready
    }

    /// Nil while there is no machine to show, which hides the capacity altogether.
    private var load: MachineFleetLoad? {
        capacityStore.fleetLoad
    }

    private var titleAnimation: Animation? {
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
        titleRow
            .lineLimit(1)
            .fixedSize()
            .opacity(controlActiveState == .key ? 1 : 0.5)
            .animation(titleAnimation, value: presentation.cli)
            .animation(titleAnimation, value: load)
            .background {
                if showsAnchor {
                    CapturePanelTitleAnchor()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(presentation.heading(with: load))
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
                titleLabel("CLI")
                    .padding(.trailing, CapturePanelLayout.titleLabelSpacing)
                titleHalf(presentation.cli)
                if let load {
                    titleLabel("·")
                        .padding(.horizontal, CapturePanelLayout.titleSeparatorSpacing)
                    titleLabel("CAP")
                        .padding(.trailing, CapturePanelLayout.titleLabelSpacing)
                    capacityBadge(load)
                    if let note = Self.fittingNote(load) {
                        Text(note)
                            .font(labelFont)
                            .foregroundStyle(.secondary)
                            .padding(.leading, CapturePanelLayout.titleNoteSpacing)
                    }
                }
            }
        }
    }

    /// The fleet's used share in the menu bar's badge and colors.
    private func capacityBadge(_ load: MachineFleetLoad) -> some View {
        let colors = load.ink.colors(dark: colorScheme == .dark)
        let font = Font.system(size: CapturePanelLayout.titleFontSize).monospacedDigit()
        return HStack(
            alignment: .firstTextBaseline, spacing: CapturePanelLayout.titleBadgeTextSpacing
        ) {
            Text(load.fraction)
                .font(font.weight(.semibold))
            if let percentage = load.percentage {
                Text(percentage)
                    .font(font)
            }
        }
        .foregroundStyle(Color(nsColor: NSColor(srgbHex: colors.text)))
        .padding(.horizontal, CapturePanelLayout.titleBadgePadding)
        .frame(height: CapturePanelLayout.titleBadgeHeight)
        .background(
            Color(nsColor: NSColor(srgbHex: colors.background)),
            in: RoundedRectangle(cornerRadius: CapturePanelLayout.titleBadgeRadius)
        )
    }

    /// The load's note, without the machine's name when that name is too wide.
    static func fittingNote(_ load: MachineFleetLoad) -> String? {
        guard let note = load.note else {
            return nil
        }
        let font = NSFont.systemFont(ofSize: CapturePanelLayout.titleLabelFontSize)
        let width = (note as NSString).size(withAttributes: [.font: font]).width
        return width <= CapturePanelLayout.titleNoteMaximumWidth ? note : load.compactNote
    }

    private func titleLabel(_ text: String) -> some View {
        Text(text)
            .font(labelFont)
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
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
