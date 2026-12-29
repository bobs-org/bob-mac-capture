import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

/// Knows every word but `typos`, and never touches the Mac's own dictionary.
@MainActor
final class FakeSpellingChecker: SpellingChecker {
    var language = "en"
    /// Each word it does not know, with its suggestions.
    var typos: [String: [String]]
    private(set) var checked: [String] = []
    private(set) var suggested: [String] = []
    /// How long one check takes.
    var delay: TimeInterval = 0

    init(_ typos: [String: [String]] = [:]) { self.typos = typos }

    func knows(_ word: String, language: String) -> Bool {
        checked.append(word)
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        return typos[word] == nil
    }

    func suggestions(for word: String, language: String) -> [String] {
        suggested.append(word)
        return typos[word] ?? []
    }

    func learn(_ word: String) { typos[word] = nil }

    func unlearn(_ word: String) { typos[word] = [] }
}

@MainActor
final class CaptureSpellingStoreTests: XCTestCase {
    static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    private var now = Date(timeIntervalSince1970: 1_800_000_000)
    /// What the fake bob lists. A test may write another list or remove it.
    private nonisolated let list = FileManager.default.temporaryDirectory
        .appendingPathComponent("spelling-\(UUID().uuidString).json")

    override func setUpWithError() throws {
        try write(["forcast", "vimium"])
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: list)
    }

    private nonisolated func write(_ words: [String]) throws {
        let json: [String: Any] = ["ok": true, "schema_version": 1, "words": words]
        try JSONSerialization.data(withJSONObject: json).write(to: list, options: .atomic)
    }

    private func client(_ environment: [String: String] = [:]) -> BobProcessClient {
        BobProcessClient(
            executablePath: Self.fixtures.appendingPathComponent("fake-bob").path,
            environment: [
                "HOME": "/tmp", "PATH": "/usr/bin:/bin", "FAKE_BOB_LEXICON_FIXTURE": list.path,
            ].merging(environment) { $1 })
    }

    private func store(
        _ checker: FakeSpellingChecker, client: BobProcessClient? = nil
    ) -> CaptureSpellingStore {
        CaptureSpellingStore(
            checker: checker, processClient: client ?? self.client(),
            now: { [unowned self] in now })
    }

    private func startedStore(_ checker: FakeSpellingChecker) async throws -> CaptureSpellingStore {
        let store = store(checker)
        store.start()
        try await waitUntil("the list") { store.vaultWords != nil }
        return store
    }

    private func waitUntil(
        _ what: String, line: UInt = #line, _ isTrue: () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !isTrue() {
            guard Date() < deadline else {
                XCTFail("timed out: \(what)", line: line)
                throw CancellationError()
            }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    private func words(_ draft: String) -> [CaptureSpellingWord] {
        var start = 0
        let ranges = draft.split(separator: " ", omittingEmptySubsequences: false).map { word in
            defer { start += word.utf8.count + 1 }
            return start..<(start + word.utf8.count)
        }
        return validatedSpellingWords(in: draft, spelling: CaptureSpelling(words: ranges))
    }

    private func typos(_ store: CaptureSpellingStore, _ draft: String) -> [String] {
        store.typos(in: words(draft)).map(\.text)
    }

    // MARK: - Words

    func testANewWordIsCheckedOnceAndRememberedByItsText() async throws {
        let checker = FakeSpellingChecker(["teh": ["the"]])
        let store = try await startedStore(checker)
        var changes = 0
        store.onChange = { changes += 1 }
        XCTAssertEqual(typos(store, "Ask teh teh"), [], "nothing is known yet")
        try await waitUntil("the check") { changes == 1 }
        XCTAssertEqual(typos(store, "Ask teh teh"), ["teh", "teh"])
        XCTAssertEqual(typos(store, "teh"), ["teh"], "wherever it moves")
        XCTAssertEqual(checker.checked.filter { $0 != "spelling" }, ["Ask", "teh"])
        XCTAssertEqual(changes, 1)
    }

    func testGoodWordsAskForNoRepaint() async throws {
        let checker = FakeSpellingChecker()
        let store = try await startedStore(checker)
        store.onChange = { XCTFail("nothing to repaint") }
        XCTAssertEqual(typos(store, "Ask the dentist"), [])
        try await waitUntil("the check") { checker.checked.contains("dentist") }
        try await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertEqual(typos(store, "Ask the dentist"), [])
    }

    func testVaultWordsAreFineUnlessTheyLookLikeASlip() async throws {
        let checker = FakeSpellingChecker([
            "Vimium": ["Helium"], "forcast": ["forecast"], "abuot": ["about"],
        ])
        let store = try await startedStore(checker)
        var changed = false
        store.onChange = { changed = true }
        _ = typos(store, "Vimium forcast abuot")
        try await waitUntil("the check") { changed }
        XCTAssertEqual(typos(store, "Vimium forcast abuot"), ["forcast", "abuot"])
        XCTAssertEqual(checker.suggested, ["Vimium", "forcast"], "only the vault's own words")
    }

    func testALongPasteIsCheckedInSlices() async throws {
        let checker = FakeSpellingChecker(["w59": []])
        let store = try await startedStore(checker)
        // The first check of all runs beside the list, so let it pass.
        try await waitUntil("the warm-up") { checker.checked == ["spelling"] }
        checker.delay = 0.002
        var changed = false
        store.onChange = { changed = true }
        _ = typos(store, (0..<60).map { "w\($0)" }.joined(separator: " "))
        XCTAssertEqual(checker.checked.count, 1, "the paste itself checks nothing")
        var most = 0
        var last = checker.checked.count
        while !changed {
            await Task.yield()
            most = max(most, checker.checked.count - last)
            last = checker.checked.count
        }
        XCTAssertEqual(checker.checked.count, 61)
        XCTAssertLessThanOrEqual(most, 3, "5 ms holds three 2 ms checks")
    }

    func testLearningClearsEveryFormOfAWordAndUnlearningMarksItAgain() async throws {
        let checker = FakeSpellingChecker(["snipstop": [], "Snipstop": [], "teh": ["the"]])
        let store = try await startedStore(checker)
        var answers = 0
        store.onAnswers = { answers += 1 }
        let draft = "Snipstop teh snipstop"
        _ = typos(store, draft)
        try await waitUntil("the checks") { answers == 1 }
        XCTAssertEqual(typos(store, draft), ["Snipstop", "teh", "snipstop"])

        store.learn("snipstop")
        checker.typos["Snipstop"] = nil
        XCTAssertEqual(typos(store, draft), ["teh"], "at once, and other marks stay")
        try await waitUntil("the other form") { answers == 2 }
        XCTAssertEqual(typos(store, draft), ["teh"])

        store.unlearn("snipstop")
        XCTAssertEqual(typos(store, draft), ["teh", "snipstop"])
        XCTAssertEqual(checker.typos["snipstop"], [])
    }

    func testAWordLearnedElsewhereClearsWhenThePanelOpens() async throws {
        let checker = FakeSpellingChecker(["snipstop": []])
        let store = try await startedStore(checker)
        var changes = 0
        store.onChange = { changes += 1 }
        _ = typos(store, "Ask snipstop")
        try await waitUntil("the check") { changes == 1 }
        checker.learn("snipstop")
        XCTAssertEqual(typos(store, "Ask snipstop"), ["snipstop"])
        store.panelDidShow()
        XCTAssertEqual(typos(store, "Ask snipstop"), [])
        try await waitUntil("the new check") {
            checker.checked.filter { $0 == "snipstop" }.count == 2
        }
        XCTAssertEqual(typos(store, "Ask snipstop"), [])
        XCTAssertEqual(checker.checked.filter { $0 == "Ask" }.count, 1, "good words are kept")
    }

    func testAnotherLanguageAsksAgain() async throws {
        let checker = FakeSpellingChecker(["teh": []])
        let store = try await startedStore(checker)
        var changes = 0
        store.onChange = { changes += 1 }
        _ = typos(store, "teh")
        try await waitUntil("the check") { changes == 1 }
        checker.language = "de"
        XCTAssertEqual(typos(store, "teh"), [])
        try await waitUntil("the other check") { changes == 2 }
    }

    // MARK: - The vault's words

    func testWithoutAListThereAreNoTyposAndNoChecks() async throws {
        for environment in [
            ["FAKE_BOB_LEXICON_UNSUPPORTED": "1"], ["FAKE_BOB_LEXICON_FIXTURE": "/nonexistent"],
        ] {
            let checker = FakeSpellingChecker(["teh": []])
            let store = store(checker, client: client(environment))
            store.onChange = { XCTFail("nothing changed") }
            store.start()
            try await waitUntil("the warm-up") { !checker.checked.isEmpty }
            try await Task.sleep(nanoseconds: 300_000_000)
            XCTAssertNil(store.vaultWords)
            XCTAssertEqual(typos(store, "teh"), [])
            try await Task.sleep(nanoseconds: 30_000_000)
            XCTAssertEqual(checker.checked, ["spelling"])
        }
    }

    func testTheListIsReadAgainAfterADay() async throws {
        let store = try await startedStore(FakeSpellingChecker())
        try write(["later"])
        now += 23 * 60 * 60
        store.panelDidShow()
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(store.vaultWords, ["forcast", "vimium"])
        now += 2 * 60 * 60
        store.panelDidShow()
        try await waitUntil("the new list") { store.vaultWords == ["later"] }
    }

    func testAFailedRefreshKeepsTheListAndTriesAgainSoon() async throws {
        let store = try await startedStore(FakeSpellingChecker())
        try FileManager.default.removeItem(at: list)
        now += 25 * 60 * 60
        store.panelDidShow()
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(store.vaultWords, ["forcast", "vimium"])
        try write(["later"])
        now += 6 * 60
        store.panelDidShow()
        try await waitUntil("the new list") { store.vaultWords == ["later"] }
    }

    func testANewBobOrVaultIsAskedAtOnceAndAnOldBobEndsTheMarks() async throws {
        let store = try await startedStore(FakeSpellingChecker())
        var changes = 0
        store.onChange = { changes += 1 }
        try write(["other"])
        store.processClient = client()
        XCTAssertEqual(store.vaultWords, ["forcast", "vimium"], "kept until the new list lands")
        try await waitUntil("the new list") { store.vaultWords == ["other"] }
        store.processClient = client(["FAKE_BOB_LEXICON_UNSUPPORTED": "1"])
        try await waitUntil("no list") { store.vaultWords == nil }
        XCTAssertEqual(changes, 2)
    }
}
