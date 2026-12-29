import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// The machine rows in the status menu: their place, their words, and how they
/// change while the menu is open.
@MainActor
final class MachineCapacityMenuTests: XCTestCase {
    private static let now = ISO8601DateFormatter().date(from: "2026-12-28T20:40:20Z")!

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
                "athena, 1 free, 6.25 of 8 in use, 2 queued",
                "apollo, 0 free, 4.25 of 5 in use, "
                    + "0.75 unit free, so a default agent would queue",
                "mac, 2 free, 0 of 2 in use",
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

    func testEveryLineFitsItsViewAndShowsItsWords() throws {
        for fixture in ["three", "states"] {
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
        for fixture in ["three", "states"] {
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
