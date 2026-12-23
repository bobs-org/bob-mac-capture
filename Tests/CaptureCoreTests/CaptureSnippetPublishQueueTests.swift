import Foundation
import XCTest

@testable import CaptureCore

/// What is published after a save, and what the receipt says, from real snipstop replies.
final class CaptureSnippetPublishQueueTests: XCTestCase {
    private typealias Queue = CaptureSnippetPublishQueue
    private typealias Request = SnipstopPublishRequest

    /// A recorded reply with some fields replaced.
    private func reply(
        _ fixture: String, _ changes: [String: Any] = [:]
    ) throws -> Result<SnipstopPublishReply, any Error> {
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: SnippetAuthoringFixtures.data(fixture))
                as? [String: Any])
        object.merge(changes) { $1 }
        let data = try JSONSerialization.data(withJSONObject: object)
        return .success(try JSONDecoder().decode(SnipstopPublishReply.self, from: data))
    }

    /// A queue whose first publish, of `triggers`, got this reply.
    private func queue(
        after fixture: String, _ changes: [String: Any] = [:], saved triggers: [String] = ["cpan"]
    ) throws -> Queue {
        var queue = Queue()
        for trigger in triggers.dropLast() {
            _ = queue.saved(trigger, isLive: true)
            _ = queue.finish(.failure(CancellationError()))
        }
        XCTAssertEqual(
            queue.saved(try XCTUnwrap(triggers.last), isLive: true),
            Request(expectedTriggers: triggers))
        XCTAssertNil(queue.finish(try reply(fixture, changes)))
        XCTAssertFalse(queue.isRunning)
        return queue
    }

    private func assertReceipt(
        _ queue: Queue, _ sentence: String, action: String? = nil, fades: Bool = false,
        line: UInt = #line
    ) {
        XCTAssertEqual(queue.receipt?.sentence, sentence, line: line)
        XCTAssertEqual(queue.receipt?.action?.title, action, line: line)
        XCTAssertEqual(queue.receipt?.fades, fades, line: line)
    }

    private let github: [String: Any] = ["destination": "someone/dotfiles"]

    // MARK: - After a save

    func testASaveIsReadyBeforeGitStartsAndPublishedAfterIt() throws {
        var queue = Queue()
        XCTAssertEqual(
            queue.saved("cpan", isLive: true), Request(expectedTriggers: ["cpan"]))
        assertReceipt(queue, "cpan saved and ready to use", fades: true)
        XCTAssertNil(queue.finish(try reply("publish-pushed")))
        assertReceipt(queue, "cpan saved, committed, and pushed", fades: true)
        XCTAssertEqual(queue.unpublished, [])
    }

    func testNothingToDoMeansTheSnippetWasPublishedAlready() throws {
        let queue = try queue(after: "publish-dry-run-clean")
        assertReceipt(queue, "cpan saved, committed, and pushed", fades: true)
        XCTAssertEqual(queue.unpublished, [])
    }

    func testASnippetThatTheListDoesNotShowSaysSoUntilDismissed() throws {
        var queue = Queue()
        _ = queue.saved("cpan", isLive: false)
        assertReceipt(queue, "cpan saved, but this list has not refreshed")
        _ = queue.finish(try reply("publish-pushed"))
        assertReceipt(
            queue, "cpan saved, committed, and pushed, but this list has not refreshed")
        queue.dismissReceipt()
        XCTAssertNil(queue.receipt)
    }

    func testSnippetsFromTheRemoteThatAreNotInUseAreMentioned() throws {
        let queue = try queue(
            after: "publish-pushed", github.merging(["apply_error": "chezmoi failed"]) { $1 })
        assertReceipt(
            queue,
            "cpan saved, committed, and pushed. "
                + "Newer snippets from GitHub are not in use here yet")
        XCTAssertEqual(queue.receipt?.detail, "chezmoi failed")
    }

    // MARK: - One at a time

    func testSavesDuringAPublishJoinTheNextOne() throws {
        var queue = Queue()
        _ = queue.saved("cpan", isLive: true)
        XCTAssertNil(queue.saved("far", isLive: true))
        XCTAssertNil(queue.saved("near", isLive: true))
        assertReceipt(queue, "near saved and ready to use", fades: true)

        XCTAssertEqual(
            queue.finish(try reply("publish-pushed")),
            Request(expectedTriggers: ["far", "near"]))
        assertReceipt(queue, "near saved and ready to use", fades: true)
        XCTAssertNil(queue.finish(try reply("publish-pushed")))
        assertReceipt(queue, "far and near saved, committed, and pushed", fades: true)
    }

    /// The first run can see the second save as someone else's edit.
    func testAHoldThatANewerSaveCausedIsNotShown() throws {
        var queue = Queue()
        _ = queue.saved("cpan", isLive: true)
        _ = queue.saved("q", isLive: true)
        XCTAssertEqual(
            queue.finish(try reply("publish-other-edits")),
            Request(expectedTriggers: ["cpan", "q"]))
        assertReceipt(queue, "q saved and ready to use", fades: true)
    }

    func testSavingTheSameSnippetTwiceNamesItOnce() throws {
        var queue = try queue(after: "publish-unreachable", saved: ["cpan", "far"])
        XCTAssertEqual(
            queue.saved("cpan", isLive: true), Request(expectedTriggers: ["far", "cpan"]))
    }

    /// A Wi-Fi outage: the next save publishes both.
    func testUnpublishedSnippetsAreNamedAgain() throws {
        var queue = try queue(after: "publish-unreachable")
        XCTAssertEqual(queue.unpublished, ["cpan"])
        XCTAssertEqual(
            queue.saved("far", isLive: true), Request(expectedTriggers: ["cpan", "far"]))
        _ = queue.finish(try reply("publish-pushed"))
        assertReceipt(queue, "cpan and far saved, committed, and pushed", fades: true)
        XCTAssertEqual(queue.unpublished, [])
    }

    func testLongListsAreCut() throws {
        assertReceipt(
            try queue(after: "publish-pushed", saved: ["a", "b", "c"]),
            "a, b, and c saved, committed, and pushed", fades: true)
        assertReceipt(
            try queue(after: "publish-pushed", saved: ["a", "b", "c", "d"]),
            "a, b, and 2 more saved, committed, and pushed", fades: true)
    }

    // MARK: - Held

    func testAnUnreachableRemoteOffersRetry() throws {
        var queue = try queue(after: "publish-unreachable", github)
        assertReceipt(
            queue, "cpan saved and committed. Could not reach GitHub", action: "Retry")
        XCTAssertEqual(queue.receipt?.detail?.hasPrefix("fatal: "), true)

        XCTAssertEqual(queue.pressAction(), Request(expectedTriggers: ["cpan"]))
        assertReceipt(queue, "Trying again…")
        XCTAssertNil(queue.pressAction(), "One run at a time")
        XCTAssertNil(queue.finish(try reply("publish-pushed")))
        assertReceipt(queue, "cpan saved, committed, and pushed", fades: true)
    }

    func testAnotherRemoteIsNamedInFull() throws {
        for destination in ["git.example.com/dotfiles", "git.example.com/me/dotfiles", "/srv/d"] {
            assertReceipt(
                try queue(after: "publish-unreachable", ["destination": destination]),
                "cpan saved and committed. Could not reach \(destination)", action: "Retry")
        }
    }

    func testOtherEditsAreNamedAndCommittedOnlyByTheButton() throws {
        var queue = try queue(after: "publish-other-edits")
        assertReceipt(
            queue, "cpan saved. Not committed: snippets.yml has other edits (q)",
            action: "Commit all edits")

        XCTAssertEqual(
            queue.pressAction(), Request(expectedTriggers: ["cpan"], isDryRun: true))
        assertReceipt(queue, "Committing all edits to snippets.yml…")
        XCTAssertEqual(
            queue.finish(try reply("publish-other-edits")),
            Request(expectedTriggers: ["cpan"], includesEverything: true, pushes: false),
            "Other waiting commits are not part of what the button says")
        XCTAssertEqual(
            queue.finish(try reply("publish-no-push")), Request(expectedTriggers: ["cpan"]))
        XCTAssertNil(queue.finish(try reply("publish-pushed")))
        assertReceipt(queue, "cpan saved, committed, and pushed", fades: true)
    }

    func testManyOtherEditsAreCut() throws {
        let names = ["a", "b", "c", "d", "e", "f"]
        assertReceipt(
            try queue(after: "publish-other-edits", ["other_triggers": names]),
            "cpan saved. Not committed: snippets.yml has other edits (a, b, c, d, e, and f)",
            action: "Commit all edits")
        assertReceipt(
            try queue(after: "publish-other-edits", ["other_triggers": names + ["g"]]),
            "cpan saved. Not committed: snippets.yml has other edits "
                + "(a, b, c, d, e, and 2 more)",
            action: "Commit all edits")
        assertReceipt(
            try queue(after: "publish-other-edits", ["other_triggers": [String]()]),
            "cpan saved. Not committed: snippets.yml has other edits",
            action: "Commit all edits")
    }

    private let fourWaiting: [String: Any] = [
        "destination": "someone/dotfiles", "waiting_commit_count": 4, "other_commit_count": 3,
    ]

    func testOtherCommitsAreCountedAndPushedOnlyByTheButton() throws {
        var queue = try queue(after: "publish-other-commits", fourWaiting)
        assertReceipt(
            queue,
            "cpan saved and committed. Not pushed: 3 other dotfiles commits are waiting",
            action: "Push all 4")

        XCTAssertEqual(
            queue.pressAction(), Request(expectedTriggers: ["cpan"], isDryRun: true))
        assertReceipt(queue, "Pushing 4 commits…")
        XCTAssertEqual(
            queue.finish(try reply("publish-dry-run-other-commits", fourWaiting)),
            Request(expectedTriggers: ["cpan"], includesEverything: true))
        XCTAssertNil(queue.finish(try reply("publish-all")))
        assertReceipt(queue, "cpan saved, committed, and pushed", fades: true)
        XCTAssertEqual(queue.unpublished, [])
    }

    func testOneOtherCommitIsSingular() throws {
        assertReceipt(
            try queue(after: "publish-other-commits", github),
            "cpan saved and committed. Not pushed: 1 other dotfiles commit is waiting",
            action: "Push all 2")
    }

    /// Nothing the receipt did not name is ever pushed.
    func testAButtonThatWouldTakeMoreThanItSaysAsksAgain() throws {
        let fiveWaiting = fourWaiting.merging([
            "waiting_commit_count": 5, "other_commit_count": 4,
        ]) { $1 }
        for answer in [
            try reply("publish-dry-run-other-commits", fiveWaiting),
            try reply("publish-other-edits"),
        ] {
            var queue = try queue(after: "publish-other-commits", fourWaiting)
            _ = queue.pressAction()
            XCTAssertEqual(queue.finish(answer), Request(expectedTriggers: ["cpan"]))
            XCTAssertNil(queue.finish(try reply("publish-other-commits", fiveWaiting)))
            assertReceipt(
                queue,
                "cpan saved and committed. Not pushed: 4 other dotfiles commits are waiting",
                action: "Push all 5")
        }

        var queue = try queue(after: "publish-other-edits")
        _ = queue.pressAction()
        XCTAssertEqual(
            queue.finish(try reply("publish-other-edits", ["other_triggers": ["q", "zz"]])),
            Request(expectedTriggers: ["cpan"]))
    }

    func testASaveBeforeTheButtonIsConfirmedStopsIt() throws {
        var queue = try queue(after: "publish-other-commits", fourWaiting)
        _ = queue.pressAction()
        XCTAssertNil(queue.saved("far", isLive: true))
        XCTAssertEqual(
            queue.finish(try reply("publish-dry-run-other-commits", fourWaiting)),
            Request(expectedTriggers: ["cpan", "far"]))
    }

    func testAFailureAfterTheButtonOffersItsOwnNextStep() throws {
        var queue = try queue(after: "publish-other-commits", fourWaiting)
        _ = queue.pressAction()
        _ = queue.finish(try reply("publish-dry-run-other-commits", fourWaiting))
        XCTAssertNil(queue.finish(try reply("publish-unreachable", github)))
        assertReceipt(
            queue, "cpan saved and committed. Could not reach GitHub", action: "Retry")
        XCTAssertEqual(queue.pressAction(), Request(expectedTriggers: ["cpan"]))
    }

    func testEveryOtherHoldSaysWhyAndOffersRetry() throws {
        let sentences = [
            "commit_failed": "Not committed: git commit failed",
            "hook_added_files": "Not pushed: a Git hook added other files to the commit",
            "no_upstream": "Not pushed: this branch has no remote branch",
            "push_rejected": "Not pushed: GitHub refused it",
            "rebase_conflict": "Not pushed: newer commits on GitHub conflict with this one",
            "remote_ahead":
                "Not pushed: GitHub has newer commits, and some files here are not committed",
            "repo_busy": "Not published: another Git operation is unfinished",
            "something_new": "Not published: a new sentence",
        ]
        for (reason, sentence) in sentences {
            let changes = github.merging(["reason": reason, "detail": "a new sentence"]) { $1 }
            assertReceipt(
                try queue(after: "publish-unreachable", changes),
                "cpan saved and committed. \(sentence)", action: "Retry")
        }
    }

    // MARK: - The last result

    func testTheLastResultOutlivesTheReceiptAndKeepsItsButton() throws {
        var queue = Queue()
        _ = queue.saved("cpan", isLive: true)
        XCTAssertNil(queue.lastResult, "Nothing has ended yet")
        _ = queue.finish(try reply("publish-other-commits", fourWaiting))
        let held = try XCTUnwrap(queue.receipt)
        XCTAssertEqual(queue.lastResult, held)

        queue.dismissReceipt()
        XCTAssertNil(queue.receipt)
        XCTAssertEqual(queue.lastResult, held)
        XCTAssertEqual(
            queue.pressAction(), Request(expectedTriggers: ["cpan"], isDryRun: true))
        XCTAssertEqual(queue.lastResult, held, "A run changes it only when it ends")
        XCTAssertEqual(
            queue.finish(try reply("publish-dry-run-other-commits", fourWaiting)),
            Request(expectedTriggers: ["cpan"], includesEverything: true),
            "The button still stands for the report that it was written for")
        _ = queue.finish(try reply("publish-all"))
        XCTAssertEqual(queue.lastResult?.sentence, "cpan saved, committed, and pushed")
        XCTAssertNil(queue.pressAction(), "Nothing is left to do")
    }

    // MARK: - No report

    func testACatalogOutsideGitHasNothingToRetry() throws {
        let queue = try queue(after: "publish-not-in-repo")
        assertReceipt(
            queue, "cpan saved. Not published: snippets.yml is not in a Git repository")
    }

    func testAFailureKeepsTheSnippetForTheNextRun() throws {
        let failures: [(any Error, String)] = [
            (
                SnipstopProcessError.timedOut(command: [], seconds: 90),
                "snipstop took too long to answer"
            ),
            (CancellationError(), "snipstop did not give a usable answer"),
            (SnipstopRefusal(kind: .other, message: "no git"), "snipstop could not use Git"),
        ]
        for (error, sentence) in failures {
            var queue = Queue()
            _ = queue.saved("cpan", isLive: true)
            XCTAssertNil(queue.finish(.failure(error)))
            assertReceipt(queue, "cpan saved. Not published: \(sentence)", action: "Retry")
            XCTAssertEqual(queue.pressAction(), Request(expectedTriggers: ["cpan"]))
        }
    }
}
