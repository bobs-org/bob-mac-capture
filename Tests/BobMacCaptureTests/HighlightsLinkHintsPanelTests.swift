import AppKit
import RefsCore
import SwiftUI
import XCTest

@testable import BobMacCapture

@MainActor
final class HighlightsLinkHintsPanelTests: XCTestCase {
    func testPanelStyleMaskLevelAndCollectionBehavior() {
        let panel = HighlightsLinkHintsPanel.makePanel()
        XCTAssertEqual(panel.styleMask, [.borderless, .nonactivatingPanel])
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertEqual(panel.level, .floating)
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertTrue(panel.collectionBehavior.contains(.transient))
        XCTAssertTrue(panel.collectionBehavior.contains(.ignoresCycle))
        XCTAssertFalse(panel.isOpaque)
        XCTAssertFalse(panel.hasShadow)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertFalse(panel.isReleasedWhenClosed)
        XCTAssertFalse(panel.becomesKeyOnlyIfNeeded)
        XCTAssertTrue(panel.ignoresMouseEvents)
    }

    func testHintKeyViewIsAccessibilityGroupFirstResponder() {
        let view = HighlightsHintKeyView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        XCTAssertTrue(view.acceptsFirstResponder)
        XCTAssertTrue(view.isAccessibilityElement())
        XCTAssertEqual(view.accessibilityRole(), .group)
        XCTAssertEqual(view.accessibilityLabel(), "Highlights link hints")
    }

    func testEventRouterMapsHintKeysDismissAliasesAndConsumesCommandChords() {
        XCTAssertEqual(
            HighlightsLinkHintsEventRouter.outcome(
                keyCode: 1, charactersIgnoringModifiers: "s",
                command: false, option: false, control: false
            ),
            .action(.hintCharacter("s"))
        )
        XCTAssertEqual(
            HighlightsLinkHintsEventRouter.outcome(
                keyCode: 0, charactersIgnoringModifiers: "a",
                command: false, option: false, control: false
            ),
            .action(.hintCharacter("a"))
        )
        XCTAssertEqual(
            HighlightsLinkHintsEventRouter.outcome(
                keyCode: HighlightsLinkHintsEventRouter.KeyCode.delete,
                charactersIgnoringModifiers: "",
                command: false, option: false, control: false
            ),
            .action(.backspace)
        )
        XCTAssertEqual(
            HighlightsLinkHintsEventRouter.outcome(
                keyCode: HighlightsLinkHintsEventRouter.KeyCode.tab,
                charactersIgnoringModifiers: "\t",
                command: false, option: false, control: false
            ),
            .action(.tab)
        )
        XCTAssertEqual(
            HighlightsLinkHintsEventRouter.outcome(
                keyCode: HighlightsLinkHintsEventRouter.KeyCode.return,
                charactersIgnoringModifiers: "\r",
                command: false, option: false, control: false
            ),
            .action(.returnKey)
        )
        XCTAssertEqual(
            HighlightsLinkHintsEventRouter.outcome(
                keyCode: HighlightsLinkHintsEventRouter.KeyCode.escape,
                charactersIgnoringModifiers: "\u{1b}",
                command: false, option: false, control: false
            ),
            .action(.escape)
        )
        XCTAssertEqual(
            HighlightsLinkHintsEventRouter.outcome(
                keyCode: HighlightsLinkHintsEventRouter.KeyCode.q,
                charactersIgnoringModifiers: "q",
                command: false, option: false, control: false
            ),
            .action(.q)
        )
        XCTAssertEqual(
            HighlightsLinkHintsEventRouter.outcome(
                keyCode: HighlightsLinkHintsEventRouter.KeyCode.leftBracket,
                charactersIgnoringModifiers: "[",
                command: false, option: false, control: true
            ),
            .action(.controlBracket)
        )
        XCTAssertEqual(
            HighlightsLinkHintsEventRouter.outcome(
                keyCode: 12, charactersIgnoringModifiers: "q",
                command: true, option: false, control: false
            ),
            .dismissAndConsume
        )
        XCTAssertEqual(
            HighlightsLinkHintsEventRouter.outcome(
                keyCode: 4, charactersIgnoringModifiers: "h",
                command: true, option: false, control: false
            ),
            .dismissAndConsume
        )
    }

