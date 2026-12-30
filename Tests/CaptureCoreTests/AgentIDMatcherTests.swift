import XCTest

@testable import CaptureCore

/// The agent ID rules against bob's own vectors, copied byte for byte from
/// bob-cli's `tests/fixtures/task_agent_ids/vectors.json`.
final class AgentIDMatcherTests: XCTestCase {
    private struct Vectors: Decodable {
        struct Rank: Decodable {
            let id: String
            let term: String
            let score: Int?
        }
        struct Order: Decodable {
            struct Row: Decodable {
                let key: String
                let title: String
                let locator: String
                let agentIDs: [String]

                enum CodingKeys: String, CodingKey {
                    case key, title, locator
                    case agentIDs = "agent_ids"
                }
            }
            let name: String
            let query: String
            let rows: [Row]
            let expected: [String]
        }
        let ranks: [Rank]
        let orders: [Order]
    }

    private func vectors() throws -> Vectors {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/task-agent-ids-vectors.json")
        return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }

    func testEveryRankMatchesBob() throws {
        let ranks = try vectors().ranks
        XCTAssertGreaterThan(ranks.count, 50)
        for rank in ranks {
            let match = AgentIDMatcher.match(term: rank.term, id: rank.id)
            XCTAssertEqual(match?.score, rank.score, "\(rank.term) in \(rank.id)")
        }
    }

    func testTheMatchedPartIsHighlighted() {
        func range(_ term: String) -> Range<Int>? {
            AgentIDMatcher.match(term: term, id: "sase-281")?.range
        }
        XCTAssertEqual(range("SASE-281"), 0..<8)
        XCTAssertEqual(range("sase-281.1.3"), 0..<8)
        XCTAssertEqual(range("sase-28"), 0..<7)
        XCTAssertEqual(range("281"), 5..<8)
        XCTAssertEqual(range("28"), 5..<7)
        XCTAssertEqual(range("sas"), 0..<3)
        XCTAssertNil(range("s281"))
    }

    func testEveryOrderMatchesBob() throws {
        // Without `agent_ids`, this app keeps the link's words searchable for
        // an older Bob. Bob itself never answers that way.
        let olderBob = "the ID in the title's agent link counts only as an ID"
        let orders = try vectors().orders
        XCTAssertTrue(orders.contains { $0.name == olderBob })
        for order in orders where order.name != olderBob {
            let rows = order.rows.map { row in
                [
                    "replacement": "", "text": row.title, "locator": row.locator,
                    "note_path": "note.md", "ref": row.key, "agent_ids": row.agentIDs,
                ] as [String: Any]
            }
            let candidates = try JSONDecoder().decode(
                [CaptureCompletionCandidate].self,
                from: JSONSerialization.data(withJSONObject: rows))
            let presentation = WikilinkTaskPickerIndex(candidates: candidates)
                .presentation(filter: order.query)
            XCTAssertEqual(
                presentation.orderedRowIDs, order.expected.map { "note.md|\($0)" }, order.name)
        }
    }

    func testOnlyATaskTitleIsSearchedPastTheOrdinaryLimit() {
        XCTAssertEqual(FuzzyMatcher.maxFieldLength, 256)
        XCTAssertEqual(FuzzyMatcher.maxTaskTitleLength, 2_048)
        func text(_ offset: Int) -> String {
            String(repeating: "a", count: offset) + "zq"
        }
        func matches(_ field: FuzzyField) -> Bool {
            FuzzyMatcher.matchPreFolded(token: "zq", in: field) != nil
        }
        XCTAssertTrue(matches(FuzzyField(text(254))))
        XCTAssertFalse(matches(FuzzyField(text(255))))
        XCTAssertTrue(matches(TaskPickerTitle(text: text(2_046), agentIDs: []).field))
        XCTAssertFalse(matches(TaskPickerTitle(text: text(2_047), agentIDs: []).field))
    }

    func testFoldingKeepsItsRulesForEveryKindOfCharacter() {
        XCTAssertEqual(FuzzyMatcher.folded("AZaz09 [`~"), "azaz09 [`~")
        XCTAssertEqual(FuzzyMatcher.folded("ÉＡø"), FuzzyMatcher.folded("éaØ"))
        for byte in UInt8(0x20)...0x7E {
            let character = Character(UnicodeScalar(byte))
            XCTAssertEqual(
                String(FuzzyMatcher.foldedCharacter(character)), String(character).lowercased())
        }
    }

    func testOnlyLinksToTheTasksAgentsLeaveTheTitle() {
        func split(_ text: String, _ ids: [String] = ["sase-281", "k3"]) -> [String?] {
            let split = AgentLinkSplit(text, agentIDs: ids)
            return [split.title, split.label]
        }
        let link = "[[agents/2026/k3|🤖 sase-281]]"
        XCTAssertEqual(split("Cap the queue \(link)"), ["Cap the queue", "🤖 sase-281"])
        XCTAssertEqual(split("Cap \(link) the queue"), ["Cap the queue", "🤖 sase-281"])
        // An alias alone names the agent, and so does the file alone.
        XCTAssertEqual(split("Cap [[agents/x|🤖 K3]]"), ["Cap", "🤖 K3"])
        XCTAssertEqual(split("Cap [[agents/2026/k3.md]]"), ["Cap", "agents/2026/k3.md"])
        for kept in [
            "Cap [[sase#^cap|sase-281]]", "Cap [[agents/2026/m9|🤖 m9]]", "Cap `\(link)`",
            "Cap !\(link)", "Cap [[agents/2026/k3", link,
        ] {
            XCTAssertEqual(split(kept), [kept, nil])
        }
        XCTAssertEqual(split("Cap \(link)", []), ["Cap \(link)", nil])
    }

    func testAMalformedListCostsOnlyTheList() throws {
        func ids<Row: Decodable>(_ type: Row.Type, _ json: String, _ key: KeyPath<Row, [String]>)
            throws
        {
            for (list, expected) in [
                (#""sase-281""#, []), (#"{"a":1}"#, []), ("[1]", []), ("null", []),
                (#"["sase-281","k3"]"#, ["sase-281", "k3"]),
            ] {
                let row = try JSONDecoder().decode(
                    type, from: Data("{\(json),\"agent_ids\":\(list)}".utf8))
                XCTAssertEqual(row[keyPath: key], expected, "\(type) \(list)")
            }
            let older = try JSONDecoder().decode(type, from: Data("{\(json)}".utf8))
            XCTAssertEqual(older[keyPath: key], [], "\(type)")
        }
        let note = #""note_path":"sase.md","line":3,"text":"Cap""#
        try ids(CaptureCompletionCandidate.self, #""replacement":"cap""#, \.agentIDs)
        try ids(
            CaptureGotoRow.self,
            #""block_id":"cap","target":"/v/sase.md","ref":"3:a","target_kind":"task",\#(note)"#,
            \.agentIDs)
        try ids(
            CaptureMoveChoiceRow.self, #""key":"sase.md#^cap","choices":[],\#(note)"#, \.agentIDs)
        try ids(TaskCompleteUnblocked.self, note, \.agentIDs)
        try ids(TaskCompleteStillBlocked.self, #""remaining":1,\#(note)"#, \.agentIDs)
    }
}
