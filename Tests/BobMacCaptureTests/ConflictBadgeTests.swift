import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// The red badge, its menu rows, the review key, and the idle band's drawing.
@MainActor
final class ConflictBadgeTests: XCTestCase {
    private typealias Pixel = (x: Int, y: Int)

    static func alarm(
        _ count: Int, change: String = "missing", title: String = "Order seed trays",
        halted: Bool = false, failures: Int = 0
    ) throws -> ConflictAlarm {
        var status = ConflictStatus()
        if count > 0 || halted {
            let items = (0..<count).map {
                ConflictItem(id: "c-\($0)", change: change, path: "garden.md", title: title)
            }
            status.succeed(
                ConflictReport(
                    openCount: count, halted: halted,
                    haltReason: halted ? "sync was interrupted twice" : nil,
                    runbook: halted ? URL(string: "https://example.org/runbook") : nil,
                    items: items),
                at: Date(timeIntervalSince1970: 1_798_018_320))
        }
        for _ in 0..<failures {
            status.fail(ConflictFailure(kind: .definite, message: "Bob took too long to answer."))
        }
        return try XCTUnwrap(status.alarm(timeZone: XCTUnwrap(TimeZone(identifier: "UTC"))))
    }

    // MARK: - Badge

    /// Pixels with ink, at four per point, row 0 on top.
    private func ink(_ image: NSImage) throws -> [Pixel] {
        let side = 72
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return (0..<side * side).map { (x: $0 % side, y: $0 / side) }
            .filter { (rep.colorAt(x: $0.x, y: $0.y)?.alphaComponent ?? 0) > 0.02 }
    }

    func testTheRedBadgeSitsLowerRightClearOfTheAmberOne() throws {
        let amberBottom = try XCTUnwrap(ink(StatusItemBeaconGlyph.image(count: 3)).map(\.y).max())
        let alarms = try [Self.alarm(1), Self.alarm(12), Self.alarm(0, halted: true)]
        for alarm in alarms {
            let image = StatusItemConflictGlyph.image(StatusItemConflictBadge(alarm))
            XCTAssertFalse(image.isTemplate, "the red must survive tinting")
            let red = try ink(image)
            let top = try XCTUnwrap(red.map(\.y).min())
            let left = try XCTUnwrap(red.map(\.x).min())
            XCTAssertGreaterThan(top, amberBottom + 4, "a point of air under the amber feet")
            XCTAssertGreaterThanOrEqual(left, 32, "the bullet stays visible: \(alarm.badgeText)")
            XCTAssertLessThan(try XCTUnwrap(red.map(\.x).max()), 72, "not clipped")
            XCTAssertLessThan(try XCTUnwrap(red.map(\.y).max()), 71, "not clipped")
        }
    }

