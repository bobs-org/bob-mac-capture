import AppKit
import RefsCore
import XCTest

@testable import BobMacCapture

@MainActor
final class HighlightsLinkHintsDispatcherTests: XCTestCase {
    func testChromeOsascriptPassesURLOnlyAsArgvAndPreservesActiveTab() {
        let url = URL(string: "https://docs.paperclip.ing/a?q=1")!
        XCTAssertEqual(ChromeOsascriptBackgroundTab.executablePath, "/usr/bin/osascript")
        XCTAssertEqual(ChromeOsascriptBackgroundTab.arguments(url: url), ["-", url.absoluteString])
        XCTAssertTrue(ChromeOsascriptBackgroundTab.script.contains("on run argv"))
        XCTAssertTrue(ChromeOsascriptBackgroundTab.script.contains("active tab index"))
        XCTAssertTrue(ChromeOsascriptBackgroundTab.script.contains("mode is \"normal\""))
        XCTAssertTrue(ChromeOsascriptBackgroundTab.script.contains("make new tab at end"))
        XCTAssertFalse(ChromeOsascriptBackgroundTab.script.contains(url.absoluteString))
        XCTAssertFalse(ChromeOsascriptBackgroundTab.script.contains("docs.paperclip.ing"))
    }

    func testChromeOsascriptParsesOKTabIdNoWindowAndTCCDenial() {
        XCTAssertEqual(
            ChromeOsascriptBackgroundTab.parseResult(
                stdout: "OK:648482142", stderr: "", status: 0),
            .opened(tabID: "648482142")
        )
        XCTAssertEqual(
            ChromeOsascriptBackgroundTab.parseResult(
                stdout: "ERR:no-window", stderr: "", status: 0),
            .noWindow
        )
        XCTAssertEqual(
            ChromeOsascriptBackgroundTab.parseResult(
                stdout: "",
                stderr: "execution error: Not authorized to send Apple events"
                    + " to Google Chrome. (-1743)",
                status: 1
            ),
            .notAuthorized
        )
        XCTAssertEqual(
            ChromeOsascriptBackgroundTab.parseResult(stdout: "oops", stderr: "", status: 1),
            .failed
        )
    }

    func testHammerspoonPageJumpURLPercentEncodesPathAndFormatsY() {
        let omitted = HighlightsLinkHintsDispatcher.hammerspoonPageJumpURL(
            path: "/Users/bryan/bob/lib/paperclip readme.pdf",
            pageNumber: 5
        )
        XCTAssertEqual(omitted?.scheme, "hammerspoon")
        XCTAssertEqual(omitted?.host, "bob-highlights-page")
        let omittedComponents = URLComponents(url: omitted!, resolvingAgainstBaseURL: false)
        XCTAssertEqual(
            omittedComponents?.queryItems?.first(where: { $0.name == "path" })?.value,
            "/Users/bryan/bob/lib/paperclip readme.pdf"
        )
        XCTAssertEqual(
            omittedComponents?.queryItems?.first(where: { $0.name == "page" })?.value,
            "5"
        )
        XCTAssertNil(omittedComponents?.queryItems?.first(where: { $0.name == "y" }))

        for nonFinite in [CGFloat.nan, .infinity, -.infinity] {
            let url = HighlightsLinkHintsDispatcher.hammerspoonPageJumpURL(
                path: "/tmp/doc.pdf",
                pageNumber: 2,
                normalizedY: nonFinite
            )
            let components = URLComponents(url: url!, resolvingAgainstBaseURL: false)
            XCTAssertNil(components?.queryItems?.first(where: { $0.name == "y" }))
        }

        let cases: [(CGFloat, String)] = [
            (-0.0, "0.000000"),
            (-0.4, "0.000000"),
            (0.0, "0.000000"),
            (0.713182, "0.713182"),
            (1.0, "1.000000"),
            (1.6, "1.000000"),
        ]
        for (input, expected) in cases {
            let url = HighlightsLinkHintsDispatcher.hammerspoonPageJumpURL(
                path: "/tmp/doc.pdf",
                pageNumber: 13,
                normalizedY: input
            )
            let components = URLComponents(url: url!, resolvingAgainstBaseURL: false)
            let yItems = components?.queryItems?.filter { $0.name == "y" } ?? []
            XCTAssertEqual(yItems.count, 1)
            XCTAssertEqual(yItems.first?.value, expected)
        }
    }

