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

    func testParseStampedVersions() {
        XCTAssertEqual(
            BobVersion.parse(stdout: "bob 0.8.0+130.g9b60a31\n"),
            "0.8.0+130.g9b60a31"
        )
        XCTAssertEqual(
            BobVersion.parse(stdout: "bob 0.8.0+130.g9b60a31.dirty\n"),
            "0.8.0+130.g9b60a31.dirty"
        )
        XCTAssertEqual(
            BobVersion.parse(stdout: "bob 0.8.0+g9b60a31\n"),
            "0.8.0+g9b60a31"
        )
        XCTAssertEqual(
            BobVersion.parse(stdout: "bob 0.8.0+unstamped\n"),
            "0.8.0+unstamped"
        )
        XCTAssertEqual(
            BobVersion.parse(stdout: "bob 0.10.12+1234.g9b60a31.dirty\n"),
            "0.10.12+1234.g9b60a31.dirty"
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

    func testParseRejectsOver64Characters() {
        let long = "1.0.0+" + String(repeating: "b", count: 60)
        XCTAssertGreaterThan(long.count, 64)
        XCTAssertNil(BobVersion.parse(stdout: "bob \(long)\n"))
    }

    func testParseAcceptsLongStampedFutureVersion() {
        let version = "0.10.12+1234.g" + String(repeating: "a", count: 40) + ".dirty"
        XCTAssertLessThanOrEqual(version.count, 64)
        XCTAssertEqual(BobVersion.parse(stdout: "bob \(version)\n"), version)
    }

    func testParseSkipsLeadingBlankLines() {
        XCTAssertEqual(BobVersion.parse(stdout: "\n\n  \nbob 0.8.0\nwarning\n"), "0.8.0")
    }

    func testParseUsesFirstNonEmptyLineOnly() {
        XCTAssertEqual(BobVersion.parse(stdout: "bob 0.8.0\nbob 9.9.9\n"), "0.8.0")
    }
}

final class DisplayVersionTests: XCTestCase {
    func testTaggedBase() {
        let display = DisplayVersion.parse("0.8.0")
        XCTAssertEqual(display?.base, "0.8.0")
        XCTAssertNil(display?.commitCount)
        XCTAssertNil(display?.sha)
        XCTAssertFalse(display?.isDirty ?? true)
        XCTAssertFalse(display?.isUnstamped ?? true)
        XCTAssertEqual(display?.mainText, "0.8.0")
        XCTAssertEqual(display?.compactMainText, "0.8.0")
        XCTAssertNil(display?.warningToken)
        XCTAssertEqual(display?.spoken, "0.8.0")
        XCTAssertTrue(display?.isCleanCommit ?? false)
    }

    func testStampedClean() {
        let display = DisplayVersion.parse("0.8.0+130.g9b60a31")
        XCTAssertEqual(display?.base, "0.8.0")
        XCTAssertEqual(display?.commitCount, 130)
        XCTAssertEqual(display?.sha, "9b60a31")
        XCTAssertFalse(display?.isDirty ?? true)
        XCTAssertEqual(display?.mainText, "0.8.0+130.g9b60a31")
        XCTAssertEqual(display?.compactMainText, "0.8.0+g9b60a31")
        XCTAssertNil(display?.warningToken)
        XCTAssertEqual(display?.spoken, "0.8.0 plus 130 commits")
        XCTAssertTrue(display?.isCleanCommit ?? false)
    }

    func testStampedDirty() {
        let display = DisplayVersion.parse("0.8.0+130.g9b60a31.dirty")
        XCTAssertTrue(display?.isDirty ?? false)
        XCTAssertEqual(display?.mainText, "0.8.0+130.g9b60a31")
        XCTAssertEqual(display?.compactMainText, "0.8.0+g9b60a31")
        XCTAssertEqual(display?.warningToken, ".dirty")
        XCTAssertEqual(display?.spoken, "0.8.0 plus 130 commits, uncommitted changes")
        XCTAssertFalse(display?.isCleanCommit ?? true)
    }

    func testStampedWithoutCount() {
        let display = DisplayVersion.parse("0.8.0+g9b60a31")
        XCTAssertNil(display?.commitCount)
        XCTAssertEqual(display?.sha, "9b60a31")
        XCTAssertEqual(display?.mainText, "0.8.0+g9b60a31")
        XCTAssertEqual(display?.compactMainText, "0.8.0+g9b60a31")
        XCTAssertNil(display?.warningToken)
        XCTAssertEqual(display?.spoken, "0.8.0")
        XCTAssertTrue(display?.isCleanCommit ?? false)
    }

    func testUnstamped() {
        let display = DisplayVersion.parse("0.8.0+unstamped")
        XCTAssertTrue(display?.isUnstamped ?? false)
        XCTAssertEqual(display?.mainText, "0.8.0")
        XCTAssertEqual(display?.warningToken, "+unstamped")
        XCTAssertEqual(display?.spoken, "0.8.0 unstamped build")
        XCTAssertFalse(display?.isCleanCommit ?? true)
    }

    func testSingularCommit() {
        XCTAssertEqual(DisplayVersion.parse("0.8.0+1.g9b60a31")?.spoken, "0.8.0 plus 1 commit")
    }

    func testAcceptsSevenToFortyHex() {
        XCTAssertNotNil(DisplayVersion.parse("0.8.0+1.g1234567")?.sha)
        let forty = String(repeating: "a", count: 40)
        XCTAssertEqual(DisplayVersion.parse("0.8.0+1.g\(forty)")?.sha, forty)
        XCTAssertNil(DisplayVersion.parse("0.8.0+1.g123456")?.sha)
        XCTAssertEqual(
            DisplayVersion.parse("0.8.0+1.g\(forty)1")?.base,
            "0.8.0+1.g\(forty)1"
        )
    }

    func testLegacyBuildStaysWhole() {
        let display = DisplayVersion.parse("0.9.0-alpha.2+exp.sha.5114f85")
        XCTAssertEqual(display?.mainText, "0.9.0-alpha.2+exp.sha.5114f85")
        XCTAssertNil(display?.sha)
        XCTAssertNil(display?.warningToken)
        XCTAssertTrue(display?.isCleanCommit ?? false)
    }

    func testRejectsEmpty() {
        XCTAssertNil(DisplayVersion.parse(""))
        XCTAssertNil(DisplayVersion.parse("+unstamped"))
    }
}

final class CapturePanelTitlePresentationTests: XCTestCase {
    private typealias Title = CapturePanelTitlePresentation
    private func bothKnown(
        cli: String = "0.8.0+130.g9b60a31",
        app: String = "0.1.0+926.gca8f86d",
        cliUpdated: Bool = false,
        appUpdated: Bool = false
    ) -> CapturePanelTitlePresentation {
        CapturePanelTitlePresentation(
            cli: Title.cliHalf(state: .known, version: cli, updated: cliUpdated),
            app: Title.appHalf(state: .known, version: app, updated: appUpdated)
        )
    }

    func testBothKnownClean() {
        let presentation = bothKnown()
        XCTAssertEqual(presentation.cli.fullText, "0.8.0+130.g9b60a31")
        XCTAssertEqual(presentation.app.fullText, "0.1.0+926.gca8f86d")
        XCTAssertNil(presentation.cli.warningToken)
        XCTAssertNil(presentation.app.warningToken)
        XCTAssertFalse(presentation.cli.warnsWholeText)
        XCTAssertEqual(presentation.glyph, .ready)
        XCTAssertEqual(
            presentation.accessibilityLabel,
            "Bob, CLI 0.8.0 plus 130 commits; App 0.1.0 plus 926 commits"
        )
        XCTAssertEqual(
            presentation.windowTitle,
            "Bob · CLI 0.8.0+130.g9b60a31 · APP 0.1.0+926.gca8f86d"
        )
    }

    func testTaggedCliShowsBareBase() {
        let presentation = bothKnown(cli: "0.8.0")
        XCTAssertEqual(presentation.cli.fullText, "0.8.0")
        XCTAssertEqual(
            presentation.accessibilityLabel,
            "Bob, CLI 0.8.0; App 0.1.0 plus 926 commits"
        )
        XCTAssertEqual(presentation.windowTitle, "Bob · CLI 0.8.0 · APP 0.1.0+926.gca8f86d")
    }

    func testDirtyWarnsOnlyTheToken() {
        let presentation = bothKnown(
            cli: "0.8.0+130.g9b60a31.dirty",
            app: "0.1.0+926.gca8f86d.dirty"
        )
        XCTAssertEqual(presentation.cli.mainText, "0.8.0+130.g9b60a31")
        XCTAssertEqual(presentation.cli.warningToken, ".dirty")
        XCTAssertEqual(presentation.cli.fullText, "0.8.0+130.g9b60a31.dirty")
        XCTAssertFalse(presentation.cli.warnsWholeText)
        XCTAssertEqual(
            presentation.cli.spoken,
            "CLI 0.8.0 plus 130 commits, uncommitted changes"
        )
    }

    func testUnstampedWarnsOnlyTheToken() {
        let presentation = bothKnown(cli: "0.8.0+unstamped")
        XCTAssertEqual(presentation.cli.mainText, "0.8.0")
        XCTAssertEqual(presentation.cli.warningToken, "+unstamped")
        XCTAssertEqual(presentation.cli.fullText, "0.8.0+unstamped")
        XCTAssertEqual(presentation.cli.spoken, "CLI 0.8.0 unstamped build")
    }

    func testCompactDropsCountsButKeepsSha() {
        let presentation = bothKnown(
            cli: "0.10.12+1234.g9b60a31.dirty",
            app: "0.1.0+926.gca8f86d.dirty"
        )
        XCTAssertEqual(presentation.cli.compactText, "0.10.12+g9b60a31.dirty")
        XCTAssertEqual(presentation.app.compactText, "0.1.0+gca8f86d.dirty")
        XCTAssertEqual(bothKnown(cli: "0.8.0").cli.compactText, "0.8.0")
    }

    func testUpdatedFlagsPerHalf() {
        let cliUpdated = bothKnown(cliUpdated: true)
        XCTAssertEqual(
            cliUpdated.accessibilityLabel,
            "Bob, CLI 0.8.0 plus 130 commits, updated; App 0.1.0 plus 926 commits"
        )
        let appUpdated = bothKnown(appUpdated: true)
        XCTAssertEqual(
            appUpdated.accessibilityLabel,
            "Bob, CLI 0.8.0 plus 130 commits; App 0.1.0 plus 926 commits, updated"
        )
        XCTAssertEqual(cliUpdated.windowTitle, bothKnown().windowTitle)
    }

    func testPendingCli() {
        let presentation = CapturePanelTitlePresentation(
            cli: Title.cliHalf(state: .pending, version: nil, updated: false),
            app: Title.appHalf(state: .known, version: "0.1.0+926.gca8f86d", updated: false)
        )
        XCTAssertEqual(presentation.cli.fullText, "…")
        XCTAssertEqual(presentation.cli.spoken, "CLI checking")
        XCTAssertEqual(presentation.glyph, .ready)
        XCTAssertEqual(
            presentation.accessibilityLabel,
            "Bob, CLI checking; App 0.1.0 plus 926 commits"
        )
        XCTAssertEqual(presentation.windowTitle, "Bob · CLI … · APP 0.1.0+926.gca8f86d")
    }

    func testUnknownCli() {
        let presentation = CapturePanelTitlePresentation(
            cli: Title.cliHalf(state: .unknown, version: nil, updated: false),
            app: Title.appHalf(state: .known, version: "0.1.0+926.gca8f86d", updated: false)
        )
        XCTAssertEqual(presentation.cli.fullText, "unknown")
        XCTAssertTrue(presentation.cli.warnsWholeText)
        XCTAssertEqual(presentation.cli.spoken, "CLI version unknown")
        XCTAssertEqual(presentation.glyph, .ready)
        XCTAssertEqual(
            presentation.accessibilityLabel,
            "Bob, CLI version unknown; App 0.1.0 plus 926 commits"
        )
        XCTAssertEqual(presentation.windowTitle, "Bob · CLI unknown · APP 0.1.0+926.gca8f86d")
    }

    func testNotFoundCli() {
        let presentation = CapturePanelTitlePresentation(
            cli: Title.cliHalf(state: .notFound, version: nil, updated: false),
            app: Title.appHalf(state: .known, version: "0.1.0+926.gca8f86d", updated: false)
        )
        XCTAssertEqual(presentation.cli.fullText, "not found")
        XCTAssertTrue(presentation.cli.warnsWholeText)
        XCTAssertEqual(presentation.glyph, .unresolved)
        XCTAssertEqual(
            presentation.accessibilityLabel,
            "Bob, CLI not found; App 0.1.0 plus 926 commits"
        )
        XCTAssertEqual(presentation.windowTitle, "Bob · CLI not found · APP 0.1.0+926.gca8f86d")
    }

    func testUnknownApp() {
        let presentation = CapturePanelTitlePresentation(
            cli: Title.cliHalf(state: .known, version: "0.8.0+130.g9b60a31", updated: false),
            app: Title.appHalf(state: .unknown, version: nil, updated: false)
        )
        XCTAssertEqual(presentation.app.fullText, "unknown")
        XCTAssertTrue(presentation.app.warnsWholeText)
        XCTAssertEqual(presentation.glyph, .ready)
        XCTAssertEqual(
            presentation.accessibilityLabel,
            "Bob, CLI 0.8.0 plus 130 commits; App version unknown"
        )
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
