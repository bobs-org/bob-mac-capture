import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Panel key-event coverage for deleting recent templates on the Control-T shelf
/// through `HostedCaptureEditor` and `fake-bob`.
@MainActor
final class CaptureTemplateShelfDeleteHostedTests: XCTestCase {
    func testHeldControlDRepeatsKeepRowArmedAndBackspaceOrAtCancels() async throws {
        let recordURL = temporaryURL("hosted-template-delete-cancel")
        defer { try? FileManager.default.removeItem(at: recordURL) }
        let hosted = try HostedCaptureEditor(
            "Buy mi|lk",
            recordURL: recordURL,
            environment: [
                "FAKE_BOB_TEMPLATES_LIST_FIXTURE": "capture-templates-list-populated.json",
                "FAKE_BOB_TEMPLATES_DELETE_FIXTURE": "capture-templates-delete.json",
            ]
        )
        defer { hosted.close() }

        hosted.model.savedTemplateShelf.refresh(reason: .launch)
        await waitUntil { hosted.model.savedTemplateShelf.count == 3 }

        XCTAssertNil(hosted.controller.routeKeyDown(controlT()))
        XCTAssertTrue(hosted.model.isTemplateShelfPresented)
        XCTAssertEqual(hosted.shown, "Buy mi|lk")

        XCTAssertNil(hosted.controller.routeKeyDown(controlD()))
        XCTAssertEqual(hosted.model.armedDeleteTemplateID, "3e96cbec7865")
        XCTAssertEqual(hosted.model.statusText, "Press ⌃D again to delete template 1")
        XCTAssertEqual(hosted.shown, "Buy mi|lk")

        for _ in 0..<5 {
            XCTAssertNil(hosted.controller.routeKeyDown(controlD(isARepeat: true)))
            XCTAssertEqual(hosted.model.armedDeleteTemplateID, "3e96cbec7865")
            XCTAssertEqual(hosted.model.templateShelfCount, 3)
            XCTAssertEqual(hosted.shown, "Buy mi|lk")
        }
        XCTAssertEqual(deleteLines(in: hosted.record), [])

        XCTAssertNil(hosted.controller.routeKeyDown(backspace()))
        XCTAssertNil(hosted.model.armedDeleteTemplateID)
        XCTAssertEqual(hosted.model.statusText, "Template kept")
        XCTAssertTrue(hosted.model.isTemplateShelfPresented)
        XCTAssertEqual(hosted.shown, "Buy mi|lk")

        XCTAssertNil(hosted.controller.routeKeyDown(backspace(.option)))
        XCTAssertNil(hosted.controller.routeKeyDown(backspace(.command)))
        XCTAssertEqual(hosted.shown, "Buy mi|lk")

        XCTAssertNil(hosted.controller.routeKeyDown(controlD()))
        XCTAssertEqual(hosted.model.armedDeleteTemplateID, "3e96cbec7865")
        XCTAssertNil(hosted.controller.routeKeyDown(shiftAt()))
        XCTAssertNil(hosted.model.armedDeleteTemplateID)
        XCTAssertEqual(hosted.model.statusText, "Template kept")
        XCTAssertTrue(hosted.model.isTemplateShelfPresented)
        XCTAssertEqual(hosted.shown, "Buy mi|lk")

        XCTAssertNil(hosted.controller.routeKeyDown(controlD()))
        XCTAssertEqual(hosted.model.armedDeleteTemplateID, "3e96cbec7865")
        XCTAssertNil(hosted.controller.routeKeyDown(controlLeftBracket()))
        XCTAssertNil(hosted.model.armedDeleteTemplateID)
        XCTAssertEqual(hosted.model.statusText, "Template kept")
        XCTAssertTrue(hosted.model.isTemplateShelfPresented)
        XCTAssertEqual(hosted.shown, "Buy mi|lk")
        XCTAssertEqual(deleteLines(in: hosted.record), [])
    }

    func testTwoFreshControlDPressesDeleteThroughFakeBobAndStayGoneAfterRefresh() async throws {
        let recordURL = temporaryURL("hosted-template-delete-confirm")
        defer { try? FileManager.default.removeItem(at: recordURL) }
        defer {
            try? FileManager.default.removeItem(
                at: URL(fileURLWithPath: recordURL.path + ".templates-deleted")
            )
        }
        let hosted = try HostedCaptureEditor(
            "Buy mi|lk",
            recordURL: recordURL,
            environment: [
                "FAKE_BOB_TEMPLATES_LIST_FIXTURE": "capture-templates-list-populated.json",
                "FAKE_BOB_TEMPLATES_LIST_AFTER_DELETE_FIXTURE":
                    "capture-templates-list-after-delete.json",
                "FAKE_BOB_TEMPLATES_DELETE_FIXTURE": "capture-templates-delete.json",
            ]
        )
        defer { hosted.close() }

        let shelf = hosted.model.savedTemplateShelf
        shelf.refresh(reason: .launch)
        await waitUntil { shelf.count == 3 && shelf.lastRefreshedAt != nil }

        XCTAssertNil(hosted.controller.routeKeyDown(controlT()))
        XCTAssertTrue(hosted.model.isTemplateShelfPresented)
        XCTAssertEqual(hosted.shown, "Buy mi|lk")

        XCTAssertNil(hosted.controller.routeKeyDown(controlD()))
        XCTAssertEqual(hosted.model.armedDeleteTemplateID, "3e96cbec7865")
        XCTAssertEqual(hosted.shown, "Buy mi|lk")

        let beforeRefresh = try XCTUnwrap(shelf.lastRefreshedAt)
        XCTAssertNil(hosted.controller.routeKeyDown(controlD()))
        XCTAssertEqual(hosted.model.statusText, "Template deleted")
        XCTAssertEqual(hosted.shown, "Buy mi|lk")

        await waitUntil {
            (shelf.lastRefreshedAt.map { $0 > beforeRefresh } ?? false)
                && self.deleteLines(in: hosted.record).count == 1
        }
        XCTAssertEqual(
            deleteLines(in: hosted.record),
            ["argv=capture-templates delete 3e96cbec7865 --format json"]
        )
        XCTAssertFalse(shelf.templates.contains { $0.id == "3e96cbec7865" })
        XCTAssertEqual(hosted.model.templateShelfCount, 2)
        XCTAssertEqual(hosted.model.selectedTemplateEntry?.id, "a132f04b26f3")
        XCTAssertEqual(hosted.shown, "Buy mi|lk")
    }

