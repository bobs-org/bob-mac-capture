import AppKit
import RefsCore
import XCTest

@testable import BobMacCapture

@MainActor
final class HighlightsLinkHintsKeyMonitorTests: XCTestCase {
    func testTapGatingRespectsSettingTrustFrontmostBobPanelsOverlayAndOverride() {
        let center = NotificationCenter()
        let installer = FakeHighlightsLinkHintsTapInstaller()
        var frontmost: String? = "other.app"
        var trusted = true
        var enabled = true
        var bobPanelVisible = false
        var overlayVisible = false
        var expectedID = HighlightsLocator.bundleIdentifier

        let monitor = HighlightsLinkHintsKeyMonitor(
            notificationCenter: center,
            installer: installer,
            frontmostBundleID: { frontmost },
            expectedBundleID: { expectedID },
            isTrusted: { trusted },
            isEnabled: { enabled },
            isAnyBobPanelVisible: { bobPanelVisible },
            isOverlayVisible: { overlayVisible },
            isPDFReadingFocused: { true },
            onTrigger: { _ in }
        )

        monitor.start()
        XCTAssertEqual(installer.installCount, 0)
        XCTAssertFalse(monitor.isTapInstalled)

        frontmost = HighlightsLocator.bundleIdentifier
        monitor.sync()
        XCTAssertEqual(installer.installCount, 1)
        XCTAssertTrue(monitor.isTapInstalled)

        bobPanelVisible = true
        monitor.sync()
        XCTAssertEqual(installer.removeCount, 1)
        XCTAssertFalse(monitor.isTapInstalled)

        bobPanelVisible = false
        monitor.sync()
        XCTAssertEqual(installer.installCount, 2)

        overlayVisible = true
        monitor.sync()
        XCTAssertEqual(installer.removeCount, 2)

        overlayVisible = false
        monitor.sync()
        XCTAssertEqual(installer.installCount, 3)

        trusted = false
        monitor.sync()
        XCTAssertEqual(installer.removeCount, 3)

        trusted = true
        monitor.sync(enabled: false)
        XCTAssertEqual(installer.installCount, 3)

        enabled = false
        monitor.sync()
        XCTAssertEqual(installer.installCount, 3)

        enabled = true
        monitor.sync(enabled: true)
        XCTAssertEqual(installer.installCount, 4)

        let overrideID = "net.highlightsapp.beta"
        monitor.sync(expectedBundleID: overrideID)
        XCTAssertEqual(installer.removeCount, 4)
        frontmost = overrideID
        expectedID = overrideID
        monitor.sync()
        XCTAssertEqual(installer.installCount, 5)

        monitor.stop()
        XCTAssertEqual(installer.removeCount, 5)
        XCTAssertFalse(monitor.isTapInstalled)
    }