    func testAccessoryShowsWhileEitherBadgeIsOn() throws {
        let view = StatusItemBeaconAccessoryView(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
        XCTAssertTrue(view.isHidden)
        view.conflict = StatusItemConflictBadge(try Self.alarm(1))
        XCTAssertFalse(view.isHidden)
        view.count = 2
        view.conflict = nil
        XCTAssertFalse(view.isHidden)
        view.count = 0
        XCTAssertTrue(view.isHidden)
        XCTAssertNil(view.hitTest(NSPoint(x: 16, y: 5)))
    }

    func testTooltipAndVoiceOverNameBothBadges() throws {
        let one = StatusItemPresentation(
            isBobResolved: true, snoozeCount: 2, conflict: try Self.alarm(1))
        XCTAssertEqual(
            one.toolTip,
            "Bob Mac Capture — 1 change set aside by sync — 2 snoozed tasks ready")
        XCTAssertEqual(
            one.accessibilityLabel,
            "Bob Mac Capture, 1 change set aside by sync, 2 snoozed tasks ready")
        XCTAssertEqual(
            StatusItemPresentation(
                isBobResolved: true, conflict: try Self.alarm(0, halted: true)
            ).toolTip,
            "Bob Mac Capture — sync stopped")
    }

    // MARK: - Menu

    private func titles(_ menu: NSMenu) -> [String] { menu.items.map(\.title) }

    func testConflictRowsComeAndGoWithTheAlarm() throws {
        let menu = AppDelegate.makeStatusMenu()
        let healthy = titles(menu)
        var frames: [StatusItemFrame] = []
        let controller = StatusItemController(render: { frames.append($0) }, menu: menu)
        controller.update(isBobResolved: true)

        let one = try Self.alarm(1)
        controller.setConflict(one)
        controller.setConflict(one)
        XCTAssertEqual(frames.count, 2, "the same alarm redraws nothing")
        XCTAssertEqual(frames.last?.conflictBadge, StatusItemConflictBadge(one))
        XCTAssertEqual(
            titles(menu),
            ["Review Conflicts…", "Or run bob conflicts in a terminal", ""] + healthy)
        XCTAssertEqual(menu.items[0].subtitle, "Lost in sync: Order seed trays · garden")
        XCTAssertEqual(menu.items[0].action, #selector(AppDelegate.reviewConflicts))
        XCTAssertNil(menu.items[1].action)

        // A missing bob still leads the menu, and both badges survive the change.
        controller.setSnoozeCount(2)
        controller.setConflict(try Self.alarm(2, halted: true))
        controller.update(isBobResolved: false)
        XCTAssertEqual(
            Array(titles(menu).prefix(6)),
            [
                "bob Not Resolved — Open Settings…", "", "Review Conflicts…",
                "Open Sync Runbook…", "Or run bob conflicts in a terminal", "",
            ])
        XCTAssertEqual(frames.last?.conflictBadge?.text, "!")
        XCTAssertEqual(frames.last?.snoozeCount, 2)

        controller.update(isBobResolved: true)
        controller.setConflict(nil)
        XCTAssertEqual(titles(menu), healthy)
        XCTAssertNil(frames.last?.conflictBadge)
    }

    func testThePulseKeepsTheBadge() async throws {
        var frames: [StatusItemFrame] = []
        let controller = StatusItemController(
            render: { frames.append($0) }, menu: AppDelegate.makeStatusMenu(),
            reduceMotion: { false }, sleep: { _ in await Task.yield() })
        controller.setConflict(try Self.alarm(3))
        controller.playCaptureLandedPulse()
        await controller.pulseTask?.value
        XCTAssertTrue(frames.allSatisfy { $0.conflictBadge?.text == "3" })
    }

    // MARK: - Key

    private func press(
        _ modifiers: NSEvent.ModifierFlags, isRepeat: Bool = false,
        context: CaptureKeyRoutingContext = CaptureKeyRoutingContext()
    ) throws -> CaptureKeyCommand? {
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: 0, context: nil, characters: "c",
                charactersIgnoringModifiers: "c", isARepeat: isRepeat, keyCode: 8))
        return CaptureKeyCommandRouter().command(for: event, context: context)
    }

    func testShiftCommandCReviewsAndTheOtherCKeysStay() throws {
        XCTAssertEqual(try press([.command, .shift]), .reviewConflicts)
        XCTAssertEqual(try press([.command, .shift, .capsLock]), .reviewConflicts)
        XCTAssertEqual(try press([.command, .shift], isRepeat: true), .consumeKey)
        XCTAssertNil(try press(.command), "Command-C still copies")
        XCTAssertEqual(try press(.control), .stashDraftAndClose)
        XCTAssertNil(
            try press(
                [.command, .shift], context: CaptureKeyRoutingContext(taskIDPromptVisible: true)),
            "a prompt keeps its keys")
    }

    // MARK: - Band

    private func agenda(
        _ name: String, _ alarm: ConflictAlarm?
    ) throws -> CaptureAgendaPresentation {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        let snapshot = try JSONDecoder().decode(
            CaptureAgendaSnapshot.self, from: Data(contentsOf: url))
        return CaptureAgendaPresentation(
            snapshot: snapshot, today: snapshot.date ?? "", now: nil, conflict: alarm)
    }

    private func alarms() throws -> [(String, ConflictAlarm)] {
        let long = String(repeating: "Order the seed trays for the greenhouse ", count: 6)
        return try [
            ("one", Self.alarm(1)), ("long", Self.alarm(1, title: long)),
            ("three", Self.alarm(3)), ("stale", Self.alarm(1, failures: 2)),
            ("stopped", Self.alarm(2, halted: true)),
            ("stopped-empty", Self.alarm(0, halted: true)),
            ("unknown", Self.alarm(0, failures: 1)),
        ]
    }

