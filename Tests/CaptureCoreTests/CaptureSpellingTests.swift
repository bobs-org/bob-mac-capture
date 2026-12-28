import Foundation
import XCTest

@testable import CaptureCore

/// The `spelling-*.json` fixtures come from a real bob.
final class CaptureSpellingTests: XCTestCase {
    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    private func parse(
        _ name: String, edit: (inout [String: Any]) -> Void = { _ in }
    ) throws -> CaptureParseResponse {
        let data = try Data(
            contentsOf: Self.fixtures.appendingPathComponent("spelling-\(name)-parse.json"))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        edit(&json)
        return try JSONDecoder().decode(
            CaptureParseResponse.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func words(_ parse: CaptureParseResponse) throws -> [String] {
        validatedSpellingWords(in: parse.input, spelling: try XCTUnwrap(parse.spelling))
            .map(\.text)
    }

    // MARK: - Bob's words

    func testBobsWordsAreReadFromTheDraft() throws {
        XCTAssertEqual(
            try words(parse("sample")), ["Ask", "teh", "dentist", "abuot", "the", "crown"])
        XCTAssertEqual(
            try words(parse("syntax")), ["Read", "teh", "page"],
            "no URL, code, route, ID, or recipe")
    }

    func testNoWordsIsNotTheSameAsAnOlderBob() throws {
        let empty = try parse("sample") { $0["spelling"] = ["words": [Any]()] }
        XCTAssertEqual(empty.spelling, CaptureSpelling(words: []))
        XCTAssertNil(try parse("sample") { $0["spelling"] = nil }.spelling)
    }

    func testAMalformedListCostsOnlyTheMarks() throws {
        let malformed: [[String: Any]] = [
            ["words": [[4]]], ["words": [[7, 4]]], ["words": [[-1, 2]]], ["words": 3], [:],
        ]
        for bad in malformed {
            let parse = try parse("sample") { $0["spelling"] = bad }
            XCTAssertNil(parse.spelling, "\(bad)")
            XCTAssertEqual(parse.mode, "bullet")
        }
    }

    func testTheListSurvivesARoundTrip() throws {
        let spelling = CaptureSpelling(words: [0..<3, 4..<7])
        XCTAssertEqual(
            try JSONDecoder().decode(
                CaptureSpelling.self, from: JSONEncoder().encode(spelling)), spelling)
    }

    func testABadRangeDropsOnlyItsOwnWord() {
        let draft = "caf\u{E9} teh 🚀 abuot"
        let placed = validatedSpellingWords(
            in: draft,
            spelling: CaptureSpelling(words: [0..<5, 4..<8, 6..<9, 11..<13, 15..<20, 18..<99]))
        XCTAssertEqual(placed.map(\.text), ["caf\u{E9}", "teh", "abuot"])
        XCTAssertEqual(placed.map(\.bytes), [0..<5, 6..<9, 15..<20])
    }

    func testBothEdgesOfAWordHoldTheCaret() throws {
        let teh = try XCTUnwrap(
            validatedSpellingWords(in: "Ask teh", spelling: CaptureSpelling(words: [4..<7])).first)
        XCTAssertEqual((3...8).filter { teh.holdsCaret($0) }, [4, 5, 6, 7])
        XCTAssertFalse(teh.holdsCaret(nil))
    }

    // MARK: - Verdicts

    private func verdict(
        _ word: String, isKnown: Bool? = nil, firstSuggestion: String?? = .none,
        vaultWords: Set<String> = []
    ) -> CaptureSpellingMemory.Verdict {
        var memory = CaptureSpellingMemory()
        if let isKnown { memory.remember(isKnown: isKnown, word: word, language: "en") }
        if let firstSuggestion {
            memory.remember(firstSuggestion: firstSuggestion, word: word, language: "en")
        }
        return memory.verdict(on: word, language: "en", vaultWords: vaultWords)
    }

    func testAWordIsAskedAboutOnceAndOnlyWhatIsNeeded() {
        XCTAssertEqual(verdict("teh"), .ask(.isKnown))
        XCTAssertEqual(verdict("the", isKnown: true), .fine)
        XCTAssertEqual(verdict("teh", isKnown: false), .typo)
        XCTAssertEqual(verdict("Vim", isKnown: false, vaultWords: ["vim"]), .fine)
        XCTAssertEqual(
            verdict("Forcast", isKnown: false, vaultWords: ["forcast"]), .ask(.firstSuggestion))
        XCTAssertEqual(
            verdict(
                "Forcast", isKnown: false, firstSuggestion: "Forecast", vaultWords: ["forcast"]),
            .typo)
        XCTAssertEqual(
            verdict("vimium", isKnown: false, firstSuggestion: "helium", vaultWords: ["vimium"]),
            .fine)
        XCTAssertEqual(
            verdict("vimium", isKnown: false, firstSuggestion: .some(nil), vaultWords: ["vimium"]),
            .fine)
    }

    func testAnswersBelongToOneLanguageAndUnknownWordsAreForgotten() {
        var memory = CaptureSpellingMemory()
        memory.remember(isKnown: true, word: "the", language: "en")
        memory.remember(isKnown: false, word: "teh", language: "en")
        XCTAssertEqual(
            memory.verdict(on: "the", language: "de", vaultWords: []), .ask(.isKnown))
        memory.forgetUnknownWords()
        XCTAssertEqual(memory.verdict(on: "the", language: "en", vaultWords: []), .fine)
        XCTAssertEqual(
            memory.verdict(on: "teh", language: "en", vaultWords: []), .ask(.isKnown))
    }

    func testTheGuardMarksOnlyNearMissesOfLongerWords() {
        for (word, suggestion, isTypo) in [
            ("forcast", "forecast", true),
            ("seperate", "separate", true),
            ("tommorrow", "tomorrow", true),
            ("freind", "friend", true),
            ("Forcast", "forecast", true),
            ("abuot", "about", false),
            ("refererence", "reference", false),
            ("pubfeat", "defeat", false),
            ("sharded", "charded", false),
            ("webhook", "webhook", false),
        ] {
            XCTAssertEqual(
                CaptureSpellingGuard.isCloseTypo(word, of: suggestion), isTypo,
                "\(word) \(suggestion)")
        }
    }

    // MARK: - Hint

    func testTheHintCountsAndIsSilentWithoutMarks() {
        XCTAssertNil(CaptureSpellingHint.text(count: 0))
        XCTAssertNil(CaptureSpellingHint.spoken(count: 0))
        XCTAssertEqual(CaptureSpellingHint.text(count: 1), "1 possible typo · ⌘; to fix")
        XCTAssertEqual(CaptureSpellingHint.text(count: 2), "2 possible typos · ⌘; to fix")
        XCTAssertEqual(
            CaptureSpellingHint.spoken(count: 2), "2 possible typos, Command-semicolon to fix")
    }

    // MARK: - The vault's words

    private func client(_ environment: [String: String] = [:]) -> BobProcessClient {
        BobProcessClient(
            executablePath: Self.fixtures.appendingPathComponent("fake-bob").path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"].merging(environment) { $1 })
    }

    func testTheVaultsWordsAreRead() async throws {
        let record = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: record) }
        let response = try await client(["FAKE_BOB_RECORD_PATH": record.path]).captureLexicon()
        XCTAssertTrue(response.ok)
        XCTAssertEqual(response.words, ["forcast", "vimium"])
        XCTAssertTrue(
            try String(contentsOf: record, encoding: .utf8)
                .contains("argv=capture-lexicon --format json"))
    }

    func testAnOlderBobHasNoVaultWords() async {
        do {
            _ = try await client(["FAKE_BOB_LEXICON_UNSUPPORTED": "1"]).captureLexicon()
            XCTFail("expected an error")
        } catch BobClientError.unsupportedCommand(let command) {
            XCTAssertEqual(command, "capture-lexicon")
        } catch {
            XCTFail("unexpected \(error)")
        }
    }
}
