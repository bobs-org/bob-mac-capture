import AppKit
import Foundation
import RefsCore

enum ChromeBackgroundTabOutcome: Equatable, Sendable {
    case opened(tabID: String)
    case noWindow
    case notAuthorized
    case failed
}

@MainActor
protocol HighlightsLinkURLOpening: AnyObject {
    func open(_ url: URL) async -> Bool
    func openNonActivating(_ url: URL, applicationURL: URL?) async -> Bool
}

@MainActor
protocol ChromeBackgroundTabOpening: AnyObject {
    func openBackgroundTab(url: URL) async -> ChromeBackgroundTabOutcome
}

@MainActor
protocol HighlightsPageJumping: AnyObject {
    func jumpToPage(
        documentPath: String,
        targetPageIndex: Int,
        currentPageIndex: Int?,
        normalizedY: CGFloat?,
        totalPages: Int
    ) async -> Bool
}

@MainActor
protocol HighlightsRemotePDFOpening: AnyObject {
    func openPDF(_ url: URL) async -> Bool
}

@MainActor
protocol HighlightsLinkHintsToastPresenting: AnyObject {
    func showBottomCenter(
        title: String,
        value: String,
        detail: String?,
        style: RefsGlassToastStyle,
        holdDuration: TimeInterval?,
        in host: NSRect
    )
}

@MainActor
protocol HighlightsLinkHintsFreshnessChecking: AnyObject {
    func validateFreshness(
        for snapshot: HighlightsLinkHintsSnapshot,
        selectedPageIndex: Int
    ) async -> Bool
}

/// AppleScript source and argv contract for Chrome background tabs.
/// The URL is passed only as `argv`; it is never interpolated into source.
enum ChromeOsascriptBackgroundTab {
    static let executablePath = "/usr/bin/osascript"
    static let timeout: TimeInterval = 1.5
    static let chromeBundleIdentifier = "com.google.Chrome"
    static let hammerspoonBundleIdentifier = "org.hammerspoon.Hammerspoon"

    static let script = """
        on run argv
          if (count of argv) is 0 then return "ERR:missing-url"
          set targetURL to item 1 of argv
          tell application "Google Chrome"
            set targetWins to (every window whose mode is "normal")
            if (count of targetWins) is 0 then return "ERR:no-window"
            set targetWin to item 1 of targetWins
            set savedIndex to active tab index of targetWin
            set newTab to make new tab at end of tabs of targetWin with properties {URL:targetURL}
            set active tab index of targetWin to savedIndex
            return "OK:" & (id of newTab)
          end tell
        end run
        """

    static func arguments(url: URL) -> [String] {
        ["-", url.absoluteString]
    }

    static func parseResult(stdout: String, stderr: String, status: Int32)
        -> ChromeBackgroundTabOutcome
    {
        let combined = stdout + "\n" + stderr
        if combined.contains("-1743") {
            return .notAuthorized
        }
        let output = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if output.hasPrefix("OK:"), output.count > 3 {
            return .opened(tabID: String(output.dropFirst(3)))
        }
        if output.contains("ERR:no-window") || combined.contains("ERR:no-window") {
            return .noWindow
        }
        return .failed
    }
}

@MainActor
final class WorkspaceHighlightsLinkURLOpener: HighlightsLinkURLOpening {
    func open(_ url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            let configuration = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open(url, configuration: configuration) { _, error in
                continuation.resume(returning: error == nil)
            }
        }
    }

    func openNonActivating(_ url: URL, applicationURL: URL?) async -> Bool {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        if let applicationURL {
            return await withCheckedContinuation { continuation in
                NSWorkspace.shared.open(
                    [url],
                    withApplicationAt: applicationURL,
                    configuration: configuration
                ) { _, error in
                    continuation.resume(returning: error == nil)
                }
            }
        }
        return await withCheckedContinuation { continuation in
            NSWorkspace.shared.open(url, configuration: configuration) { _, error in
                continuation.resume(returning: error == nil)
            }
        }
    }
}

