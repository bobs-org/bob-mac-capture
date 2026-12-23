import Foundation

typealias SaseLspObject = [String: Any]

public enum SaseLspError: Error, Equatable {
    case invalidFrame
    case invalidResponse
    case server(Int, String)
    case timedOut(String)
    case disconnected
    case restartLimit
    case staleDocument
    /// A newer document version or completion replaced this completion.
    case superseded
}

/// LSP positions are zero-based UTF-16 code units in the dedented payload.
public struct SaseLspPosition: Equatable, Sendable {
    public let line: Int
    public let character: Int

    public init(line: Int, character: Int) {
        self.line = line
        self.character = character
    }

    init?(_ object: SaseLspObject?) {
        guard let line = object?["line"] as? Int, let character = object?["character"] as? Int,
            line >= 0, character >= 0
        else { return nil }
        self.init(line: line, character: character)
    }

    var json: SaseLspObject { ["line": line, "character": character] }
}

public struct SaseLspRange: Equatable, Sendable {
    public let start: SaseLspPosition
    public let end: SaseLspPosition

    public init(start: SaseLspPosition, end: SaseLspPosition) {
        self.start = start
        self.end = end
    }

    init?(_ object: SaseLspObject?) {
        guard let start = SaseLspPosition(object?["start"] as? SaseLspObject),
            let end = SaseLspPosition(object?["end"] as? SaseLspObject),
            (start.line, start.character) <= (end.line, end.character)
        else { return nil }
        self.init(start: start, end: end)
    }
}

public struct SaseLspCapabilities: Equatable, Sendable {
    public let serverVersion: String?
    public let tokenTypes: [String]
    public let tokenModifiers: [String]
    public let triggerCharacters: [String]
    public let resolveProvider: Bool
    public let projectTagPalette: [String]

    init(_ result: Any) throws {
        let root = result as? SaseLspObject
        guard let capabilities = root?["capabilities"] as? SaseLspObject,
            let provider = capabilities["semanticTokensProvider"] as? SaseLspObject,
            let legend = provider["legend"] as? SaseLspObject,
            let types = legend["tokenTypes"] as? [String],
            let modifiers = legend["tokenModifiers"] as? [String]
        else { throw SaseLspError.invalidResponse }

        serverVersion = (root?["serverInfo"] as? SaseLspObject)?["version"] as? String
        tokenTypes = types
        tokenModifiers = modifiers
        let completion = capabilities["completionProvider"] as? SaseLspObject
        triggerCharacters = completion?["triggerCharacters"] as? [String] ?? []
        resolveProvider = completion?["resolveProvider"] as? Bool ?? false
        let experimental = capabilities["experimental"] as? SaseLspObject
        let sase = experimental?["sase"] as? SaseLspObject
        projectTagPalette = sase?["projectTagPalette"] as? [String] ?? []
    }

    func tokens(from result: Any) throws -> [SaseLspToken] {
        if result is NSNull { return [] }
        guard let data = (result as? SaseLspObject)?["data"] as? [Int],
            data.count.isMultiple(of: 5),
            data.allSatisfy({ (0...0x7FFF_FFFF).contains($0) })
        else { throw SaseLspError.invalidResponse }

        var line = 0
        var column = 0
        var tokens: [SaseLspToken] = []
        for i in stride(from: 0, to: data.count, by: 5) {
            line += data[i]
            column = (data[i] == 0 ? column : 0) + data[i + 1]
            let length = data[i + 2]
            let type = data[i + 3]
            let bits = data[i + 4]
            guard length > 0, tokenTypes.indices.contains(type) else {
                throw SaseLspError.invalidResponse
            }
            let modifiers = tokenModifiers.enumerated().compactMap { index, name in
                bits & (1 << index) == 0 ? nil : name
            }
            let range = SaseLspRange(
                start: .init(line: line, character: column),
                end: .init(line: line, character: column + length))
            tokens.append(.init(range: range, type: tokenTypes[type], modifiers: modifiers))
        }
        return tokens
    }
}

public struct SaseLspToken: Equatable, Sendable {
    public let range: SaseLspRange
    public let type: String
    public let modifiers: [String]

    public var accentIndex: Int? {
        guard let accent = modifiers.first(where: { $0.hasPrefix("accent") }) else { return nil }
        return Int(accent.dropFirst("accent".count))
    }
}

