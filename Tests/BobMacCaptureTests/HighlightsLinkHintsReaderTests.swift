import AppKit
import PDFKit
import RefsCore
import XCTest

@testable import BobMacCapture

final class HighlightsLinkHintsReaderTests: XCTestCase {
    func testUnknownBundleIDNeverLaunchesHighlightsAndFailsClosed() async {
        let identifier = "org.example.highlights-link-hints-test-\(UUID().uuidString)"
        let reader = HighlightsLinkHintsReader(bundleIdentifier: { identifier })
        let dummySnapshot = HighlightsLinkHintsSnapshot(
            highlightsPID: 999_999,
            documentURL: URL(fileURLWithPath: "/tmp/dummy.pdf"),
            canonicalPath: "/tmp/dummy.pdf",
            fileSize: 10,
            fileModificationTime: 100,
            scrollAreaFrame: CGRect(x: 0, y: 0, width: 800, height: 600),
            visiblePages: [
                HighlightsVisiblePDFPage(
                    pageIndex: 0,
                    frame: CGRect(x: 0, y: 0, width: 600, height: 800)
                )
            ],
            currentPageIndex: 0,
            totalPages: 1,
            annotations: []
        )

        XCTAssertFalse(reader.isPDFReadingFocused())
        let snapshot = await reader.captureSnapshot()
        XCTAssertNil(snapshot)
        let isFresh = await reader.validateFreshness(for: dummySnapshot, selectedPageIndex: 0)
        XCTAssertFalse(isFresh)
        let didScroll = await reader.scrollToPage(0, normalizedY: 0.5, totalPages: 1)
        XCTAssertFalse(didScroll)
        XCTAssertTrue(
            NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty
        )
    }