@MainActor
final class ProcessChromeBackgroundTabOpener: ChromeBackgroundTabOpening {
    var isChromeRunning: () -> Bool = {
        !NSRunningApplication.runningApplications(
            withBundleIdentifier: ChromeOsascriptBackgroundTab.chromeBundleIdentifier
        ).isEmpty
    }

    func openBackgroundTab(url: URL) async -> ChromeBackgroundTabOutcome {
        guard isChromeRunning() else { return .noWindow }
        return await runOsascript(url: url)
    }

    private func runOsascript(url: URL) async -> ChromeBackgroundTabOutcome {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(
                fileURLWithPath: ChromeOsascriptBackgroundTab.executablePath)
            process.arguments = ChromeOsascriptBackgroundTab.arguments(url: url)
            let stdin = Pipe()
            let stdout = Pipe()
            let stderr = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = stderr

            let timeout = ChromeOsascriptBackgroundTab.timeout
            process.terminationHandler = { finished in
                let out =
                    String(
                        data: stdout.fileHandleForReading.readDataToEndOfFile(),
                        encoding: .utf8
                    ) ?? ""
                let err =
                    String(
                        data: stderr.fileHandleForReading.readDataToEndOfFile(),
                        encoding: .utf8
                    ) ?? ""
                let outcome = ChromeOsascriptBackgroundTab.parseResult(
                    stdout: out,
                    stderr: err,
                    status: finished.terminationStatus
                )
                continuation.resume(returning: outcome)
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: .failed)
                return
            }
            try? stdin.fileHandleForWriting.write(
                contentsOf: Data(ChromeOsascriptBackgroundTab.script.utf8))
            try? stdin.fileHandleForWriting.close()
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if process.isRunning {
                    process.terminate()
                }
            }
        }
    }
}

@MainActor
final class HighlightsHammerspoonPageJumper: HighlightsPageJumping {
    var isHammerspoonRunning: () -> Bool
    private let urlOpener: HighlightsLinkURLOpening
    var scrollToPage: (Int, CGFloat?, Int) async -> Bool

    init(
        isHammerspoonRunning: @escaping () -> Bool = {
            !NSRunningApplication.runningApplications(
                withBundleIdentifier: ChromeOsascriptBackgroundTab.hammerspoonBundleIdentifier
            ).isEmpty
        },
        urlOpener: HighlightsLinkURLOpening,
        scrollToPage: @escaping (Int, CGFloat?, Int) async -> Bool
    ) {
        self.isHammerspoonRunning = isHammerspoonRunning
        self.urlOpener = urlOpener
        self.scrollToPage = scrollToPage
    }

    func jumpToPage(
        documentPath: String,
        targetPageIndex: Int,
        currentPageIndex: Int?,
        normalizedY: CGFloat?,
        totalPages: Int
    ) async -> Bool {
        let crossPage = currentPageIndex.map { $0 != targetPageIndex } ?? true
        if crossPage, isHammerspoonRunning(),
            let url = HighlightsLinkHintsDispatcher.hammerspoonPageJumpURL(
                path: documentPath,
                pageNumber: targetPageIndex + 1,
                normalizedY: normalizedY
            )
        {
            return await urlOpener.openNonActivating(url, applicationURL: nil)
        }
        return await scrollToPage(targetPageIndex, normalizedY, totalPages)
    }
}

@MainActor
final class HighlightsLocatorRemotePDFOpener: HighlightsRemotePDFOpening {
    private let locator: RefsHighlightsLocating
    private let opener: RefsOpening

    init(
        locator: RefsHighlightsLocating = HighlightsLocator(),
        opener: RefsOpening = WorkspaceRefsOpener()
    ) {
        self.locator = locator
        self.opener = opener
    }

    func openPDF(_ url: URL) async -> Bool {
        guard let app = locator.highlightsAppURL() else { return false }
        return await withCheckedContinuation { continuation in
            opener.openInHighlights(url, app: app) { error in
                continuation.resume(returning: error == nil)
            }
        }
    }
}

