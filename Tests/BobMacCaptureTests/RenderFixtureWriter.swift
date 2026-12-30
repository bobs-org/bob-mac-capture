import AppKit
import SwiftUI
import XCTest

/// Shared PNG render helper for design tests: every design-test render goes
/// through here so CI uploads one uniform set of fixtures.
///
/// Renders `view` at the given width with `ImageRenderer` at scale 2 onto an
/// opaque `windowBackgroundColor` base, then writes
/// `<name>-<light|dark>.png` to `BOB_MAC_CAPTURE_RENDER_DIR`. Throws `XCTSkip`
/// when that variable is unset, like the design tests that predate it.
/// Call it from a `@MainActor` context: `ImageRenderer` is main-actor
/// isolated, the way the neighbor design tests already assume.
enum RenderFixtureWriter {
    @MainActor
    static func write<V: View>(
        _ view: V,
        name: String,
        width: CGFloat,
        appearance: NSAppearance.Name
    ) throws {
        guard let renderDir = ProcessInfo.processInfo.environment[
            "BOB_MAC_CAPTURE_RENDER_DIR"
        ], !renderDir.isEmpty else {
            throw XCTSkip(
                "Set BOB_MAC_CAPTURE_RENDER_DIR to render the \(name) images."
            )
        }
        let directory = URL(fileURLWithPath: renderDir, isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        let dark = appearance == .darkAqua
        let composed = ZStack {
            Color(nsColor: .windowBackgroundColor)
            view
        }
        .frame(width: width)
        .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: composed)
        renderer.scale = 2
        guard let image = renderer.nsImage else {
            throw NSError(
                domain: "RenderFixtureWriter",
                code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Could not render \(name) (\(appearance.rawValue))."
                ]
            )
        }
        let url = directory.appendingPathComponent(
            "\(name)-\(dark ? "dark" : "light").png"
        )
        try pngData(for: image, name: name).write(to: url)
    }

    /// Like `write`, but draws a live `NSHostingView` in a window, so
    /// scrolling lists and AppKit fields appear. `ImageRenderer` leaves
    /// them blank.
    @MainActor
    static func writeHosted<V: View>(
        _ view: V,
        name: String,
        size: CGSize,
        appearance: NSAppearance.Name
    ) throws {
        guard
            let renderDir = ProcessInfo.processInfo.environment["BOB_MAC_CAPTURE_RENDER_DIR"],
            !renderDir.isEmpty
        else {
            throw XCTSkip("Set BOB_MAC_CAPTURE_RENDER_DIR to render the \(name) images.")
        }
        _ = NSApplication.shared
        let dark = appearance == .darkAqua || appearance == .accessibilityHighContrastDarkAqua
        let host = NSHostingView(
            rootView:
                view
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.colorScheme, dark ? .dark : .light)
        )
        host.appearance = NSAppearance(named: appearance)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: host.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = host.appearance
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        // At scale 2, like `write`, whatever the display's own scale is.
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2),
                pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                bitsPerPixel: 0))
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let directory = URL(fileURLWithPath: renderDir, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try png.write(
            to: directory.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png")
        )
    }

    private static func pngData(for image: NSImage, name: String) throws
        -> Data
    {
        guard let tiff = image.tiffRepresentation,
            let rep = NSBitmapImageRep(data: tiff),
            let png = rep.representation(using: .png, properties: [:])
        else {
            throw NSError(
                domain: "RenderFixtureWriter",
                code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Could not encode \(name) render as PNG."
                ]
            )
        }
        return png
    }
}
