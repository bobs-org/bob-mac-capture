import XCTest

@testable import BobMacCapture

/// Footer scan status: the hints carry the ⌘S shortcut, and the status
/// decision keeps its priority order — scanning, refresh failed, the
/// scan notice, updating, updated.
final class RefsFooterTests: XCTestCase {
    func testHintsCarryCopyAndScanShortcuts() {
        XCTAssertEqual(
            RefsFooter.hintsText(openHint: "↵ Open in Highlights"),
            "↵ Open in Highlights  ⌘↵ Note  ⌥↵ Reveal  ⌘Y Copy  ⌘N Today  ⌘K Actions  "
                + "⌘S Scan  ⌘0 Newest  ⌘D Daily  ⌘1–5 Scope  ⌘P Scope  ⌘T Tabs  esc Close"
        )
        XCTAssertEqual(
            RefsFooter.hintsText(openHint: "↵ Open note"),
            "↵ Open note  ⌘↵ Note  ⌥↵ Reveal  ⌘Y Copy  ⌘N Today  ⌘K Actions  ⌘S Scan  "
                + "⌘0 Newest  ⌘D Daily  ⌘1–5 Scope  ⌘P Scope  ⌘T Tabs  esc Close"
        )
        // Only the widest variant names the ⌘P scope filter.
        XCTAssertEqual(
            RefsFooter.hintVariants(openHint: "↵ Open note").map {
                $0.contains("⌘P Scope")
            },
            [true, false, false]
        )
        XCTAssertEqual(
            RefsFooter.hintVariants(openHint: "↵ Open note").map {
                $0.contains("⌘1–5 Scope")
            },
            [true, false, false]
        )
        XCTAssertFalse(
            RefsFooter.hintVariants(openHint: "↵ Open note")[2]
                .contains("⌘S Scan")
        )
    }

    func testDailyHintsNameTheLibraryInEveryVariant() {
        let openHint = "↵ Open in Highlights"
        let library = RefsFooter.hintVariants(openHint: openHint)
        XCTAssertEqual(library.map { $0.contains("⌘0 Newest  ⌘D Daily") }, [true, true, false])

        let daily = RefsFooter.hintVariants(openHint: openHint, dailyOn: true)
        XCTAssertEqual(daily.count, 3)
        XCTAssertTrue(daily.allSatisfy { $0.contains("⌘D Library") })
        XCTAssertFalse(daily.joined().contains("⌘D Daily"))
        XCTAssertTrue(daily[0].contains("⌘0 Newest"))
        XCTAssertTrue(daily[2].hasSuffix("⌘D Library"))
        for other in [
            RefsFooter.hintVariants(openHint: openHint, newestOn: true),
            RefsFooter.hintVariants(openHint: openHint, tabsFilter: true),
        ] {
            XCTAssertFalse(other.joined().contains("⌘D"))
        }
    }

    func testStatusPriorityOrder() {
        XCTAssertEqual(
            RefsFooter.statusPriority(
                isScanning: true,
                refreshFailed: true,
                hasScanNotice: true,
                refreshing: true
            ),
            .scanning
        )
        XCTAssertEqual(
            RefsFooter.statusPriority(
                isScanning: false,
                refreshFailed: true,
                hasScanNotice: true,
                refreshing: true
            ),
            .refreshFailed
        )
        XCTAssertEqual(
            RefsFooter.statusPriority(
                isScanning: false,
                refreshFailed: false,
                hasScanNotice: true,
                refreshing: true
            ),
            .scan
        )
        XCTAssertEqual(
            RefsFooter.statusPriority(
                isScanning: false,
                refreshFailed: false,
                hasScanNotice: false,
                refreshing: true
            ),
            .updating
        )
        XCTAssertEqual(
            RefsFooter.statusPriority(
                isScanning: false,
                refreshFailed: false,
                hasScanNotice: false,
                refreshing: false
            ),
            .updated
        )
    }

    func testRenameStatusYieldsToScanningRefreshFailureAndScanNotice() {
        XCTAssertFalse(
            RefsFooter.showsRenameStatus(
                renameStatus: nil,
                isScanning: false,
                refreshFailed: false,
                hasScanNotice: false
            )
        )
        XCTAssertTrue(
            RefsFooter.showsRenameStatus(
                renameStatus: "Renamed → paper.pdf · no links updated",
                isScanning: false,
                refreshFailed: false,
                hasScanNotice: false
            )
        )
        XCTAssertFalse(
            RefsFooter.showsRenameStatus(
                renameStatus: "Renamed → paper.pdf · no links updated",
                isScanning: true,
                refreshFailed: false,
                hasScanNotice: false
            )
        )
        XCTAssertFalse(
            RefsFooter.showsRenameStatus(
                renameStatus: "Renamed → paper.pdf · no links updated",
                isScanning: false,
                refreshFailed: true,
                hasScanNotice: false
            )
        )
        XCTAssertFalse(
            RefsFooter.showsRenameStatus(
                renameStatus: "Renamed → paper.pdf · no links updated",
                isScanning: false,
                refreshFailed: false,
                hasScanNotice: true
            )
        )
    }