private func markupText(_ value: Any?) -> String? {
    if let text = value as? String { return text }
    return (value as? SaseLspObject)?["value"] as? String
}

public struct SaseLspHover: Equatable, Sendable {
    public let contents: String
    public let range: SaseLspRange?

    init?(_ result: Any) {
        guard let hover = result as? SaseLspObject, let value = hover["contents"] else {
            return nil
        }
        let parts = (value as? [Any] ?? [value]).compactMap(markupText)
        guard !parts.isEmpty else { return nil }
        contents = parts.joined(separator: "\n\n")
        range = SaseLspRange(hover["range"] as? SaseLspObject)
    }
}

public struct SaseLspDiagnostic: Equatable, Sendable {
    public let range: SaseLspRange
    public let message: String
    public let severity: Int?
    public let code: String?

    init?(_ object: SaseLspObject) {
        guard let range = SaseLspRange(object["range"] as? SaseLspObject),
            let message = object["message"] as? String
        else { return nil }
        self.range = range
        self.message = message
        severity = object["severity"] as? Int
        code = object["code"] as? String ?? (object["code"] as? Int).map(String.init)
    }
}

public struct SaseLspTextEdit: Equatable, Sendable {
    public let range: SaseLspRange
    public let newText: String

    init?(_ object: SaseLspObject?) {
        // An annotated edit asks for a confirmation Capture cannot show.
        guard object?["annotationId"] == nil,
            let range = SaseLspRange((object?["range"] ?? object?["replace"]) as? SaseLspObject),
            let text = object?["newText"] as? String
        else { return nil }
        self.range = range
        newText = text
    }
}

/// Preserve the server's opaque arguments and completion data for execute/resolve.
/// Both wire objects are immutable JSONSerialization output.
public struct SaseLspCommand: @unchecked Sendable {
    public let title: String
    public let command: String
    let arguments: [Any]

    init?(_ object: SaseLspObject?) {
        guard let command = object?["command"] as? String else { return nil }
        title = object?["title"] as? String ?? ""
        self.command = command
        arguments = object?["arguments"] as? [Any] ?? []
    }
}

public struct SaseLspCompletionItem: @unchecked Sendable {
    public let label: String
    public let kind: Int?
    public let detail: String?
    public let documentation: String?
    /// The server's own word for the row, such as `model` or `project`.
    public let labelDescription: String?
    public let textEdit: SaseLspTextEdit?
    public let additionalTextEdits: [SaseLspTextEdit]
    public let insertText: String?
    public let insertTextFormat: Int
    public let filterText: String?
    public let sortText: String?
    public let preselect: Bool
    public let command: SaseLspCommand?
    let original: SaseLspObject

    init?(_ object: SaseLspObject) {
        guard let label = object["label"] as? String else { return nil }
        self.label = label
        kind = object["kind"] as? Int
        detail = object["detail"] as? String
        documentation = markupText(object["documentation"])
        textEdit = SaseLspTextEdit(object["textEdit"] as? SaseLspObject)
        if object["textEdit"] is SaseLspObject && textEdit == nil { return nil }
        // Applying some of a row's edits would corrupt the recipe, so a row
        // with one unreadable edit is no row at all.
        let extras = object["additionalTextEdits"].flatMap { $0 is NSNull ? nil : $0 } ?? []
        guard let extras = extras as? [Any] else { return nil }
        additionalTextEdits = extras.compactMap { SaseLspTextEdit($0 as? SaseLspObject) }
        guard additionalTextEdits.count == extras.count else { return nil }
        labelDescription = (object["labelDetails"] as? SaseLspObject)?["description"] as? String
        insertText = object["insertText"] as? String
        insertTextFormat = object["insertTextFormat"] as? Int ?? 1
        filterText = object["filterText"] as? String
        sortText = object["sortText"] as? String
        preselect = object["preselect"] as? Bool ?? false
        command = SaseLspCommand(object["command"] as? SaseLspObject)
        original = object
    }

    /// The text or snippet the row inserts.
    var insertionTemplate: String { textEdit?.newText ?? insertText ?? label }

    static func decode(_ result: Any) throws -> [Self] {
        if result is NSNull { return [] }
        let list = (result as? SaseLspObject)?["items"] ?? result
        guard let items = list as? [SaseLspObject] else { throw SaseLspError.invalidResponse }
        return items.compactMap(Self.init)
    }
}
