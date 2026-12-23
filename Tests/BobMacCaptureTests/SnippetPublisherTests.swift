import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// One publish at a time in the background, and the receipt's life.
@MainActor
final class SnippetPublisherTests: XCTestCase {
    private let snipstop = FakeSnipstop()

    private func publisher() -> SnippetPublisher {
        let snipstop = snipstop
        let publisher = SnippetPublisher(makeClient: { snipstop })
        publisher.announce = { _ in }
        return publisher
    }

    private func wait(_ what: String, line: UInt = #line, _ isTrue: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !isTrue() {
            guard Date() < deadline else {
                return XCTFail("Timed out waiting until \(what)", line: line)
            }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
    }

    func testSavesDuringAPublishJoinTheNextOne() async throws {
        let publisher = publisher()
        snipstop.held = [.publish]
        publisher.saved("one", isLive: true)
        try await wait("the first publish starts") { snipstop.publishes.count == 1 }
        publisher.saved("two", isLive: true)
        publisher.saved("three", isLive: true)
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertEqual(snipstop.publishes.count, 1, "One at a time")
        snipstop.held = []
        try await wait("both publishes end") { !publisher.queue.isRunning }
        XCTAssertEqual(
            snipstop.publishes.map(\.expectedTriggers), [["one"], ["two", "three"]])
        XCTAssertEqual(publisher.queue.unpublished, [])
    }

    func testSuccessFadesByItselfAndOnTheNextKey() async throws {
        let publisher = publisher()
        publisher.fadeNanoseconds = 10_000_000
        publisher.saved("cpan", isLive: true)
        try await wait("the publish ends") { !publisher.queue.isRunning }
        try await wait("the receipt fades") { publisher.receipt == nil }

        publisher.fadeNanoseconds = 60_000_000_000
        publisher.saved("cpan", isLive: true)
        try await wait("the publish ends") { !publisher.queue.isRunning }
        XCTAssertNotNil(publisher.receipt)
        publisher.noteKeystroke()
        XCTAssertNil(publisher.receipt)
    }

    func testAHeldPublishStaysUntilItIsRetriedOrDismissed() async throws {
        let publisher = publisher()
        publisher.fadeNanoseconds = 1_000_000
        snipstop.onPublish = { _ in try RecordedSnipstop.reply("publish-unreachable") }
        var finished = 0
        publisher.didFinishRun = { finished += 1 }
        publisher.saved("cpan", isLive: true)
        try await wait("the publish ends") { finished == 1 }
        publisher.noteKeystroke()
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertEqual(publisher.receipt?.action, .retry)

        snipstop.onPublish = { _ in throw SnipstopProcessError.timedOut(command: [], seconds: 90) }
        publisher.pressAction()
        try await wait("the retry ends") { finished == 2 }
        XCTAssertEqual(
            publisher.receipt?.sentence,
            "cpan saved. Not published: snipstop took too long to answer")
        publisher.dismissReceipt()
        XCTAssertNil(publisher.receipt)
        XCTAssertEqual(publisher.queue.unpublished, ["cpan"])
        XCTAssertEqual(snipstop.publishes.map(\.includesEverything), [false, false])
    }
}