    func testReparentStatusYieldsToScanningRefreshFailureAndScanNotice() {
        XCTAssertFalse(
            RefsFooter.showsReparentStatus(
                reparentStatus: nil,
                isScanning: false,
                refreshFailed: false,
                hasScanNotice: false
            )
        )
        XCTAssertTrue(
            RefsFooter.showsReparentStatus(
                reparentStatus: "Now lives under x · ⌘Z move back",
                isScanning: false,
                refreshFailed: false,
                hasScanNotice: false
            )
        )
        XCTAssertFalse(
            RefsFooter.showsReparentStatus(
                reparentStatus: "Now lives under x · ⌘Z move back",
                isScanning: true,
                refreshFailed: false,
                hasScanNotice: false
            )
        )
        XCTAssertFalse(
            RefsFooter.showsReparentStatus(
                reparentStatus: "Now lives under x · ⌘Z move back",
                isScanning: false,
                refreshFailed: true,
                hasScanNotice: false
            )
        )
        XCTAssertFalse(
            RefsFooter.showsReparentStatus(
                reparentStatus: "Now lives under x · ⌘Z move back",
                isScanning: false,
                refreshFailed: false,
                hasScanNotice: true
            )
        )
    }

    func testTabsHintsLeadWithSwitchAndNameTheLibrary() {
        XCTAssertEqual(
            RefsFooter.hintsText(openHint: "↵ Switch", tabsFilter: true),
            "↵ Switch  ⌃X Close Tab  ⌘↵ Note  ⌥↵ Reveal  ⌘Y Copy  ⌘N Today  "
                + "⌘K Actions  ⌘T Library  ⌘1–5 Scope  ⌘P Scope  esc Close"
        )
        let variants = RefsFooter.hintVariants(
            openHint: "↵ Switch",
            tabsFilter: true
        )
        XCTAssertEqual(variants.count, 4)
        XCTAssertTrue(variants.allSatisfy { $0.contains("⌘T Library") })
        XCTAssertTrue(variants.allSatisfy { $0.contains("⌃X Close Tab") })
        XCTAssertTrue(variants.allSatisfy { $0.hasPrefix("↵ Switch") })
        XCTAssertFalse(variants.joined().contains("⌘S Scan"))
        XCTAssertTrue(variants[0].contains("⌥↵ Reveal"))
        XCTAssertFalse(variants[3].contains("⌥↵ Reveal"))
        // Library mode keeps its own hints and names the Tabs entry
        // only in the widest variant.
        XCTAssertTrue(
            RefsFooter.hintVariants(openHint: "↵ Open in Highlights")[0]
                .contains("⌘T Tabs")
        )
        XCTAssertFalse(
            RefsFooter.hintVariants(openHint: "↵ Open in Highlights")[2]
                .contains("⌘T Tabs")
        )
    }

    func testNewestHintsNameTheLibraryInEveryVariant() {
        XCTAssertEqual(
            RefsFooter.hintsText(
                openHint: "↵ Open in Highlights",
                newestOn: true
            ),
            "↵ Open in Highlights  ⌘↵ Note  ⌥↵ Reveal  ⌘Y Copy  ⌘N Today  "
                + "⌘K Actions  ⌘S Scan  ⌘0 Library  ⌘1–5 Scope  ⌘P Scope  ⌘T Tabs  esc Close"
        )
        let variants = RefsFooter.hintVariants(
            openHint: "↵ Open in Highlights",
            newestOn: true
        )
        XCTAssertEqual(variants.count, 3)
        XCTAssertTrue(variants.allSatisfy { $0.contains("⌘0 Library") })
        XCTAssertFalse(variants.joined().contains("⌘0 Newest"))
        XCTAssertTrue(variants[0].contains("⌘S Scan"))
        XCTAssertFalse(variants[1].contains("⌘S Scan"))
        XCTAssertEqual(variants[2].hasSuffix("⌘0 Library"), true)
        XCTAssertTrue(
            RefsFooter.hintVariants(openHint: "↵ Open in Highlights")[0]
                .contains("⌘0 Newest")
        )
        XCTAssertTrue(
            RefsFooter.hintVariants(openHint: "↵ Open in Highlights")[1]
                .contains("⌘0 Newest")
        )
        XCTAssertFalse(
            RefsFooter.hintVariants(openHint: "↵ Open in Highlights")[2]
                .contains("⌘0 Newest")
        )
    }
}
