import Foundation

/// The one sentence a New snippet card shows under its fields, and what Return does while
/// it is there.
public struct CaptureSnippetCardStatus: Sendable, Equatable {
    /// Drawn beside the words, so that no state is told by color alone.
    public enum Symbol: String, Sendable, Equatable {
        case prompt = "○"
        case working = "◌"
        case ready = "✓"
        case attention = "●"
    }

    public enum Segment: Sendable, Equatable {
        case text(String)
        /// A place Tab stops at, holding its default text if it has any.
        case field(index: Int, placeholder: String)
    }

    public enum ReturnKey: Sendable, Equatable {
        case blocked
        /// A save is running already.
        case consumed
        case moveToText
        case save
        case retry
    }

    public let symbol: Symbol
    public let segments: [Segment]
    public let returnKey: ReturnKey

    init(_ symbol: Symbol, _ segments: [Segment], _ returnKey: ReturnKey) {
        self.symbol = symbol
        self.segments = segments
        self.returnKey = returnKey
    }

    init(_ symbol: Symbol, _ sentence: String, _ returnKey: ReturnKey) {
        self.init(symbol, [.text(sentence)], returnKey)
    }

    /// The words alone.
    public var sentence: String {
        segments.map { segment in
            switch segment {
            case .text(let text): text
            case .field(let index, let placeholder):
                "‹\(placeholder.isEmpty ? String(index) : placeholder)›"
            }
        }.joined()
    }
}

/// One entry of the card's footer.
public struct CaptureSnippetCardKey: Sendable, Equatable {
    public let key: String
    public let label: String
}

/// Where a save will end up, for the card's footer.
public enum CaptureSnippetCardDestination: Sendable, Equatable {
    /// `snipstop publish --dry-run` has not answered.
    case unknown
    case publishes(to: String)
    /// Something else is waiting, or there is nowhere to publish to.
    case savesOnly

    /// Reads a dry run. `unpublished` are the snippets this session saved and will name again
    /// when it publishes.
    public init(dryRun reply: SnipstopPublishReply, unpublished: [String] = []) {
        guard case .report(let report) = reply, report.status != .held,
            let destination = report.destination,
            Set(report.triggers).isSubset(of: unpublished)
        else {
            self = .savesOnly
            return
        }
        self = .publishes(to: destination)
    }

    public var label: String? {
        switch self {
        case .unknown: nil
        case .publishes(let destination): "publishes to \(destination)"
        case .savesOnly: "will save, not publish"
        }
    }

    public var needsAttention: Bool { self == .savesOnly }
}

/// Wording and text rules for the card.
enum CaptureSnippetCardText {
    static let maximumBytes = 32 * 1024
    static let longBytes = 2 * 1024
    private static let quoteLimit = 48
    private static let previewLimit = 160

    static func isBlank(_ text: String) -> Bool {
        text.allSatisfy(\.isWhitespace)
    }

    /// The first `#{name}`. It picks the starting scope and refuses a flip to Global; whether
    /// a text can be saved is always snipstop's answer.
    static func firstVariable(in text: String) -> String? {
        text.range(of: "#\\{[A-Za-z_][A-Za-z0-9_]*\\}", options: .regularExpression)
            .map { String(text[$0]) }
    }

    static func startsInSase(_ text: String) -> Bool {
        text.contains("{{") || text.contains("{%") || firstVariable(in: text) != nil
    }

    /// Whether plain text could mean something else as a template.
    static func needsConversion(_ text: String) -> Bool {
        ["$", "\\", "#[", "#{"].contains(where: text.contains)
    }

    static func droppingTrailingNewlines(_ text: String) -> String {
        var text = text
        while text.last?.isNewline == true {
            text.removeLast()
        }
        return text
    }

    static func quoted(_ text: String) -> String {
        "\"\(oneLine(text, limit: quoteLimit))\""
    }

    static func preview(of text: String) -> [CaptureSnippetCardStatus.Segment] {
        [.text(oneLine(text, limit: previewLimit))]
    }

    /// The text snipstop will insert, with each field where Tab stops.
    static func preview(of check: SnipstopEntryCheck) -> [CaptureSnippetCardStatus.Segment] {
        let text = check.text as NSString
        var segments: [CaptureSnippetCardStatus.Segment] = []
        var cursor = 0
        var room = previewLimit
        func take(upTo end: Int) -> String {
            let range = NSRange(location: cursor, length: end - cursor)
            let piece = oneLine(text.substring(with: range), limit: room)
            room -= piece.count
            cursor = end
            return piece
        }
        func appendText(upTo end: Int) {
            guard end > cursor, room > 0 else { return }
            segments.append(.text(take(upTo: end)))
        }
        for stop in check.stopsUTF16.sorted(by: { $0.location < $1.location })
        where stop.index > 0 {
            let end = stop.location + stop.length
            guard stop.location >= cursor, stop.length >= 0, end <= text.length else { continue }
            appendText(upTo: stop.location)
            guard room > 0 else { break }
            segments.append(.field(index: stop.index, placeholder: take(upTo: end)))
        }
        appendText(upTo: text.length)
        if check.fieldCount > 0 {
            let noun = check.fieldCount == 1 ? "field" : "fields"
            segments.append(.text(" · \(check.fieldCount) \(noun)"))
        }
        return segments
    }

    private static func oneLine(_ text: String, limit: Int) -> String {
        // Cut first: the text can be far longer than what is shown.
        let head = text.prefix(limit + 1)
        let line = String(head.map { $0.isNewline ? "⏎" : $0 })
        return head.count > limit ? line.dropLast() + "…" : line
    }
}
