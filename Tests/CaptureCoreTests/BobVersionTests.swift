import XCTest

@testable import CaptureCore

final class BobVersionTests: XCTestCase {
    func testParsePrefixedRelease() {
        XCTAssertEqual(BobVersion.parse(stdout: "bob 0.8.0\n"), "0.8.0")
    }

    func testParsePreReleaseAndBuildSuffixes() {
        XCTAssertEqual(BobVersion.parse(stdout: "bob 0.8.0-rc.1\n"), "0.8.0-rc.1")
        XCTAssertEqual(BobVersion.parse(stdout: "bob 1.0.0+build.5\n"), "1.0.0+build.5")
        XCTAssertEqual(
            BobVersion.parse(stdout: "0.9.0-alpha.2+exp.sha.5114f85\n"),
            "0.9.0-alpha.2+exp.sha.5114f85"
        )
    }

    func testParseBareVersion() {
        XCTAssertEqual(BobVersion.parse(stdout: "0.8.0\n"), "0.8.0")
        XCTAssertEqual(BobVersion.parse(stdout: "0.8\n"), "0.8")
    }

    func testParseRejectsEmptyBobAloneAndErrorLine() {
        XCTAssertNil(BobVersion.parse(stdout: ""))
        XCTAssertNil(BobVersion.parse(stdout: "\n\n"))
        XCTAssertNil(BobVersion.parse(stdout: "bob\n"))
        XCTAssertNil(BobVersion.parse(stdout: "bob \n"))
        XCTAssertNil(BobVersion.parse(stdout: "error: unrecognized subcommand\n"))
    }

    func testParseRejectsExtraTokens() {
        XCTAssertNil(BobVersion.parse(stdout: "bob 0.8.0 extra\n"))
        XCTAssertNil(BobVersion.parse(stdout: "0.8.0 extra\n"))
    }

    func testParseRejectsOver32Characters() {
        let long = "1.0.0+" + String(repeating: "b", count: 28)
        XCTAssertGreaterThan(long.count, 32)
        XCTAssertNil(BobVersion.parse(stdout: "bob \(long)\n"))
    }

    func testParseSkipsLeadingBlankLines() {
        XCTAssertEqual(BobVersion.parse(stdout: "\n\n  \nbob 0.8.0\nwarning\n"), "0.8.0")
    }

    func testParseUsesFirstNonEmptyLineOnly() {
        XCTAssertEqual(BobVersion.parse(stdout: "bob 0.8.0\nbob 9.9.9\n"), "0.8.0")
    }
}

final class CapturePanelTitlePresentationTests: XCTestCase {
    func testResolvedVersion() {
        let presentation = CapturePanelTitlePresentation(
            version: "0.8.0",
            resolved: true,
            updated: false
        )
        XCTAssertEqual(presentation.wordmark, "BOB")
        XCTAssertEqual(presentation.versionText, "(0.8.0)")
        XCTAssertEqual(presentation.emphasis, .quiet)
        XCTAssertEqual(presentation.glyph, .ready)
        XCTAssertEqual(presentation.accessibilityLabel, "Bob 0.8.0")
        XCTAssertEqual(presentation.windowTitle, "Bob 0.8.0")
    }

    func testUpdatedVersion() {
        let presentation = CapturePanelTitlePresentation(
            version: "0.9.0",
            resolved: true,
            updated: true
        )
        XCTAssertEqual(presentation.versionText, "(0.9.0)")
        XCTAssertEqual(presentation.emphasis, .updated)
        XCTAssertEqual(presentation.accessibilityLabel, "Bob 0.9.0, updated")
        XCTAssertEqual(presentation.windowTitle, "Bob 0.9.0")
    }

    func testUnknownVersion() {
        let presentation = CapturePanelTitlePresentation(
            version: nil,
            resolved: true,
            updated: true
        )
        XCTAssertNil(presentation.versionText)
        XCTAssertEqual(presentation.emphasis, .quiet)
        XCTAssertEqual(presentation.glyph, .ready)
        XCTAssertEqual(presentation.accessibilityLabel, "Bob, version unknown")
        XCTAssertEqual(presentation.windowTitle, "Bob")
    }

