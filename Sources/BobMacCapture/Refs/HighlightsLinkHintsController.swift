import AppKit
import RefsCore

/// Owns one link-hints session: snapshot capture, overlay presentation,
/// dispatch, and empty-viewport toasts. The key monitor calls
/// `beginSession(mode:)` on `@MainActor`.
@MainActor
final class HighlightsLinkHintsController {
    private let reader: HighlightsLinkHintsReading
    let dispatcher: HighlightsLinkHintsDispatcher
    let panel: HighlightsLinkHintsPanelController
    var onOverlayVisibilityChange: (() -> Void)?

    var isOverlayVisible: Bool { panel.isVisible }

    init(
        reader: HighlightsLinkHintsReading,
        dispatcher: HighlightsLinkHintsDispatcher,
        panel: HighlightsLinkHintsPanelController? = nil
    ) {
        let panel = panel ?? HighlightsLinkHintsPanelController()
        self.reader = reader
        self.dispatcher = dispatcher
        self.panel = panel
        panel.onDispatch = { [weak self] hint, snapshot, mode in
            guard let self else { return }
            Task { @MainActor in
                await self.dispatcher.dispatch(hint, snapshot: snapshot, mode: mode)
            }
        }
        panel.onDismiss = { [weak self] in
            self?.onOverlayVisibilityChange?()
        }
    }

    func beginSession(mode: HighlightsLinkHintMode) {
        Task { @MainActor in
            await self.start(mode: mode)
        }
    }

    func dismissOverlay() {
        guard panel.isVisible else { return }
        panel.dismiss()
    }

    func stop() {
        dismissOverlay()
    }

    private func start(mode: HighlightsLinkHintMode) async {
        guard let snapshot = await reader.captureSnapshot() else { return }
        let session = HighlightsLinkHintsSession(
            allVisibleTargets: snapshot.annotations,
            viewport: snapshot.scrollAreaFrame,
            mode: mode
        )
        if session.activeHints.isEmpty {
            dispatcher.showEmptyViewport(
                session: session,
                host: dispatcher.hostRect(for: snapshot)
            )
            return
        }
        panel.show(session: session, snapshot: snapshot)
        onOverlayVisibilityChange?()
    }

    static func production(reader: HighlightsLinkHintsReading) -> HighlightsLinkHintsController {
        let urlOpener = WorkspaceHighlightsLinkURLOpener()
        let chromeOpener = ProcessChromeBackgroundTabOpener()
        let pageJumper = HighlightsHammerspoonPageJumper(
            openURL: { url in await urlOpener.open(url) },
            scrollToPage: { page, normalizedY, totalPages in
                await reader.scrollToPage(
                    page, normalizedY: normalizedY, totalPages: totalPages)
            }
        )
        let dispatcher = HighlightsLinkHintsDispatcher(
            urlOpener: urlOpener,
            chromeOpener: chromeOpener,
            pageJumper: pageJumper,
            remotePDFOpener: HighlightsLocatorRemotePDFOpener(),
            toasts: HighlightsLinkHintsGlassToastPresenter(),
            freshness: HighlightsLinkHintsReaderFreshness(reader: reader)
        )
        return HighlightsLinkHintsController(reader: reader, dispatcher: dispatcher)
    }
}

@MainActor
private final class HighlightsLinkHintsReaderFreshness: HighlightsLinkHintsFreshnessChecking {
    private let reader: HighlightsLinkHintsReading

    init(reader: HighlightsLinkHintsReading) {
        self.reader = reader
    }

    func validateFreshness(
        for snapshot: HighlightsLinkHintsSnapshot,
        selectedPageIndex: Int
    ) async -> Bool {
        await reader.validateFreshness(for: snapshot, selectedPageIndex: selectedPageIndex)
    }
}
