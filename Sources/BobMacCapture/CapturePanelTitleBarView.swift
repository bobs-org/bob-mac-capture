import AppKit
import CaptureCore
import SwiftUI

/// Mouse-transparent AppKit anchor matching the frame of one part of the title bar, so
/// hosted tests can measure it against the traffic lights.
final class CapturePanelTitleAnchorView: NSView {
    enum Part {
        case version
        case capacity
    }

    let part: Part

    init(part: Part) {
        self.part = part
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

private struct CapturePanelTitleAnchor: NSViewRepresentable {
    let part: CapturePanelTitleAnchorView.Part

    func makeNSView(context: Context) -> CapturePanelTitleAnchorView {
        CapturePanelTitleAnchorView(part: part)
    }

    func updateNSView(_ nsView: CapturePanelTitleAnchorView, context: Context) {}
}

/// The capture panel's title bar: bob's version in the center and the fleet's capacity at
/// the right. It observes only its own two stores, so typing never redraws it.
@available(macOS 26.0, *)
struct CapturePanelTitleBarView: View {
    @ObservedObject var store: BobVersionStore
    @ObservedObject var capacityStore: MachineCapacityStore
    /// Design fixtures pass false: the anchors are transparent in production,
    /// but `ImageRenderer` paints AppKit-backed views as an opaque badge.
    var showsAnchors = true
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    /// Nil while there is no machine to show, which hides the capacity altogether.
    private var load: MachineFleetLoad? {
        capacityStore.fleetLoad
    }

    /// In light mode a full fleet has white text on deep red, and every other load has
    /// near-black text on a bright color. Halfway between the two, the digits would
    /// blend into the fill.
    private var invertsText: Bool {
        colorScheme == .light && load?.ink == .exhausted
    }

    var body: some View {
        CapturePanelTitleBarLayout(trailingInset: CapturePanelLayout.rootPadding) {
            CapturePanelTitleView(presentation: store.presentation)
                .background { anchor(.version) }
            if let load {
                CapturePanelCapacityView(load: load)
                    .background { anchor(.capacity) }
            }
        }
        .opacity(controlActiveState == .key ? 1 : 0.5)
        // The inner modifier wins, so a change into or out of solid red is immediate.
        .animation(nil, value: invertsText)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: load)
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.18), value: store.presentation.cli)
    }

    @ViewBuilder
    private func anchor(_ part: CapturePanelTitleAnchorView.Part) -> some View {
        if showsAnchors {
            CapturePanelTitleAnchor(part: part)
        }
    }
}

/// Places the version and, when there is one, the capacity on one center line.
@available(macOS 26.0, *)
private struct CapturePanelTitleBarLayout: Layout {
    let trailingInset: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(
            width: proposal.width ?? sizes.map(\.width).reduce(0, +),
            height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        guard let title = subviews.first else {
            return
        }
        let capacity = subviews.dropFirst().first
        let titleWidth = title.sizeThatFits(.unspecified).width
        let placement = CapturePanelTitlePlacement(
            panelWidth: bounds.width,
            titleWidth: titleWidth,
            capacityWidth: (capacity?.sizeThatFits(.unspecified).width).map { Double($0) },
            trailingInset: trailingInset)
        // A shortened version can end up a little narrower than its limit. Anchoring its
        // right edge keeps the gap before the capacity exact.
        title.place(
            at: CGPoint(x: bounds.minX + placement.titleMaxX, y: bounds.midY),
            anchor: .trailing,
            proposal: placement.titleWidth < titleWidth
                ? ProposedViewSize(width: CGFloat(placement.titleWidth), height: nil)
                : .unspecified)
        capacity?.place(
            at: CGPoint(x: bounds.maxX - trailingInset, y: bounds.midY),
            anchor: .trailing,
            proposal: .unspecified)
    }
}