    func testUnresolved() {
        let presentation = CapturePanelTitlePresentation(
            version: "0.8.0",
            resolved: false,
            updated: true
        )
        XCTAssertNil(presentation.versionText)
        XCTAssertEqual(presentation.emphasis, .quiet)
        XCTAssertEqual(presentation.glyph, .unresolved)
        XCTAssertEqual(presentation.accessibilityLabel, "Bob, not resolved")
        XCTAssertEqual(presentation.windowTitle, "Bob")
        XCTAssertEqual(presentation, .unresolved)
    }
}

final class BobVersionAcknowledgementTests: XCTestCase {
    func testFirstRunAcknowledgesSilently() {
        var machine = BobVersionAcknowledgement()
        machine.publish(version: "0.8.0")
        XCTAssertEqual(machine.acknowledged, "0.8.0")
        XCTAssertFalse(machine.isUpdated)
    }

    func testSameVersionIsNeverUpdated() {
        var machine = BobVersionAcknowledgement(acknowledged: "0.8.0")
        machine.publish(version: "0.8.0")
        XCTAssertFalse(machine.isUpdated)
        machine.panelShown()
        XCTAssertFalse(machine.isUpdated)
        XCTAssertNil(machine.panelHidden())
        XCTAssertEqual(machine.acknowledged, "0.8.0")
    }

    func testChangedVersionUpdatedUntilPresentedShowEnds() {
        var machine = BobVersionAcknowledgement(acknowledged: "0.8.0")
        machine.publish(version: "0.9.0")
        XCTAssertTrue(machine.isUpdated)
        machine.panelShown()
        XCTAssertTrue(machine.isUpdated)
        XCTAssertEqual(machine.panelHidden(), "0.9.0")
        XCTAssertFalse(machine.isUpdated)
        XCTAssertEqual(machine.acknowledged, "0.9.0")
    }

    func testChangeWhileHiddenStaysUpdatedUntilShown() {
        var machine = BobVersionAcknowledgement(acknowledged: "0.8.0")
        machine.publish(version: "0.9.0")
        XCTAssertTrue(machine.isUpdated)
        XCTAssertNil(machine.panelHidden())
        XCTAssertTrue(machine.isUpdated)
        machine.panelShown()
        XCTAssertTrue(machine.isUpdated)
        XCTAssertEqual(machine.panelHidden(), "0.9.0")
        XCTAssertFalse(machine.isUpdated)
    }

    func testChangeWhileVisibleHighlightsUntilHide() {
        var machine = BobVersionAcknowledgement(acknowledged: "0.8.0")
        machine.panelShown()
        machine.publish(version: "0.9.0")
        XCTAssertTrue(machine.isUpdated)
        XCTAssertEqual(machine.panelHidden(), "0.9.0")
        XCTAssertEqual(machine.acknowledged, "0.9.0")
        XCTAssertFalse(machine.isUpdated)
    }

    func testNilVersionIsNeverUpdatedAndLeavesAcknowledgedAlone() {
        var machine = BobVersionAcknowledgement(acknowledged: "0.8.0")
        machine.panelShown()
        machine.publish(version: "0.9.0")
        XCTAssertTrue(machine.isUpdated)
        machine.publish(version: nil)
        XCTAssertFalse(machine.isUpdated)
        XCTAssertEqual(machine.acknowledged, "0.8.0")
        XCTAssertNil(machine.panelHidden())
        XCTAssertEqual(machine.acknowledged, "0.8.0")
    }

    func testNilOnFirstRunLeavesAcknowledgedEmpty() {
        var machine = BobVersionAcknowledgement()
        machine.publish(version: nil)
        XCTAssertNil(machine.acknowledged)
        XCTAssertFalse(machine.isUpdated)
        machine.publish(version: "0.8.0")
        XCTAssertEqual(machine.acknowledged, "0.8.0")
        XCTAssertFalse(machine.isUpdated)
    }
}
