import AppKit
import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

/// Hosted coverage for configured `@<digit>` route scopes (grammar 46).
/// Bob owns the scoped domain, ranking, replacements, and continuations;
/// the panel defers the warm route cache to Bob and presents Bob's menu.
/// Replies come from `Scripts/generate-route-scope-fixtures.sh` through
/// fake-bob's `FAKE_BOB_ROUTE_SCOPE` lane.
@MainActor
final class CaptureRouteScopePanelTests: XCTestCase {
    func testBareScopeDefersWarmCacheToBobsAlbumMenu() async throws {
        let recordURL = temporaryURL()
        let model = try scopedModel(recordURL: recordURL)
        // Without the deferral the warm cache answers `@1` with the
        // substring match `sase_blog_v1_draft`.
        installTargetCache(on: model, targets: [blogDraftTarget(), zettelAlbumTarget()])

        type("@1", into: model)
        await waitUntil { model.completionResponse?.routeScope?.key == "1" }

        XCTAssertEqual(model.completionResponse?.context, "route")
        XCTAssertEqual(
            model.completionResponse?.candidates.map(\.route),
            ["sase_blog_zettel/", "subscriptions/"]
        )
        XCTAssertFalse(
            model.completionResponse?.candidates.contains { $0.route == "sase_blog_v1_draft" }
                ?? true
        )
        XCTAssertTrue(
            recordLog(recordURL).contains(
                "argv=capture-complete --all-tasks --cursor 2 --format json -- @1\n"
            )
        )
        XCTAssertTrue(model.completionVisible)
        XCTAssertEqual(model.selectedCompletionIndex, 0)
        XCTAssertEqual(model.routeScopeMenuPresentation()?.title, "Albums")
        XCTAssertNil(model.routeScopeMenuPresentation()?.emptyStateText)
    }

    func testUnconfiguredDigitKeepsWarmCacheAnswer() async throws {
        let recordURL = temporaryURL()
        let model = try scopedModel(recordURL: recordURL, scope: "unconfigured")
        installTargetCache(on: model, targets: [blogDraftTarget(), zettelAlbumTarget()])

        type("@1", into: model)
        await waitUntil {
            model.completionResponse?.candidates.first?.route == "sase_blog_v1_draft"
        }

        XCTAssertNil(model.completionResponse?.routeScope)
        XCTAssertNil(model.routeScopeMenuPresentation())
        XCTAssertFalse(
            recordLog(recordURL).contains(
                "argv=capture-complete --all-tasks --cursor 2 --format json -- @1\n"
            )
        )
    }

    func testEmptyScopeStaysOpenWithHeaderAndEmptyState() async throws {
        let recordURL = temporaryURL()
        let model = try scopedModel(recordURL: recordURL)
        installTargetCache(on: model, targets: [zettelAlbumTarget()])

        type("@1q", into: model)
        await waitUntil { model.completionResponse?.routeScope?.key == "1" }

        XCTAssertEqual(model.completionResponse?.candidates.count, 0)
        XCTAssertTrue(model.completionVisible)
        XCTAssertTrue(model.completionShellVisible)
        XCTAssertNil(model.selectedCompletionIndex)
        let presentation = try XCTUnwrap(model.routeScopeMenuPresentation())
        XCTAssertEqual(presentation.title, "Albums")
        XCTAssertEqual(presentation.emptyStateText, "No albums match “q”")
        // An empty scope has nothing to accept; the draft stays as typed.
        XCTAssertFalse(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "@1q")
    }