    func testPanelKeyHandlingNarrowsPrefixFlipsModeAndDismisses() {
        let controller = HighlightsLinkHintsPanelController(
            reduceMotion: { true },
            reduceTransparency: { true },
            primaryScreenHeight: { 900 }
        )
        defer { controller.dismiss() }
        controller.show(session: makeSession(), snapshot: makeSnapshot())

        // 15 targets use the prefix-free codebook: S is the two-letter
        // prefix (SS, SA), not a unique one-letter dispatch.
        XCTAssertEqual(
            controller.apply(.hintCharacter("S")),
            .prefixMatched
        )
        XCTAssertEqual(controller.currentSession?.prefix, "S")
        XCTAssertEqual(controller.currentSession?.matchingHints.count, 2)

        XCTAssertEqual(controller.apply(.backspace), .prefixMatched)
        XCTAssertEqual(controller.currentSession?.prefix, "")

        XCTAssertEqual(controller.apply(.tab), .modeChanged)
        XCTAssertEqual(controller.currentSession?.mode, .backgroundTab)
        XCTAssertEqual(controller.currentSession?.activeHints.count, 1)

        XCTAssertEqual(controller.apply(.tab), .modeChanged)
        XCTAssertEqual(controller.apply(.returnKey), .unchanged)

        let event = keyEvent(
            keyCode: 12, characters: "q", modifiers: .command)
        XCTAssertNil(controller.processKeyEvent(event))
        XCTAssertFalse(controller.isVisible)
    }

    func testUniqueCompleteOneLetterHintDispatches() {
        let controller = HighlightsLinkHintsPanelController(
            reduceMotion: { true },
            reduceTransparency: { true },
            primaryScreenHeight: { 900 }
        )
        defer { controller.dismiss() }
        let session = HighlightsLinkHintsSession(
            allVisibleTargets: [
                annotation(
                    id: "web",
                    target: .web(URL(string: "https://example.com/a")!),
                    rect: CGRect(x: 40, y: 40, width: 24, height: 12)
                ),
                annotation(
                    id: "goto",
                    target: .internalGoTo(pageIndex: 1, normalizedY: 0.3),
                    rect: CGRect(x: 120, y: 40, width: 24, height: 12)
                ),
                annotation(
                    id: "mail",
                    target: .externalApp(URL(string: "mailto:reader@example.com")!),
                    rect: CGRect(x: 200, y: 40, width: 24, height: 12)
                ),
            ],
            viewport: CGRect(x: 0, y: 0, width: 640, height: 480)
        )
        controller.show(
            session: session,
            snapshot: makeSnapshot(annotations: session.allVisibleTargets)
        )
        let result = controller.apply(.hintCharacter("S"))
        guard case .dispatch(let hint) = result else {
            return XCTFail(
                "Expected unique S to dispatch, got \(String(describing: result))")
        }
        XCTAssertEqual(hint.id, "web")
        XCTAssertEqual(hint.code, "S")
    }

    func testEscapeQAndControlBracketDismissTheOverlay() {
        for action in [
            HighlightsLinkHintsSessionAction.escape,
            .q,
            .controlBracket,
        ] {
            let controller = HighlightsLinkHintsPanelController(
                reduceMotion: { true },
                reduceTransparency: { true },
                primaryScreenHeight: { 900 }
            )
            controller.show(session: makeSession(), snapshot: makeSnapshot())
            XCTAssertEqual(controller.apply(action), .dismiss)
            XCTAssertFalse(controller.isVisible)
        }
    }