    func testDeletingOnlyRowSwallowsRepeatsAfterCloseThenAllowsFreshControlD() async throws {
        let recordURL = temporaryURL("hosted-template-delete-last")
        defer { try? FileManager.default.removeItem(at: recordURL) }
        defer {
            try? FileManager.default.removeItem(
                at: URL(fileURLWithPath: recordURL.path + ".templates-deleted")
            )
        }
        let hosted = try HostedCaptureEditor(
            "Buy mi|lk",
            recordURL: recordURL,
            environment: [
                "FAKE_BOB_TEMPLATES_LIST_FIXTURE": "capture-templates-list-after-new.json",
                "FAKE_BOB_TEMPLATES_LIST_AFTER_DELETE_FIXTURE": "capture-templates-list-empty.json",
                "FAKE_BOB_TEMPLATES_DELETE_FIXTURE": "capture-templates-delete.json",
            ]
        )
        defer { hosted.close() }

        let shelf = hosted.model.savedTemplateShelf
        shelf.refresh(reason: .launch)
        await waitUntil { shelf.count == 1 && shelf.lastRefreshedAt != nil }

        XCTAssertNil(hosted.controller.routeKeyDown(controlT()))
        XCTAssertTrue(hosted.model.isTemplateShelfPresented)
        XCTAssertEqual(hosted.shown, "Buy mi|lk")

        XCTAssertNil(hosted.controller.routeKeyDown(controlD()))
        XCTAssertEqual(hosted.model.armedDeleteTemplateID, "24370f765a9b")
        XCTAssertEqual(hosted.shown, "Buy mi|lk")

        let beforeRefresh = try XCTUnwrap(shelf.lastRefreshedAt)
        XCTAssertNil(hosted.controller.routeKeyDown(controlD()))
        XCTAssertFalse(hosted.model.isTemplateShelfPresented)
        XCTAssertEqual(hosted.model.statusText, "Template deleted · shelf is empty")
        XCTAssertEqual(hosted.shown, "Buy mi|lk")

        for _ in 0..<5 {
            XCTAssertNil(hosted.controller.routeKeyDown(controlD(isARepeat: true)))
            XCTAssertEqual(hosted.shown, "Buy mi|lk")
        }

        XCTAssertNotNil(hosted.controller.routeKeyDown(controlD()))
        XCTAssertEqual(hosted.shown, "Buy mi|lk")

        await waitUntil {
            (shelf.lastRefreshedAt.map { $0 > beforeRefresh } ?? false)
                && self.deleteLines(in: hosted.record).count == 1
        }
        XCTAssertEqual(
            deleteLines(in: hosted.record),
            ["argv=capture-templates delete 24370f765a9b --format json"]
        )
        XCTAssertTrue(shelf.isEmpty)
        XCTAssertEqual(hosted.shown, "Buy mi|lk")
    }

    private func controlT() -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .control,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: "\u{14}",
            charactersIgnoringModifiers: "t",
            isARepeat: false,
            keyCode: 17
        )!
    }

    private func controlD(
        _ modifiers: NSEvent.ModifierFlags = .control,
        isARepeat: Bool = false
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: "\u{4}",
            charactersIgnoringModifiers: "d",
            isARepeat: isARepeat,
            keyCode: 2
        )!
    }

    private func backspace(_ modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: "\u{7f}",
            charactersIgnoringModifiers: "\u{7f}",
            isARepeat: false,
            keyCode: 51
        )!
    }

    private func shiftAt() -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .shift,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: "@",
            charactersIgnoringModifiers: "2",
            isARepeat: false,
            keyCode: 19
        )!
    }

    private func controlLeftBracket() -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .control,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: "\u{1b}",
            charactersIgnoringModifiers: "[",
            isARepeat: false,
            keyCode: 33
        )!
    }

    private func deleteLines(in record: String) -> [Substring] {
        record.split(separator: "\n").filter {
            $0.hasPrefix("argv=capture-templates delete ")
        }
    }

    private func temporaryURL(_ name: String) -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("bob-mac-capture-\(name)-\(UUID().uuidString)")
    }

    private func waitUntil(
        timeout: Duration = .seconds(5),
        file: StaticString = #filePath,
        line: UInt = #line,
        predicate: @escaping () -> Bool
    ) async {
        let deadline = ContinuousClock.now + timeout
        while !predicate(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        if !predicate() {
            XCTFail("Condition not met before timeout", file: file, line: line)
        }
    }
}