    func testFocusGuardAllowsPDFCanvasAndBlocksEveryTypingOrSheetContext() {
        let base = HighlightsFocusContext(
            highlightsPID: 42,
            focusedPID: 42,
            focusedRole: "AXGroup",
            focusedSubrole: "AXSharedDocumentContainer",
            isValueSettable: false,
            ancestorRoles: ["AXScrollArea", "AXSplitGroup", "AXWindow"],
            windowHasSheet: false,
            hasValidDocument: true,
            hasPDFScrollArea: true
        )
        XCTAssertTrue(HighlightsFocusGuard.isPDFReadingFocused(base))

        let searchBar = HighlightsFocusContext(
            highlightsPID: 42,
            focusedPID: 42,
            focusedRole: "AXTextField",
            focusedSubrole: "AXSearchField",
            isValueSettable: true,
            ancestorRoles: ["AXGroup", "AXToolbar", "AXWindow"],
            windowHasSheet: false,
            hasValidDocument: true,
            hasPDFScrollArea: true
        )
        XCTAssertFalse(HighlightsFocusGuard.isPDFReadingFocused(searchBar))

        let searchRoleOnly = HighlightsFocusContext(
            highlightsPID: 42,
            focusedPID: 42,
            focusedRole: "AXSearchField",
            focusedSubrole: nil,
            isValueSettable: false,
            ancestorRoles: ["AXToolbar", "AXWindow"],
            windowHasSheet: false,
            hasValidDocument: true,
            hasPDFScrollArea: true
        )
        XCTAssertFalse(HighlightsFocusGuard.isPDFReadingFocused(searchRoleOnly))

        let notesDirect = HighlightsFocusContext(
            highlightsPID: 42,
            focusedPID: 42,
            focusedRole: "AXWebArea",
            focusedSubrole: nil,
            isValueSettable: false,
            ancestorRoles: ["AXScrollArea", "AXGroup", "AXSplitGroup", "AXWindow"],
            windowHasSheet: false,
            hasValidDocument: true,
            hasPDFScrollArea: true
        )
        XCTAssertFalse(HighlightsFocusGuard.isPDFReadingFocused(notesDirect))

        let notesDescendant = HighlightsFocusContext(
            highlightsPID: 42,
            focusedPID: 42,
            focusedRole: "AXGroup",
            focusedSubrole: nil,
            isValueSettable: false,
            ancestorRoles: ["AXGroup", "AXWebArea", "AXScrollArea", "AXWindow"],
            windowHasSheet: false,
            hasValidDocument: true,
            hasPDFScrollArea: true
        )
        XCTAssertFalse(HighlightsFocusGuard.isPDFReadingFocused(notesDescendant))

        let stickyNotePopover = HighlightsFocusContext(
            highlightsPID: 42,
            focusedPID: 42,
            focusedRole: "AXTextArea",
            focusedSubrole: nil,
            isValueSettable: true,
            ancestorRoles: ["AXScrollArea", "AXPopover", "AXWindow"],
            windowHasSheet: false,
            hasValidDocument: true,
            hasPDFScrollArea: true
        )
        XCTAssertFalse(HighlightsFocusGuard.isPDFReadingFocused(stickyNotePopover))

        let popoverAncestorOnly = HighlightsFocusContext(
            highlightsPID: 42,
            focusedPID: 42,
            focusedRole: "AXGroup",
            focusedSubrole: nil,
            isValueSettable: false,
            ancestorRoles: ["AXPopover", "AXWindow"],
            windowHasSheet: false,
            hasValidDocument: true,
            hasPDFScrollArea: true
        )
        XCTAssertFalse(HighlightsFocusGuard.isPDFReadingFocused(popoverAncestorOnly))

        let saveSheet = HighlightsFocusContext(
            highlightsPID: 42,
            focusedPID: 42,
            focusedRole: "AXGroup",
            focusedSubrole: "AXSharedDocumentContainer",
            isValueSettable: false,
            ancestorRoles: ["AXScrollArea", "AXSplitGroup", "AXWindow"],
            windowHasSheet: true,
            hasValidDocument: true,
            hasPDFScrollArea: true
        )
        XCTAssertFalse(HighlightsFocusGuard.isPDFReadingFocused(saveSheet))

        let sheetAncestor = HighlightsFocusContext(
            highlightsPID: 42,
            focusedPID: 42,
            focusedRole: "AXButton",
            focusedSubrole: nil,
            isValueSettable: false,
            ancestorRoles: ["AXSheet", "AXWindow"],
            windowHasSheet: false,
            hasValidDocument: true,
            hasPDFScrollArea: true
        )
        XCTAssertFalse(HighlightsFocusGuard.isPDFReadingFocused(sheetAncestor))

        let settableGroup = HighlightsFocusContext(
            highlightsPID: 42,
            focusedPID: 42,
            focusedRole: "AXGroup",
            focusedSubrole: nil,
            isValueSettable: true,
            ancestorRoles: ["AXScrollArea", "AXWindow"],
            windowHasSheet: false,
            hasValidDocument: true,
            hasPDFScrollArea: true
        )
        XCTAssertFalse(HighlightsFocusGuard.isPDFReadingFocused(settableGroup))

        let wrongPID = HighlightsFocusContext(
            highlightsPID: 42,
            focusedPID: 99,
            focusedRole: "AXGroup",
            focusedSubrole: nil,
            isValueSettable: false,
            ancestorRoles: ["AXWindow"],
            windowHasSheet: false,
            hasValidDocument: true,
            hasPDFScrollArea: true
        )
        XCTAssertFalse(HighlightsFocusGuard.isPDFReadingFocused(wrongPID))

        let missingDoc = HighlightsFocusContext(
            highlightsPID: 42,
            focusedPID: 42,
            focusedRole: "AXGroup",
            focusedSubrole: nil,
            isValueSettable: false,
            ancestorRoles: ["AXWindow"],
            windowHasSheet: false,
            hasValidDocument: false,
            hasPDFScrollArea: true
        )
        XCTAssertFalse(HighlightsFocusGuard.isPDFReadingFocused(missingDoc))

        let missingContainer = HighlightsFocusContext(
            highlightsPID: 42,
            focusedPID: 42,
            focusedRole: "AXGroup",
            focusedSubrole: nil,
            isValueSettable: false,
            ancestorRoles: ["AXWindow"],
            windowHasSheet: false,
            hasValidDocument: true,
            hasPDFScrollArea: false
        )
        XCTAssertFalse(HighlightsFocusGuard.isPDFReadingFocused(missingContainer))
    }

