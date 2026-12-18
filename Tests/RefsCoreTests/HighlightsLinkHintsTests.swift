import Foundation
import XCTest

@testable import RefsCore

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

final class HighlightsLinkHintsTests: XCTestCase {
    private let viewport = CGRect(x: 0, y: 0, width: 640, height: 480)

    func testHintAlphabetIsPrefixFreeAndCappedForEverySupportedCount() {
        let alphabet = HighlightsLinkHintsGeometry.alphabet
        XCTAssertEqual(
            alphabet, ["S", "A", "D", "F", "J", "K", "L", "E", "W", "C", "M", "P", "G", "H"])
        XCTAssertFalse(alphabet.contains("Q"))
        for count in 1...210 {
            let codes = HighlightsLinkHintsGeometry.getLinkHintLetters(for: count)
            XCTAssertEqual(codes.count, min(count, 196))
            XCTAssertEqual(Set(codes).count, codes.count)
            let capped = min(count, 196)
            let prefixCount = min(14, max(0, Int(ceil(Double(capped - 14) / 13.0))))
            for (index, code) in codes.enumerated() {
                XCTAssertEqual(code.count, index < 14 - prefixCount ? 1 : 2)
                XCTAssertTrue(code.allSatisfy { alphabet.contains(String($0)) })
                XCTAssertFalse(code.hasPrefix("Q"))
                XCTAssertFalse(codes.contains(where: { $0 != code && $0.hasPrefix(code) }))
            }
        }
        XCTAssertEqual(
            HighlightsLinkHintsGeometry.getLinkHintLetters(for: 15).prefix(13), alphabet.dropFirst()
        )
        XCTAssertEqual(HighlightsLinkHintsGeometry.getLinkHintLetters(for: 15)[13], "SS")
        XCTAssertEqual(HighlightsLinkHintsGeometry.getLinkHintLetters(for: 196).count, 196)
        XCTAssertTrue(
            HighlightsLinkHintsGeometry.getLinkHintLetters(for: 196).allSatisfy { $0.count == 2 })
    }

    func testRotationProjectionUsesCropOriginAndExactQuarterTurns() {
        let crop = CGRect(x: 10, y: 20, width: 100, height: 200)
        let annotation = CGRect(x: 20, y: 40, width: 20, height: 20)
        let cases: [(Int, CGRect, CGRect)] = [
            (
                0, CGRect(x: 0, y: 0, width: 200, height: 400),
                CGRect(x: 20, y: 320, width: 40, height: 40)
            ),
            (
                90, CGRect(x: 0, y: 0, width: 400, height: 200),
                CGRect(x: 40, y: 20, width: 40, height: 40)
            ),
            (
                180, CGRect(x: 0, y: 0, width: 200, height: 400),
                CGRect(x: 140, y: 40, width: 40, height: 40)
            ),
            (
                270, CGRect(x: 0, y: 0, width: 400, height: 200),
                CGRect(x: 320, y: 140, width: 40, height: 40)
            ),
        ]
        for (rotation, page, expected) in cases {
            let actual = HighlightsLinkHintsGeometry.project(
                annotationBounds: annotation,
                cropBox: crop,
                rawRotation: rotation,
                pageFrame: page,
                viewport: page
            )
            XCTAssertNotNil(actual)
            assertRect(actual!, equals: expected)
        }

        let normalized = HighlightsLinkHintsGeometry.project(
            annotationBounds: annotation,
            cropBox: crop,
            rawRotation: -270,
            pageFrame: cases[1].1,
            viewport: cases[1].1
        )
        XCTAssertEqual(normalized, cases[1].2)
        XCTAssertNil(
            HighlightsLinkHintsGeometry.project(
                annotationBounds: annotation,
                cropBox: crop,
                rawRotation: 45,
                pageFrame: cases[0].1,
                viewport: cases[0].1
            )
        )
    }

