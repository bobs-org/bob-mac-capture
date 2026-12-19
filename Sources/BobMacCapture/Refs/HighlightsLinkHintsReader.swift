import AppKit
import ApplicationServices
import Foundation
import PDFKit
import RefsCore

/// One visible PDF page captured from Highlights' Accessibility tree.
struct HighlightsVisiblePDFPage: Equatable, Sendable {
    let pageIndex: Int
    let frame: CGRect
}

/// An immutable viewport snapshot for one active link-hints session.
struct HighlightsLinkHintsSnapshot: Equatable, Sendable {
    let highlightsPID: pid_t
    let documentURL: URL
    let canonicalPath: String
    let fileSize: UInt64
    let fileModificationTime: TimeInterval
    let scrollAreaFrame: CGRect
    let visiblePages: [HighlightsVisiblePDFPage]
    let currentPageIndex: Int?
    let totalPages: Int
    let annotations: [HighlightsLinkHintAnnotation]

    /// 1-based page number of the page currently covering the viewport center.
    var currentPageNumber: Int? {
        currentPageIndex.map { $0 + 1 }
    }
}

/// Pure inputs evaluated by the fail-closed two-layer focus guard.
struct HighlightsFocusContext: Equatable, Sendable {
    let highlightsPID: pid_t
    let focusedPID: pid_t?
    let focusedRole: String?
    let focusedSubrole: String?
    let isValueSettable: Bool
    let ancestorRoles: [String]
    let windowHasSheet: Bool
    let hasValidDocument: Bool
    let hasPDFScrollArea: Bool
}

/// Pure focus-guard classification so unit tests verify every typing context.
enum HighlightsFocusGuard {
    static let maxAncestorDepth = 8
    static let blockedFocusedRoles: Set<String> = [
        "AXTextField",
        "AXSearchField",
        "AXTextArea",
        "AXComboBox",
        "AXWebArea",
        "AXPopover",
        "AXSheet",
    ]
    static let blockedAncestorRoles: Set<String> = [
        "AXWebArea",
        "AXPopover",
        "AXSheet",
    ]

    /// Returns `true` only when both the Highlights PDF window layer and the
    /// system-wide focused-element layer confirm non-editing PDF reading focus.
    static func isPDFReadingFocused(_ context: HighlightsFocusContext) -> Bool {
        guard context.hasValidDocument,
            context.hasPDFScrollArea,
            !context.windowHasSheet,
            let focusedPID = context.focusedPID,
            focusedPID == context.highlightsPID,
            !context.isValueSettable,
            let focusedRole = context.focusedRole,
            !blockedFocusedRoles.contains(focusedRole)
        else {
            return false
        }
        if let subrole = context.focusedSubrole, blockedFocusedRoles.contains(subrole) {
            return false
        }
        for ancestorRole in context.ancestorRoles.prefix(maxAncestorDepth)
        where blockedAncestorRoles.contains(ancestorRole) {
            return false
        }
        return true
    }
}

/// Pure commit-time freshness evaluation for an active hint snapshot.
enum HighlightsLinkHintsFreshness {
    static let maximumDriftPoints: CGFloat = 2

    /// Returns `true` when all four edges match within `tolerance` points.
    static func framesMatch(
        _ lhs: CGRect,
        _ rhs: CGRect,
        tolerance: CGFloat = maximumDriftPoints
    ) -> Bool {
        let a = lhs.standardized
        let b = rhs.standardized
        guard isUsableRect(a), isUsableRect(b) else {
            return false
        }
        return abs(a.minX - b.minX) <= tolerance
            && abs(a.minY - b.minY) <= tolerance
            && abs(a.maxX - b.maxX) <= tolerance
            && abs(a.maxY - b.maxY) <= tolerance
    }

    /// Returns `true` only when PID, canonical document path, scroll area, and
    /// selected page frame still match within `tolerance`.
    static func isFresh(
        snapshot: HighlightsLinkHintsSnapshot,
        currentPID: pid_t,
        currentCanonicalPath: String?,
        currentScrollAreaFrame: CGRect?,
        selectedPageIndex: Int,
        currentSelectedPageFrame: CGRect?,
        tolerance: CGFloat = maximumDriftPoints
    ) -> Bool {
        guard currentPID == snapshot.highlightsPID,
            let currentCanonicalPath,
            currentCanonicalPath == snapshot.canonicalPath,
            let currentScrollAreaFrame,
            framesMatch(snapshot.scrollAreaFrame, currentScrollAreaFrame, tolerance: tolerance),
            let previousPage = snapshot.visiblePages.first(where: {
                $0.pageIndex == selectedPageIndex
            }),
            let currentSelectedPageFrame
        else {
            return false
        }
        return framesMatch(previousPage.frame, currentSelectedPageFrame, tolerance: tolerance)
    }

    static func isUsableRect(_ rect: CGRect) -> Bool {
        !rect.isNull
            && !rect.isInfinite
            && rect.origin.x.isFinite
            && rect.origin.y.isFinite
            && rect.width.isFinite
            && rect.height.isFinite
    }
}

/// Pure viewport calculations for current page lookup and AXScrollBar fallback.
enum HighlightsLinkHintsViewport {
    /// Returns the 0-based page index covering the viewport center, falling back
    /// to the page with the largest visible area in `viewport`.
    static func currentPageIndex(
        in visiblePages: [HighlightsVisiblePDFPage],
        viewport: CGRect
    ) -> Int? {
        let normalizedViewport = viewport.standardized
        guard !visiblePages.isEmpty,
            !normalizedViewport.isNull,
            normalizedViewport.width > 0,
            normalizedViewport.height > 0
        else {
            return nil
        }
        let center = CGPoint(x: normalizedViewport.midX, y: normalizedViewport.midY)
        if let direct = visiblePages.first(where: { $0.frame.standardized.contains(center) }) {
            return direct.pageIndex
        }
        if let rowMatch = visiblePages.first(where: { page in
            let rect = page.frame.standardized
            return center.y >= rect.minY && center.y <= rect.maxY
        }) {
            return rowMatch.pageIndex
        }
        var bestIndex: Int?
        var bestArea: CGFloat = -1
        for page in visiblePages {
            let intersection = page.frame.standardized.intersection(normalizedViewport)
            let area = intersection.isNull ? 0 : intersection.width * intersection.height
            if area > bestArea {
                bestArea = area
                bestIndex = page.pageIndex
            }
        }
        return bestIndex
    }

