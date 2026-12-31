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
        XCTAssertNil(display?.warningToken)
        XCTAssertEqual(display?.spoken, "0.8.0 plus 130 commits")
        XCTAssertTrue(display?.isCleanCommit ?? false)
    }

    func testStampedDirty() {
        let display = DisplayVersion.parse("0.8.0+130.g9b60a31.dirty")
        XCTAssertTrue(display?.isDirty ?? false)
        XCTAssertEqual(display?.mainText, "0.8.0+130.g9b60a31")
        XCTAssertEqual(display?.warningToken, ".dirty")
        XCTAssertEqual(display?.spoken, "0.8.0 plus 130 commits, uncommitted changes")
        XCTAssertFalse(display?.isCleanCommit ?? true)
    }

    func testStampedWithoutCount() {
        let display = DisplayVersion.parse("0.8.0+g9b60a31")
        XCTAssertNil(display?.commitCount)
        XCTAssertEqual(display?.sha, "9b60a31")
        XCTAssertEqual(display?.mainText, "0.8.0+g9b60a31")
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

    private func title(
        _ state: Title.HalfState = .known, version: String? = nil, updated: Bool = false
    ) -> Title {
        Title(cli: Title.cliHalf(state: state, version: version, updated: updated))
    }

    func testClean() {
        let presentation = title(version: "0.8.0+130.g9b60a31")
        XCTAssertEqual(presentation.cli.fullText, "0.8.0+130.g9b60a31")
        XCTAssertNil(presentation.cli.warningToken)
        XCTAssertFalse(presentation.cli.warnsWholeText)
        XCTAssertEqual(presentation.glyph, .ready)
        XCTAssertEqual(presentation.accessibilityLabel, "Bob, CLI 0.8.0 plus 130 commits")
        XCTAssertEqual(presentation.windowTitle, "Bob · CLI 0.8.0+130.g9b60a31")
    }

    func testTaggedCliShowsBareBase() {
        let presentation = title(version: "0.8.0")
        XCTAssertEqual(presentation.cli.fullText, "0.8.0")
        XCTAssertEqual(presentation.accessibilityLabel, "Bob, CLI 0.8.0")
        XCTAssertEqual(presentation.windowTitle, "Bob · CLI 0.8.0")
    }

    func testDirtyWarnsOnlyTheToken() {
        let cli = title(version: "0.8.0+130.g9b60a31.dirty").cli
        XCTAssertEqual(cli.mainText, "0.8.0+130.g9b60a31")
        XCTAssertEqual(cli.warningToken, ".dirty")
        XCTAssertEqual(cli.fullText, "0.8.0+130.g9b60a31.dirty")
        XCTAssertFalse(cli.warnsWholeText)
        XCTAssertEqual(cli.spoken, "CLI 0.8.0 plus 130 commits, uncommitted changes")
    }

    func testUnstampedWarnsOnlyTheToken() {
        let cli = title(version: "0.8.0+unstamped").cli
        XCTAssertEqual(cli.mainText, "0.8.0")
        XCTAssertEqual(cli.warningToken, "+unstamped")
        XCTAssertEqual(cli.fullText, "0.8.0+unstamped")
        XCTAssertEqual(cli.spoken, "CLI 0.8.0 unstamped build")
    }

    func testUpdatedIsSpokenAndLeavesTheWindowTitle() {
        let updated = title(version: "0.8.0+130.g9b60a31", updated: true)
        XCTAssertEqual(updated.accessibilityLabel, "Bob, CLI 0.8.0 plus 130 commits, updated")
        XCTAssertEqual(updated.windowTitle, title(version: "0.8.0+130.g9b60a31").windowTitle)
    }

    func testPending() {
        let presentation = title(.pending)
        XCTAssertEqual(presentation.cli.fullText, "…")
        XCTAssertEqual(presentation.glyph, .ready)
        XCTAssertEqual(presentation.accessibilityLabel, "Bob, CLI checking")
        XCTAssertEqual(presentation.windowTitle, "Bob · CLI …")
    }

    func testUnknown() {
        let presentation = title(.unknown)
        XCTAssertEqual(presentation.cli.fullText, "unknown")
        XCTAssertTrue(presentation.cli.warnsWholeText)
        XCTAssertEqual(presentation.glyph, .ready)
        XCTAssertEqual(presentation.accessibilityLabel, "Bob, CLI version unknown")
        XCTAssertEqual(presentation.windowTitle, "Bob · CLI unknown")
    }

    func testNotFound() {
        let presentation = title(.notFound)
        XCTAssertEqual(presentation.cli.fullText, "not found")
        XCTAssertTrue(presentation.cli.warnsWholeText)
        XCTAssertEqual(presentation.glyph, .unresolved)
        XCTAssertEqual(presentation.accessibilityLabel, "Bob, CLI not found")
        XCTAssertEqual(presentation.windowTitle, "Bob · CLI not found")
    }

    func testTheHeadingAddsAnyCapacity() {
        let presentation = title(version: "0.8.0")
        XCTAssertEqual(presentation.heading(with: nil), "Bob, CLI 0.8.0")
        let face = MachineCapacityFace(
            tone: .room, glance: "4", used: 10, limit: 32, queued: 0, headline: "4 free")
        XCTAssertEqual(
            presentation.heading(
                with: MachineFleetLoad(rows: [MachineCapacityRow(name: "athena", face: face)])),
            "Bob, CLI 0.8.0; fleet capacity 10 of 32 in use, 31 percent")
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
