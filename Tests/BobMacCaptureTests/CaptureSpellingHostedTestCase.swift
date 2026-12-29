import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// A live draft whose words come from `spelling-*.json`, which a real bob wrote.
@MainActor
class CaptureSpellingHostedTestCase: XCTestCase {
    let checker = FakeSpellingChecker(["teh": ["the"], "abuot": ["about"]])

    func dot(_ word: String) -> DrawnUnderline {
        DrawnUnderline(text: word, pattern: [.single, .patternDot], color: .systemRed)
    }

    func parse(
        _ name: String, edit: (inout [String: Any]) -> Void = { _ in }
    ) throws -> CaptureParseResponse {
        let url = CaptureSpellingStoreTests.fixtures
            .appendingPathComponent("spelling-\(name)-parse.json")
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        edit(&json)
        return try JSONDecoder().decode(
            CaptureParseResponse.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// The debounce outlasts the test, so only the test's own parses land.
    func quietModel(environment: [String: String] = [:]) async throws -> CapturePanelModel {
        let client = BobProcessClient(
            executablePath: CaptureSpellingStoreTests.fixtures
                .appendingPathComponent("fake-bob").path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"].merging(environment) { $1 })
        let store = CaptureSpellingStore(checker: checker)
        let model = CapturePanelModel(
            processClient: client, debounceNanoseconds: 60_000_000_000, spellingStore: store)
        store.start()
        if environment.isEmpty { try await waitUntil("the list") { store.vaultWords != nil } }
        return model
    }

    /// `isTrue` escapes because Swift 6.3.3 rejects a non-escaping one here.
    func waitUntil(
        _ what: String, line: UInt = #line, _ isTrue: @escaping () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !isTrue() {
            guard Date() < deadline else {
                XCTFail("timed out: \(what)", line: line)
                throw CancellationError()
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    func type(
        _ draft: String, into live: LiveCapturePanel, _ model: CapturePanelModel
    ) async throws {
        let all = NSRange(location: 0, length: (live.editor.string as NSString).length)
        live.editor.insertText(draft, replacementRange: all)
        try await waitUntil("the draft") { model.plainDraft == draft }
    }

    /// Applies `parse` until its typos are drawn. A caret report that SwiftUI
    /// sends late retires a parse, and here no other one follows.
    func draw(
        _ parse: CaptureParseResponse, typos: DrawnUnderline..., in live: LiveCapturePanel,
        _ model: CapturePanelModel, line: UInt = #line
    ) async throws {
        try await waitUntil("the dots", line: line) {
            if DrawnUnderline.all(in: live.editor).filter({ $0.color == .systemRed }) == typos {
                return true
            }
            model.applyParseForTests(parse, draft: parse.input)
            return false
        }
    }

    func marked(_ model: CapturePanelModel) -> [String] {
        CaptureEditorUnderline.misspelling.marked(in: model.attributedDraft)
    }
}