    /// Computes a normalized `0.0...1.0` vertical `AXScrollBar` value using
    /// the live document container, scroll viewport height, and target page
    /// frame in matching screen coordinates.
    static func scrollBarValue(
        pageIndex: Int,
        targetPageFrame: CGRect,
        normalizedY: CGFloat?,
        documentFrame: CGRect,
        viewportHeight: CGFloat
    ) -> Double? {
        guard pageIndex >= 0,
            viewportHeight.isFinite,
            viewportHeight > 0
        else {
            return nil
        }
        let doc = documentFrame.standardized
        let page = targetPageFrame.standardized
        guard HighlightsLinkHintsFreshness.isUsableRect(doc),
            HighlightsLinkHintsFreshness.isUsableRect(page),
            doc.height > 0,
            page.height > 0
        else {
            return nil
        }
        let fraction = sanitizedNormalizedY(normalizedY) ?? 0
        let maxScroll = max(0, Double(doc.height - viewportHeight))
        guard maxScroll > 0 else {
            return 0
        }
        let anchor = Double(page.minY) + Double(fraction) * Double(page.height)
        let offset: Double
        if pageIndex == 0 && fraction == 0 {
            offset = 0
        } else {
            offset = min(max(anchor - Double(doc.minY), 0), maxScroll)
        }
        let value = offset / maxScroll
        guard value.isFinite else {
            return nil
        }
        return min(max(value, 0), 1)
    }

    static func sanitizedNormalizedY(_ normalizedY: CGFloat?) -> CGFloat? {
        guard let normalizedY, normalizedY.isFinite else {
            return nil
        }
        let clamped = min(max(normalizedY, 0), 1)
        return clamped <= 0 ? 0 : clamped
    }

    /// Computes a normalized `0.0...1.0` vertical `AXScrollBar` value using
    /// live `AXPage` frames when available, or a proportional fallback over
    /// `totalPages`.
    static func scrollBarValue(
        pageIndex: Int,
        normalizedY: CGFloat?,
        totalPages: Int,
        pages: [HighlightsVisiblePDFPage] = [],
        viewportHeight: CGFloat? = nil
    ) -> Double? {
        let clampedY = min(max(Double(normalizedY ?? 0), 0), 1)
        if let targetPage = pages.first(where: { $0.pageIndex == pageIndex }),
            let viewportHeight,
            viewportHeight > 0
        {
            let frames = pages.map { $0.frame.standardized }
            guard let contentMinY = frames.map(\.minY).min(),
                let contentMaxY = frames.map(\.maxY).max()
            else {
                return nil
            }
            let maxScroll = contentMaxY - contentMinY - viewportHeight
            guard maxScroll > 0 else {
                return 0
            }
            let pageFrame = targetPage.frame.standardized
            let targetY = pageFrame.minY + CGFloat(clampedY) * pageFrame.height
            let fraction = Double((targetY - contentMinY) / maxScroll)
            return min(max(fraction, 0), 1)
        }
        guard totalPages > 0 else {
            return nil
        }
        let clampedPage = min(max(pageIndex, 0), totalPages - 1)
        if totalPages == 1 {
            return clampedY
        }
        let fraction = (Double(clampedPage) + clampedY) / Double(totalPages)
        return min(max(fraction, 0), 1)
    }
}

/// Cache key invalidating on coordinated file reloads (`decisions:open-pdf-writes-are-coordinated`).
struct HighlightsPDFCacheKey: Hashable, Sendable {
    let canonicalPath: String
    let fileSize: UInt64
    let modificationTime: TimeInterval
}

/// Bounded in-memory LRU cache confined to the reader's serial queue.
struct HighlightsPDFDocumentLRUCache<Document> {
    let capacity: Int
    private var entries: [HighlightsPDFCacheKey: Document] = [:]
    private(set) var orderedKeys: [HighlightsPDFCacheKey] = []

    init(capacity: Int = 16) {
        self.capacity = max(1, capacity)
    }

    var count: Int {
        entries.count
    }

    mutating func get(_ key: HighlightsPDFCacheKey) -> Document? {
        guard let document = entries[key] else {
            return nil
        }
        touch(key)
        return document
    }

    mutating func insert(_ document: Document, for key: HighlightsPDFCacheKey) {
        entries[key] = document
        touch(key)
        while orderedKeys.count > capacity {
            let evicted = orderedKeys.removeFirst()
            entries.removeValue(forKey: evicted)
        }
    }

    mutating func removeAll() {
        entries.removeAll()
        orderedKeys.removeAll()
    }

    private mutating func touch(_ key: HighlightsPDFCacheKey) {
        orderedKeys.removeAll { $0 == key }
        orderedKeys.append(key)
    }
}

/// Protocol seam allowing controller and dispatcher tests to stub AX/PDFKit.
protocol HighlightsLinkHintsReading: Sendable {
    func isPDFReadingFocused(expectedBundleID: String?) -> Bool
    func captureSnapshot() async -> HighlightsLinkHintsSnapshot?
    func validateFreshness(
        for snapshot: HighlightsLinkHintsSnapshot,
        selectedPageIndex: Int
    ) async -> Bool
    func scrollToPage(_ pageIndex: Int, normalizedY: CGFloat?, totalPages: Int) async -> Bool
}

extension HighlightsLinkHintsReading {
    func isPDFReadingFocused() -> Bool {
        isPDFReadingFocused(expectedBundleID: nil)
    }
}

/// Reads Highlights' focused PDF viewport over Accessibility and extracts
/// `/Subtype /Link` annotations with an in-process bounded `PDFDocument` cache.
/// Non-`Sendable` `PDFDocument` values and all AX IPC stay strictly confined
/// to one dedicated serial queue.
final class HighlightsLinkHintsReader: HighlightsLinkHintsReading, @unchecked Sendable {
    static let queueLabel = "org.bobs.bob-mac-capture.highlights-link-hints"
    static let cacheCapacity = 16
    static let focusMessagingTimeout: Float = 0.20
    static let snapshotMessagingTimeout: Float = 0.25
    static let freshnessMessagingTimeout: Float = 0.20

