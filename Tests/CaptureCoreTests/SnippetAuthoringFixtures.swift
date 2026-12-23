import Foundation

@testable import CaptureCore

/// Real snipstop replies, recorded by `Scripts/generate-snippet-authoring-fixtures.sh`.
enum SnippetAuthoringFixtures {
    static func data(_ name: String) throws -> Data {
        try Data(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures/snippet-authoring/\(name).json"))
    }

    static func decode<Reply: Decodable>(_ name: String, as type: Reply.Type) throws -> Reply {
        try JSONDecoder().decode(type, from: data(name))
    }

    static func reply(_ name: String) throws -> SnipstopSaveReply {
        try decode(name, as: SnipstopSaveReply.self)
    }

    static func publish(_ name: String) throws -> SnipstopPublishReply {
        try decode(name, as: SnipstopPublishReply.self)
    }

    static func snapshot(_ name: String, profile: String) throws -> SnipstopCatalogSnapshot {
        try decode(name, as: SnipstopExportDocument.self)
            .validatedSnapshot(expectedProfile: profile)
    }

    /// The catalogs before `save-add`, or right after it.
    static func catalog(afterAdd: Bool = false) throws -> CaptureSnippetCardCatalog {
        let moment = afterAdd ? "after-add" : "before-add"
        return CaptureSnippetCardCatalog(
            capture: try snapshot("export-capture-\(moment)", profile: "capture"),
            sase: try snapshot("export-sase-\(moment)", profile: "sase"))
    }
}