    func testExtractsURLAndGoToAnnotationsAcrossZeroAndNinetyDegreeRotations() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("highlights-reader-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let currentPDF = tempDir.appendingPathComponent("main.pdf")
        let remotePDF = tempDir.appendingPathComponent("linked.pdf")
        FileManager.default.createFile(atPath: remotePDF.path, contents: Data())

        let doc = PDFDocument()
        let page0 = PDFPage()
        page0.setBounds(CGRect(x: 10, y: 20, width: 100, height: 200), for: .mediaBox)
        page0.setBounds(CGRect(x: 10, y: 20, width: 100, height: 200), for: .cropBox)

        let page1 = PDFPage()
        page1.setBounds(CGRect(x: 10, y: 20, width: 100, height: 200), for: .mediaBox)
        page1.setBounds(CGRect(x: 10, y: 20, width: 100, height: 200), for: .cropBox)
        page1.rotation = 90

        doc.insert(page0, at: 0)
        doc.insert(page1, at: 1)

        let webAnnot = PDFAnnotation(
            bounds: CGRect(x: 20, y: 40, width: 20, height: 20),
            forType: .link,
            withProperties: nil
        )
        webAnnot.action = PDFActionURL(url: URL(string: "https://example.com/guide")!)
        page0.addAnnotation(webAnnot)

        let unsafeAnnot = PDFAnnotation(
            bounds: CGRect(x: 20, y: 80, width: 20, height: 20),
            forType: .link,
            withProperties: nil
        )
        unsafeAnnot.action = PDFActionURL(url: URL(string: "javascript:alert(1)")!)
        page0.addAnnotation(unsafeAnnot)

        let goToAnnot = PDFAnnotation(
            bounds: CGRect(x: 20, y: 120, width: 30, height: 15),
            forType: .link,
            withProperties: nil
        )
        // On page1 (rotation=90, crop x=10..110), x=35 maps to normalizedY = 0.25.
        goToAnnot.action = PDFActionGoTo(
            destination: PDFDestination(page: page1, at: CGPoint(x: 35, y: 60))
        )
        page0.addAnnotation(goToAnnot)

        let namedAnnot = PDFAnnotation(
            bounds: CGRect(x: 20, y: 150, width: 20, height: 15),
            forType: .link,
            withProperties: nil
        )
        namedAnnot.action = PDFActionNamed(name: .nextPage)
        page0.addAnnotation(namedAnnot)

        let rotatedWebAnnot = PDFAnnotation(
            bounds: CGRect(x: 20, y: 40, width: 20, height: 20),
            forType: .link,
            withProperties: nil
        )
        rotatedWebAnnot.action = PDFActionURL(url: URL(string: "obsidian://open?vault=Bob")!)
        page1.addAnnotation(rotatedWebAnnot)

        let existingRemote = PDFAnnotation(
            bounds: CGRect(x: 50, y: 80, width: 20, height: 20),
            forType: .link,
            withProperties: nil
        )
        existingRemote.action = PDFActionRemoteGoTo(
            pageIndex: 3,
            at: .zero,
            fileURL: remotePDF
        )
        page1.addAnnotation(existingRemote)

        let missingRemote = PDFAnnotation(
            bounds: CGRect(x: 50, y: 120, width: 20, height: 20),
            forType: .link,
            withProperties: nil
        )
        missingRemote.action = PDFActionRemoteGoTo(
            pageIndex: 0,
            at: .zero,
            fileURL: tempDir.appendingPathComponent("missing.pdf")
        )
        page1.addAnnotation(missingRemote)

        let visiblePages = [
            HighlightsVisiblePDFPage(
                pageIndex: 0,
                frame: CGRect(x: 0, y: 0, width: 200, height: 400)
            ),
            HighlightsVisiblePDFPage(
                pageIndex: 1,
                frame: CGRect(x: 0, y: 410, width: 400, height: 200)
            ),
        ]
        let viewport = CGRect(x: 0, y: 0, width: 500, height: 700)

        let reader = HighlightsLinkHintsReader(
            fileAttributes: { _ in (fileSize: 1024, modificationTime: 500) },
            documentLoader: { _ in doc }
        )
        let snapshot = await reader.snapshot(
            for: currentPDF,
            visiblePages: visiblePages,
            scrollAreaFrame: viewport,
            highlightsPID: 123
        )

        XCTAssertEqual(snapshot.totalPages, 2)
        XCTAssertEqual(snapshot.currentPageIndex, 0)
        XCTAssertEqual(snapshot.currentPageNumber, 1)
        XCTAssertEqual(snapshot.annotations.count, 4)

        XCTAssertEqual(
            snapshot.annotations[0].target,
            .web(URL(string: "https://example.com/guide")!)
        )
        assertRect(
            snapshot.annotations[0].rect,
            equals: CGRect(x: 20, y: 320, width: 40, height: 40)
        )

        guard case .internalGoTo(let pageIndex, let normalizedY) = snapshot.annotations[1].target
        else {
            return XCTFail("Expected internalGoTo annotation")
        }
        XCTAssertEqual(pageIndex, 1)
        XCTAssertEqual(normalizedY ?? -1, 0.25, accuracy: 0.001)

        XCTAssertEqual(
            snapshot.annotations[2].target,
            .externalApp(URL(string: "obsidian://open?vault=Bob")!)
        )
        assertRect(
            snapshot.annotations[2].rect,
            equals: CGRect(x: 40, y: 430, width: 40, height: 40)
        )

        XCTAssertEqual(
            snapshot.annotations[3].target,
            .remotePDF(filePath: remotePDF.standardizedFileURL.path, pageIndex: 3)
        )
    }