    func testTheBandIsOneRowOfThePlannedHeight() throws {
        for (name, alarm) in try alarms() {
            for contentWidth in [724, 584] as [CGFloat] {
                let width = contentWidth - 2 * CGFloat(CaptureAgendaLayoutMetrics.panePadding)
                let presentation = try agenda("agenda-heavy.json", alarm)
                let plan = CaptureAgendaHeightResolver.resolve(
                    presentation: presentation, budget: 533, expanded: [], width: width,
                    measurer: CaptureAgendaRowMeasurer())
                XCTAssertEqual(plan.rows.first?.kind, .conflict, name)
                XCTAssertFalse(plan.overflows, "the agenda folds to make room: \(name)")

                let host = NSHostingView(
                    rootView: CaptureAgendaRowsView(plan: plan, presentation: presentation)
                        .frame(width: width))
                host.layoutSubtreeIfNeeded()
                XCTAssertEqual(
                    host.fittingSize.height, CGFloat(plan.totalHeight), accuracy: 2, name)

                let band = CaptureAgendaRowMeasurer().height(
                    for: try XCTUnwrap(presentation.conflictRow), role: .later, at: width)
                XCTAssertLessThan(band, 36, "one line, however long the title: \(name)")
                XCTAssertNil(
                    CaptureAgendaChipMap.targets(presentation: presentation, plan: plan)[0])
            }
        }
    }

    /// Set `BOB_MAC_CAPTURE_RENDER_DIR` to write the review images.
    func testRenderConflictBandAndBadgeToPNG() throws {
        guard let path = ProcessInfo.processInfo.environment["BOB_MAC_CAPTURE_RENDER_DIR"],
            !path.isEmpty
        else {
            throw XCTSkip("Set BOB_MAC_CAPTURE_RENDER_DIR to render the conflict images.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        for (name, alarm) in try alarms() {
            let presentation = try agenda("agenda-current.json", alarm)
            for width in [724, 584] as [CGFloat] {
                let plan = CaptureAgendaHeightResolver.resolve(
                    presentation: presentation, budget: 533, expanded: [],
                    width: width - 2 * CGFloat(CaptureAgendaLayoutMetrics.panePadding),
                    measurer: CaptureAgendaRowMeasurer())
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    try RenderFixtureWriter.write(
                        CaptureAgendaPaneView(plan: plan, presentation: presentation),
                        name: "conflict-band-\(name)-\(Int(width))", width: width,
                        appearance: appearance)
                }
            }
        }
        // Each badge beside the glyph at 8x, alone and with the amber one.
        let badges = try [
            Self.alarm(1), Self.alarm(12), Self.alarm(0, halted: true),
            Self.alarm(1, failures: 2), Self.alarm(0, failures: 1),
        ]
        let cell = 144
        for (name, backdrop) in [("light", NSColor.white), ("dark", NSColor.black)] {
            let rep = try XCTUnwrap(
                NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: cell * badges.count, pixelsHigh: cell * 2,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            backdrop.setFill()
            NSRect(x: 0, y: 0, width: cell * badges.count, height: cell * 2).fill()
            for (index, alarm) in badges.enumerated() {
                for row in 0..<2 {
                    let rect = NSRect(x: index * cell, y: row * cell, width: cell, height: cell)
                    let glyph = StatusItemGlyph.image(for: .ready)
                    let tinted = NSImage(size: glyph.size, flipped: false) { bounds in
                        glyph.draw(in: bounds)
                        (name == "light" ? NSColor.black : .white).set()
                        bounds.fill(using: .sourceAtop)
                        return true
                    }
                    tinted.draw(in: rect)
                    if row == 1 {
                        StatusItemBeaconGlyph.image(count: 2).draw(in: rect)
                    }
                    StatusItemConflictGlyph.image(StatusItemConflictBadge(alarm)).draw(in: rect)
                }
            }
            NSGraphicsContext.restoreGraphicsState()
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(
                to: directory.appendingPathComponent("conflict-badge-\(name).png"))
        }
    }
}
