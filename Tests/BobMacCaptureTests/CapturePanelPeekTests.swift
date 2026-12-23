import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

@MainActor
final class CapturePanelPeekTests: XCTestCase {
    func testPeekSettingDefaultsOnAndPersists() {
        let suiteName = "CapturePanelPeekTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.capturePeekEnabled)
        settings.capturePeekEnabled = false
        XCTAssertFalse(AppSettings(defaults: defaults).capturePeekEnabled)
    }

    func testThePanelIsSolidUntilItPeeks() {
        let panel = CapturePanelController(model: CapturePanelModel()).makePanelIfNeeded()
        defer { panel.orderOut(nil) }

        XCTAssertTrue(panel.isOpaque)
        XCTAssertEqual(panel.backgroundColor, .windowBackgroundColor)
        XCTAssertEqual(panel.alphaValue, 1)
    }

    func testEveryExitRestoresThePanel() throws {
        let exits: [(name: String, run: (Harness) throws -> Void)] = [
            ("option up", { try $0.sendFlags([]) }),
            ("another modifier", { try $0.sendFlags([.option, .command]) }),
            ("key", { _ = $0.controller.handleMonitoredEvent(try $0.key("a", code: 0)) }),
            ("escape", { _ = $0.controller.handleMonitoredEvent(try $0.key("\u{1b}", code: 53)) }),
            ("left click", { try $0.sendMouseDown(.leftMouseDown) }),
            ("right click", { try $0.sendMouseDown(.rightMouseDown) }),
            ("other click", { try $0.sendMouseDown(.otherMouseDown) }),
            (
                "resign key",
                {
                    $0.controller.windowDidResignKey(
                        Notification(name: NSWindow.didResignKeyNotification))
                }
            ),
            ("hide", { $0.model.panelDismisser() }),
            (
                "close",
                {
                    $0.controller.windowWillClose(
                        Notification(name: NSWindow.willCloseNotification))
                }
            ),
            ("submit", { $0.model.isSubmitting = true }),
            ("setting off", { $0.controller.setPeekEnabled(false) }),
            ("show", { $0.controller.show() }),
        ]
        for exit in exits {
            let harness = makeHarness()
            defer { harness.panel.orderOut(nil) }
            try harness.peek()
            XCTAssertEqual(harness.panel.alphaValue, 0.12, accuracy: 0.01, exit.name)
            XCTAssertFalse(harness.panel.ignoresMouseEvents, exit.name)

            try exit.run(harness)

            XCTAssertEqual(harness.panel.alphaValue, 1, exit.name)
            XCTAssertNotEqual(harness.controller.peek.state, .peeking, exit.name)
        }
    }