    func testCacheHitsAndInvalidatesOnMtimeOrSizeAndHandlesUnreadablePDF() async {
        final class CacheProbeState: @unchecked Sendable {
            private let lock = NSLock()
            private var currentSize: UInt64 = 100
            private var currentMtime: TimeInterval = 1_000
            private var loadCount = 0
            private var returnNilDocument = false
            private let document: PDFDocument

            init(document: PDFDocument) {
                self.document = document
            }

            func attributes() -> (fileSize: UInt64, modificationTime: TimeInterval) {
                lock.lock()
                defer { lock.unlock() }
                return (currentSize, currentMtime)
            }

            func loadDocument() -> PDFDocument? {
                lock.lock()
                defer { lock.unlock() }
                loadCount += 1
                return returnNilDocument ? nil : document
            }

            func currentLoadCount() -> Int {
                lock.lock()
                defer { lock.unlock() }
                return loadCount
            }

            func bumpMtime() {
                lock.lock()
                defer { lock.unlock() }
                currentMtime += 1
            }

            func bumpSize(by delta: UInt64) {
                lock.lock()
                defer { lock.unlock() }
                currentSize += delta
            }

            func setReturnNil(_ value: Bool) {
                lock.lock()
                defer { lock.unlock() }
                returnNilDocument = value
            }
        }

        let doc = PDFDocument()
        let page = PDFPage()
        page.setBounds(CGRect(x: 0, y: 0, width: 200, height: 200), for: .cropBox)
        let annot = PDFAnnotation(
            bounds: CGRect(x: 10, y: 10, width: 50, height: 20),
            forType: .link,
            withProperties: nil
        )
        annot.action = PDFActionURL(url: URL(string: "https://example.com")!)
        page.addAnnotation(annot)
        doc.insert(page, at: 0)

        let state = CacheProbeState(document: doc)
        let reader = HighlightsLinkHintsReader(
            fileAttributes: { _ in state.attributes() },
            documentLoader: { _ in state.loadDocument() }
        )

        let pdfURL = URL(fileURLWithPath: "/tmp/cached-\(UUID().uuidString).pdf")
        let visible = [
            HighlightsVisiblePDFPage(
                pageIndex: 0,
                frame: CGRect(x: 0, y: 0, width: 200, height: 200)
            )
        ]
        let viewport = CGRect(x: 0, y: 0, width: 200, height: 200)

        let first = await reader.snapshot(
            for: pdfURL,
            visiblePages: visible,
            scrollAreaFrame: viewport,
            highlightsPID: 10
        )
        XCTAssertEqual(first.annotations.count, 1)
        XCTAssertEqual(state.currentLoadCount(), 1)

        let second = await reader.snapshot(
            for: pdfURL,
            visiblePages: visible,
            scrollAreaFrame: viewport,
            highlightsPID: 10
        )
        XCTAssertEqual(second.annotations.count, 1)
        XCTAssertEqual(state.currentLoadCount(), 1)

        state.bumpMtime()
        _ = await reader.snapshot(
            for: pdfURL,
            visiblePages: visible,
            scrollAreaFrame: viewport,
            highlightsPID: 10
        )
        XCTAssertEqual(state.currentLoadCount(), 2)

        state.bumpSize(by: 64)
        _ = await reader.snapshot(
            for: pdfURL,
            visiblePages: visible,
            scrollAreaFrame: viewport,
            highlightsPID: 10
        )
        XCTAssertEqual(state.currentLoadCount(), 3)

        state.bumpMtime()
        state.setReturnNil(true)
        let empty = await reader.snapshot(
            for: pdfURL,
            visiblePages: visible,
            scrollAreaFrame: viewport,
            highlightsPID: 10
        )
        XCTAssertTrue(empty.annotations.isEmpty)
        XCTAssertEqual(empty.totalPages, 0)
        XCTAssertEqual(state.currentLoadCount(), 4)

        state.setReturnNil(false)
        let recovered = await reader.snapshot(
            for: pdfURL,
            visiblePages: visible,
            scrollAreaFrame: viewport,
            highlightsPID: 10
        )
        XCTAssertEqual(recovered.annotations.count, 1)
        XCTAssertEqual(state.currentLoadCount(), 5)
    }