    func testPageJumperUsesNonActivatingHandoffForCrossPageJump() async {
        let opener = FakeURLOpener()
        var scrolls: [(Int, CGFloat?, Int)] = []
        let jumper = HighlightsHammerspoonPageJumper(
            isHammerspoonRunning: { true },
            urlOpener: opener,
            scrollToPage: { page, y, count in
                scrolls.append((page, y, count))
                return true
            }
        )

        let accepted = await jumper.jumpToPage(
            documentPath: "/tmp/report & notes.pdf",
            targetPageIndex: 12,
            currentPageIndex: 7,
            normalizedY: 0.713182,
            totalPages: 23
        )

        XCTAssertTrue(accepted)
        XCTAssertTrue(opener.opened.isEmpty)
        XCTAssertEqual(opener.nonActivating.count, 1)
        XCTAssertNil(opener.nonActivating[0].1)
        let components = URLComponents(
            url: opener.nonActivating[0].0, resolvingAgainstBaseURL: false
        )
        XCTAssertEqual(components?.scheme, "hammerspoon")
        XCTAssertEqual(components?.host, "bob-highlights-page")
        XCTAssertEqual(
            components?.queryItems?.first(where: { $0.name == "path" })?.value,
            "/tmp/report & notes.pdf"
        )
        XCTAssertEqual(
            components?.queryItems?.first(where: { $0.name == "page" })?.value,
            "13"
        )
        XCTAssertEqual(
            components?.queryItems?.first(where: { $0.name == "y" })?.value,
            "0.713182"
        )
        XCTAssertTrue(scrolls.isEmpty)
    }

    func testPageJumperCrossPageRoutesAndDirectFallbacks() async {
        // Cross-page with nil normalizedY omits y; unknown current page uses cross-page route.
        let opener = FakeURLOpener()
        var scrolls: [(Int, CGFloat?, Int)] = []
        var hammerspoonRunning = true
        let jumper = HighlightsHammerspoonPageJumper(
            isHammerspoonRunning: { hammerspoonRunning },
            urlOpener: opener,
            scrollToPage: { page, y, count in
                scrolls.append((page, y, count))
                return true
            }
        )

        let nilOffsetAccepted = await jumper.jumpToPage(
            documentPath: "/tmp/report & notes.pdf",
            targetPageIndex: 12,
            currentPageIndex: 7,
            normalizedY: nil,
            totalPages: 23
        )
        XCTAssertTrue(nilOffsetAccepted)
        let nilOffsetComponents = URLComponents(
            url: opener.nonActivating[0].0, resolvingAgainstBaseURL: false
        )
        XCTAssertNil(nilOffsetComponents?.queryItems?.first(where: { $0.name == "y" }))
        XCTAssertTrue(scrolls.isEmpty)

        let unknownCurrentAccepted = await jumper.jumpToPage(
            documentPath: "/tmp/report & notes.pdf",
            targetPageIndex: 12,
            currentPageIndex: nil,
            normalizedY: 0.713182,
            totalPages: 23
        )
        XCTAssertTrue(unknownCurrentAccepted)
        XCTAssertEqual(opener.nonActivating.count, 2)
        let unknownComponents = URLComponents(
            url: opener.nonActivating[1].0, resolvingAgainstBaseURL: false
        )
        XCTAssertEqual(
            unknownComponents?.queryItems?.first(where: { $0.name == "y" })?.value,
            "0.713182"
        )
        XCTAssertTrue(scrolls.isEmpty)

        // Rejected handoff returns false with no second action and no scroll fallback.
        opener.openResult = false
        let rejected = await jumper.jumpToPage(
            documentPath: "/tmp/report & notes.pdf",
            targetPageIndex: 12,
            currentPageIndex: 7,
            normalizedY: 0.713182,
            totalPages: 23
        )
        XCTAssertFalse(rejected)
        XCTAssertEqual(opener.nonActivating.count, 3)
        XCTAssertTrue(opener.opened.isEmpty)
        XCTAssertTrue(scrolls.isEmpty)

        // Same-page link scrolls directly once with original arguments without opening a URL.
        opener.openResult = true
        let samePage = await jumper.jumpToPage(
            documentPath: "/tmp/report & notes.pdf",
            targetPageIndex: 7,
            currentPageIndex: 7,
            normalizedY: 0.713182,
            totalPages: 23
        )
        XCTAssertTrue(samePage)
        XCTAssertEqual(opener.nonActivating.count, 3)
        XCTAssertEqual(scrolls.count, 1)
        XCTAssertEqual(scrolls[0].0, 7)
        XCTAssertEqual(scrolls[0].1, 0.713182)
        XCTAssertEqual(scrolls[0].2, 23)

        // Hammerspoon absent scrolls directly once with original arguments without opening a URL.
        hammerspoonRunning = false
        let noHammerspoon = await jumper.jumpToPage(
            documentPath: "/tmp/report & notes.pdf",
            targetPageIndex: 12,
            currentPageIndex: 7,
            normalizedY: 0.4,
            totalPages: 23
        )
        XCTAssertTrue(noHammerspoon)
        XCTAssertEqual(opener.nonActivating.count, 3)
        XCTAssertEqual(scrolls.count, 2)
        XCTAssertEqual(scrolls[1].0, 12)
        XCTAssertEqual(scrolls[1].1, 0.4)
        XCTAssertEqual(scrolls[1].2, 23)
    }

