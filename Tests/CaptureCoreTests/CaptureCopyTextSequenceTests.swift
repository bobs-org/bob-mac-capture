import XCTest

@testable import CaptureCore

final class CaptureCopyTextSequenceTests: XCTestCase {
    @MainActor
    func testCopiesInReverseOrderWithTheHistoryInterval() async {
        let sequence = CaptureCopyTextSequence()
        var changeCount = 0
        var writes: [String] = []
        var intervals: [UInt64] = []

        sequence.copy(
            ["first", "second", "third"],
            changeCount: { changeCount },
            write: { text in
                writes.append(text)
                changeCount += 1
                return true
            },
            sleep: { interval in
                intervals.append(interval)
                await Task.yield()
            }
        )

        XCTAssertEqual(writes, ["third"])
        for _ in 0..<8 {
            await Task.yield()
        }
        XCTAssertEqual(writes, ["third", "second", "first"])
        XCTAssertEqual(
            intervals,
            [CaptureCopyTextSequence.historyEntryIntervalNanoseconds,
             CaptureCopyTextSequence.historyEntryIntervalNanoseconds]
        )
    }

    @MainActor
    func testSingleTextWritesImmediatelyWithoutWaiting() async {
        let sequence = CaptureCopyTextSequence()
        var writes: [String] = []
        var didSleep = false

        sequence.copy(
            ["only task"],
            changeCount: { 1 },
            write: { text in
                writes.append(text)
                return true
            },
            sleep: { _ in didSleep = true }
        )

        XCTAssertEqual(writes, ["only task"])
        XCTAssertFalse(didSleep)
    }

    @MainActor
    func testStopsWhenTheUserChangesThePasteboard() async {
        let sequence = CaptureCopyTextSequence()
        var changeCount = 0
        var writes: [String] = []

        sequence.copy(
            ["first", "second"],
            changeCount: { changeCount },
            write: { text in
                writes.append(text)
                changeCount += 1
                return true
            },
            sleep: { _ in await Task.yield() }
        )
        changeCount += 1
        for _ in 0..<4 {
            await Task.yield()
        }

        XCTAssertEqual(writes, ["second"])
    }

    @MainActor
    func testNewCopySequenceCancelsTheOlderSequence() async {
        let sequence = CaptureCopyTextSequence()
        var changeCount = 0
        var writes: [String] = []
        let write: (String) -> Bool = { text in
            writes.append(text)
            changeCount += 1
            return true
        }
        let sleep: (UInt64) async throws -> Void = { _ in await Task.yield() }

        sequence.copy(["old first", "old second"], changeCount: { changeCount }, write: write, sleep: sleep)
        sequence.copy(["new first", "new second"], changeCount: { changeCount }, write: write, sleep: sleep)
        for _ in 0..<8 {
            await Task.yield()
        }

        XCTAssertEqual(writes, ["old second", "new second", "new first"])
    }
}
