import Foundation
import XCTest

@testable import CaptureCore

final class SaseLspTests: XCTestCase {
    func testResolverUsesOnlyGUIPathsAndHonorsAnExplicitOverride() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let resolver = SaseExecutableResolver(homeDirectory: home)
        XCTAssertEqual(
            resolver.candidates,
            [
                "\(home.path)/.local/bin/sase", "\(home.path)/.cargo/bin/sase",
                "/opt/homebrew/bin/sase", "/usr/local/bin/sase",
            ])
        for path in resolver.candidates.prefix(2) {
            let url = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
        }
        XCTAssertEqual(try resolver.resolve(), resolver.candidates[0])
        XCTAssertEqual(
            try resolver.resolve(configuredOverride: resolver.candidates[1]), resolver.candidates[1]
        )
        for path in ["sase", home.path, home.path + "/absent"] {
            XCTAssertThrowsError(try resolver.resolve(configuredOverride: path))
        }
    }

    func testFramingSplitsUTF8CoalescesAndBoundsHeadersAndBodies() throws {
        var framer = SaseLspFramer()
        let bytes = Data("✨".utf8)
        let header = "content-length: 3\r\nContent-Type: application/json\r\n\r\n"
        XCTAssertTrue(try framer.append(Data(header.utf8.dropLast())).isEmpty)
        XCTAssertTrue(try framer.append(Data([10]) + bytes.prefix(1)).isEmpty)
        XCTAssertEqual(
            try framer.append(bytes.dropFirst() + Data(header.utf8) + bytes), [bytes, bytes])
        for bad in [
            "Content-Length: -1", "Content-Length: \(SaseLspFramer.maxBody + 1)",
            "Content-Length: 1\r\nContent-Length: 2", "X: 1", String(repeating: "x", count: 9_000),
        ] {
            var invalid = SaseLspFramer()
            XCTAssertThrowsError(try invalid.append(Data((bad + "\r\n\r\n").utf8)))
        }
        var unfinished = SaseLspFramer()
        XCTAssertThrowsError(try unfinished.append(Data(repeating: 65, count: 9_000)))
    }

    func testURIUsesAnEncodedLabelAndAlwaysMarksABobBlock() {
        XCTAssertEqual(
            SaseLspDocument.uri(item: 2, project: "demo +/&#é"),
            "sase-block://capture/2?project=demo%20%2B%2F%26%23%C3%A9&bob_block=1")
        XCTAssertEqual(
            SaseLspDocument.uri(item: 0, project: nil), "sase-block://capture/0?bob_block=1")
    }

    func testPlainAndSnippetEditsUseUTF16WithStructuralIndent() {
        let expansion = SaseLspSnippet.parse(
            #"🌟$2 \$1 \\ \}"# + "\n" + #"${1:hi\}🌟} $0!"#, structuralPrefix: "\t  ")
        XCTAssertEqual(expansion.text, "🌟 $1 \\ }\n\t  hi}🌟 !")
        XCTAssertEqual(
            expansion.stops,
            [
                .init(index: 1, location: 13, length: 5),
                .init(index: 2, location: 2, length: 0),
                .init(index: 0, location: 19, length: 0),
            ])
        XCTAssertEqual(expansion.exit, 19)
        let crlf = SaseLspSnippet.parse("demo\r\n$1\r\n$0", structuralPrefix: "\t")
        XCTAssertEqual(crlf.text, "demo\r\n\t\r\n\t")
        XCTAssertEqual(crlf.stops.map(\.location), [7, 10])
        XCTAssertEqual(
            SaseLspSnippet.reindent("$1\n\n$0\n", structuralPrefix: "\t"), "$1\n\t\n\t$0\n\t")
        XCTAssertEqual(
            SaseLspSnippet.parse(#"${1:a\$b} $3"#).text, "a$b ")
    }

    func testDecodeArrayPlainTextAndRejectBrokenTokenDeltas() throws {
        let items = try SaseLspCompletionItem.decode([
            ["label": "Demo", "documentation": "Help", "insertText": "demo"]
        ])
        XCTAssertEqual(items.first?.documentation, "Help")
        XCTAssertEqual(items.first?.insertText, "demo")
        XCTAssertEqual(items.first?.insertTextFormat, 1)
        XCTAssertTrue(try SaseLspCompletionItem.decode(NSNull()).isEmpty)
        let capabilities = try SaseLspCapabilities([
            "capabilities": [
                "semanticTokensProvider": [
                    "legend": ["tokenTypes": ["macro"], "tokenModifiers": ["unknown"]]
                ]
            ]
        ])
        for data in [[0], [0, 0, 1, 1, 0], [-1, 0, 1, 0, 1], [0, Int.max, 1, 0, 1]] {
            XCTAssertThrowsError(try capabilities.tokens(from: ["data": data]))
        }
        XCTAssertNil(SaseLspHover(NSNull()))
        XCTAssertEqual(SaseLspHover(["contents": ["value": "Demo"]])?.contents, "Demo")
    }
}