    func testLeadingAlbumAcceptKeepsCaretAfterSlashAndOpensRecordMenu() async throws {
        let recordURL = temporaryURL()
        let model = try scopedModel(recordURL: recordURL)
        installTargetCache(on: model, targets: [zettelAlbumTarget()])

        type("@1z", into: model)
        await waitUntil {
            model.completionResponse?.routeScope?.key == "1"
                && model.selectedCompletionIndex == 0
        }
        XCTAssertEqual(model.completionResponse?.candidates.first?.matchKind, "segment")

        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "@sase_blog_zettel/")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 18)

        await waitUntil { model.completionResponse?.context == "record_target" }
        XCTAssertEqual(model.plainDraft, "@sase_blog_zettel/")
        XCTAssertEqual(
            model.completionResponse?.candidates.first?.replacement,
            "@sase_blog_zettel/first"
        )
        XCTAssertTrue(
            recordLog(recordURL).contains(
                "argv=capture-complete --all-tasks --cursor 18 --format json -- @sase_blog_zettel/\n"
            )
        )
    }

    func testTrailingAlbumAcceptAsksBobAtItsContinuationCursor() async throws {
        let recordURL = temporaryURL()
        let model = try scopedModel(recordURL: recordURL)
        // The warm cache knows the album, so only the continuation deferral
        // keeps it from answering `Title @sase_blog_zettel/` with the
        // album's own route row instead of Bob's record menu.
        installTargetCache(on: model, targets: [zettelAlbumTarget()])

        type("Title @1sa", into: model)
        await waitUntil {
            model.completionResponse?.routeScope?.key == "1"
                && model.selectedCompletionIndex == 0
        }

        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "Title @sase_blog_zettel/")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 24)

        await waitUntil { model.completionResponse?.context == "record_target" }
        XCTAssertEqual(model.plainDraft, "Title @sase_blog_zettel/")
        XCTAssertTrue(
            recordLog(recordURL).contains(
                "argv=capture-complete --all-tasks --cursor 24 --format json -- Title @sase_blog_zettel/\n"
            )
        )
        XCTAssertFalse(
            model.completionResponse?.candidates.contains {
                $0.kind == "record" && $0.route == "sase_blog_zettel/"
            } ?? true
        )
    }

    func testProseAcceptInsertsSectionHashAndOpensSectionMenu() async throws {
        let recordURL = temporaryURL()
        let model = try scopedModel(recordURL: recordURL)
        installTargetCache(on: model, targets: [zettelAlbumTarget()])

        type("@3s", into: model)
        await waitUntil {
            model.completionResponse?.routeScope?.kind == "prose"
                && model.selectedCompletionIndex == 0
        }
        XCTAssertEqual(model.routeScopeMenuPresentation()?.title, "Prose notes")
        let row = try XCTUnwrap(model.completionResponse?.candidates.first)
        XCTAssertEqual(model.rowContent(for: row).badges, ["Prose"])

        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "@sase_blog_contents#")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 20)

        await waitUntil { model.completionResponse?.context == "section" }
        XCTAssertEqual(
            model.completionResponse?.candidates.map(\.replacement),
            ["Contents", "Intro", "Outro"]
        )
        XCTAssertNil(model.routeScopeMenuPresentation())
        XCTAssertTrue(
            recordLog(recordURL).contains(
                "argv=capture-complete --all-tasks --cursor 20 --format json -- @sase_blog_contents#\n"
            )
        )
    }

    func testNotebookAcceptInsertsStemWithoutContinuation() async throws {
        let recordURL = temporaryURL()
        let model = try scopedModel(recordURL: recordURL)
        installTargetCache(on: model, targets: [zettelAlbumTarget()])

        type("@2py", into: model)
        await waitUntil {
            model.completionResponse?.routeScope?.kind == "notebook"
                && model.selectedCompletionIndex == 0
        }
        XCTAssertEqual(model.routeScopeMenuPresentation()?.title, "Notebooks")

        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "@python")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 7)
        XCTAssertNil(model.completionResponse)

        // Notebook rows carry no continuation: the follow-up analysis parses
        // the accepted draft but never asks for another menu.
        await waitUntil {
            self.recordLog(recordURL).contains("argv=capture-parse --format json -- @python\n")
        }
        XCTAssertFalse(
            recordLog(recordURL).contains("argv=capture-complete --all-tasks --cursor 7")
        )
    }

    /// The accepted header only lacks its note. Bob refuses to capture it, so
    /// the panel skips that dry run and stays calm instead of showing
    /// "python.md is a notebook and holds no tasks" in red.
    func testLoneNotebookHeaderAsksForItsNoteInsteadOfFailingThePreview() async throws {
        let recordURL = temporaryURL()
        let model = try scopedModel(recordURL: recordURL)

        type("@python", into: model)
        await waitUntil { model.statusText == CapturePickerNeed.notebookNote.statusText }

        let parse = try XCTUnwrap(model.latestParse)
        XCTAssertEqual(parse.input, "@python")
        XCTAssertEqual(CapturePanelModel.pickerNeed(in: parse), .notebookNote)
        XCTAssertEqual(model.previewState, .idle)
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.errorCode)

        // Nothing else is queued once the analysis settles: no doomed preview.
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertFalse(
            recordLog(recordURL).split(separator: "\n").contains {
                $0.hasPrefix("argv=capture ") && $0.hasSuffix("-- @python")
            }
        )
        XCTAssertEqual(model.previewState, .idle)
    }

    func testARealPickerNeedOutranksAPendingNotebookNote() {
        XCTAssertEqual(
            CapturePickerNeedRules.resolve(
                needs: ["notebook_note", "active_task"],
                itemNeeds: [["notebook_note"], ["active_task"]],
                hasTransferSource: false,
                scopes: []
            ),
            .activeTask
        )
        XCTAssertEqual(
            CapturePickerNeedRules.resolve(
                needs: [],
                itemNeeds: [[], ["notebook_note"]],
                hasTransferSource: false,
                scopes: []
            ),
            .notebookNote
        )
    }

    // MARK: - Helpers

    private func scopedModel(recordURL: URL, scope: String = "1") throws -> CapturePanelModel {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_ROUTE_SCOPE": scope,
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        return model
    }

    private func type(_ draft: String, into model: CapturePanelModel) {
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
    }

    private func blogDraftTarget() -> CaptureTarget {
        CaptureTarget(
            route: "sase_blog_v1_draft",
            name: "sase_blog_v1_draft",
            label: "sase_blog_v1_draft.md",
            kind: "project",
            relativePath: "sase_blog_v1_draft.md"
        )
    }

    private func zettelAlbumTarget() -> CaptureTarget {
        CaptureTarget(
            route: "sase_blog_zettel/",
            name: "sase_blog_zettel/",
            label: "Zettel",
            kind: "record",
            relativePath: "sase_blog_zettel/",
            recordType: "zettel",
            count: 1
        )
    }

    private func installTargetCache(on model: CapturePanelModel, targets: [CaptureTarget]) {
        model.updateTargetCacheSnapshot(
            CaptureTargetsSnapshot(
                targets: CaptureTargetsResponse(ok: true, targets: targets),
                refreshedAt: Date(),
                stale: false,
                errorDescription: nil
            )
        )
    }

    private func recordLog(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Condition not met before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func fakeBobPath() throws -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }
}
