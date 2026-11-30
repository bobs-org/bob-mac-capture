import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Hosted regression coverage for auxiliary scroll ownership when Bob's
/// incomplete-directive preview error arrives beside the `%` menu.
@available(macOS 26.0, *)
@MainActor
final class CaptureDirectiveMenuScrollHostedTests: XCTestCase {
    func testErrorThenMenuRevealsTheMenuAtTheTop() throws {
        let harness = try makeHarness(errorFirst: true)
        defer { harness.window.orderOut(nil) }

        assertMenuOwnsTop(harness)
        moveSelectionToLastRow(harness)
    }

    func testMenuThenErrorKeepsTheMenuAtTheTop() throws {
        let harness = try makeHarness(errorFirst: false)
        defer { harness.window.orderOut(nil) }

        assertMenuOwnsTop(harness)
        moveSelectionToLastRow(harness)
    }

    func testClosingMenuRevealsTheStillVisibleError() throws {
        let harness = try makeHarness(errorFirst: false)
        defer { harness.window.orderOut(nil) }
        assertMenuOwnsTop(harness)
        let outer = try XCTUnwrap(scrollPair(in: harness.window)?.outer)
        let errorMessage = try XCTUnwrap(harness.model.errorMessage)

        harness.model.dismissCompletion()
        XCTAssertNil(harness.model.completionResponse)
        XCTAssertEqual(harness.model.errorMessage, errorMessage)
        XCTAssertTrue(
            wait(in: harness.window) {
                guard case nil = self.scrollPair(in: harness.window),
                    let document = outer.documentView
                else {
                    return false
                }
                return outer.documentVisibleRect.minY <= 0.5
                    && document.frame.height <= outer.contentView.bounds.height + 1
            }, diagnostics(harness, outer: outer))
    }

    private struct Harness {
        let model: CapturePanelModel
        let window: NSWindow
    }

    private func makeHarness(errorFirst: Bool) throws -> Harness {
        let model = CapturePanelModel()
        model.plainDraft = "Fix sink %"
        model.availableScreenHeight = 900
        let menu = try decodeCompletion("directive-complete-task-groups.json")
        let error = try decodeRefusal("directive-capture-bare-percent-refused.json")

        if errorFirst {
            installPreviewRefusal(error, on: model)
        } else {
            model.completionResponse = menu
        }
        model.selectedCompletionIndex = nil

        let hostingView = NSHostingView(rootView: CapturePanelView(model: model))
        hostingView.sizingOptions = []
        let window = NSWindow(
            contentRect: NSRect(x: 80, y: 80, width: 760, height: 900),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = hostingView
        window.orderFrontRegardless()
        settle(window)

        if errorFirst {
            model.completionResponse = menu
        } else {
            installPreviewRefusal(error, on: model)
        }
        settle(window)
        return Harness(model: model, window: window)
    }

    private func assertMenuOwnsTop(_ harness: Harness) {
        XCTAssertTrue(
            wait(in: harness.window) {
                guard let pair = self.scrollPair(in: harness.window),
                    let document = pair.inner.documentView
                else {
                    return false
                }
                return pair.outer.documentVisibleRect.minY <= 0.5
                    && document.frame.height <= pair.inner.contentView.bounds.height + 1
            }, diagnostics(harness))

        guard let pair = scrollPair(in: harness.window),
            let document = pair.inner.documentView
        else {
            XCTFail(
                "expected nested auxiliary and completion scroll views: \(diagnostics(harness))")
            return
        }
        XCTAssertLessThanOrEqual(
            document.frame.height,
            pair.inner.contentView.bounds.height + 1,
            diagnostics(harness)
        )
        XCTAssertLessThanOrEqual(
            pair.outer.documentVisibleRect.minY,
            0.5,
            diagnostics(harness)
        )
    }

    private func moveSelectionToLastRow(_ harness: Harness) {
        let count = harness.model.completionResponse?.candidates.count ?? 0
        XCTAssertEqual(count, 8)
        for _ in 0..<count {
            harness.model.selectNextCompletion()
        }
        XCTAssertEqual(harness.model.selectedCompletionIndex, count - 1)
        settle(harness.window)
        guard let pair = scrollPair(in: harness.window) else {
            XCTFail(
                "expected nested auxiliary and completion scroll views: \(diagnostics(harness))")
            return
        }
        XCTAssertLessThanOrEqual(
            pair.outer.documentVisibleRect.minY,
            0.5,
            diagnostics(harness)
        )
    }

    private func scrollPair(in window: NSWindow) -> (outer: NSScrollView, inner: NSScrollView)? {
        let scrolls = scrollViews(in: window.contentView)
        for outer in scrolls {
            guard let document = outer.documentView else {
                continue
            }
            if let inner = scrolls.first(where: {
                $0 !== outer && $0.isDescendant(of: document)
            }) {
                return (outer, inner)
            }
        }
        return nil
    }

    private func scrollViews(in view: NSView?) -> [NSScrollView] {
        guard let view else {
            return []
        }
        var result = (view as? NSScrollView).map { [$0] } ?? []
        for subview in view.subviews {
            result.append(contentsOf: scrollViews(in: subview))
        }
        return result
    }

    private func diagnostics(_ harness: Harness, outer: NSScrollView? = nil) -> String {
        guard let outer = outer ?? scrollPair(in: harness.window)?.outer else {
            let count = scrollViews(in: harness.window.contentView).count
            return "no nested scroll views found; \(count) scroll views"
        }
        let outerDocumentHeight = outer.documentView?.frame.height ?? -1
        let inner = scrollPair(in: harness.window)?.inner
        let innerDescription =
            inner.map {
                "inner clip=\($0.contentView.bounds), documentHeight=\($0.documentView?.frame.height ?? -1)"
            } ?? "inner scroll not mounted"
        return "outer clip=\(outer.contentView.bounds), documentHeight=\(outerDocumentHeight), "
            + "visibleRect=\(outer.documentVisibleRect); \(innerDescription)"
    }

    private func settle(_ window: NSWindow) {
        let deadline = Date().addingTimeInterval(0.3)
        while Date() < deadline {
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
        }
    }

    @discardableResult
    private func wait(
        in window: NSWindow,
        timeout: TimeInterval = 2,
        condition: () -> Bool
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            window.contentView?.layoutSubtreeIfNeeded()
            if condition() {
                return true
            }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        window.contentView?.layoutSubtreeIfNeeded()
        return condition()
    }

    private func decodeCompletion(_ name: String) throws -> CaptureCompletionResponse {
        let data = try fixtureData(name)
        return try JSONDecoder().decode(CaptureCompletionResponse.self, from: data)
    }

    private func decodeRefusal(_ name: String) throws -> String {
        try JSONDecoder().decode(CaptureRefusalFixture.self, from: fixtureData(name)).error
    }

    private func installPreviewRefusal(_ error: String, on model: CapturePanelModel) {
        model.previewState = .failed(error)
        model.errorMessage = error
        model.errorCode = "incomplete_directive"
        model.statusText = "Preview failed"
    }

    private func fixtureData(_ name: String) throws -> Data {
        try Data(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures", isDirectory: true)
                .appendingPathComponent(name)
        )
    }

    private struct CaptureRefusalFixture: Decodable {
        let error: String
    }
}
