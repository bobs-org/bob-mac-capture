import AppKit
import SwiftUI

enum CapturePanelBackdropStyle: String, CaseIterable {
    case popover
    case hudWindow
    case glass

    static func resolve(_ rawValue: String?, defaultStyle: Self = .popover) -> Self {
        guard let rawValue, let style = Self(rawValue: rawValue) else {
            return defaultStyle
        }
        return style
    }
}

/// A non-interactive behind-window material. The panel keeps its NSHostingView as its
/// content view; SwiftUI owns placement of this representable below the capture content.
struct CapturePanelBackdrop: NSViewRepresentable {
    let style: CapturePanelBackdropStyle
    var previewMode = false

    func makeNSView(context: Context) -> CapturePanelBackdropHostView {
        let view = CapturePanelBackdropHostView()
        view.configure(style: style, previewMode: previewMode)
        return view
    }

    func updateNSView(_ view: CapturePanelBackdropHostView, context: Context) {
        view.configure(style: style, previewMode: previewMode)
    }
}

final class CapturePanelBackdropHostView: NSView {
    private var installedStyle: CapturePanelBackdropStyle?

    override func hitTest(_: NSPoint) -> NSView? { nil }

    func configure(style: CapturePanelBackdropStyle, previewMode: Bool) {
        guard !previewMode else {
            subviews.forEach { $0.removeFromSuperview() }
            installedStyle = nil
            return
        }
        guard installedStyle != style else { return }

        subviews.forEach { $0.removeFromSuperview() }
        let effectView = makeEffectView(for: style)
        effectView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(effectView)
        NSLayoutConstraint.activate([
            effectView.leadingAnchor.constraint(equalTo: leadingAnchor),
            effectView.trailingAnchor.constraint(equalTo: trailingAnchor),
            effectView.topAnchor.constraint(equalTo: topAnchor),
            effectView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        installedStyle = style
    }

    private func makeEffectView(for style: CapturePanelBackdropStyle) -> NSView {
        if style == .glass, #available(macOS 26.0, *) {
            let effectView = NSGlassEffectView()
            effectView.cornerRadius = 0
            return effectView
        }

        let effectView = NSVisualEffectView()
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.material = style == .hudWindow ? .hudWindow : .popover
        return effectView
    }
}
