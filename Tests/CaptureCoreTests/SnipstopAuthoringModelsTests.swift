import Foundation
import XCTest

@testable import CaptureCore

/// Decoding of real snipstop replies.
final class SnipstopAuthoringModelsTests: XCTestCase {
    private typealias Fixtures = SnippetAuthoringFixtures

    private func report(_ name: String) throws -> SnipstopPublishReport {
        switch try Fixtures.publish(name) {
        case .report(let report): return report
        case .refused(let refusal): throw refusal
        }
    }

    func testEscapeRepliesCarryATemplateOrAReason() throws {
        XCTAssertEqual(
            try Fixtures.decode("escape-money", as: SnipstopEscapeReply.self),
            .template("pay \\$10"))
        for (name, kind, detail) in [
            ("escape-call", SnipstopRefusal.Kind.literalCall, "#[fu]"),
            ("escape-variable", .literalVariable, "#{project}"),
        ] {
            guard
                case .refused(let refusal) = try Fixtures.decode(
                    name, as: SnipstopEscapeReply.self)
            else { return XCTFail("\(name) should be refused") }
            XCTAssertEqual(refusal.kind, kind)
            XCTAssertEqual(refusal.detail, detail)
        }
    }

    func testEveryRecordedRefusalHasItsOwnKind() throws {
        for (name, kind) in [
            ("check-taken", SnipstopRefusal.Kind.alreadyExists),
            ("check-taken-empty-text", .emptyBody),
            ("check-alias", .aliasConflict),
            ("check-capital", .aliasConflict),
            ("check-needs-variable", .needsVariable),
            ("check-scope-violation", .validation),
            ("check-edit-not-found", .notFound),
            ("check-unreadable", .other),
            ("save-raced", .alreadyExists),
            ("save-edit-conflict", .conflict),
            ("save-target-edited", .targetEdited),
            ("save-chezmoi-missing", .chezmoiMissing),
            ("save-apply-failed", .applyFailed),
        ] {
            let reply = try Fixtures.reply(name)
            XCTAssertEqual(reply.refusal?.kind, kind, name)
            XCTAssertNil(reply.savedRevision, name)
            XCTAssertEqual(reply.facts == nil, kind == .other, name)
        }
    }

    func testAFinishedSaveNamesTheRevisionThatProvesItIsLive() throws {
        let reply = try Fixtures.reply("save-add")
        let revision = try XCTUnwrap(reply.savedRevision)
        XCTAssertNil(reply.refusal)
        XCTAssertFalse(reply.isUnchanged)
        XCTAssertEqual(reply.facts?.isDeployed, true)

        let capture = try Fixtures.snapshot("export-capture-after-add", profile: "capture")
        let sase = try Fixtures.snapshot("export-sase-after-add", profile: "sase")
        let live = SnipstopLiveExpectation(
            trigger: "cpan", revision: revision, isInCaptureCatalog: true)
        XCTAssertTrue(live.isMet(capture: capture, sase: sase))

        let oldCapture = try Fixtures.snapshot("export-capture-before-add", profile: "capture")
        let oldSase = try Fixtures.snapshot("export-sase-before-add", profile: "sase")
        XCTAssertFalse(live.isMet(capture: oldCapture, sase: oldSase))
        XCTAssertFalse(live.isMet(capture: oldCapture, sase: sase))
        XCTAssertFalse(live.isMet(capture: capture, sase: oldSase))
        // The right revision without the snippet is not proof either.
        XCTAssertFalse(
            SnipstopLiveExpectation(
                trigger: "nope", revision: revision, isInCaptureCatalog: false
            ).isMet(capture: capture, sase: sase))
        // The capture export leaves out snippets with more than one line.
        XCTAssertTrue(
            SnipstopLiveExpectation(trigger: "cb", revision: revision, isInCaptureCatalog: false)
                .isMet(capture: capture, sase: sase))
    }

    func testAHalfFinishedSaveIsNotDeployed() throws {
        XCTAssertEqual(try Fixtures.reply("save-apply-failed").facts?.state.isInSource, true)
        let check = try Fixtures.reply("check-half-saved")
        XCTAssertTrue(check.isUnchanged)
        XCTAssertEqual(check.facts?.isDeployed, false)
        let finished = try Fixtures.reply("save-finished")
        XCTAssertTrue(finished.isUnchanged)
        XCTAssertEqual(finished.facts?.isDeployed, true)
        XCTAssertNotNil(finished.savedRevision)
    }