    func testForegroundWebAndGoToTransports() async {
        let env = makeEnvironment()
        let web = makeHint(
            id: "web",
            target: .web(URL(string: "https://example.com/x")!),
            pageIndex: 0
        )
        await env.dispatcher.dispatch(web, snapshot: env.snapshot, mode: .foreground)
        XCTAssertEqual(env.urlOpener.opened, [URL(string: "https://example.com/x")!])
        XCTAssertTrue(env.toasts.shown.isEmpty)

        let goTo = makeHint(
            id: "goto",
            target: .internalGoTo(pageIndex: 4, normalizedY: 0.25),
            pageIndex: 0
        )
        await env.dispatcher.dispatch(goTo, snapshot: env.snapshot, mode: .foreground)
        XCTAssertEqual(env.pageJumper.jumps.count, 1)
        XCTAssertEqual(env.pageJumper.jumps[0].targetPageIndex, 4)
        XCTAssertEqual(env.pageJumper.jumps[0].currentPageIndex, 0)
        XCTAssertEqual(env.pageJumper.jumps[0].normalizedY, 0.25)
    }

    func testRemotePDFOpensInHighlights() async {
        let env = makeEnvironment()
        let hint = makeHint(
            id: "remote",
            target: .remotePDF(filePath: "/tmp/other.pdf", pageIndex: 2),
            pageIndex: 0
        )
        await env.dispatcher.dispatch(hint, snapshot: env.snapshot, mode: .foreground)
        XCTAssertEqual(env.remotePDF.opened.map(\.path), ["/tmp/other.pdf"])
    }

    func testBackgroundTabSuccessShowsBurstToastAndColdChromeOpensNonActivating() async {
        let env = makeEnvironment()
        env.chrome.outcome = .opened(tabID: "1")
        let url = URL(string: "https://docs.paperclip.ing/guides")!
        let hint = makeHint(id: "web", target: .web(url), pageIndex: 0, text: "guides")
        await env.dispatcher.dispatch(hint, snapshot: env.snapshot, mode: .backgroundTab)
        XCTAssertEqual(env.chrome.opened, [url])
        XCTAssertEqual(env.toasts.shown.last?.title, "Opened in background")
        XCTAssertEqual(env.toasts.shown.last?.value, "docs.paperclip.ing/guides")
        XCTAssertEqual(env.toasts.shown.last?.style, .backgroundTab)

        env.nowDate = env.nowDate.addingTimeInterval(1)
        await env.dispatcher.dispatch(hint, snapshot: env.snapshot, mode: .backgroundTab)
        XCTAssertEqual(env.toasts.shown.last?.title, "Opened in background · 2")

        env.chrome.outcome = .noWindow
        await env.dispatcher.dispatch(hint, snapshot: env.snapshot, mode: .backgroundTab)
        XCTAssertEqual(env.urlOpener.nonActivating.count, 1)
        XCTAssertEqual(env.urlOpener.nonActivating[0].0, url)
        XCTAssertEqual(env.toasts.shown.last?.title, "Opened in Chrome")
    }