    func testSingleHintReturnDispatchesAndCommandQIsConsumed() async {
        var dispatched: HighlightsLinkHint?
        let controller = HighlightsLinkHintsPanelController(
            reduceMotion: { true },
            reduceTransparency: { true },
            primaryScreenHeight: { 900 }
        )
        controller.onDispatch = { hint, _, _ in dispatched = hint }
        let session = HighlightsLinkHintsSession(
            allVisibleTargets: [
                annotation(
                    id: "one",
                    target: .internalGoTo(pageIndex: 2, normalizedY: 0.4),
                    rect: CGRect(x: 40, y: 50, width: 24, height: 12)
                )
            ],
            viewport: CGRect(x: 0, y: 0, width: 640, height: 480)
        )
        controller.show(
            session: session,
            snapshot: makeSnapshot(annotations: session.allVisibleTargets)
        )
        XCTAssertEqual(controller.apply(.returnKey), .dispatch(session.activeHints[0]))
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(dispatched?.id, "one")

        let reopen = HighlightsLinkHintsPanelController(
            reduceMotion: { true },
            reduceTransparency: { true },
            primaryScreenHeight: { 900 }
        )
        reopen.show(
            session: session,
            snapshot: makeSnapshot(annotations: session.allVisibleTargets)
        )
        let commandQ = keyEvent(keyCode: 12, characters: "q", modifiers: .command)
        XCTAssertNil(reopen.processKeyEvent(commandQ))
        XCTAssertFalse(reopen.isVisible)
    }

    func testPalettesMatchModeAndTargetFamilies() {
        XCTAssertEqual(
            HighlightsLinkHintsKeycapPalette.palette(
                for: .web(URL(string: "https://example.com")!),
                mode: .foreground
            ),
            .external
        )
        XCTAssertEqual(
            HighlightsLinkHintsKeycapPalette.palette(
                for: .internalGoTo(pageIndex: 1, normalizedY: nil),
                mode: .foreground
            ),
            .goTo
        )
        XCTAssertEqual(
            HighlightsLinkHintsKeycapPalette.palette(
                for: .web(URL(string: "https://example.com")!),
                mode: .backgroundTab
            ),
            .backgroundTab
        )
    }