    func testProjectionClipsToViewportAndDiscardsTinySlivers() {
        let crop = CGRect(x: 0, y: 0, width: 100, height: 100)
        let page = CGRect(x: 0, y: 0, width: 100, height: 100)
        let clipped = HighlightsLinkHintsGeometry.project(
            annotationBounds: CGRect(x: 0, y: 50, width: 20, height: 20),
            cropBox: crop,
            rawRotation: 0,
            pageFrame: page,
            viewport: CGRect(x: 0, y: 0, width: 8, height: 100)
        )
        XCTAssertEqual(clipped, CGRect(x: 0, y: 30, width: 8, height: 20))

        let sliver = HighlightsLinkHintsGeometry.project(
            annotationBounds: CGRect(x: 0, y: 50, width: 5, height: 20),
            cropBox: crop,
            rawRotation: 0,
            pageFrame: page,
            viewport: page
        )
        XCTAssertNil(sliver)
        XCTAssertNil(
            HighlightsLinkHintsGeometry.project(
                annotationBounds: CGRect(x: 0, y: 0, width: 0, height: 10),
                cropBox: crop,
                rawRotation: 0,
                pageFrame: page,
                viewport: page
            )
        )
    }

    func testQuartzFrameConvertsToAppKitWithPrimaryScreenHeight() {
        XCTAssertEqual(
            HighlightsLinkHintsGeometry.appKitFrame(
                fromQuartz: CGRect(x: 40, y: 100, width: 300, height: 200),
                primaryScreenHeight: 900
            ),
            CGRect(x: 40, y: 600, width: 300, height: 200)
        )
    }

    func testURLClassificationAllowsOnlySupportedHygienicDestinations() {
        XCTAssertEqual(
            HighlightsLinkTarget.classify(urlString: "https://example.com/a"),
            .web(URL(string: "https://example.com/a")!)
        )
        XCTAssertEqual(
            HighlightsLinkTarget.classify(urlString: "obsidian://open?vault=Notes"),
            .externalApp(URL(string: "obsidian://open?vault=Notes")!)
        )
        for rejected in [
            "", "foo__cdx.md", "javascript:alert(1)", "file:///tmp/example.pdf",
            "https://user:pass@example.com/", "http://", "https://bad host/path",
            "https://example.com/\u{0001}bad", "https://example.com/\u{007F}bad",
        ] {
            XCTAssertNil(HighlightsLinkTarget.classify(urlString: rejected), rejected)
        }

        let internalTarget = HighlightsLinkTarget.internalGoTo(pageIndex: 2, normalizedY: 0.4)
        XCTAssertTrue(internalTarget.isEligible(in: .foreground))
        XCTAssertFalse(internalTarget.isEligible(in: .backgroundTab))
        XCTAssertTrue(
            HighlightsLinkTarget.web(URL(string: "https://example.com")!).isEligible(
                in: .backgroundTab))
    }

    func testReadingOrderAndWrappedAnnotationsCoalesceButDistantOccurrencesStayDistinct() {
        let target = HighlightsLinkTarget.web(URL(string: "https://example.com/article")!)
        let layout = HighlightsLinkHintsGeometry.layout(
            annotations: [
                annotation(
                    "wrapped-2", target: target, rect: CGRect(x: 35, y: 37, width: 40, height: 10)),
                annotation(
                    "later", target: target, rect: CGRect(x: 100, y: 90, width: 30, height: 10)),
                annotation(
                    "wrapped-1", target: target, rect: CGRect(x: 20, y: 20, width: 60, height: 10)),
            ],
            viewport: viewport
        )
        XCTAssertEqual(layout.hints.count, 2)
        XCTAssertEqual(layout.hints[0].id, "wrapped-1")
        XCTAssertEqual(layout.hints[0].highlightRects.count, 2)
        XCTAssertEqual(layout.hints[1].id, "later")
    }

    func testSameTargetAnnotationsOnDifferentPagesNeverCoalesce() {
        let target = HighlightsLinkTarget.web(URL(string: "https://example.com")!)
        let layout = HighlightsLinkHintsGeometry.layout(
            annotations: [
                annotation(
                    "page-1", page: 1, target: target,
                    rect: CGRect(x: 20, y: 20, width: 30, height: 10)),
                annotation(
                    "page-0", page: 0, target: target,
                    rect: CGRect(x: 20, y: 20, width: 30, height: 10)),
            ],
            viewport: viewport
        )
        XCTAssertEqual(layout.hints.map(\.id), ["page-0", "page-1"])
        XCTAssertTrue(layout.hints.allSatisfy { $0.highlightRects.count == 1 })
    }