    func testTCCDenialAndOpenFailureToasts() async {
        let env = makeEnvironment()
        let url = URL(string: "https://example.com")!
        let hint = makeHint(id: "web", target: .web(url), pageIndex: 0)
        env.chrome.outcome = .notAuthorized
        await env.dispatcher.dispatch(hint, snapshot: env.snapshot, mode: .backgroundTab)
        XCTAssertEqual(
            env.toasts.shown.last?.title,
            HighlightsLinkHintsDispatcher.automationToast
        )
        XCTAssertEqual(env.toasts.shown.last?.style, .warning)

        env.chrome.outcome = .failed
        await env.dispatcher.dispatch(hint, snapshot: env.snapshot, mode: .backgroundTab)
        XCTAssertEqual(
            env.toasts.shown.last?.title,
            HighlightsLinkHintsDispatcher.openFailureToast
        )

        env.urlOpener.openResult = false
        await env.dispatcher.dispatch(hint, snapshot: env.snapshot, mode: .foreground)
        XCTAssertEqual(
            env.toasts.shown.last?.title,
            HighlightsLinkHintsDispatcher.openFailureToast
        )
    }

    func testStaleSnapshotAbortsDispatch() async {
        let env = makeEnvironment()
        env.freshness.fresh = false
        let hint = makeHint(
            id: "web",
            target: .web(URL(string: "https://example.com")!),
            pageIndex: 0
        )
        await env.dispatcher.dispatch(hint, snapshot: env.snapshot, mode: .foreground)
        XCTAssertTrue(env.urlOpener.opened.isEmpty)
        XCTAssertEqual(
            env.toasts.shown.last?.title,
            HighlightsLinkHintsDispatcher.staleToast
        )
        XCTAssertEqual(env.toasts.shown.last?.style, .warning)
    }

    func testEmptyViewportToastUsesSessionCopy() {
        let env = makeEnvironment()
        let session = HighlightsLinkHintsSession(
            allVisibleTargets: [
                HighlightsLinkHintAnnotation(
                    id: "goto",
                    pageIndex: 0,
                    target: .internalGoTo(pageIndex: 1, normalizedY: nil),
                    rect: CGRect(x: 20, y: 20, width: 20, height: 10)
                )
            ],
            viewport: CGRect(x: 0, y: 0, width: 400, height: 300),
            mode: .backgroundTab
        )
        env.dispatcher.showEmptyViewport(
            session: session,
            host: NSRect(x: 0, y: 0, width: 400, height: 300)
        )
        XCTAssertEqual(
            env.toasts.shown.last?.title,
            "No web links visible · press f for 1 internal links"
        )
        XCTAssertEqual(env.toasts.shown.last?.style, .info)
        XCTAssertEqual(
            env.toasts.shown.last?.holdDuration,
            RefsGlassToastController.bottomToastHoldDuration
        )
    }

    func testGoToFailureToastNamesThePage() async {
        let env = makeEnvironment()
        env.pageJumper.result = false
        let hint = makeHint(
            id: "goto",
            target: .internalGoTo(pageIndex: 6, normalizedY: nil),
            pageIndex: 0
        )
        await env.dispatcher.dispatch(hint, snapshot: env.snapshot, mode: .foreground)
        XCTAssertEqual(env.toasts.shown.last?.title, "Couldn't jump to page 7")
    }

    func testAppSettingsLinkHintsDefaultOnAndPersist() {
        let suiteName = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.refsHighlightsLinkHintsEnabled)

        settings.refsHighlightsLinkHintsEnabled = false
        XCTAssertFalse(defaults.bool(forKey: "refsHighlightsLinkHintsEnabled"))
        XCTAssertFalse(AppSettings(defaults: defaults).refsHighlightsLinkHintsEnabled)

