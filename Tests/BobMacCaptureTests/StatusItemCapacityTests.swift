import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// The machine cells beside the "b": their place, their drawing, their words, and
/// the badges that must stay on the "b" however wide the item is.
@MainActor
final class StatusItemCapacityTests: XCTestCase {
    // MARK: - Fixtures

    static func rows(_ fixture: String) -> [MachineCapacityRow] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/capacity/\(fixture).json")
        let now = ISO8601DateFormatter().date(from: "2026-12-28T20:40:20Z")!
        let report = try! JSONDecoder().decode(
            MachineCapacityReport.self, from: Data(contentsOf: url))
        return report.rows(at: now)
    }

    static func cells(_ fixture: String) -> [StatusItemCapacityCell] {
        rows(fixture).map(StatusItemCapacityCell.init)
    }

    static func cell(
        _ glance: String, tone: MachineCapacityFace.Tone = .room, used: Double? = nil,
        of limit: Double? = nil
    ) -> StatusItemCapacityCell {
        StatusItemCapacityCell(row(glance, tone: tone, used: used, of: limit))
    }

    static func row(
        _ glance: String, tone: MachineCapacityFace.Tone = .room, used: Double? = nil,
        of limit: Double? = nil
    ) -> MachineCapacityRow {
        MachineCapacityRow(
            name: "m",
            face: MachineCapacityFace(
                tone: tone, glance: glance, used: used, limit: limit, headline: "h"))
    }

    /// Bryan's screenshot: 12 of 32 free, and two idle machines.
    static let screenshot = [
        cell("12", used: 20, of: 32), cell("20", used: 0, of: 20), cell("4", used: 0, of: 4),
    ]

    // MARK: - Drawing helpers

    /// A menu bar to draw on. The highlight of an open menu is a pill in the bar's
    /// own appearance; `accent` is the solid one of older systems.
    enum Bar: String, CaseIterable {
        case light
        case dark
        case lightHighlighted = "light-highlighted"
        case darkHighlighted = "dark-highlighted"
        case accent
        /// Bryan's own menu bar: a blue wallpaper under a dark bar.
        case blue

        var isLight: Bool { self == .light || self == .lightHighlighted }
        var ink: NSColor { isLight ? .black : .white }
        var appearance: NSAppearance { NSAppearance(named: isLight ? .aqua : .darkAqua)! }

        var fill: NSColor {
            switch self {
            case .light: return NSColor(white: 0.93, alpha: 1)
            case .dark: return NSColor(white: 0.12, alpha: 1)
            case .lightHighlighted: return NSColor(white: 0.78, alpha: 1)
            case .darkHighlighted: return NSColor(white: 0.32, alpha: 1)
            case .accent: return .systemBlue
            case .blue:
                return NSColor(srgbRed: 0x3F / 255, green: 0x77 / 255, blue: 0xAD / 255, alpha: 1)
            }
        }
    }

    private static func bitmap(_ size: NSSize, scale: Int) throws -> NSBitmapImageRep {
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                bitsPerPixel: 0))
        rep.size = size
        return rep
    }

    private static func draw(
        into rep: NSBitmapImageRep, _ body: () throws -> Void
    ) rethrows {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        try body()
    }

    /// Items stacked top to bottom as the status bar would show them.
    static func sheet(
        _ items: [(cells: [StatusItemCapacityCell], snoozed: Int, badge: StatusItemConflictBadge?)],
        bar: Bar, scale: Int
    ) throws -> NSBitmapImageRep {
        let height: CGFloat = 22
        let width = items.map { StatusItemLayout.contentSize($0.cells).width }.max() ?? 0
        let size = NSSize(width: width + 4, height: height * CGFloat(items.count))
        let rep = try bitmap(size, scale: scale)
        draw(into: rep) {
            bar.fill.setFill()
            NSRect(origin: .zero, size: size).fill()
            for (index, item) in items.enumerated() {
                let content = StatusItemLayout.contentSize(item.cells)
                let bounds = NSRect(
                    x: 0, y: size.height - height * CGFloat(index + 1),
                    width: content.width + 4, height: height)
                let rect = StatusItemLayout.contentRect(in: bounds, cells: item.cells)
                let template = StatusItemGlyph.image(for: .ready, cells: item.cells)
                NSImage(size: content, flipped: false) { tint in
                    template.draw(in: tint)
                    bar.ink.set()
                    tint.fill(using: .sourceAtop)
                    return true
                }.draw(in: rect)
                StatusItemCapacityGlyph.colorImage(item.cells, appearance: bar.appearance)
                    .draw(in: rect)
                let glyph = StatusItemLayout.glyphRect(in: bounds, cells: item.cells)
                if item.snoozed > 0 {
                    StatusItemBeaconGlyph.image(count: item.snoozed).draw(in: glyph)
                }
                if let badge = item.badge {
                    StatusItemConflictGlyph.image(badge).draw(in: glyph)
                }
            }
        }
        return rep
    }

    /// Alpha at 2x for one image, row 0 on top.
    private func alphas(_ image: NSImage) throws -> [[CGFloat]] {
        let rep = try Self.bitmap(image.size, scale: 2)
        Self.draw(into: rep) { image.draw(in: NSRect(origin: .zero, size: image.size)) }
        return (0..<rep.pixelsHigh).map { y in
            (0..<rep.pixelsWide).map { rep.colorAt(x: $0, y: y)?.alphaComponent ?? 0 }
        }
    }

    /// Largest alpha within a rectangle of the y-down canvas, in points.
    private func strongest(_ alphas: [[CGFloat]], in rect: NSRect) -> CGFloat {
        let rows = alphas[Int(rect.minY * 2)..<Int(rect.maxY * 2)]
        return rows.flatMap { $0[Int(rect.minX * 2)..<Int(rect.maxX * 2)] }.max() ?? 0
    }

    /// Brightness, 0 to 1, of each cell's badge, and how far its text gets from it.
    /// Badges are opaque, so alpha cannot tell their text from their background.
    private func brightness(
        _ cells: [StatusItemCapacityCell], _ bar: Bar
    ) throws -> [(badge: CGFloat, text: CGFloat)] {
        let image = StatusItemCapacityGlyph.colorImage(cells, appearance: bar.appearance)
        let rep = try Self.bitmap(image.size, scale: 2)
        Self.draw(into: rep) { image.draw(in: NSRect(origin: .zero, size: image.size)) }
        func gray(_ x: Int, _ y: Int) throws -> CGFloat {
            let color = try XCTUnwrap(rep.colorAt(x: x, y: y))
            XCTAssertGreaterThan(color.alphaComponent, 0.98, "the wallpaper never shows through")
            return 0.299 * color.redComponent + 0.587 * color.greenComponent
                + 0.114 * color.blueComponent
        }
        return try StatusItemLayout.cellRects(cells).map { rect in
            let middle = Int(rect.midY * 2)
            let badge = try gray(Int(rect.minX * 2) + 3, middle)
            // Clear of the rounded corners.
            let inside = rect.insetBy(dx: 2, dy: 2)
            var farthest: CGFloat = 0
            for y in Int(inside.minY * 2)..<Int(inside.maxY * 2) {
                for x in Int(inside.minX * 2)..<Int(inside.maxX * 2) {
                    farthest = max(farthest, abs(try gray(x, y) - badge))
                }
            }
            return (badge, farthest)
        }
    }

    // MARK: - Place

    func testBadgesStayOnTheBHoweverWideTheItemIs() throws {
        /// The accessory's badge pixels, relative to where AppKit puts the image.
        func badgePixels(_ cells: [StatusItemCapacityCell]) throws -> Set<[Int]> {
            let width = cells.isEmpty ? 22 : StatusItemLayout.itemLength(cells)
            let bounds = NSRect(x: 0, y: 0, width: width, height: 22)
            let button = NSButton(frame: bounds)
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.image = StatusItemGlyph.image(for: .ready, cells: cells)
            let image = try XCTUnwrap(button.cell?.imageRect(forBounds: bounds))
            XCTAssertEqual(image, StatusItemLayout.contentRect(in: bounds, cells: cells))
            XCTAssertEqual(image.size, button.image?.size, "never scaled")

            let view = StatusItemBeaconAccessoryView(frame: bounds)
            view.count = 3
            view.conflict = StatusItemConflictBadge(try ConflictBadgeTests.alarm(12))
            view.cells = cells
            let rep = try Self.bitmap(bounds.size, scale: 2)
            Self.draw(into: rep) { view.draw(bounds) }
            var pixels: Set<[Int]> = []
            let left = Int(image.minX * 2)
            for x in left..<(left + 36) {
                for y in 0..<rep.pixelsHigh
                where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.02 {
                    pixels.insert([x - left, y])
                }
            }
            return pixels
        }
        let square = try badgePixels([])
        XCTAssertFalse(square.isEmpty)
        for cells in [Self.cells("three"), Self.cells("states"), [Self.cell("10")]] {
            XCTAssertEqual(try badgePixels(cells), square, "\(cells.count) machines")
        }
    }

    func testThreeTwoDigitCountsFitIn102Points() {
        XCTAssertEqual(StatusItemLayout.itemLength([]), NSStatusItem.squareLength)
        XCTAssertEqual(StatusItemLayout.itemLength(Self.cells("three")), 80)
        XCTAssertEqual(StatusItemLayout.itemLength(Self.screenshot), 94)
        let widest = ["10", "10", "10"].map { Self.cell($0) }
        XCTAssertLessThanOrEqual(StatusItemLayout.itemLength(widest), 102)
        for cells in [Self.cells("three"), widest] {
            let rects = StatusItemLayout.cellRects(cells)
            XCTAssertGreaterThan(rects[0].minX, StatusItemGlyph.Metrics.conflictTrailing + 1)
            for (left, right) in zip(rects, rects.dropFirst()) {
                XCTAssertEqual(right.minX - left.maxX, StatusItemLayout.cellGap)
            }
        }
    }

    // MARK: - Drawing

    func testEachStateReadsWithoutColor() throws {
        let cells = [
            Self.cell("1", used: 6.25, of: 8), Self.cell("0", tone: .noRoom, used: 4.25, of: 5),
            Self.cell("0", tone: .noRoom, used: 5, of: 5), Self.cell("–", tone: .unknown),
            Self.cell("!", tone: .blocked),
        ]
        for bar in [Bar.dark, .light] {
            let found = try brightness(cells, bar)
            for (cell, one) in zip(cells, found) {
                XCTAssertGreaterThan(one.text, 0.3, "\(cell.glance) on \(bar)")
            }
            let plain = found[0].badge
            XCTAssertEqual(found[1].badge, plain, accuracy: 0.02)
            XCTAssertEqual(found[3].badge, plain, accuracy: 0.02)
            // A full 0 and a partly free 0 differ by their badge, not only by hue.
            XCTAssertGreaterThan(abs(found[2].badge - plain), 0.25, "\(bar)")
            XCTAssertEqual(found[4].badge, found[2].badge, accuracy: 0.02)
        }
    }

    func testTheTemplateIsTheBAlone() throws {
        let cells = Self.cells("states")
        let template = StatusItemGlyph.image(for: .ready, cells: cells)
        XCTAssertTrue(template.isTemplate, "macOS tints the b")
        let color = StatusItemCapacityGlyph.colorImage(cells, appearance: Bar.light.appearance)
        XCTAssertFalse(color.isTemplate)
        XCTAssertEqual(template.size, color.size, "AppKit places both layers alike")
        let ink = try alphas(template)
        let beside = NSRect(x: 18, y: 0, width: template.size.width - 18, height: 18)
        XCTAssertEqual(strongest(ink, in: beside), 0)
        XCTAssertGreaterThan(strongest(ink, in: NSRect(x: 0, y: 0, width: 18, height: 18)), 0.9)
    }

    func testTheGlyphItselfIsTheSameWithCells() throws {
        let alone = try alphas(StatusItemGlyph.image(for: .ready))
        let beside = try alphas(StatusItemGlyph.image(for: .ready, cells: Self.cells("three")))
        XCTAssertEqual(beside.map { Array($0.prefix(36)) }, alone)
        XCTAssertEqual(
            StatusItemGlyph.image(for: .ready).size, NSSize(width: 18, height: 18))
    }

    func testBadgesFollowTheMenuBarsAppearance() throws {
        for (bar, dark) in [(Bar.light, false), (.dark, true), (.blue, true)] {
            let cells = [Self.cell("1", used: 0, of: 1)]
            let view = StatusItemBeaconAccessoryView(
                frame: NSRect(x: 0, y: 0, width: StatusItemLayout.itemLength(cells), height: 22))
            view.appearance = bar.appearance
            view.cells = cells
            let rep = try Self.bitmap(view.bounds.size, scale: 2)
            Self.draw(into: rep) { view.draw(view.bounds) }
            let rect = StatusItemLayout.cellRects(cells)[0]
            let x = Int((StatusItemLayout.margin + rect.minX) * 2) + 3
            let found = try XCTUnwrap(rep.colorAt(x: x, y: rep.pixelsHigh / 2))
            let hex = MachineCapacityInk.step(9).colors(dark: dark).background
            let expected = NSColor(srgbHex: hex)
            XCTAssertEqual(found.alphaComponent, 1, accuracy: 0.02)
            XCTAssertEqual(found.redComponent, expected.redComponent, accuracy: 0.08)
            XCTAssertEqual(found.greenComponent, expected.greenComponent, accuracy: 0.08)
            XCTAssertEqual(found.blueComponent, expected.blueComponent, accuracy: 0.08)
        }
    }

    func testTheAccessoryShowsForCellsAlone() {
        let view = StatusItemBeaconAccessoryView(frame: NSRect(x: 0, y: 0, width: 80, height: 22))
        view.cells = Self.cells("three")
        XCTAssertFalse(view.isHidden)
        XCTAssertNil(view.hitTest(NSPoint(x: 40, y: 11)), "clicks reach the button")
        view.cells = []
        XCTAssertTrue(view.isHidden)
    }

    // MARK: - Words

    func testTooltipAndVoiceOverNameEveryMachine() throws {
        let presentation = StatusItemPresentation(
            isBobResolved: true, snoozeCount: 2, capacity: Self.rows("three"))
        XCTAssertEqual(
            presentation.toolTip,
            """
            Bob Mac Capture — 2 snoozed tasks ready
            athena, 1 free, 22% free, 6.25 of 8 in use, 2 queued
            apollo, 0 free, 15% free, 4.25 of 5 in use, \
            0.75 unit free, so a default agent would queue
            mac, 2 free, 100% free, 0 of 2 in use
            """)
        XCTAssertEqual(
            presentation.accessibilityLabel,
            "Bob Mac Capture, 2 snoozed tasks ready"
                + ". athena, 1 free, 22% free, 6.25 of 8 in use, 2 queued"
                + ". apollo, 0 free, 15% free, 4.25 of 5 in use, "
                + "0.75 unit free, so a default agent would queue"
                + ". mac, 2 free, 100% free, 0 of 2 in use")
        let pick = StatusItemPresentation(isBobResolved: true, capacity: Self.rows("auto"))
        XCTAssertEqual(
            pick.toolTip,
            """
            Bob Mac Capture
            athena, 11 free, 34% free, 21 of 32 in use
            apollo, 7 free, 35% free, 13 of 20 in use, auto
            hypnos, 4 free, 100% free, 0 of 4 in use, not automatic
            """)
        XCTAssertTrue(
            pick.accessibilityLabel.contains("apollo, 7 free, 35% free, 13 of 20 in use, auto"))
        let gone = StatusItemPresentation(isBobResolved: false, capacity: Self.rows("states"))
        XCTAssertTrue(
            gone.toolTip.hasSuffix("\ngone, no answer, Last seen 3 of 8 in use"),
            "a tooltip does not tick, so it claims no age: \(gone.toolTip)")
        XCTAssertTrue(gone.toolTip.contains("Check Settings.\nblocked, blocked"))
    }

    // MARK: - Controller

    private func controller(
        _ render: @escaping (StatusItemFrame) -> Void
    ) -> StatusItemController {
        StatusItemController(
            render: render, menu: AppDelegate.makeStatusMenu(), reduceMotion: { false },
            sleep: { _ in await Task.yield() })
    }

    func testOnlyAVisibleChangeRedraws() {
        var frames: [StatusItemFrame] = []
        let controller = controller { frames.append($0) }
        controller.update(isBobResolved: true)
        controller.setCapacity([])
        XCTAssertEqual(frames.count, 1, "no machines changes nothing")
        let rows = Self.rows("three")
        controller.setCapacity(rows)
        XCTAssertEqual(frames.last?.cells, Self.cells("three"))
        // The next poll brings the same numbers with a newer time.
        controller.setCapacity(
            rows.map {
                MachineCapacityRow(
                    name: $0.name, hue: $0.hue, face: $0.face, note: $0.note, asOf: Date())
            })
        XCTAssertEqual(frames.count, 2)
        controller.setCapacity([])
        XCTAssertEqual(frames.last?.cells, [])
        XCTAssertEqual(frames.last?.toolTip, "Bob Mac Capture")
    }

    func testAColorStepRedrawsTheSameDigit() {
        var frames: [StatusItemFrame] = []
        let controller = controller { frames.append($0) }
        controller.setCapacity([Self.row("1", used: 5, of: 8)])
        controller.setCapacity([Self.row("1", used: 5, of: 8)])
        XCTAssertEqual(frames.count, 1)
        controller.setCapacity([Self.row("1", used: 6, of: 8)])
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames.map { $0.cells[0].glance }, ["1", "1"])
        XCTAssertEqual(frames.map { $0.cells[0].ink }, [.step(3), .step(2)])
    }

    func testCellsSurviveThePulseBothBadgesAndAMissingBob() async throws {
        var frames: [StatusItemFrame] = []
        let controller = controller { frames.append($0) }
        controller.setCapacity(Self.rows("three"))
        controller.setSnoozeCount(2)
        controller.setConflict(try ConflictBadgeTests.alarm(1))
        controller.playCaptureLandedPulse()
        await controller.pulseTask?.value
        controller.update(isBobResolved: false)
        controller.update(isBobResolved: true, snoozeCount: 1)
        XCTAssertGreaterThan(frames.count, StatusItemPulse.frameCount)
        XCTAssertTrue(frames.allSatisfy { $0.cells == Self.cells("three") })

        // New numbers during a pulse are never undone by a later frame of it.
        controller.playCaptureLandedPulse()
        let inFlight = controller.pulseTask
        controller.setCapacity(Self.rows("states"))
        await inFlight?.value
        XCTAssertEqual(frames.last?.cells, Self.cells("states"))
    }
}