    func testLRUCacheEvictsLeastRecentlyUsedAtSixteenEntries() {
        var cache = HighlightsPDFDocumentLRUCache<Int>(capacity: 16)
        let keys = (0..<17).map { index in
            HighlightsPDFCacheKey(
                canonicalPath: "/tmp/doc-\(index).pdf",
                fileSize: UInt64(100 + index),
                modificationTime: TimeInterval(index)
            )
        }
        for index in 0..<16 {
            cache.insert(index, for: keys[index])
        }
        XCTAssertEqual(cache.count, 16)
        XCTAssertEqual(cache.get(keys[0]), 0)

        cache.insert(16, for: keys[16])
        XCTAssertEqual(cache.count, 16)
        XCTAssertEqual(cache.get(keys[0]), 0)
        XCTAssertNil(cache.get(keys[1]))
        XCTAssertEqual(cache.get(keys[16]), 16)
    }

    func testFreshnessGuardChecksTwoPointDriftAndDocumentPath() {
        let scroll = CGRect(x: 100, y: 100, width: 800, height: 600)
        let page0 = CGRect(x: 120, y: 110, width: 760, height: 900)
        let snapshot = HighlightsLinkHintsSnapshot(
            highlightsPID: 77,
            documentURL: URL(fileURLWithPath: "/vault/lib/book.pdf"),
            canonicalPath: "/vault/lib/book.pdf",
            fileSize: 512,
            fileModificationTime: 1_200,
            scrollAreaFrame: scroll,
            visiblePages: [HighlightsVisiblePDFPage(pageIndex: 0, frame: page0)],
            currentPageIndex: 0,
            totalPages: 5,
            annotations: []
        )

        XCTAssertTrue(
            HighlightsLinkHintsFreshness.isFresh(
                snapshot: snapshot,
                currentPID: 77,
                currentCanonicalPath: "/vault/lib/book.pdf",
                currentScrollAreaFrame: CGRect(x: 102, y: 98, width: 800, height: 600),
                selectedPageIndex: 0,
                currentSelectedPageFrame: CGRect(x: 120, y: 112, width: 760, height: 900)
            )
        )

        XCTAssertFalse(
            HighlightsLinkHintsFreshness.isFresh(
                snapshot: snapshot,
                currentPID: 77,
                currentCanonicalPath: "/vault/lib/other.pdf",
                currentScrollAreaFrame: scroll,
                selectedPageIndex: 0,
                currentSelectedPageFrame: page0
            )
        )

        XCTAssertFalse(
            HighlightsLinkHintsFreshness.isFresh(
                snapshot: snapshot,
                currentPID: 77,
                currentCanonicalPath: "/vault/lib/book.pdf",
                currentScrollAreaFrame: CGRect(x: 102.1, y: 100, width: 800, height: 600),
                selectedPageIndex: 0,
                currentSelectedPageFrame: page0
            )
        )

        XCTAssertFalse(
            HighlightsLinkHintsFreshness.isFresh(
                snapshot: snapshot,
                currentPID: 77,
                currentCanonicalPath: "/vault/lib/book.pdf",
                currentScrollAreaFrame: scroll,
                selectedPageIndex: 0,
                currentSelectedPageFrame: CGRect(x: 120, y: 110, width: 762.5, height: 900)
            )
        )

        XCTAssertFalse(
            HighlightsLinkHintsFreshness.isFresh(
                snapshot: snapshot,
                currentPID: 77,
                currentCanonicalPath: "/vault/lib/book.pdf",
                currentScrollAreaFrame: scroll,
                selectedPageIndex: 1,
                currentSelectedPageFrame: page0
            )
        )
    }