        settings.refsHighlightsLinkHintsEnabled = true
        XCTAssertTrue(defaults.bool(forKey: "refsHighlightsLinkHintsEnabled"))
        XCTAssertTrue(AppSettings(defaults: defaults).refsHighlightsLinkHintsEnabled)
    }

    func testControllerShowsEmptyToastAndOverlayForHints() async {
        let reader = FakeLinkHintsReader()
        reader.snapshot = makeSnapshot(annotations: [])
        let env = makeEnvironment()
        let controller = HighlightsLinkHintsController(
            reader: reader,
            dispatcher: env.dispatcher,
            panel: HighlightsLinkHintsPanelController(
                reduceMotion: { true },
                reduceTransparency: { true },
                primaryScreenHeight: { 900 }
            )
        )
        defer { controller.stop() }

        controller.beginSession(mode: .foreground)
        try? await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertFalse(controller.isOverlayVisible)
        XCTAssertEqual(env.toasts.shown.last?.style, .info)

        reader.snapshot = makeSnapshot(annotations: [
            HighlightsLinkHintAnnotation(
                id: "web",
                pageIndex: 0,
                target: .web(URL(string: "https://example.com")!),
                rect: CGRect(x: 30, y: 30, width: 24, height: 12)
            )
        ])
        controller.beginSession(mode: .foreground)
        try? await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertTrue(controller.isOverlayVisible)
        controller.dismissOverlay()
        XCTAssertFalse(controller.isOverlayVisible)
    }

    private func makeEnvironment() -> TestEnvironment {
        let urlOpener = FakeURLOpener()
        let chrome = FakeChromeOpener()
        let pageJumper = FakePageJumper()
        let remotePDF = FakeRemotePDFOpener()
        let toasts = FakeToastPresenter()
        let freshness = FakeFreshness()
        var now = Date(timeIntervalSince1970: 1_000)
        let dispatcher = HighlightsLinkHintsDispatcher(
            urlOpener: urlOpener,
            chromeOpener: chrome,
            pageJumper: pageJumper,
            remotePDFOpener: remotePDF,
            toasts: toasts,
            freshness: freshness,
            chromeAppURL: { URL(fileURLWithPath: "/Applications/Google Chrome.app") },
            now: { now },
            primaryScreenHeight: { 900 }
        )
        return TestEnvironment(
            dispatcher: dispatcher,
            urlOpener: urlOpener,
            chrome: chrome,
            pageJumper: pageJumper,
            remotePDF: remotePDF,
            toasts: toasts,
            freshness: freshness,
            snapshot: makeSnapshot(),
            nowDate: now,
            setNow: { now = $0 }
        )
    }

    private func makeSnapshot(
        annotations: [HighlightsLinkHintAnnotation] = []
    ) -> HighlightsLinkHintsSnapshot {
        HighlightsLinkHintsSnapshot(
            highlightsPID: 11,
            documentURL: URL(fileURLWithPath: "/tmp/paperclip.pdf"),
            canonicalPath: "/tmp/paperclip.pdf",
            fileSize: 64,
            fileModificationTime: 2,
            scrollAreaFrame: CGRect(x: 10, y: 20, width: 800, height: 600),
            visiblePages: [
                HighlightsVisiblePDFPage(
                    pageIndex: 0,
                    frame: CGRect(x: 10, y: 20, width: 800, height: 600)
                )
            ],
            currentPageIndex: 0,
            totalPages: 12,
            annotations: annotations
        )
    }

    private func makeHint(
        id: String,
        target: HighlightsLinkTarget,
        pageIndex: Int,
        text: String? = nil
    ) -> HighlightsLinkHint {
        HighlightsLinkHint(
            id: id,
            pageIndex: pageIndex,
            target: target,
            code: "S",
            highlightRects: [CGRect(x: 20, y: 20, width: 30, height: 12)],
            badgeFrame: CGRect(x: 17, y: 17, width: 18, height: 17.5),
            anchorPoint: CGPoint(x: 17, y: 17),
            needsLeaderTick: false,
            linkText: text
        )
    }
}

@MainActor
private final class TestEnvironment {
    let dispatcher: HighlightsLinkHintsDispatcher
    let urlOpener: FakeURLOpener
    let chrome: FakeChromeOpener
    let pageJumper: FakePageJumper
    let remotePDF: FakeRemotePDFOpener
    let toasts: FakeToastPresenter
    let freshness: FakeFreshness
    let snapshot: HighlightsLinkHintsSnapshot
    var nowDate: Date {
        didSet { setNow(nowDate) }
    }
    private let setNow: (Date) -> Void