@MainActor
final class HighlightsLinkHintsGlassToastPresenter: HighlightsLinkHintsToastPresenting {
    let controller: RefsGlassToastController

    init(controller: RefsGlassToastController? = nil) {
        self.controller = controller ?? RefsGlassToastController()
    }

    func showBottomCenter(
        title: String,
        value: String,
        detail: String?,
        style: RefsGlassToastStyle,
        holdDuration: TimeInterval?,
        in host: NSRect
    ) {
        controller.showBottomCenter(
            title: title,
            value: value,
            detail: detail,
            style: style,
            holdDuration: holdDuration,
            in: host
        )
    }
}

/// Dispatches a matched hint through foreground, GoTo, or Chrome transports
/// and presents silent glass toasts. Freshness is re-checked immediately
/// before any write.
@MainActor
final class HighlightsLinkHintsDispatcher {
    static let automationToast =
        "Allow Chrome control in System Settings › Privacy & Security › Automation"
    static let staleToast = "Page moved · press f again"
    static let openFailureToast = "Couldn't open link"
    static let openedInChromeToast = "Opened in Chrome"

    private let urlOpener: HighlightsLinkURLOpening
    private let chromeOpener: ChromeBackgroundTabOpening
    private let pageJumper: HighlightsPageJumping
    private let remotePDFOpener: HighlightsRemotePDFOpening
    private let toasts: HighlightsLinkHintsToastPresenting
    private let freshness: HighlightsLinkHintsFreshnessChecking
    private let chromeAppURL: () -> URL?
    private let now: () -> Date
    private let primaryScreenHeight: () -> CGFloat
    private var burstTracker = HighlightsBackgroundTabToastTracker()