    private static let maxWindowSearchDepth = 5
    private static let skippedContainerRoles: Set<String> = [
        "AXPage",
        "AXWebArea",
        "AXOutline",
        "AXTable",
        "AXToolbar",
        "AXTabGroup",
        "AXMenuBar",
        "AXMenu",
    ]

    private struct PDFContainerElements {
        let scrollArea: AXUIElement
        let documentContainer: AXUIElement
    }

    private let bundleIdentifier: @Sendable () -> String
    private let isTrusted: @Sendable () -> Bool
    private let fileExists: @Sendable (String) -> Bool
    private let fileAttributes:
        @Sendable (String) -> (fileSize: UInt64, modificationTime: TimeInterval)?
    private let documentLoader: @Sendable (URL) -> PDFDocument?
    private let queue = DispatchQueue(label: queueLabel)
    private var cache = HighlightsPDFDocumentLRUCache<PDFDocument>(capacity: cacheCapacity)

    init(
        bundleIdentifier: @escaping @Sendable () -> String = { HighlightsLocator.bundleIdentifier },
        isTrusted: @escaping @Sendable () -> Bool = { AccessibilityTrust.isTrusted() },
        fileExists: @escaping @Sendable (String) -> Bool = {
            FileManager.default.fileExists(atPath: $0)
        },
        fileAttributes:
            @escaping @Sendable (String) -> (
                fileSize: UInt64, modificationTime: TimeInterval
            )? = { path in
                guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else {
                    return nil
                }
                let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
                let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
                return (size, mtime)
            },
        documentLoader: @escaping @Sendable (URL) -> PDFDocument? = { PDFDocument(url: $0) }
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.isTrusted = isTrusted
        self.fileExists = fileExists
        self.fileAttributes = fileAttributes
        self.documentLoader = documentLoader
    }

    /// Prewarms PDFKit off the main thread after app launch so the first `f`
    /// gesture avoids cold framework load latency.
    static func prewarmPDFKit() {
        Task.detached(priority: .utility) {
            _ = PDFDocument()
        }
    }

    /// Synchronous bounded fail-closed check used inside the CGEventTap
    /// callback. Returns `false` on any error, timeout, or typing context.
    func isPDFReadingFocused(expectedBundleID: String?) -> Bool {
        let targetBundleID = expectedBundleID ?? bundleIdentifier()
        return queue.sync {
            evaluatePDFReadingFocusOnQueue(expectedBundleID: targetBundleID)
        }
    }

    /// Captures the visible Highlights scroll viewport and projects PDFKit link
    /// annotations onto Quartz screen coordinates.
    func captureSnapshot() async -> HighlightsLinkHintsSnapshot? {
        let targetBundleID = bundleIdentifier()
        return await onQueue {
            self.captureSnapshotOnQueue(expectedBundleID: targetBundleID)
        }
    }

    /// Re-reads `AXDocument`, `AXScrollArea.AXFrame`, and the selected
    /// `AXPage.AXFrame` to confirm the target has not moved by `> 2 pt`.
    func validateFreshness(
        for snapshot: HighlightsLinkHintsSnapshot,
        selectedPageIndex: Int
    ) async -> Bool {
        let targetBundleID = bundleIdentifier()
        return await onQueue {
            self.validateFreshnessOnQueue(
                for: snapshot,
                selectedPageIndex: selectedPageIndex,
                expectedBundleID: targetBundleID
            )
        }
    }

    struct DirectScrollChild {
        let role: () throws -> String?
        let pageIndex: () throws -> Int?
        let frame: () throws -> CGRect?
    }

    /// Positions Highlights' vertical `AXScrollBar` to `(pageIndex, normalizedY)`
    /// as the direct fallback when Hammerspoon page jumping is unused.
    func scrollToPage(_ pageIndex: Int, normalizedY: CGFloat?, totalPages: Int) async -> Bool {
        let targetBundleID = bundleIdentifier()
        return await onQueue {
            self.scrollToPageOnQueue(
                pageIndex,
                normalizedY: normalizedY,
                totalPages: totalPages,
                expectedBundleID: targetBundleID
            )
        }
    }

    /// Test seam running direct scroll target resolution and proportional fallback
    /// on the serial reader queue using synthetic AX lookups.
    func scrollToPage(
        _ pageIndex: Int,
        normalizedY: CGFloat?,
        totalPages: Int,
        nowNanoseconds: @escaping @Sendable () -> UInt64 = {
            DispatchTime.now().uptimeNanoseconds
        },
        deadlineNanoseconds: UInt64? = nil,
        scrollAreaFrame: @escaping @Sendable () throws -> CGRect?,
        documentFrame: @escaping @Sendable () throws -> CGRect?,
        lookupChild: @escaping @Sendable (Int) throws -> DirectScrollChild?,
        writeScrollBar: @escaping @Sendable (Double) -> Bool
    ) async -> Bool {
        await onQueue {
            let deadline =
                deadlineNanoseconds
                ?? (nowNanoseconds()
                    + UInt64(TimeInterval(Self.snapshotMessagingTimeout) * 1_000_000_000))
            return self.scrollToPageWithOpsOnQueue(
                pageIndex,
                normalizedY: normalizedY,
                totalPages: totalPages,
                deadline: deadline,
                nowNanoseconds: nowNanoseconds,
                scrollAreaFrame: scrollAreaFrame,
                documentFrame: documentFrame,
                readPage: { index in
                    try Self.readValidatedPage(
                        at: index,
                        deadline: deadline,
                        nowNanoseconds: nowNanoseconds,
                        lookupChild: lookupChild
                    )
                },
                writeScrollBar: writeScrollBar
            )
        }
    }

    /// Test seam running annotation extraction and LRU caching on the reader's
    /// dedicated queue without requiring a live Highlights process.
    func snapshot(
        for documentURL: URL,
        visiblePages: [HighlightsVisiblePDFPage],
        scrollAreaFrame: CGRect,
        highlightsPID: pid_t
    ) async -> HighlightsLinkHintsSnapshot {
        await onQueue {
            self.buildSnapshotOnQueue(
                documentURL: documentURL,
                visiblePages: visiblePages,
                scrollAreaFrame: scrollAreaFrame,
                highlightsPID: highlightsPID
            )
        }
    }

