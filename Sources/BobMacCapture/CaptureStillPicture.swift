import AppKit
import SwiftUI

/// The panel above its footer, as it looked when Control-G Return was pressed. It stays
/// up while one capture is on its way, so the panel does not shrink and grow behind it.
struct CaptureStillPicture {
    let image: NSImage
    var height: CGFloat { image.size.height }
}

/// Marks the part of the panel that a still picture shows.
@MainActor
final class CaptureStillPictureArea {
    fileprivate weak var anchor: NSView?

    /// Nil when nothing is on screen to take a picture of.
    func takePicture() -> CaptureStillPicture? {
        guard let anchor, let window = anchor.window, window.isVisible,
            let content = window.contentView
        else { return nil }
        let bounds = content.backingAlignedRect(
            content.convert(anchor.bounds, from: anchor), options: .alignAllEdgesNearest)
        guard bounds.width > 1, bounds.height > 1,
            let bitmap = content.bitmapImageRepForCachingDisplay(in: bounds)
        else { return nil }
        content.cacheDisplay(in: bounds, to: bitmap)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(bitmap)
        return CaptureStillPicture(image: image)
    }
}

private struct CaptureStillPictureAnchor: NSViewRepresentable {
    private final class AnchorView: NSView {
        override func hitTest(_: NSPoint) -> NSView? { nil }
    }

    let area: CaptureStillPictureArea

    func makeNSView(context: Context) -> NSView {
        let view = AnchorView()
        view.setAccessibilityElement(false)
        area.anchor = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        area.anchor = view
    }
}

/// Shows the picture in place of the live content and keeps its height. The live content
/// is hidden, not removed, so the editor keeps the keyboard.
struct CaptureStillPictureHold: ViewModifier {
    static let fadeSeconds = 0.12

    let picture: CaptureStillPicture?
    let area: CaptureStillPictureArea
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // The picture appears at once. Only leaving fades.
        let fade: Animation? =
            picture == nil && !reduceMotion ? .easeInOut(duration: Self.fadeSeconds) : nil
        content
            .background { CaptureStillPictureAnchor(area: area) }
            .animation(fade) { $0.opacity(picture == nil ? 1 : 0) }
            .frame(height: picture?.height, alignment: .top)
            .allowsHitTesting(picture == nil)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    if let picture {
                        Image(nsImage: picture.image)
                            .accessibilityHidden(true)
                            .transition(.opacity)
                    }
                }
                .animation(fade, value: picture == nil)
                .allowsHitTesting(false)
            }
    }
}