    func testKeyRestoresBeforeRoutingAndStillReachesTheEditor() throws {
        let harness = makeHarness()
        defer { harness.panel.orderOut(nil) }
        harness.editor.setSelectedRange(NSRange(location: 0, length: 0))

        // Control-L is routed by the panel and moves the caret, so its selection change shows the
        // panel's opacity at the moment the key took effect.
        try harness.peek()
        var alphaWhenRouted: CGFloat?
        let panel = harness.panel
        let observer = NotificationCenter.default.addObserver(
            forName: NSTextView.didChangeSelectionNotification,
            object: harness.editor,
            queue: nil
        ) { _ in
            MainActor.assumeIsolated { alphaWhenRouted = panel.alphaValue }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        let controlL = try harness.key("\u{c}", code: 37, modifiers: .control)
        XCTAssertNil(harness.controller.handleMonitoredEvent(controlL))
        XCTAssertEqual(harness.editor.selectedRange(), NSRange(location: 4, length: 0))
        XCTAssertEqual(alphaWhenRouted, 1)

        // A plain character is handed back to AppKit for the editor to insert.
        try harness.sendFlags([])
        try harness.peek()
        let plain = try harness.key("a", code: 0)
        let routed = try XCTUnwrap(harness.controller.handleMonitoredEvent(plain))
        XCTAssertTrue(routed === plain)
        XCTAssertEqual(harness.panel.alphaValue, 1)
        harness.editor.insertText(
            routed.characters ?? "",
            replacementRange: harness.editor.selectedRange()
        )
        XCTAssertEqual(harness.editor.string, "foo abar")
    }

    func testAKeyDuringTheFadeCannotLeaveThePanelGhosted() async throws {
        let harness = makeHarness(reduceMotion: false)
        defer { harness.panel.orderOut(nil) }
        harness.panel.orderFrontRegardless()

        try harness.peek()
        _ = harness.controller.handleMonitoredEvent(try harness.key("a", code: 0))
        XCTAssertEqual(harness.panel.alphaValue, 1)
        for _ in 0..<15 {
            try await Task.sleep(nanoseconds: 20_000_000)
            XCTAssertEqual(harness.panel.alphaValue, 1)
        }
    }

    func testTheArmingTimerFadesThePanel() async throws {
        let harness = makeHarness(reduceMotion: false)
        defer { harness.panel.orderOut(nil) }
        harness.panel.orderFrontRegardless()
        harness.controller.peek.now = { ProcessInfo.processInfo.systemUptime }

        try harness.sendFlags(.option)
        XCTAssertEqual(harness.panel.alphaValue, 1)
        for _ in 0..<250 where harness.panel.alphaValue > 0.13 {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(harness.controller.peek.state, .peeking)
        XCTAssertEqual(harness.panel.alphaValue, 0.12, accuracy: 0.01)
    }

    func testAReleaseTheMonitorHasNotDeliveredYetStopsThePeek() throws {
        let harness = makeHarness()
        defer { harness.panel.orderOut(nil) }

        try harness.sendFlags(.option)
        harness.liveFlags = []
        try harness.elapseArmDelay()

        XCTAssertEqual(harness.controller.peek.state, .readable)
        XCTAssertEqual(harness.panel.alphaValue, 1)
    }

    func testDisabledSettingShowWithOptionHeldAndMarkedTextNeverArm() throws {
        let disabled = makeHarness()
        defer { disabled.panel.orderOut(nil) }
        disabled.controller.setPeekEnabled(false)
        try disabled.sendFlags(.option)
        XCTAssertEqual(disabled.controller.peek.state, .readable)

        let shown = makeHarness()
        defer { shown.panel.orderOut(nil) }
        shown.liveFlags = .option
        shown.controller.windowDidBecomeKey(
            Notification(name: NSWindow.didBecomeKeyNotification))
        try shown.sendFlags(.option)
        XCTAssertEqual(shown.controller.peek.state, .suppressed)

        let composing = makeHarness()
        defer { composing.panel.orderOut(nil) }
        composing.editor.setMarkedText(
            "é",
            selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: 0, length: 0)
        )
        XCTAssertTrue(composing.editor.hasMarkedText())
        try composing.sendFlags(.option)
        XCTAssertEqual(composing.controller.peek.state, .suppressed)
    }

    func testPeekPublishesNothingFromTheModel() throws {
        let harness = makeHarness()
        defer { harness.panel.orderOut(nil) }
        var published = 0
        let subscription = harness.model.objectWillChange.sink { published += 1 }

        try harness.peek()
        try harness.sendFlags([])

        XCTAssertEqual(published, 0)
        withExtendedLifetime(subscription) {}
    }

    private func makeHarness(reduceMotion: Bool = true) -> Harness {
        Harness(reduceMotion: reduceMotion)
    }

    /// A hosted panel with a plain editor, a hand-driven clock, and fake live modifiers.
    @MainActor
    private final class Harness {
        let model = CapturePanelModel()
        let controller: CapturePanelController
        let panel: NSPanel
        let editor = NSTextView()
        var liveFlags: NSEvent.ModifierFlags = []
        private var time: TimeInterval = 100

        init(reduceMotion: Bool) {
            controller = CapturePanelController(model: model, reduceMotion: { reduceMotion })
            panel = controller.makePanelIfNeeded()
            editor.isEditable = true
            editor.string = "foo bar"
            panel.contentView = editor
            XCTAssertTrue(panel.makeFirstResponder(editor))
            controller.peek.now = { [weak self] in self?.time ?? 0 }
            controller.peek.currentModifierFlags = { [weak self] in self?.liveFlags ?? [] }
        }

        func peek() throws {
            try sendFlags(.option)
            try elapseArmDelay()
            XCTAssertEqual(controller.peek.state, .peeking)
        }

        func elapseArmDelay() throws {
            guard case .armed(let generation) = controller.peek.state else {
                return XCTFail("Option alone should arm")
            }
            time += CapturePeekDefaults.armDelay
            controller.peek.armElapsed(generation: generation)
        }

        func sendFlags(_ flags: NSEvent.ModifierFlags) throws {
            liveFlags = flags
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .flagsChanged, location: .zero, modifierFlags: flags,
                    timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                    characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                    keyCode: 58
                ))
            XCTAssertTrue(controller.handleMonitoredEvent(event) === event)
        }

        func sendMouseDown(_ type: NSEvent.EventType) throws {
            let event = try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type, location: .zero, modifierFlags: .option,
                    timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: 1
                ))
            XCTAssertTrue(controller.handleMonitoredEvent(event) === event)
        }

        func key(
            _ characters: String,
            code: UInt16,
            modifiers: NSEvent.ModifierFlags = []
        ) throws -> NSEvent {
            try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers,
                    timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                    characters: characters, charactersIgnoringModifiers: characters,
                    isARepeat: false, keyCode: code
                ))
        }
    }
}