    func testPublishRepliesSayWhatHappenedAndWhatIsWaiting() throws {
        let pushed = try report("publish-pushed")
        XCTAssertEqual(pushed.status, .published)
        XCTAssertTrue(pushed.isPushed)
        XCTAssertEqual(pushed.triggers, ["cpan", "q"])
        XCTAssertNotNil(pushed.commit)

        let committed = try report("publish-no-push")
        XCTAssertEqual(committed.status, .published)
        XCTAssertFalse(committed.isPushed)
        XCTAssertEqual(committed.waitingCommitCount, 1)

        let edits = try report("publish-other-edits")
        XCTAssertEqual(edits.status, .held)
        XCTAssertEqual(edits.reason, .otherEdits)
        XCTAssertEqual(edits.otherTriggers, ["q"])
        XCTAssertNil(edits.commit)

        let commits = try report("publish-other-commits")
        XCTAssertEqual(commits.reason, .otherCommits)
        XCTAssertEqual(commits.waitingCommitCount, 2)
        XCTAssertEqual(commits.otherCommitCount, 1)
        XCTAssertNotNil(commits.commit)

        let unreachable = try report("publish-unreachable")
        XCTAssertEqual(unreachable.reason, .unreachable)
        XCTAssertNotNil(unreachable.gitOutput)

        XCTAssertEqual(try report("publish-dry-run-clean").status, .nothingToDo)
        guard case .refused = try Fixtures.publish("publish-not-in-repo") else {
            return XCTFail("A catalog outside a repository has no report")
        }
    }

    func testTheDestinationWarnsWhenASaveWouldNotPublishByItself() throws {
        let clean = CaptureSnippetCardDestination(
            dryRun: try Fixtures.publish("publish-dry-run-clean"))
        XCTAssertEqual(clean, .publishes(to: "someone/dotfiles"))
        XCTAssertEqual(clean.label, "publishes to someone/dotfiles")
        XCTAssertFalse(clean.needsAttention)

        let edits = try Fixtures.publish("publish-dry-run-edits")
        XCTAssertEqual(CaptureSnippetCardDestination(dryRun: edits), .savesOnly)
        XCTAssertEqual(CaptureSnippetCardDestination(dryRun: edits, unpublished: ["q"]), .savesOnly)
        // Snippets this session saved go along with the next one.
        XCTAssertEqual(
            CaptureSnippetCardDestination(dryRun: edits, unpublished: ["q", "cpan"]),
            .publishes(to: "someone/dotfiles"))

        for name in ["publish-dry-run-other-commits", "publish-not-in-repo"] {
            let held = CaptureSnippetCardDestination(dryRun: try Fixtures.publish(name))
            XCTAssertEqual(held.label, "will save, not publish", name)
            XCTAssertTrue(held.needsAttention, name)
        }
        XCTAssertNil(CaptureSnippetCardDestination.unknown.label)
    }

    func testNewReasonsFromALaterSnipstopStillDecode() throws {
        let refusal = try JSONDecoder().decode(
            SnipstopRefusal.self, from: Data(#"{"kind":"brand_new","message":"No."}"#.utf8))
        XCTAssertEqual(refusal, SnipstopRefusal(kind: .other, message: "No."))

        var held = String(decoding: try Fixtures.data("publish-other-edits"), as: UTF8.self)
        held = held.replacingOccurrences(of: "\"other_edits\"", with: "\"brand_new\"")
        let report = try JSONDecoder().decode(SnipstopPublishReport.self, from: Data(held.utf8))
        XCTAssertEqual(report.reason, .other)
    }

    func testTheExportSaysWhetherSnipstopCanSaveSnippets() throws {
        let export = try Fixtures.decode(
            "export-capture-before-add", as: SnipstopExportDocument.self)
        XCTAssertEqual(export.authoring, 1)
        XCTAssertEqual(try export.validatedSnapshot().authoring, 1)
        XCTAssertNil(SnipstopCatalogSnapshot.fallback.authoring)
    }
}