    init(
        urlOpener: HighlightsLinkURLOpening,
        chromeOpener: ChromeBackgroundTabOpening,
        pageJumper: HighlightsPageJumping,
        remotePDFOpener: HighlightsRemotePDFOpening,
        toasts: HighlightsLinkHintsToastPresenting,
        freshness: HighlightsLinkHintsFreshnessChecking,
        chromeAppURL: @escaping () -> URL? = {
            NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: ChromeOsascriptBackgroundTab.chromeBundleIdentifier
            )
        },
        now: @escaping () -> Date = Date.init,
        primaryScreenHeight: @escaping () -> CGFloat = {
            NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
                ?? NSScreen.main?.frame.height
                ?? 0
        }
    ) {
        self.urlOpener = urlOpener
        self.chromeOpener = chromeOpener
        self.pageJumper = pageJumper
        self.remotePDFOpener = remotePDFOpener
        self.toasts = toasts
        self.freshness = freshness
        self.chromeAppURL = chromeAppURL
        self.now = now
        self.primaryScreenHeight = primaryScreenHeight
    }

    static func hammerspoonPageJumpURL(
        path: String,
        pageNumber: Int,
        normalizedY: CGFloat? = nil
    ) -> URL? {
        var components = URLComponents()
        components.scheme = "hammerspoon"
        components.host = "bob-highlights-page"
        var items = [
            URLQueryItem(name: "path", value: path),
            URLQueryItem(name: "page", value: String(pageNumber)),
        ]
        if let normalizedY, normalizedY.isFinite {
            let clamped = min(max(Double(normalizedY), 0), 1)
            let canonical = clamped <= 0 ? 0.0 : clamped
            let formatted = String(
                format: "%.6f",
                locale: Locale(identifier: "en_US_POSIX"),
                canonical
            )
            items.append(URLQueryItem(name: "y", value: formatted))
        }
        components.queryItems = items
        return components.url
    }

    func hostRect(for snapshot: HighlightsLinkHintsSnapshot) -> NSRect {
        HighlightsLinkHintsGeometry.appKitFrame(
            fromQuartz: snapshot.scrollAreaFrame,
            primaryScreenHeight: primaryScreenHeight()
        )
    }

    func showEmptyViewport(session: HighlightsLinkHintsSession, host: NSRect) {
        toasts.showBottomCenter(
            title: session.modeCapsuleCopy,
            value: "",
            detail: nil,
            style: .info,
            holdDuration: RefsGlassToastController.bottomToastHoldDuration,
            in: host
        )
    }

    func dispatch(
        _ hint: HighlightsLinkHint,
        snapshot: HighlightsLinkHintsSnapshot,
        mode: HighlightsLinkHintMode
    ) async {
        let host = hostRect(for: snapshot)
        let fresh = await freshness.validateFreshness(
            for: snapshot,
            selectedPageIndex: hint.pageIndex
        )
        guard fresh else {
            toasts.showBottomCenter(
                title: Self.staleToast,
                value: "",
                detail: nil,
                style: .warning,
                holdDuration: nil,
                in: host
            )
            return
        }
        switch mode {
        case .backgroundTab:
            await dispatchBackgroundTab(hint, host: host)
        case .foreground:
            await dispatchForeground(hint, snapshot: snapshot, host: host)
        }
    }

    private func dispatchForeground(
        _ hint: HighlightsLinkHint,
        snapshot: HighlightsLinkHintsSnapshot,
        host: NSRect
    ) async {
        switch hint.target {
        case .web(let url), .externalApp(let url):
            let opened = await urlOpener.open(url)
            if !opened {
                toasts.showBottomCenter(
                    title: Self.openFailureToast,
                    value: "",
                    detail: nil,
                    style: .warning,
                    holdDuration: nil,
                    in: host
                )
            }
        case .internalGoTo(let pageIndex, let normalizedY):
            let jumped = await pageJumper.jumpToPage(
                documentPath: snapshot.canonicalPath,
                targetPageIndex: pageIndex,
                currentPageIndex: snapshot.currentPageIndex,
                normalizedY: normalizedY,
                totalPages: snapshot.totalPages
            )
            if !jumped {
                toasts.showBottomCenter(
                    title: "Couldn't jump to page \(pageIndex + 1)",
                    value: "",
                    detail: nil,
                    style: .warning,
                    holdDuration: nil,
                    in: host
                )
            }
        case .remotePDF(let filePath, _):
            let opened = await remotePDFOpener.openPDF(URL(fileURLWithPath: filePath))
            if !opened {
                toasts.showBottomCenter(
                    title: Self.openFailureToast,
                    value: "",
                    detail: nil,
                    style: .warning,
                    holdDuration: nil,
                    in: host
                )
            }
        }
    }

    private func dispatchBackgroundTab(_ hint: HighlightsLinkHint, host: NSRect) async {
        guard case .web(let url) = hint.target else { return }
        let outcome = await chromeOpener.openBackgroundTab(url: url)
        switch outcome {
        case .opened:
            let toast = burstTracker.record(url: url, linkText: hint.linkText, now: now())
            toasts.showBottomCenter(
                title: toast.title,
                value: toast.destination,
                detail: toast.detail,
                style: .backgroundTab,
                holdDuration: RefsGlassToastController.backgroundTabHoldDuration,
                in: host
            )
        case .noWindow:
            let opened = await urlOpener.openNonActivating(
                url,
                applicationURL: chromeAppURL()
            )
            toasts.showBottomCenter(
                title: opened ? Self.openedInChromeToast : Self.openFailureToast,
                value: HighlightsLinkHintsDisplay.cleanWebDestination(url),
                detail: nil,
                style: opened ? .backgroundTab : .warning,
                holdDuration: nil,
                in: host
            )
        case .notAuthorized:
            toasts.showBottomCenter(
                title: Self.automationToast,
                value: "",
                detail: nil,
                style: .warning,
                holdDuration: nil,
                in: host
            )
        case .failed:
            toasts.showBottomCenter(
                title: Self.openFailureToast,
                value: "",
                detail: nil,
                style: .warning,
                holdDuration: nil,
                in: host
            )
        }
    }
}