    init(
        dispatcher: HighlightsLinkHintsDispatcher,
        urlOpener: FakeURLOpener,
        chrome: FakeChromeOpener,
        pageJumper: FakePageJumper,
        remotePDF: FakeRemotePDFOpener,
        toasts: FakeToastPresenter,
        freshness: FakeFreshness,
        snapshot: HighlightsLinkHintsSnapshot,
        nowDate: Date,
        setNow: @escaping (Date) -> Void
    ) {
        self.dispatcher = dispatcher
        self.urlOpener = urlOpener
        self.chrome = chrome
        self.pageJumper = pageJumper
        self.remotePDF = remotePDF
        self.toasts = toasts
        self.freshness = freshness
        self.snapshot = snapshot
        self.nowDate = nowDate
        self.setNow = setNow
    }
}

@MainActor
private final class FakeURLOpener: HighlightsLinkURLOpening {
    var opened: [URL] = []
    var nonActivating: [(URL, URL?)] = []
    var openResult = true

    func open(_ url: URL) async -> Bool {
        opened.append(url)
        return openResult
    }

    func openNonActivating(_ url: URL, applicationURL: URL?) async -> Bool {
        nonActivating.append((url, applicationURL))
        return openResult
    }
}

@MainActor
private final class FakeChromeOpener: ChromeBackgroundTabOpening {
    var opened: [URL] = []
    var outcome: ChromeBackgroundTabOutcome = .opened(tabID: "1")

    func openBackgroundTab(url: URL) async -> ChromeBackgroundTabOutcome {
        opened.append(url)
        return outcome
    }
}

@MainActor
private final class FakePageJumper: HighlightsPageJumping {
    struct Jump: Equatable {
        var documentPath: String
        var targetPageIndex: Int
        var currentPageIndex: Int?
        var normalizedY: CGFloat?
        var totalPages: Int
    }

    var jumps: [Jump] = []
    var result = true

    func jumpToPage(
        documentPath: String,
        targetPageIndex: Int,
        currentPageIndex: Int?,
        normalizedY: CGFloat?,
        totalPages: Int
    ) async -> Bool {
        jumps.append(
            Jump(
                documentPath: documentPath,
                targetPageIndex: targetPageIndex,
                currentPageIndex: currentPageIndex,
                normalizedY: normalizedY,
                totalPages: totalPages
            )
        )
        return result
    }
}

@MainActor
private final class FakeRemotePDFOpener: HighlightsRemotePDFOpening {
    var opened: [URL] = []
    var result = true

    func openPDF(_ url: URL) async -> Bool {
        opened.append(url)
        return result
    }
}

@MainActor
private final class FakeToastPresenter: HighlightsLinkHintsToastPresenting {
    struct Toast: Equatable {
        var title: String
        var value: String
        var detail: String?
        var style: RefsGlassToastStyle
        var holdDuration: TimeInterval?
    }

    var shown: [Toast] = []

    func showBottomCenter(
        title: String,
        value: String,
        detail: String?,
        style: RefsGlassToastStyle,
        holdDuration: TimeInterval?,
        in host: NSRect
    ) {
        shown.append(
            Toast(
                title: title, value: value, detail: detail, style: style,
                holdDuration: holdDuration)
        )
    }
}

@MainActor
private final class FakeFreshness: HighlightsLinkHintsFreshnessChecking {
    var fresh = true

    func validateFreshness(
        for snapshot: HighlightsLinkHintsSnapshot,
        selectedPageIndex: Int
    ) async -> Bool {
        fresh
    }
}

private final class FakeLinkHintsReader: HighlightsLinkHintsReading, @unchecked Sendable {
    var snapshot: HighlightsLinkHintsSnapshot?
    var focused = true
    var fresh = true

    func isPDFReadingFocused(expectedBundleID: String?) -> Bool { focused }

    func captureSnapshot() async -> HighlightsLinkHintsSnapshot? { snapshot }

    func validateFreshness(
        for snapshot: HighlightsLinkHintsSnapshot,
        selectedPageIndex: Int
    ) async -> Bool {
        fresh
    }

    func scrollToPage(_ pageIndex: Int, normalizedY: CGFloat?, totalPages: Int) async -> Bool {
        true
    }
}