    func testModeAwareFilteringAndOverflowCap() {
        let web = HighlightsLinkTarget.web(URL(string: "https://example.com")!)
        let local = HighlightsLinkTarget.externalApp(URL(string: "mailto:reader@example.com")!)
        let annotations = (0..<200).map { index in
            annotation(
                "link-\(index)",
                target: index.isMultiple(of: 2) ? web : local,
                rect: CGRect(
                    x: 10 + CGFloat(index % 20) * 30, y: 10 + CGFloat(index / 20) * 30, width: 8,
                    height: 8)
            )
        }
        let foreground = HighlightsLinkHintsGeometry.layout(
            annotations: annotations, viewport: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        XCTAssertEqual(foreground.totalEligible, 200)
        XCTAssertEqual(foreground.hints.count, 196)
        XCTAssertEqual(foreground.overflowCount, 4)
        let background = HighlightsLinkHintsGeometry.layout(
            annotations: annotations,
            viewport: CGRect(x: 0, y: 0, width: 1000, height: 1000),
            mode: .backgroundTab
        )
        XCTAssertEqual(background.totalEligible, 100)
        XCTAssertTrue(background.hints.allSatisfy { $0.target.isWebLink })
    }

    func testCollisionSolverSeparatesDenseBadgesAndMarksLeaderTicks() {
        let target = HighlightsLinkTarget.web(URL(string: "https://example.com")!)
        let layout = HighlightsLinkHintsGeometry.layout(
            annotations: [60, 69, 73].enumerated().map { index, x in
                annotation(
                    "dense-\(index)", target: target,
                    rect: CGRect(x: CGFloat(x), y: 80, width: 18, height: 10))
            },
            viewport: viewport
        )
        XCTAssertEqual(layout.hints.count, 3)
        for first in layout.hints.indices {
            for second in layout.hints.indices where second > first {
                let expandedFirst = layout.hints[first].badgeFrame.insetBy(dx: -1, dy: -1)
                let expandedSecond = layout.hints[second].badgeFrame.insetBy(dx: -1, dy: -1)
                XCTAssertFalse(expandedFirst.intersects(expandedSecond))
            }
        }
        XCTAssertTrue(layout.hints.dropFirst().contains(where: \.needsLeaderTick))
        XCTAssertTrue(
            layout.hints.allSatisfy { viewport.insetBy(dx: 4, dy: 4).contains($0.badgeFrame) })
    }

    func testSessionKeepsCapturedCodesAcrossPrefixAndHandlesBackspaceAndNoMatch() {
        let target = HighlightsLinkTarget.web(URL(string: "https://example.com")!)
        var session = HighlightsLinkHintsSession(
            allVisibleTargets: (0..<15).map { index in
                annotation(
                    "link-\(index)", target: target,
                    rect: CGRect(x: CGFloat(index) * 32, y: 50, width: 12, height: 10))
            },
            viewport: CGRect(x: 0, y: 0, width: 640, height: 480)
        )
        let original = session.activeHints
        XCTAssertEqual(session.handle(.hintCharacter("S")), .prefixMatched)
        XCTAssertEqual(session.prefix, "S")
        XCTAssertEqual(session.activeHints, original)
        XCTAssertEqual(session.handle(.hintCharacter("Z")), .noMatch)
        XCTAssertEqual(session.feedback, "No match · ⌫ reset")
        XCTAssertEqual(session.prefix, "S")
        XCTAssertEqual(session.handle(.backspace), .prefixMatched)
        XCTAssertEqual(session.prefix, "")
        XCTAssertEqual(session.handle(.backspace), .unchanged)
        XCTAssertEqual(session.handle(.hintCharacter("S")), .prefixMatched)
        guard case .dispatch(let selected) = session.handle(.hintCharacter("A")) else {
            return XCTFail("Expected SA to select a target")
        }
        XCTAssertEqual(selected.code, "SA")
        XCTAssertEqual(selected, original[14])
    }

    func testSessionTabRefiltersSnapshotAndResetsPrefix() {
        let web = HighlightsLinkTarget.web(URL(string: "https://example.com")!)
        let apps = (0..<14).map { index in
            annotation(
                "app-\(index)",
                target: .externalApp(URL(string: "mailto:reader\(index)@example.com")!),
                rect: CGRect(x: CGFloat(index) * 32, y: 30, width: 12, height: 10)
            )
        }
        var session = HighlightsLinkHintsSession(
            allVisibleTargets: apps + [
                annotation("web", target: web, rect: CGRect(x: 448, y: 30, width: 12, height: 10))
            ],
            viewport: viewport
        )
        XCTAssertEqual(session.handle(.hintCharacter("S")), .prefixMatched)
        XCTAssertEqual(session.handle(.tab), .modeChanged)
        XCTAssertEqual(session.mode, .backgroundTab)
        XCTAssertEqual(session.prefix, "")
        XCTAssertEqual(session.activeHints.map(\.id), ["web"])

        XCTAssertEqual(session.modeCapsuleCopy, "Background tab · 1 web links · ⇥ fg · esc")
        XCTAssertEqual(session.handle(.tab), .modeChanged)
        XCTAssertEqual(session.prefix, "")
        XCTAssertEqual(session.activeHints.count, 15)
    }

    func testSingleTargetWaitsForConfirmationAndDismissAliasesMatch() {
        let target = HighlightsLinkTarget.internalGoTo(pageIndex: 2, normalizedY: nil)
        var session = HighlightsLinkHintsSession(
            allVisibleTargets: [
                annotation("one", target: target, rect: CGRect(x: 30, y: 40, width: 20, height: 10))
            ],
            viewport: viewport
        )
        XCTAssertEqual(session.prefix, "")
        XCTAssertEqual(session.activeHints.count, 1)
        XCTAssertEqual(session.destinationPreview, "→ Page 3")
        XCTAssertEqual(session.handle(.returnKey), .dispatch(session.activeHints[0]))
        XCTAssertEqual(session.handle(.escape), .dismiss)
        XCTAssertEqual(session.handle(.q), .dismiss)
        XCTAssertEqual(session.handle(.controlBracket), .dismiss)
    }

    func testBackgroundModeEmptyCopyExplainsAvailableInternalTargets() {
        let internalTarget = HighlightsLinkTarget.internalGoTo(pageIndex: 0, normalizedY: nil)
        let session = HighlightsLinkHintsSession(
            allVisibleTargets: [
                annotation(
                    "internal", target: internalTarget,
                    rect: CGRect(x: 30, y: 40, width: 20, height: 10))
            ],
            viewport: viewport,
            mode: .backgroundTab
        )
        XCTAssertEqual(
            session.modeCapsuleCopy, "No web links visible · press f for 1 internal links")

        let empty = HighlightsLinkHintsSession(
            allVisibleTargets: [], viewport: viewport, mode: .backgroundTab)
        XCTAssertEqual(empty.modeCapsuleCopy, "No links visible")
    }

    func testToastTrackerUsesRollingFifteenSecondWindowAndSanitizesDisplay() {
        var tracker = HighlightsBackgroundTabToastTracker()
        let url = URL(string: "https://user:secret@example.com/article?token=hidden#part")!
        let start = Date(timeIntervalSince1970: 1_000)
        let first = tracker.record(url: url, linkText: "  Read\n  this article  ", now: start)
        XCTAssertEqual(first.title, "Opened in background")
        XCTAssertEqual(first.destination, "example.com/article")
        XCTAssertEqual(first.detail, "Read this article")

        let second = tracker.record(url: url, linkText: "", now: start.addingTimeInterval(10))
        XCTAssertEqual(second.title, "Opened in background · 2")
        XCTAssertNil(second.detail)

        let third = tracker.record(
            url: url, linkText: String(repeating: "x", count: 81),
            now: start.addingTimeInterval(25.01))
        XCTAssertEqual(third.burstCount, 1)
        XCTAssertNil(third.detail)
    }

    func testCleanDestinationAndPreviewRemoveQueryAndCredentials() {
        let url = URL(string: "https://user:pass@example.com/a/b?token=secret#fragment")!
        XCTAssertEqual(HighlightsLinkHintsDisplay.cleanWebDestination(url), "example.com/a/b")
        XCTAssertEqual(
            HighlightsLinkHintsDisplay.destinationPreview(for: .web(url)), "example.com/a/b")
        XCTAssertEqual(
            HighlightsLinkHintsDisplay.destinationPreview(
                for: .remotePDF(filePath: "/tmp/source.pdf", pageIndex: 4)),
            "source.pdf · Page 5"
        )
    }

    private func annotation(
        _ id: String,
        page: Int = 0,
        target: HighlightsLinkTarget,
        rect: CGRect
    ) -> HighlightsLinkHintAnnotation {
        HighlightsLinkHintAnnotation(id: id, pageIndex: page, target: target, rect: rect)
    }

    private func assertRect(
        _ actual: CGRect,
        equals expected: CGRect,
        accuracy: CGFloat = 0.001,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: accuracy, file: file, line: line)
    }
}