    func testRenderKeycapsModeCapsuleAndBackgroundTabToast() throws {
        let viewport = CGRect(x: 0, y: 0, width: 520, height: 220)
        let session = HighlightsLinkHintsSession(
            allVisibleTargets: [
                annotation(
                    id: "web",
                    target: .web(URL(string: "https://docs.paperclip.ing/guides")!),
                    rect: CGRect(x: 36, y: 40, width: 90, height: 14),
                    text: "guides"
                ),
                annotation(
                    id: "goto",
                    target: .internalGoTo(pageIndex: 4, normalizedY: 0.2),
                    rect: CGRect(x: 200, y: 88, width: 70, height: 14)
                ),
                annotation(
                    id: "obsidian",
                    target: .externalApp(URL(string: "obsidian://open?vault=bob")!),
                    rect: CGRect(x: 360, y: 130, width: 80, height: 14)
                ),
            ],
            viewport: viewport
        )
        let overlay = HighlightsLinkHintsOverlayView(
            session: session,
            previewMode: true,
            highlighterBackdrop: true
        )
        let capsule = HighlightsLinkHintsModeCapsuleView(
            text: "↗ Open link · 3 links · ⇥ bg · esc",
            iconName: "arrow.up.right",
            preview: "docs.paperclip.ing/guides",
            previewMode: true
        )
        let toast = RefsGlassToastView(
            title: "Opened in background · 2",
            value: "docs.paperclip.ing/guides",
            detail: "guides",
            style: .backgroundTab,
            previewMode: true
        )
        let keycaps = HStack(spacing: 16) {
            HighlightsLinkHintsKeycapView(
                code: "S", prefixLength: 0, palette: .external)
            HighlightsLinkHintsKeycapView(
                code: "A", prefixLength: 0, palette: .goTo)
            HighlightsLinkHintsKeycapView(
                code: "SA", prefixLength: 1, palette: .backgroundTab)
        }
        .padding(16)
        .background(HighlightsLinkHintsOverlayGeometry.highlighterInk)

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            try RenderFixtureWriter.write(
                overlay, name: "highlights-link-hints-overlay", width: 520,
                appearance: appearance)
            try RenderFixtureWriter.write(
                capsule.padding(16), name: "highlights-link-hints-mode-capsule",
                width: 360, appearance: appearance)
            try RenderFixtureWriter.write(
                toast, name: "highlights-link-hints-background-tab-toast",
                width: 320, appearance: appearance)
            try RenderFixtureWriter.write(
                keycaps, name: "highlights-link-hints-keycaps", width: 280,
                appearance: appearance)
        }
        try RenderFixtureWriter.write(
            HighlightsLinkHintsModeCapsuleView(
                text: "Background tab · 1 web links · ⇥ fg · esc",
                iconName: "rectangle.on.rectangle",
                preview: "docs.paperclip.ing/guides",
                previewMode: true,
                reduceTransparency: true
            ).padding(16),
            name: "highlights-link-hints-mode-capsule-reduce-transparency",
            width: 360,
            appearance: .aqua
        )
        try RenderFixtureWriter.write(
            RefsGlassToastView(
                title: "Opened in background",
                value: "docs.paperclip.ing/guides",
                style: .backgroundTab,
                previewMode: true,
                reduceTransparency: true
            ),
            name: "highlights-link-hints-background-tab-toast-reduce-transparency",
            width: 320,
            appearance: .aqua
        )
    }

    private func makeSession() -> HighlightsLinkHintsSession {
        let mail = (0..<13).map { index in
            annotation(
                id: "mail-\(index)",
                target: .externalApp(URL(string: "mailto:reader\(index)@example.com")!),
                rect: CGRect(x: CGFloat(index) * 32, y: 40, width: 24, height: 12)
            )
        }
        return HighlightsLinkHintsSession(
            allVisibleTargets: mail + [
                annotation(
                    id: "goto",
                    target: .internalGoTo(pageIndex: 1, normalizedY: 0.3),
                    rect: CGRect(x: 416, y: 40, width: 24, height: 12)
                ),
                annotation(
                    id: "web",
                    target: .web(URL(string: "https://example.com/a")!),
                    rect: CGRect(x: 448, y: 40, width: 24, height: 12)
                ),
            ],
            viewport: CGRect(x: 0, y: 0, width: 640, height: 480)
        )
    }

    private func makeSnapshot(
        annotations: [HighlightsLinkHintAnnotation]? = nil
    ) -> HighlightsLinkHintsSnapshot {
        let targets = annotations ?? makeSession().allVisibleTargets
        return HighlightsLinkHintsSnapshot(
            highlightsPID: 7,
            documentURL: URL(fileURLWithPath: "/tmp/paperclip.pdf"),
            canonicalPath: "/tmp/paperclip.pdf",
            fileSize: 32,
            fileModificationTime: 1,
            scrollAreaFrame: CGRect(x: 0, y: 0, width: 640, height: 480),
            visiblePages: [
                HighlightsVisiblePDFPage(
                    pageIndex: 0,
                    frame: CGRect(x: 0, y: 0, width: 640, height: 480)
                )
            ],
            currentPageIndex: 0,
            totalPages: 8,
            annotations: targets
        )
    }

    private func annotation(
        id: String,
        target: HighlightsLinkTarget,
        rect: CGRect,
        text: String? = nil
    ) -> HighlightsLinkHintAnnotation {
        HighlightsLinkHintAnnotation(
            id: id, pageIndex: 0, target: target, rect: rect, linkText: text)
    }

    private func keyEvent(
        keyCode: UInt16,
        characters: String,
        modifiers: NSEvent.ModifierFlags
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        )!
    }
}