    func testViewportCurrentPageAndScrollBarFallbackCalculations() {
        let viewport = CGRect(x: 100, y: 100, width: 600, height: 700)
        let pages = [
            HighlightsVisiblePDFPage(
                pageIndex: 0,
                frame: CGRect(x: 110, y: -300, width: 580, height: 700)
            ),
            HighlightsVisiblePDFPage(
                pageIndex: 1,
                frame: CGRect(x: 110, y: 416, width: 580, height: 700)
            ),
        ]
        XCTAssertEqual(
            HighlightsLinkHintsViewport.currentPageIndex(in: pages, viewport: viewport),
            1
        )

        let gapViewport = CGRect(x: 100, y: 200, width: 600, height: 416)
        XCTAssertEqual(
            HighlightsLinkHintsViewport.currentPageIndex(in: pages, viewport: gapViewport),
            0
        )

        let scrollValue = HighlightsLinkHintsViewport.scrollBarValue(
            pageIndex: 1,
            normalizedY: 0.5,
            totalPages: 2,
            pages: [
                HighlightsVisiblePDFPage(
                    pageIndex: 0,
                    frame: CGRect(x: 0, y: 0, width: 500, height: 1000)
                ),
                HighlightsVisiblePDFPage(
                    pageIndex: 1,
                    frame: CGRect(x: 0, y: 1000, width: 500, height: 1000)
                ),
            ],
            viewportHeight: 500
        )
        XCTAssertEqual(scrollValue ?? -1, 1.0, accuracy: 0.001)

        let fallback = HighlightsLinkHintsViewport.scrollBarValue(
            pageIndex: 2,
            normalizedY: 0.5,
            totalPages: 5
        )
        XCTAssertEqual(fallback ?? -1, 0.5, accuracy: 0.001)
    }