    private func onQueue<Value: Sendable>(
        _ operation: @escaping @Sendable () -> Value
    ) async -> Value {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: operation())
            }
        }
    }

    // MARK: - Focus guard (serial queue)

    private func evaluatePDFReadingFocusOnQueue(expectedBundleID: String) -> Bool {
        guard isTrusted(),
            let application = runningHighlightsApplication(bundleID: expectedBundleID)
        else {
            return false
        }

        let timeout = Self.focusMessagingTimeout
        let deadline = deadlineNanoseconds(seconds: TimeInterval(timeout))
        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        setTimeout(timeout, on: appElement)

        guard let window = focusedWindow(of: appElement, timeout: timeout, deadline: deadline)
        else {
            return false
        }

        let windowRole = try? stringAttribute(
            window,
            kAXRoleAttribute as CFString,
            timeout: timeout,
            deadline: deadline
        )
        if windowRole == (kAXSheetRole as String) || windowRole == "AXPopover" {
            return false
        }

        let windowHasSheet =
            (try? hasSheetOrPopoverChild(
                in: window,
                timeout: timeout,
                deadline: deadline
            )) ?? true
        let docURL = try? documentURL(
            of: window,
            timeout: timeout,
            deadline: deadline
        )
        let container = try? findPDFContainer(
            in: window,
            timeout: timeout,
            deadline: deadline
        )
        guard let docURL, let container, !windowHasSheet,
            (try? containerHasPages(
                container.documentContainer,
                timeout: timeout,
                deadline: deadline
            )) == true
        else {
            return false
        }

        let systemWide = AXUIElementCreateSystemWide()
        setTimeout(timeout, on: systemWide)
        guard
            let focusedRef = try? optionalAttribute(
                systemWide,
                kAXFocusedUIElementAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            ),
            let focusedElement = axElement(from: focusedRef)
        else {
            return false
        }

        var focusedPID: pid_t = 0
        guard AXUIElementGetPid(focusedElement, &focusedPID) == .success,
            focusedPID == application.processIdentifier
        else {
            return false
        }

        setTimeout(timeout, on: focusedElement)
        guard
            let isValueSettable = checkAttributeSettable(
                focusedElement,
                kAXValueAttribute as CFString,
                deadline: deadline
            ),
            let focusedRole = try? stringAttribute(
                focusedElement,
                kAXRoleAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
        else {
            return false
        }

        let focusedSubrole = try? stringAttribute(
            focusedElement,
            kAXSubroleAttribute as CFString,
            timeout: timeout,
            deadline: deadline
        )
        guard
            let ancestorRoles = collectAncestorRoles(
                of: focusedElement,
                maxDepth: HighlightsFocusGuard.maxAncestorDepth,
                timeout: timeout,
                deadline: deadline
            )
        else {
            return false
        }

        let context = HighlightsFocusContext(
            highlightsPID: application.processIdentifier,
            focusedPID: focusedPID,
            focusedRole: focusedRole,
            focusedSubrole: focusedSubrole,
            isValueSettable: isValueSettable,
            ancestorRoles: ancestorRoles,
            windowHasSheet: windowHasSheet,
            hasValidDocument: docURL.isFileURL,
            hasPDFScrollArea: true
        )
        return HighlightsFocusGuard.isPDFReadingFocused(context)
    }

    // MARK: - Snapshot & PDFKit cache (serial queue)

    private func captureSnapshotOnQueue(expectedBundleID: String) -> HighlightsLinkHintsSnapshot? {
        guard isTrusted(),
            let application = runningHighlightsApplication(bundleID: expectedBundleID)
        else {
            return nil
        }

        let timeout = Self.snapshotMessagingTimeout
        let deadline = deadlineNanoseconds(seconds: TimeInterval(timeout))
        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        guard let window = focusedWindow(of: appElement, timeout: timeout, deadline: deadline),
            let docURL = try? documentURL(of: window, timeout: timeout, deadline: deadline),
            let container = try? findPDFContainer(in: window, timeout: timeout, deadline: deadline),
            let scrollAreaFrame = try? rectAttribute(
                container.scrollArea,
                "AXFrame" as CFString,
                timeout: timeout,
                deadline: deadline
            ),
            scrollAreaFrame.width > 0,
            scrollAreaFrame.height > 0,
            let visiblePages = try? readVisiblePages(
                in: container.documentContainer,
                viewport: scrollAreaFrame,
                timeout: timeout,
                deadline: deadline
            )
        else {
            return nil
        }

        return buildSnapshotOnQueue(
            documentURL: docURL,
            visiblePages: visiblePages,
            scrollAreaFrame: scrollAreaFrame,
            highlightsPID: application.processIdentifier
        )
    }

    private func buildSnapshotOnQueue(
        documentURL: URL,
        visiblePages: [HighlightsVisiblePDFPage],
        scrollAreaFrame: CGRect,
        highlightsPID: pid_t
    ) -> HighlightsLinkHintsSnapshot {
        let canonicalURL = documentURL.resolvingSymlinksInPath().standardizedFileURL
        let canonicalPath = canonicalURL.path
        let attrs = fileAttributes(canonicalPath)
        let fileSize = attrs?.fileSize ?? 0
        let mtime = attrs?.modificationTime ?? 0
        let currentPageIndex = HighlightsLinkHintsViewport.currentPageIndex(
            in: visiblePages,
            viewport: scrollAreaFrame
        )

        guard
            let document = loadDocumentOnQueue(
                url: canonicalURL,
                canonicalPath: canonicalPath,
                fileSize: fileSize,
                modificationTime: mtime
            ),
            !document.isLocked
        else {
            return HighlightsLinkHintsSnapshot(
                highlightsPID: highlightsPID,
                documentURL: canonicalURL,
                canonicalPath: canonicalPath,
                fileSize: fileSize,
                fileModificationTime: mtime,
                scrollAreaFrame: scrollAreaFrame,
                visiblePages: visiblePages,
                currentPageIndex: currentPageIndex,
                totalPages: 0,
                annotations: []
            )
        }

        let extracted = Self.extractAnnotations(
            from: document,
            documentURL: canonicalURL,
            visiblePages: visiblePages,
            viewport: scrollAreaFrame,
            fileExists: fileExists
        )
        return HighlightsLinkHintsSnapshot(
            highlightsPID: highlightsPID,
            documentURL: canonicalURL,
            canonicalPath: canonicalPath,
            fileSize: fileSize,
            fileModificationTime: mtime,
            scrollAreaFrame: scrollAreaFrame,
            visiblePages: visiblePages,
            currentPageIndex: currentPageIndex,
            totalPages: document.pageCount,
            annotations: extracted
        )
    }

    private func loadDocumentOnQueue(
        url: URL,
        canonicalPath: String,
        fileSize: UInt64,
        modificationTime: TimeInterval
    ) -> PDFDocument? {
        let key = HighlightsPDFCacheKey(
            canonicalPath: canonicalPath,
            fileSize: fileSize,
            modificationTime: modificationTime
        )
        if let cached = cache.get(key) {
            return cached
        }
        guard let loaded = documentLoader(url), !loaded.isLocked else {
            return nil
        }
        cache.insert(loaded, for: key)
        return loaded
    }

    // MARK: - Freshness & scroll (serial queue)

    private func validateFreshnessOnQueue(
        for snapshot: HighlightsLinkHintsSnapshot,
        selectedPageIndex: Int,
        expectedBundleID: String
    ) -> Bool {
        guard isTrusted(),
            let application = runningHighlightsApplication(bundleID: expectedBundleID),
            application.processIdentifier == snapshot.highlightsPID
        else {
            return false
        }

        let timeout = Self.freshnessMessagingTimeout
        let deadline = deadlineNanoseconds(seconds: TimeInterval(timeout))
        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        guard let window = focusedWindow(of: appElement, timeout: timeout, deadline: deadline),
            let currentURL = try? documentURL(of: window, timeout: timeout, deadline: deadline),
            let container = try? findPDFContainer(in: window, timeout: timeout, deadline: deadline),
            let currentScrollFrame = try? rectAttribute(
                container.scrollArea,
                "AXFrame" as CFString,
                timeout: timeout,
                deadline: deadline
            ),
            let currentPages = try? readVisiblePages(
                in: container.documentContainer,
                viewport: currentScrollFrame,
                timeout: timeout,
                deadline: deadline
            )
        else {
            return false
        }

        let currentCanonical = currentURL.resolvingSymlinksInPath().standardizedFileURL.path
        let currentPageFrame = currentPages.first(where: {
            $0.pageIndex == selectedPageIndex
        })?.frame
        return HighlightsLinkHintsFreshness.isFresh(
            snapshot: snapshot,
            currentPID: application.processIdentifier,
            currentCanonicalPath: currentCanonical,
            currentScrollAreaFrame: currentScrollFrame,
            selectedPageIndex: selectedPageIndex,
            currentSelectedPageFrame: currentPageFrame
        )
    }

    private func scrollToPageOnQueue(
        _ pageIndex: Int,
        normalizedY: CGFloat?,
        totalPages: Int,
        expectedBundleID: String
    ) -> Bool {
        guard isTrusted(),
            let application = runningHighlightsApplication(bundleID: expectedBundleID)
        else {
            return false
        }

        let timeout = Self.snapshotMessagingTimeout
        let deadline = deadlineNanoseconds(seconds: TimeInterval(timeout))
        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        guard let window = focusedWindow(of: appElement, timeout: timeout, deadline: deadline),
            let container = try? findPDFContainer(in: window, timeout: timeout, deadline: deadline),
            let scrollBar = try? verticalScrollBar(
                in: container.scrollArea,
                timeout: timeout,
                deadline: deadline
            )
        else {
            return false
        }

        return scrollToPageWithOpsOnQueue(
            pageIndex,
            normalizedY: normalizedY,
            totalPages: totalPages,
            deadline: deadline,
            nowNanoseconds: { DispatchTime.now().uptimeNanoseconds },
            scrollAreaFrame: {
                try rectAttribute(
                    container.scrollArea,
                    "AXFrame" as CFString,
                    timeout: timeout,
                    deadline: deadline
                )
            },
            documentFrame: {
                try rectAttribute(
                    container.documentContainer,
                    "AXFrame" as CFString,
                    timeout: timeout,
                    deadline: deadline
                )
            },
            readPage: { index in
                try readPage(
                    at: index,
                    in: container.documentContainer,
                    timeout: timeout,
                    deadline: deadline
                )
            },
            writeScrollBar: { targetValue in
                setTimeout(timeout, on: scrollBar)
                let status = AXUIElementSetAttributeValue(
                    scrollBar,
                    kAXValueAttribute as CFString,
                    NSNumber(value: targetValue)
                )
                return status == .success
            }
        )
    }

    private func scrollToPageWithOpsOnQueue(
        _ pageIndex: Int,
        normalizedY: CGFloat?,
        totalPages: Int,
        deadline: UInt64,
        nowNanoseconds: () -> UInt64,
        scrollAreaFrame: () throws -> CGRect?,
        documentFrame: () throws -> CGRect?,
        readPage: (Int) throws -> HighlightsVisiblePDFPage?,
        writeScrollBar: (Double) -> Bool
    ) -> Bool {
        do {
            try Self.checkDeadline(deadline, now: nowNanoseconds())
            let viewportHeight = try scrollAreaFrame()?.height
            let docFrame = try documentFrame()
            try Self.checkDeadline(deadline, now: nowNanoseconds())
            let targetPage = try readPage(pageIndex)
            try Self.checkDeadline(deadline, now: nowNanoseconds())

            let sanitizedY = HighlightsLinkHintsViewport.sanitizedNormalizedY(normalizedY)
            let targetValue: Double?
            if let viewportHeight,
                let docFrame,
                let targetPage,
                let exact = HighlightsLinkHintsViewport.scrollBarValue(
                    pageIndex: pageIndex,
                    targetPageFrame: targetPage.frame,
                    normalizedY: sanitizedY,
                    documentFrame: docFrame,
                    viewportHeight: viewportHeight
                )
            {
                targetValue = exact
            } else {
                targetValue = HighlightsLinkHintsViewport.scrollBarValue(
                    pageIndex: pageIndex,
                    normalizedY: sanitizedY,
                    totalPages: totalPages
                )
            }

            guard let resolvedValue = targetValue else {
                return false
            }
            try Self.checkDeadline(deadline, now: nowNanoseconds())
            return writeScrollBar(resolvedValue)
        } catch {
            return false
        }
    }

    // MARK: - PDFKit annotation extraction

    static func extractAnnotations(
        from document: PDFDocument,
        documentURL: URL,
        visiblePages: [HighlightsVisiblePDFPage],
        viewport: CGRect,
        fileExists: (String) -> Bool
    ) -> [HighlightsLinkHintAnnotation] {
        var result: [HighlightsLinkHintAnnotation] = []
        for visiblePage in visiblePages {
            guard visiblePage.pageIndex >= 0,
                visiblePage.pageIndex < document.pageCount,
                let pdfPage = document.page(at: visiblePage.pageIndex)
            else {
                continue
            }
            let cropBox = pdfPage.bounds(for: .cropBox)
            let rotation = pdfPage.rotation
            for (annotationIndex, annotation) in pdfPage.annotations.enumerated()
            where annotation.type == "Link"
                || annotation.type == PDFAnnotationSubtype.link.rawValue
            {
                guard
                    let target = extractTarget(
                        from: annotation,
                        in: document,
                        documentURL: documentURL,
                        fileExists: fileExists
                    ),
                    let projected = HighlightsLinkHintsGeometry.project(
                        annotationBounds: annotation.bounds,
                        cropBox: cropBox,
                        rawRotation: rotation,
                        pageFrame: visiblePage.frame,
                        viewport: viewport
                    )
                else {
                    continue
                }
                let rawText = pdfPage.selection(for: annotation.bounds)?.string
                let cleanedText = HighlightsLinkHintsDisplay.cleanLinkText(rawText)
                result.append(
                    HighlightsLinkHintAnnotation(
                        id: "p\(visiblePage.pageIndex)-a\(annotationIndex)",
                        pageIndex: visiblePage.pageIndex,
                        target: target,
                        rect: projected,
                        linkText: cleanedText
                    )
                )
            }
        }
        return result
    }

    static func extractTarget(
        from annotation: PDFAnnotation,
        in document: PDFDocument,
        documentURL: URL,
        fileExists: (String) -> Bool
    ) -> HighlightsLinkTarget? {
        if let urlAction = annotation.action as? PDFActionURL {
            guard let url = urlAction.url else {
                return nil
            }
            return HighlightsLinkTarget.classify(urlString: url.absoluteString)
        }
        if let goTo = annotation.action as? PDFActionGoTo {
            return internalTarget(from: goTo.destination, in: document)
        }
        if let remoteGoTo = annotation.action as? PDFActionRemoteGoTo {
            return remoteTarget(
                from: remoteGoTo,
                relativeTo: documentURL,
                fileExists: fileExists
            )
        }
        if annotation.action != nil {
            return nil
        }
        if let destination = annotation.destination {
            return internalTarget(from: destination, in: document)
        }
        if let url = annotation.url {
            return HighlightsLinkTarget.classify(urlString: url.absoluteString)
        }
        return nil
    }

    private static func internalTarget(
        from destination: PDFDestination,
        in document: PDFDocument
    ) -> HighlightsLinkTarget? {
        guard let targetPage = destination.page else {
            return nil
        }
        let targetIndex = document.index(for: targetPage)
        guard targetIndex >= 0, targetIndex < document.pageCount else {
            return nil
        }
        let normalizedY = normalizedDestinationY(destination: destination, on: targetPage)
        return .internalGoTo(pageIndex: targetIndex, normalizedY: normalizedY)
    }

    private static func remoteTarget(
        from action: PDFActionRemoteGoTo,
        relativeTo documentURL: URL,
        fileExists: (String) -> Bool
    ) -> HighlightsLinkTarget? {
        let baseDirectory = documentURL.deletingLastPathComponent()
        let resolvedURL: URL
        if action.url.isFileURL {
            resolvedURL = action.url.standardizedFileURL
        } else if action.url.scheme == nil {
            resolvedURL =
                URL(
                    fileURLWithPath: action.url.relativePath,
                    relativeTo: baseDirectory
                ).standardizedFileURL
        } else {
            return nil
        }
        guard resolvedURL.isFileURL,
            resolvedURL.pathExtension.lowercased() == "pdf",
            fileExists(resolvedURL.path)
        else {
            return nil
        }
        let pageIndex = action.pageIndex >= 0 ? action.pageIndex : nil
        return .remotePDF(filePath: resolvedURL.path, pageIndex: pageIndex)
    }

    private static func normalizedDestinationY(
        destination: PDFDestination,
        on page: PDFPage
    ) -> CGFloat? {
        let rawY = destination.point.y
        let rawX = destination.point.x
        let unspecifiedThreshold = CGFloat(Float.greatestFiniteMagnitude) * 0.5
        guard rawY.isFinite, abs(rawY) < unspecifiedThreshold else {
            return nil
        }
        let crop = page.bounds(for: .cropBox).standardized
        guard crop.width > 0, crop.height > 0 else {
            return nil
        }
        let rotation = ((page.rotation % 360) + 360) % 360
        let normalized: CGFloat
        switch rotation {
        case 90:
            guard rawX.isFinite, abs(rawX) < unspecifiedThreshold else {
                return nil
            }
            normalized = (rawX - crop.minX) / crop.width
        case 180:
            normalized = (rawY - crop.minY) / crop.height
        case 270:
            guard rawX.isFinite, abs(rawX) < unspecifiedThreshold else {
                return nil
            }
            normalized = (crop.maxX - rawX) / crop.width
        default:
            normalized = (crop.maxY - rawY) / crop.height
        }
        return min(max(normalized, 0), 1)
    }

    // MARK: - Accessibility helpers (serial queue)

    private struct DeadlineExceeded: Error {}

    private func runningHighlightsApplication(bundleID: String) -> NSRunningApplication? {
        guard !bundleID.isEmpty else {
            return nil
        }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }

    private func focusedWindow(
        of appElement: AXUIElement,
        timeout: Float,
        deadline: UInt64
    ) -> AXUIElement? {
        setTimeout(timeout, on: appElement)
        guard
            let ref = try? optionalAttribute(
                appElement,
                kAXFocusedWindowAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
        else {
            return nil
        }
        return axElement(from: ref)
    }

    private func hasSheetOrPopoverChild(
        in window: AXUIElement,
        timeout: Float,
        deadline: UInt64
    ) throws -> Bool {
        guard
            let children = try elementArrayAttribute(
                window,
                kAXChildrenAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
        else {
            return false
        }
        for child in children {
            let role = try stringAttribute(
                child,
                kAXRoleAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
            if role == (kAXSheetRole as String) || role == "AXPopover" {
                return true
            }
        }
        return false
    }

    private func documentURL(
        of window: AXUIElement,
        timeout: Float,
        deadline: UInt64
    ) throws -> URL? {
        guard
            let raw = try optionalAttribute(
                window,
                kAXDocumentAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
        else {
            return nil
        }
        let parsed: URL?
        if let url = raw as? URL {
            parsed = url
        } else if let text = raw as? String {
            if let url = URL(string: text), url.isFileURL {
                parsed = url
            } else if text.hasPrefix("/") {
                parsed = URL(fileURLWithPath: text)
            } else {
                parsed = nil
            }
        } else {
            parsed = nil
        }
        guard let parsed,
            parsed.isFileURL,
            parsed.standardizedFileURL.pathExtension.lowercased() == "pdf"
        else {
            return nil
        }
        return parsed.standardizedFileURL
    }

    private func findPDFContainer(
        in element: AXUIElement,
        depth: Int = 0,
        timeout: Float,
        deadline: UInt64
    ) throws -> PDFContainerElements? {
        guard depth <= Self.maxWindowSearchDepth,
            let children = try elementArrayAttribute(
                element,
                kAXChildrenAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
        else {
            return nil
        }
        for child in children {
            try checkDeadline(deadline)
            let role = try stringAttribute(
                child,
                kAXRoleAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
            if role == (kAXScrollAreaRole as String) {
                if let documentContainer = try sharedDocumentContainer(
                    in: child,
                    timeout: timeout,
                    deadline: deadline
                ) {
                    return PDFContainerElements(
                        scrollArea: child,
                        documentContainer: documentContainer
                    )
                }
                continue
            }
            if let role, Self.skippedContainerRoles.contains(role) {
                continue
            }
            if let nested = try findPDFContainer(
                in: child,
                depth: depth + 1,
                timeout: timeout,
                deadline: deadline
            ) {
                return nested
            }
        }
        return nil
    }

    private func sharedDocumentContainer(
        in scrollArea: AXUIElement,
        timeout: Float,
        deadline: UInt64
    ) throws -> AXUIElement? {
        guard
            let children = try elementArrayAttribute(
                scrollArea,
                kAXChildrenAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
        else {
            return nil
        }
        for child in children {
            try checkDeadline(deadline)
            let role = try stringAttribute(
                child,
                kAXRoleAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
            let subrole = try stringAttribute(
                child,
                kAXSubroleAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
            if subrole == "AXSharedDocumentContainer" || role == "AXSharedDocumentContainer" {
                return child
            }
        }
        return nil
    }

    private func containerHasPages(
        _ container: AXUIElement,
        timeout: Float,
        deadline: UInt64
    ) throws -> Bool {
        if let visible = try elementArrayAttribute(
            container,
            kAXVisibleChildrenAttribute as CFString,
            timeout: timeout,
            deadline: deadline
        ),
            try containsPageRole(visible, timeout: timeout, deadline: deadline)
        {
            return true
        }
        if let children = try elementArrayAttribute(
            container,
            kAXChildrenAttribute as CFString,
            timeout: timeout,
            deadline: deadline
        ),
            try containsPageRole(children, timeout: timeout, deadline: deadline)
        {
            return true
        }
        return false
    }

    private func containsPageRole(
        _ elements: [AXUIElement],
        timeout: Float,
        deadline: UInt64
    ) throws -> Bool {
        for element in elements {
            try checkDeadline(deadline)
            let role = try stringAttribute(
                element,
                kAXRoleAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
            if role == "AXPage" {
                return true
            }
        }
        return false
    }

    private func readVisiblePages(
        in container: AXUIElement,
        viewport: CGRect,
        timeout: Float,
        deadline: UInt64
    ) throws -> [HighlightsVisiblePDFPage] {
        let normalizedViewport = viewport.standardized
        if let visible = try elementArrayAttribute(
            container,
            kAXVisibleChildrenAttribute as CFString,
            timeout: timeout,
            deadline: deadline
        ) {
            let pages = try extractPages(
                from: visible,
                intersecting: normalizedViewport,
                timeout: timeout,
                deadline: deadline
            )
            if !pages.isEmpty {
                return pages
            }
        }
        guard
            let children = try elementArrayAttribute(
                container,
                kAXChildrenAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
        else {
            return []
        }
        return try extractPages(
            from: children,
            intersecting: normalizedViewport,
            timeout: timeout,
            deadline: deadline
        )
    }

    private func extractPages(
        from elements: [AXUIElement],
        intersecting viewport: CGRect?,
        timeout: Float,
        deadline: UInt64
    ) throws -> [HighlightsVisiblePDFPage] {
        var pages: [HighlightsVisiblePDFPage] = []
        var pageOrdinal = 0
        for element in elements {
            try checkDeadline(deadline)
            let role = try stringAttribute(
                element,
                kAXRoleAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
            guard role == "AXPage" else {
                continue
            }
            let currentOrdinal = pageOrdinal
            pageOrdinal += 1
            guard
                let frame = try rectAttribute(
                    element,
                    "AXFrame" as CFString,
                    timeout: timeout,
                    deadline: deadline
                )
            else {
                continue
            }
            if let viewport, !frame.standardized.intersects(viewport) {
                continue
            }
            let pageIndex =
                (try optionalAttribute(
                    element,
                    "AXPageIndex" as CFString,
                    timeout: timeout,
                    deadline: deadline
                ) as? NSNumber)?.intValue ?? currentOrdinal
            pages.append(HighlightsVisiblePDFPage(pageIndex: pageIndex, frame: frame))
        }
        return pages
    }

    private func readPage(
        at pageIndex: Int,
        in container: AXUIElement,
        timeout: Float,
        deadline: UInt64
    ) throws -> HighlightsVisiblePDFPage? {
        try Self.readValidatedPage(
            at: pageIndex,
            deadline: deadline,
            nowNanoseconds: { DispatchTime.now().uptimeNanoseconds },
            lookupChild: { index in
                try checkDeadline(deadline)
                setTimeout(timeout, on: container)
                var valuesRef: CFArray?
                let status = AXUIElementCopyAttributeValues(
                    container,
                    kAXChildrenAttribute as CFString,
                    CFIndex(index),
                    1,
                    &valuesRef
                )
                try checkDeadline(deadline)
                guard status == .success,
                    let valuesRef,
                    CFArrayGetCount(valuesRef) == 1,
                    let rawPtr = CFArrayGetValueAtIndex(valuesRef, 0)
                else {
                    return nil
                }
                let ref: CFTypeRef = Unmanaged<AnyObject>.fromOpaque(rawPtr)
                    .takeUnretainedValue()
                guard let element = axElement(from: ref) else {
                    return nil
                }
                return DirectScrollChild(
                    role: {
                        try self.stringAttribute(
                            element,
                            kAXRoleAttribute as CFString,
                            timeout: timeout,
                            deadline: deadline
                        )
                    },
                    pageIndex: {
                        (try self.optionalAttribute(
                            element,
                            "AXPageIndex" as CFString,
                            timeout: timeout,
                            deadline: deadline
                        ) as? NSNumber)?.intValue
                    },
                    frame: {
                        try self.rectAttribute(
                            element,
                            "AXFrame" as CFString,
                            timeout: timeout,
                            deadline: deadline
                        )
                    }
                )
            }
        )
    }

    private static func readValidatedPage(
        at pageIndex: Int,
        deadline: UInt64,
        nowNanoseconds: () -> UInt64,
        lookupChild: (Int) throws -> DirectScrollChild?
    ) throws -> HighlightsVisiblePDFPage? {
        guard pageIndex >= 0 else {
            return nil
        }
        try checkDeadline(deadline, now: nowNanoseconds())
        guard let child = try lookupChild(pageIndex) else {
            return nil
        }
        try checkDeadline(deadline, now: nowNanoseconds())
        let role = try child.role()
        guard role == "AXPage" else {
            return nil
        }
        guard let actualIndex = try child.pageIndex(),
            actualIndex == pageIndex
        else {
            return nil
        }
        guard let frame = try child.frame() else {
            return nil
        }
        return HighlightsVisiblePDFPage(pageIndex: actualIndex, frame: frame)
    }

    private static func checkDeadline(_ deadline: UInt64, now: UInt64) throws {
        guard now < deadline else {
            throw DeadlineExceeded()
        }
    }

    private func verticalScrollBar(
        in scrollArea: AXUIElement,
        timeout: Float,
        deadline: UInt64
    ) throws -> AXUIElement? {
        guard
            let children = try elementArrayAttribute(
                scrollArea,
                kAXChildrenAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
        else {
            return nil
        }
        for child in children {
            try checkDeadline(deadline)
            let role = try stringAttribute(
                child,
                kAXRoleAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
            guard role == (kAXScrollBarRole as String) else {
                continue
            }
            let orientation = try stringAttribute(
                child,
                kAXOrientationAttribute as CFString,
                timeout: timeout,
                deadline: deadline
            )
            if orientation == (kAXVerticalOrientationValue as String) {
                return child
            }
        }
        return nil
    }

    private func collectAncestorRoles(
        of element: AXUIElement,
        maxDepth: Int,
        timeout: Float,
        deadline: UInt64
    ) -> [String]? {
        var roles: [String] = []
        var current = element
        for _ in 0..<maxDepth {
            guard DispatchTime.now().uptimeNanoseconds < deadline else {
                return nil
            }
            setTimeout(timeout, on: current)
            var parentRef: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(
                current,
                kAXParentAttribute as CFString,
                &parentRef
            )
            if status == .noValue || status == .attributeUnsupported {
                break
            }
            guard status == .success, let parent = axElement(from: parentRef) else {
                return nil
            }
            guard
                let role = try? stringAttribute(
                    parent,
                    kAXRoleAttribute as CFString,
                    timeout: timeout,
                    deadline: deadline
                )
            else {
                return nil
            }
            roles.append(role)
            if role == (kAXWindowRole as String) {
                break
            }
            current = parent
        }
        return roles
    }

    private func checkAttributeSettable(
        _ element: AXUIElement,
        _ attribute: CFString,
        deadline: UInt64
    ) -> Bool? {
        guard DispatchTime.now().uptimeNanoseconds < deadline else {
            return nil
        }
        var settable = DarwinBoolean(false)
        let status = AXUIElementIsAttributeSettable(element, attribute, &settable)
        switch status {
        case .success:
            return settable.boolValue
        case .attributeUnsupported, .noValue:
            return false
        default:
            return nil
        }
    }

    private func optionalAttribute(
        _ element: AXUIElement,
        _ attribute: CFString,
        timeout: Float,
        deadline: UInt64
    ) throws -> CFTypeRef? {
        try checkDeadline(deadline)
        setTimeout(timeout, on: element)
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute, &value)
        try checkDeadline(deadline)
        return status == .success ? value : nil
    }

    private func stringAttribute(
        _ element: AXUIElement,
        _ attribute: CFString,
        timeout: Float,
        deadline: UInt64
    ) throws -> String? {
        try optionalAttribute(
            element,
            attribute,
            timeout: timeout,
            deadline: deadline
        ) as? String
    }

    private func elementArrayAttribute(
        _ element: AXUIElement,
        _ attribute: CFString,
        timeout: Float,
        deadline: UInt64
    ) throws -> [AXUIElement]? {
        try optionalAttribute(
            element,
            attribute,
            timeout: timeout,
            deadline: deadline
        ) as? [AXUIElement]
    }

    private func rectAttribute(
        _ element: AXUIElement,
        _ attribute: CFString,
        timeout: Float,
        deadline: UInt64
    ) throws -> CGRect? {
        guard
            let value = try optionalAttribute(
                element,
                attribute,
                timeout: timeout,
                deadline: deadline
            ),
            CFGetTypeID(value) == AXValueGetTypeID()
        else {
            return nil
        }
        var rect = CGRect.zero
        let axValue = unsafeDowncast(value, to: AXValue.self)
        guard AXValueGetType(axValue) == .cgRect,
            AXValueGetValue(axValue, .cgRect, &rect)
        else {
            return nil
        }
        return rect
    }

    private func axElement(from value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private func setTimeout(_ timeout: Float, on element: AXUIElement) {
        _ = AXUIElementSetMessagingTimeout(element, timeout)
    }

    private func deadlineNanoseconds(seconds: TimeInterval) -> UInt64 {
        DispatchTime.now().uptimeNanoseconds + UInt64(max(0, seconds) * 1_000_000_000)
    }

    private func checkDeadline(_ deadline: UInt64) throws {
        guard DispatchTime.now().uptimeNanoseconds < deadline else {
            throw DeadlineExceeded()
        }
    }
}
