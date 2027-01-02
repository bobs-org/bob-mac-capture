import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// The machine rows in the status menu: their place, their words, and how they
/// change while the menu is open.
@MainActor
final class MachineCapacityMenuTests: XCTestCase {
    private static let now = ISO8601DateFormatter().date(from: "2026-12-28T20:40:20Z")!

    private static let fixtures = [
        "three", "states", "auto", "auto-full", "auto-failed", "auto-offline",
    ]

    private func rows(_ fixture: String) throws -> [MachineCapacityRow] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/capacity/\(fixture).json")
        return try JSONDecoder().decode(MachineCapacityReport.self, from: Data(contentsOf: url))
            .rows(at: Self.now)
    }

    private func titles(_ menu: NSMenu) -> [String] { menu.items.map(\.title) }

    private func capacityItems(_ menu: NSMenu) -> [NSMenuItem] {
        menu.items.filter { $0.tag == StatusItemController.capacityRowTag }
    }

    func testRowsSitAboveTheEverydayOnesAndLeaveWithTheMachines() throws {
        let menu = AppDelegate.makeStatusMenu()
        let everyday = titles(menu)
        let capacity = MachineCapacityMenu(menu: menu, now: { Self.now })
        capacity.rows = try rows("three")
        XCTAssertEqual(
            titles(menu),
            [
                "athena, 1 free, 22% free, 6.25 of 8 in use, 2 queued",
                "apollo, 0 free, 15% free, 4.25 of 5 in use, "
                    + "0.75 unit free, so a default agent would queue",
                "mac, 2 free, 100% free, 0 of 2 in use",
                "Updated 20 seconds ago",
                "",
            ] + everyday)
        capacity.rows = []
        XCTAssertEqual(titles(menu), everyday, "no machines means no rows")
    }

    func testBothWarningsStayAboveTheMachinesInAnyOrder() throws {
        let menu = AppDelegate.makeStatusMenu()
        let controller = StatusItemController(render: { _ in }, menu: menu)
        let capacity = MachineCapacityMenu(menu: menu, now: { Self.now })
        let alarm = try ConflictBadgeTests.alarm(1)
        let three = try rows("three")

        func order() -> [Int] {
            menu.items.map(\.tag).filter { $0 != 0 }
                .reduce(into: []) { if $0.last != $1 { $0.append($1) } }
        }
        let expected = [
            StatusItemController.issueRowTag, StatusItemController.conflictRowTag,
            StatusItemController.capacityRowTag,
        ]
        let steps: [() -> Void] = [
            { capacity.rows = three }, { controller.setConflict(alarm) },
            { controller.update(isBobResolved: false) },
        ]
        for sequence in [[0, 1, 2], [2, 1, 0], [1, 0, 2], [2, 0, 1]] {
            for step in sequence {
                steps[step]()
            }
            XCTAssertEqual(order(), expected, "\(sequence)")
            capacity.rows = []
            controller.setConflict(nil)
            controller.update(isBobResolved: true)
            XCTAssertEqual(order(), [])
        }
    }

    func testAnOpenMenuChangesInPlace() throws {
        // AppKit makes event tracking a common run loop mode.
        _ = NSApplication.shared
        let menu = AppDelegate.makeStatusMenu()
        var date = Self.now
        let capacity = MachineCapacityMenu(menu: menu, now: { date })
        var opened = 0
        capacity.onOpen = { opened += 1 }
        capacity.rows = try rows("three")
        let items = capacityItems(menu)

        capacity.menuWillOpen(menu)
        XCTAssertEqual(opened, 1)
        date = date.addingTimeInterval(3)
        // The age ticks in the mode an open menu runs.
        let deadline = Date().addingTimeInterval(5)
        while items[3].title != "Updated 23 seconds ago", Date() < deadline {
            RunLoop.main.run(mode: .eventTracking, before: Date().addingTimeInterval(0.2))
        }
        XCTAssertEqual(items[3].title, "Updated 23 seconds ago")

        let states = try rows("states")
        capacity.rows = Array(states.prefix(3))
        XCTAssertEqual(capacityItems(menu), items, "the same items, with new words")
        XCTAssertTrue(items[0].title.hasPrefix("blocked, blocked"), items[0].title)
        let view = try XCTUnwrap(items[0].view as? MachineCapacityMenuLineView)
        XCTAssertEqual(view.line.machine?.tone, .blocked)
        XCTAssertEqual(view.accessibilityLabel(), items[0].title)
        capacity.menuDidClose(menu)
    }

    func testTheMarkMovesBetweenRowsInPlace() throws {
        let menu = AppDelegate.makeStatusMenu()
        let capacity = MachineCapacityMenu(menu: menu, now: { Self.now })
        capacity.rows = try rows("auto")
        let items = capacityItems(menu)
        XCTAssertEqual(
            items.map(\.title),
            [
                "athena, 11 free, 34% free, 21 of 32 in use",
                "apollo, 7 free, 35% free, 13 of 20 in use, auto",
                "hypnos, 4 free, 100% free, 0 of 4 in use, not automatic",
                "Updated 20 seconds ago",
                "",
            ])
        let views = items.compactMap { $0.view as? MachineCapacityMenuLineView }
        func marks() -> [Bool] { views.map { $0.line.pickText(dark: false) != nil } }
        XCTAssertEqual(marks(), [false, true, false, false])
        XCTAssertEqual(views[1].frame.height, 22)

        capacity.rows = try rows("auto-full")
        XCTAssertEqual(capacityItems(menu), items)
        XCTAssertEqual(marks(), [false, true, false, false])
        XCTAssertEqual(views[1].line.captions, ["all full, shortest line"])
        XCTAssertEqual(views[1].frame.height, 37, "the reason gets its own line")

        capacity.rows = try rows("auto").enumerated().map { index, row in
            MachineCapacityRow(
                name: row.name, hue: row.hue, face: row.face, note: row.note, asOf: row.asOf,
                auto: index == 0 ? .picked(note: nil) : nil)
        }
        XCTAssertEqual(capacityItems(menu), items, "an open menu never loses its place")
        XCTAssertEqual(marks(), [true, false, false, false])
        XCTAssertEqual(views[1].frame.height, 22)
        XCTAssertTrue(items[0].title.hasSuffix(", auto"), items[0].title)
    }

    func testARowCanCarryItsOwnNoteAndThePicks() throws {
        let row = try XCTUnwrap(rows("three").dropFirst().first)
        let both = MachineCapacityRow(
            name: row.name, hue: row.hue, face: row.face, note: row.note, asOf: row.asOf,
            auto: .picked(note: "all full, shortest line"))
        let line = MachineCapacityMenuLine.machine(both, at: Self.now)
        XCTAssertEqual(
            line.captions,
            ["0.75 unit free, so a default agent would queue", "all full, shortest line"])
        let columns = MachineCapacityMenuColumns([line])
        let view = MachineCapacityMenuLineView(line: line, columns: columns)
        XCTAssertEqual(view.frame.height, 52)
        for caption in line.captionTexts {
            XCTAssertLessThanOrEqual(columns.headline + caption.size().width, view.frame.width)
        }
        XCTAssertLessThanOrEqual(columns.trailing(line), view.frame.width)
    }

    func testWithoutTheNewFieldsTheRowsMeasureAsBefore() throws {
        for fixture in ["three", "states"] {
            let lines = try rows(fixture).map { row in
                let face = MachineCapacityFace(
                    tone: row.face.tone, glance: row.face.glance, used: row.face.used,
                    limit: row.face.limit, headline: row.face.headline, detail: row.face.detail)
                return MachineCapacityMenuLine.machine(
                    MachineCapacityRow(
                        name: row.name, hue: row.hue, face: face, note: row.note, asOf: row.asOf),
                    at: Self.now)
            }
            let columns = MachineCapacityMenuColumns(lines)
            XCTAssertEqual(columns.percentWidth, 0)
            let headline = lines.compactMap { $0.headlineText?.size().width }.max() ?? 0
            XCTAssertEqual(
                columns.detail,
                columns.headline + headline.rounded(.up) + MachineCapacityMenuColumns.gap)
            for line in lines {
                let view = MachineCapacityMenuLineView(line: line, columns: columns)
                let detail = columns.detail + (line.detailText?.size().width ?? 0)
                let note = columns.headline + (line.captionTexts.first?.size().width ?? 0)
                XCTAssertEqual(
                    view.frame.width,
                    (max(detail, note) + MachineCapacityMenuColumns.inset).rounded(.up))
            }
        }
    }

    func testEveryLineFitsItsViewAndShowsItsWords() throws {
        for fixture in Self.fixtures {
            let menu = AppDelegate.makeStatusMenu()
            let capacity = MachineCapacityMenu(menu: menu, now: { Self.now })
            capacity.rows = try rows(fixture)
            let lines = capacityItems(menu).compactMap {
                ($0.view as? MachineCapacityMenuLineView)?.line
            }
            for item in capacityItems(menu).dropLast() {
                let view = try XCTUnwrap(item.view as? MachineCapacityMenuLineView)
                let columns = MachineCapacityMenuColumns(lines)
                if let detail = view.line.detailText {
                    XCTAssertLessThanOrEqual(
                        columns.detail + detail.size().width, view.frame.width, item.title)
                    if columns.auto > columns.detail {
                        XCTAssertLessThan(
                            columns.detail + detail.size().width, columns.auto, item.title)
                    }
                }
                if let percent = view.line.percentText(dark: true) {
                    XCTAssertLessThanOrEqual(
                        percent.size().width + 2 * MachineCapacityMenuBadge.percentPadding,
                        columns.percentWidth, item.title)
                }
                if view.line.machine != nil {
                    XCTAssertLessThanOrEqual(
                        columns.trailing(view.line), view.frame.width, item.title)
                }
                XCTAssertGreaterThanOrEqual(view.frame.height, 22)
                XCTAssertNil(item.action)
            }
        }
    }

    /// Set `BOB_MAC_CAPTURE_RENDER_DIR` to write the review images.
    func testRenderCapacityRowsToPNG() throws {
        guard let path = ProcessInfo.processInfo.environment["BOB_MAC_CAPTURE_RENDER_DIR"],
            !path.isEmpty
        else {
            throw XCTSkip("Set BOB_MAC_CAPTURE_RENDER_DIR to render the capacity rows.")
        }
        for fixture in Self.fixtures {
            for (name, appearance) in [
                ("light", NSAppearance.Name.aqua), ("dark", .darkAqua),
            ] {
                let menu = AppDelegate.makeStatusMenu()
                let capacity = MachineCapacityMenu(menu: menu, now: { Self.now })
                capacity.rows = try rows(fixture)
                let items = capacityItems(menu)
                let views = items.compactMap(\.view)
                // A menu item puts its own view back at the origin.
                for item in items {
                    item.view = nil
                }
                let data = try XCTUnwrap(Self.png(views, appearance: appearance))
                try data.write(
                    to: URL(fileURLWithPath: path, isDirectory: true)
                        .appendingPathComponent("capacity-menu-\(fixture)-\(name).png"))
            }
        }
    }

    private final class Backdrop: NSView {
        override func draw(_ dirtyRect: NSRect) {
            NSColor.windowBackgroundColor.setFill()
            bounds.fill()
        }
    }

    private static func png(_ views: [NSView], appearance: NSAppearance.Name) -> Data? {
        let width = views.map(\.frame.width).max() ?? 0
        let height = views.map(\.frame.height).reduce(0, +)
        let backdrop = Backdrop(frame: NSRect(x: 0, y: 0, width: width, height: height))
        backdrop.appearance = NSAppearance(named: appearance)
        var top = height
        for view in views {
            top -= view.frame.height
            view.frame = NSRect(x: 0, y: top, width: width, height: view.frame.height)
            backdrop.addSubview(view)
        }
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(width * 2), pixelsHigh: Int(height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else {
            return nil
        }
        rep.size = backdrop.bounds.size
        backdrop.cacheDisplay(in: backdrop.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}