    func testViewportScrollBarValueWithLiveDocumentAndTargetPageGeometry() {
        let docHeight: CGFloat = 23 * 800 + 22 * 20
        let viewportHeight: CGFloat = 600
        let documentFrame = CGRect(x: 0, y: 100, width: 600, height: docHeight)
        let page12Frame = CGRect(x: 0, y: 100 + 12 * 820, width: 600, height: 800)

        let expected12 = 10_410.5456 / 18_240.0
        let actual12 = HighlightsLinkHintsViewport.scrollBarValue(
            pageIndex: 12,
            targetPageFrame: page12Frame,
            normalizedY: 0.713182,
            documentFrame: documentFrame,
            viewportHeight: viewportHeight
        )
        XCTAssertEqual(actual12 ?? -1, expected12, accuracy: 1e-6)

        // Translating document and target frames together to negative screen coordinates preserves value.
        let shiftedDoc = documentFrame.offsetBy(dx: -500, dy: -15_000)
        let shiftedPage12 = page12Frame.offsetBy(dx: -500, dy: -15_000)
        let shiftedActual12 = HighlightsLinkHintsViewport.scrollBarValue(
            pageIndex: 12,
            targetPageFrame: shiftedPage12,
            normalizedY: 0.713182,
            documentFrame: shiftedDoc,
            viewportHeight: viewportHeight
        )
        XCTAssertEqual(shiftedActual12 ?? -1, expected12, accuracy: 1e-6)

        // Outer padding keeps Page 1 at zero (0.0) while allowing positive offsets on Page 1.
        let outerPad: CGFloat = 24
        let paddedDoc = CGRect(x: 0, y: 100, width: 600, height: docHeight + outerPad * 2)
        let paddedPage0 = CGRect(x: 0, y: 100 + outerPad, width: 600, height: 800)
        let paddedMaxScroll = Double(docHeight + outerPad * 2 - viewportHeight)
        let page1Zero = HighlightsLinkHintsViewport.scrollBarValue(
            pageIndex: 0,
            targetPageFrame: paddedPage0,
            normalizedY: 0,
            documentFrame: paddedDoc,
            viewportHeight: viewportHeight
        )
        XCTAssertEqual(page1Zero ?? -1, 0.0, accuracy: 1e-9)

        let page1Half = HighlightsLinkHintsViewport.scrollBarValue(
            pageIndex: 0,
            targetPageFrame: paddedPage0,
            normalizedY: 0.5,
            documentFrame: paddedDoc,
            viewportHeight: viewportHeight
        )
        XCTAssertEqual(page1Half ?? -1, (24.0 + 400.0) / paddedMaxScroll, accuracy: 1e-6)

        // Bottom clamp on Page 23 clamps to 1.0.
        let page22Frame = CGRect(x: 0, y: 100 + 22 * 820, width: 600, height: 800)
        let bottomClamped = HighlightsLinkHintsViewport.scrollBarValue(
            pageIndex: 22,
            targetPageFrame: page22Frame,
            normalizedY: 0.9,
            documentFrame: documentFrame,
            viewportHeight: viewportHeight
        )
        XCTAssertEqual(bottomClamped ?? -1, 1.0, accuracy: 1e-9)

        // Document fitting in the viewport yields 0.0.
        let fitting = HighlightsLinkHintsViewport.scrollBarValue(
            pageIndex: 0,
            targetPageFrame: CGRect(x: 0, y: 120, width: 600, height: 400),
            normalizedY: 0.5,
            documentFrame: CGRect(x: 0, y: 100, width: 600, height: 440),
            viewportHeight: 600
        )
        XCTAssertEqual(fitting ?? -1, 0.0, accuracy: 1e-9)

        // Non-finite normalizedY falls back to 0.0 fraction rather than failing.
        let nanPage12 = HighlightsLinkHintsViewport.scrollBarValue(
            pageIndex: 12,
            targetPageFrame: page12Frame,
            normalizedY: .nan,
            documentFrame: documentFrame,
            viewportHeight: viewportHeight
        )
        XCTAssertEqual(nanPage12 ?? -1, 9_840.0 / 18_240.0, accuracy: 1e-6)

        // Missing or invalid geometry returns nil.
        XCTAssertNil(
            HighlightsLinkHintsViewport.scrollBarValue(
                pageIndex: -1,
                targetPageFrame: page12Frame,
                normalizedY: 0.5,
                documentFrame: documentFrame,
                viewportHeight: viewportHeight
            )
        )
        XCTAssertNil(
            HighlightsLinkHintsViewport.scrollBarValue(
                pageIndex: 12,
                targetPageFrame: .null,
                normalizedY: 0.5,
                documentFrame: documentFrame,
                viewportHeight: viewportHeight
            )
        )
        XCTAssertNil(
            HighlightsLinkHintsViewport.scrollBarValue(
                pageIndex: 12,
                targetPageFrame: page12Frame,
                normalizedY: 0.5,
                documentFrame: CGRect(x: 0, y: 100, width: 600, height: 0),
                viewportHeight: viewportHeight
            )
        )
        XCTAssertNil(
            HighlightsLinkHintsViewport.scrollBarValue(
                pageIndex: 12,
                targetPageFrame: page12Frame,
                normalizedY: 0.5,
                documentFrame: documentFrame,
                viewportHeight: 0
            )
        )
    }

