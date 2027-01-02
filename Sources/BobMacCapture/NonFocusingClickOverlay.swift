import AppKit
import SwiftUI

/// Transparent click catcher that never accepts first responder or activates
/// the window. Rows inside a `.focusable()` SwiftUI card use this instead of
/// `.onTapGesture` so mouse-down cannot move first responder out of an
/// active `NSTextField` field editor and trigger a premature blur.
final class NonFocusingClickNSView: NSView {
    var clickTargetID = ""
    var onClick: () -> Void = {}
    private var trackingPress = false

    override var acceptsFirstResponder: Bool { false }
    override var needsPanelToBecomeKey: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func isAccessibilityElement() -> Bool { false }

    override func mouseDown(with event: NSEvent) {
        trackingPress = true
    }

    override func mouseDragged(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        let wasTracking = trackingPress
        trackingPress = false
        guard wasTracking else { return }
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) {
            onClick()
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            trackingPress = false
        }
        super.viewWillMove(toWindow: newWindow)
    }
}

@available(macOS 26.0, *)
struct NonFocusingClickOverlay: NSViewRepresentable {
    var targetID: String
    var toolTip: String? = nil
    let onClick: () -> Void

    func makeNSView(context: Context) -> NonFocusingClickNSView {
        let view = NonFocusingClickNSView()
        view.clipsToBounds = true
        view.clickTargetID = targetID
        view.toolTip = toolTip
        view.onClick = onClick
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: NonFocusingClickNSView, context: Context) {
        view.clickTargetID = targetID
        view.toolTip = toolTip
        view.onClick = onClick
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: NonFocusingClickNSView,
        context: Context
    ) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }
}