    func testWorkspaceNotificationsResyncTapWithoutPrompting() async {
        let center = NotificationCenter()
        let installer = FakeHighlightsLinkHintsTapInstaller()
        var frontmost: String? = HighlightsLocator.bundleIdentifier
        var trusted = true
        var trustChecks = 0

        let monitor = HighlightsLinkHintsKeyMonitor(
            notificationCenter: center,
            installer: installer,
            frontmostBundleID: { frontmost },
            expectedBundleID: { HighlightsLocator.bundleIdentifier },
            isTrusted: {
                trustChecks += 1
                return trusted
            },
            isEnabled: { true },
            isAnyBobPanelVisible: { false },
            isOverlayVisible: { false },
            isPDFReadingFocused: { true },
            onTrigger: { _ in }
        )

        monitor.start()
        XCTAssertEqual(installer.installCount, 1)

        frontmost = "com.apple.finder"
        center.post(name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
        await waitUntil { installer.removeCount == 1 }

        frontmost = HighlightsLocator.bundleIdentifier
        center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        await waitUntil { installer.installCount == 2 }

        trusted = false
        center.post(name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        await waitUntil { installer.removeCount == 2 }

        XCTAssertGreaterThanOrEqual(trustChecks, 3)
        monitor.stop()
    }

    func testModifiedRepeatedAndNonFKeysPassThroughWithoutFocusChecks() {
        let installer = FakeHighlightsLinkHintsTapInstaller()
        var focusChecks = 0
        var triggers: [HighlightsLinkHintMode] = []

        let monitor = HighlightsLinkHintsKeyMonitor(
            notificationCenter: NotificationCenter(),
            installer: installer,
            frontmostBundleID: { HighlightsLocator.bundleIdentifier },
            expectedBundleID: { HighlightsLocator.bundleIdentifier },
            isTrusted: { true },
            isEnabled: { true },
            isAnyBobPanelVisible: { false },
            isOverlayVisible: { false },
            isPDFReadingFocused: {
                focusChecks += 1
                return true
            },
            onTrigger: { triggers.append($0) }
        )
        monitor.start()

        let passThroughEvents: [HighlightsLinkHintsKeyEvent] = [
            keyEvent("g"),
            keyEvent("s"),
            keyEvent(nil),
            keyEvent(""),
            keyEvent("f", isARepeat: true),
            keyEvent("f", command: true),
            keyEvent("f", command: true, option: true),
            keyEvent("f", command: true, control: true),
            keyEvent("f", control: true),
            keyEvent("f", option: true),
            keyEvent("f", function: true),
            keyEvent("f", command: true, shift: true),
        ]

        for event in passThroughEvents {
            XCTAssertFalse(installer.send(event))
        }
        XCTAssertEqual(focusChecks, 0)
        XCTAssertTrue(triggers.isEmpty)
        monitor.stop()
    }

    func testFocusGuardControlsConsumptionAndModeRouting() async {
        let installer = FakeHighlightsLinkHintsTapInstaller()
        var focused = false
        var focusChecks = 0
        var triggers: [HighlightsLinkHintMode] = []

        let monitor = HighlightsLinkHintsKeyMonitor(
            notificationCenter: NotificationCenter(),
            installer: installer,
            frontmostBundleID: { HighlightsLocator.bundleIdentifier },
            expectedBundleID: { HighlightsLocator.bundleIdentifier },
            isTrusted: { true },
            isEnabled: { true },
            isAnyBobPanelVisible: { false },
            isOverlayVisible: { false },
            isPDFReadingFocused: {
                focusChecks += 1
                return focused
            },
            onTrigger: { triggers.append($0) }
        )
        monitor.start()

        XCTAssertFalse(installer.send(keyEvent("f")))
        XCTAssertFalse(installer.send(keyEvent("F", shift: true)))
        XCTAssertEqual(focusChecks, 2)
        XCTAssertTrue(triggers.isEmpty)

        focused = true
        XCTAssertTrue(installer.send(keyEvent("f")))
        XCTAssertTrue(installer.send(keyEvent("F", shift: true)))
        XCTAssertTrue(installer.send(keyEvent("f", shift: true)))
        // Caps Lock uppercase "F" without Shift remains foreground `f`.
        XCTAssertTrue(installer.send(keyEvent("F", shift: false)))

        await waitUntil { triggers.count == 4 }
        XCTAssertEqual(triggers, [.foreground, .backgroundTab, .backgroundTab, .foreground])
        monitor.stop()
    }

    private func keyEvent(
        _ characters: String?,
        command: Bool = false,
        shift: Bool = false,
        option: Bool = false,
        control: Bool = false,
        function: Bool = false,
        isARepeat: Bool = false
    ) -> HighlightsLinkHintsKeyEvent {
        HighlightsLinkHintsKeyEvent(
            charactersIgnoringModifiers: characters,
            command: command,
            shift: shift,
            option: option,
            control: control,
            function: function,
            isARepeat: isARepeat
        )
    }

    private func waitUntil(
        timeout: TimeInterval = 2,
        _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("condition did not become true before timeout")
    }
}

@MainActor
private final class FakeHighlightsLinkHintsTapInstaller: HighlightsLinkHintsTapInstalling {
    private final class Token: HighlightsLinkHintsTapToken {}

    private var handler: (@MainActor (HighlightsLinkHintsKeyEvent) -> Bool)?
    private var token: Token?
    private(set) var installCount = 0
    private(set) var removeCount = 0

    func install(
        handler: @escaping @MainActor (HighlightsLinkHintsKeyEvent) -> Bool
    ) -> HighlightsLinkHintsTapToken? {
        installCount += 1
        let token = Token()
        self.token = token
        self.handler = handler
        return token
    }

    func remove(_ token: HighlightsLinkHintsTapToken) {
        guard self.token === (token as? Token) else { return }
        removeCount += 1
        self.token = nil
        handler = nil
    }

    func send(_ event: HighlightsLinkHintsKeyEvent) -> Bool {
        handler?(event) ?? false
    }
}