    func testDirectScrollLookupUsesSingleChildReadAndFallsBackOrStopsOnDeadline() async {
        final class DirectScrollProbeState: @unchecked Sendable {
            private let lock = NSLock()
            var requestedIndices: [Int] = []
            var frameReads = 0
            var writtenValues: [Double] = []
            var now: UInt64 = 1_000

            func recordLookup(_ index: Int) {
                lock.lock()
                defer { lock.unlock() }
                requestedIndices.append(index)
            }

            func recordFrameRead() {
                lock.lock()
                defer { lock.unlock() }
                frameReads += 1
            }

            func recordWrite(_ value: Double) {
                lock.lock()
                defer { lock.unlock() }
                writtenValues.append(value)
            }

            func currentNow() -> UInt64 {
                lock.lock()
                defer { lock.unlock() }
                return now
            }

            func advanceNow(to value: UInt64) {
                lock.lock()
                defer { lock.unlock() }
                now = value
            }
        }

        let reader = HighlightsLinkHintsReader()
        let docHeight: CGFloat = 600 * 800 + 599 * 20
        let docFrame = CGRect(x: 0, y: 0, width: 600, height: docHeight)
        let areaFrame = CGRect(x: 0, y: 0, width: 700, height: 600)

        // High index (500) issues a single child lookup and computes exact offset.
        let highState = DirectScrollProbeState()
        let highPageFrame = CGRect(x: 0, y: 500 * 820, width: 600, height: 800)
        let highOK = await reader.scrollToPage(
            500,
            normalizedY: 0.25,
            totalPages: 600,
            nowNanoseconds: { highState.currentNow() },
            deadlineNanoseconds: 10_000,
            scrollAreaFrame: { areaFrame },
            documentFrame: { docFrame },
            lookupChild: { index in
                highState.recordLookup(index)
                return HighlightsLinkHintsReader.DirectScrollChild(
                    role: { "AXPage" },
                    pageIndex: { index },
                    frame: {
                        highState.recordFrameRead()
                        return highPageFrame
                    }
                )
            },
            writeScrollBar: { value in
                highState.recordWrite(value)
                return true
            }
        )
        XCTAssertTrue(highOK)
        XCTAssertEqual(highState.requestedIndices, [500])
        XCTAssertEqual(highState.frameReads, 1)
        XCTAssertEqual(highState.writtenValues.count, 1)
        let expectedHigh = Double(500 * 820 + 200) / Double(docHeight - 600)
        XCTAssertEqual(highState.writtenValues[0], expectedHigh, accuracy: 1e-6)

        // Mismatched role skips frame read and takes proportional fallback.
        let roleMismatchState = DirectScrollProbeState()
        let roleMismatchOK = await reader.scrollToPage(
            12,
            normalizedY: 0.5,
            totalPages: 23,
            nowNanoseconds: { roleMismatchState.currentNow() },
            deadlineNanoseconds: 10_000,
            scrollAreaFrame: { areaFrame },
            documentFrame: { docFrame },
            lookupChild: { index in
                roleMismatchState.recordLookup(index)
                return HighlightsLinkHintsReader.DirectScrollChild(
                    role: { "AXGroup" },
                    pageIndex: { index },
                    frame: {
                        roleMismatchState.recordFrameRead()
                        return highPageFrame
                    }
                )
            },
            writeScrollBar: { value in
                roleMismatchState.recordWrite(value)
                return true
            }
        )
        XCTAssertTrue(roleMismatchOK)
        XCTAssertEqual(roleMismatchState.requestedIndices, [12])
        XCTAssertEqual(roleMismatchState.frameReads, 0)
        XCTAssertEqual(roleMismatchState.writtenValues.count, 1)
        XCTAssertEqual(roleMismatchState.writtenValues[0], 12.5 / 23.0, accuracy: 1e-6)

        // Mismatched AXPageIndex skips frame read and takes proportional fallback.
        let indexMismatchState = DirectScrollProbeState()
        let indexMismatchOK = await reader.scrollToPage(
            12,
            normalizedY: .nan,
            totalPages: 23,
            nowNanoseconds: { indexMismatchState.currentNow() },
            deadlineNanoseconds: 10_000,
            scrollAreaFrame: { areaFrame },
            documentFrame: { docFrame },
            lookupChild: { index in
                indexMismatchState.recordLookup(index)
                return HighlightsLinkHintsReader.DirectScrollChild(
                    role: { "AXPage" },
                    pageIndex: { index + 1 },
                    frame: {
                        indexMismatchState.recordFrameRead()
                        return highPageFrame
                    }
                )
            },
            writeScrollBar: { value in
                indexMismatchState.recordWrite(value)
                return true
            }
        )
        XCTAssertTrue(indexMismatchOK)
        XCTAssertEqual(indexMismatchState.frameReads, 0)
        XCTAssertEqual(indexMismatchState.writtenValues.count, 1)
        XCTAssertEqual(indexMismatchState.writtenValues[0], 12.0 / 23.0, accuracy: 1e-6)

        // Deadline expiry during lookup returns false without performing a late write.
        let expiredState = DirectScrollProbeState()
        let expiredOK = await reader.scrollToPage(
            12,
            normalizedY: 0.713182,
            totalPages: 23,
            nowNanoseconds: { expiredState.currentNow() },
            deadlineNanoseconds: 2_000,
            scrollAreaFrame: { areaFrame },
            documentFrame: { docFrame },
            lookupChild: { index in
                expiredState.recordLookup(index)
                expiredState.advanceNow(to: 2_000)
                return HighlightsLinkHintsReader.DirectScrollChild(
                    role: { "AXPage" },
                    pageIndex: { index },
                    frame: { highPageFrame }
                )
            },
            writeScrollBar: { value in
                expiredState.recordWrite(value)
                return true
            }
        )
        XCTAssertFalse(expiredOK)
        XCTAssertEqual(expiredState.requestedIndices, [12])
        XCTAssertTrue(expiredState.writtenValues.isEmpty)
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
