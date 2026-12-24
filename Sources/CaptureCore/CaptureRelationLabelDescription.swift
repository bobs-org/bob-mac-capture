import Foundation

/// The existing label Bob thinks a new one is a variant of, from the typed
/// row's `did_you_mean`. Bob decides the match and authors the insertion.
public struct CaptureRelationLabelSuggestion: Codable, Equatable, Sendable {
    public let label: String
    public let key: String
    /// Bob's `|…` insertion for `label`.
    public let replacement: String
    /// True when `label` says the typed relation from the other task, so
    /// using it means turning the link around first.
    public let flipsDirection: Bool

    public init(
        label: String,
        key: String,
        replacement: String,
        flipsDirection: Bool = false
    ) {
        self.label = label
        self.key = key
        self.replacement = replacement
        self.flipsDirection = flipsDirection
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        label = try container.decode(String.self, forKey: .label)
        replacement = try container.decode(String.self, forKey: .replacement)
        key = (try? container.decodeIfPresent(String.self, forKey: .key)) ?? label.lowercased()
        flipsDirection =
            (try? container.decodeIfPresent(Bool.self, forKey: .flipsDirection)) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case label
        case key
        case replacement
        case flipsDirection = "flips_direction"
    }
}

/// The sentence being typed for a new label, measured the way Bob measures
/// it: whitespace collapsed, then counted in Unicode scalars.
public struct CaptureRelationLabelSentence: Equatable, Sendable {
    /// Rows cut longer sentences, so the counter turns amber past this.
    public static let aim = 100
    /// Bob refuses longer sentences.
    public static let limit = 140

    public enum Level: Equatable, Sendable {
        case fits
        case long
        case tooLong
    }

    public let text: String
    public let length: Int

    public init(_ typed: String) {
        text = typed.unicodeScalars
            .split(whereSeparator: \.properties.isWhitespace)
            .map { String(String.UnicodeScalarView($0)) }
            .joined(separator: " ")
        length = text.unicodeScalars.count
    }

    public var isEmpty: Bool {
        text.isEmpty
    }

    public var level: Level {
        if length > Self.limit {
            return .tooLong
        }
        return length > Self.aim ? .long : .fits
    }

    public var canSave: Bool {
        !isEmpty && level != .tooLong
    }

    /// `3 over the 140-character limit`, or nil while the sentence fits.
    public var limitMessage: String? {
        level == .tooLong
            ? "\(length - Self.limit) over the \(Self.limit)-character limit" : nil
    }

    public var accessibilityCount: String {
        "\(length) of \(Self.limit) characters"
    }
}

/// Every word of the naming question, shared with Obsidian's label stage.
public enum CaptureRelationLabelQuestion {
    public static let placeholder = "One short sentence"
    public static let help =
        "“It” is the task that holds the link. Call the other one “the other task”."
    public static let emptyMessage = "Write one sentence, or press ⌃D to use it once"
    public static let updateMessage = "Update bob to describe relation labels"
    public static let missingDescription = "No description yet"
    public static let offerButton = "Describe it…"
    public static let offerHelp =
        "Say what it means and it can be used again. To use it once, type || before it."

    public static func title(label: String) -> String {
        "What does it mean when one task “\(label)” another?"
    }

    public static func suggestion(label: String) -> String {
        "Did you mean “\(label)”?"
    }

    public static func inverseHint(label: String) -> String {
        "“\(label)” says this from the other task, so the link turns around."
    }

    public static func offer(label: String) -> String {
        "“\(label)” is a new label with no description"
    }

    public static func needsDescription(label: String) -> String {
        "“\(label)” needs a description"
    }

    public static func described(label: String) -> String {
        "Described “\(label)”"
    }

    public static func alreadyDescribed(label: String) -> String {
        "“\(label)” already has a description"
    }
}

/// Line two of a relation-label row.
public struct CaptureRelationLabelRowDetail: Equatable, Sendable {
    public enum Style: Equatable, Sendable {
        /// The label's sentence.
        case description
        /// Why the row is off, or what ⌃D just did.
        case state
        /// A label in use that nobody has described.
        case missing
    }

    public let text: String
    public let style: Style

    public init(text: String, style: Style) {
        self.text = text
        self.style = style
    }

    /// A row shows one thing on line two: a pending hide, else why it cannot
    /// be picked, else its meaning. A close label's refusal already shows in
    /// the slot under the list, so its row keeps the meaning. Nil leaves the
    /// line blank, for a hidden label with no sentence.
    public static func detail(
        for candidate: CaptureCompletionCandidate,
        ghost: String?
    ) -> CaptureRelationLabelRowDetail? {
        if let ghost {
            return CaptureRelationLabelRowDetail(text: ghost, style: .state)
        }
        let closesSource =
            candidate.cancelsSource || candidate.completesSource || candidate.offersSource
        if !closesSource, let reason = candidate.disabledReason, !reason.isEmpty {
            return CaptureRelationLabelRowDetail(text: reason, style: .state)
        }
        if let description = candidate.description, !description.isEmpty {
            return CaptureRelationLabelRowDetail(text: description, style: .description)
        }
        guard candidate.undescribed else {
            return nil
        }
        return CaptureRelationLabelRowDetail(
            text: CaptureRelationLabelQuestion.missingDescription, style: .missing)
    }

    /// Whether Bob knows about descriptions. An older Bob sends neither field
    /// on any row, and the card then keeps its one-line rows.
    public static func isSupported(
        catalog: [CaptureCompletionCandidate],
        hidden: [CaptureRelationLabelInfo]
    ) -> Bool {
        catalog.contains { $0.undescribed || $0.description != nil }
            || hidden.contains { $0.undescribed || $0.description != nil }
    }
}

/// Where a draft types a label that still needs its sentence.
public struct CaptureUndescribedRelation: Equatable, Sendable {
    /// The label as the draft spells it, without pipes or quotes.
    public let label: String
    /// `to` or `from`.
    public let direction: String
    /// The `~note:id` token before the pipe.
    public let tokenRange: CaptureRange
    /// The `|label` suffix, pipe and quotes included.
    public let labelRange: CaptureRange

    public init(
        label: String,
        direction: String,
        tokenRange: CaptureRange,
        labelRange: CaptureRange
    ) {
        self.label = label
        self.direction = direction
        self.tokenRange = tokenRange
        self.labelRange = labelRange
    }

    public static func key(_ label: String) -> String {
        label.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    /// The new labels Bob warned about, once each in Bob's order. Bob puts
    /// the warnings on the batch; a lone item is its own batch.
    public static func labels(in draft: CaptureCommandSuccess) -> [String] {
        var seen: Set<String> = []
        return (draft.warnings + draft.captures.flatMap(\.warnings))
            .compactMap(\.undescribedRelationLabel)
            .filter { seen.insert(key($0)).inserted }
    }

    /// The first place `parse` spells `label` as a reusable label. Bob's
    /// `range` covers the whole token and `label_range` the bare label, so the
    /// suffix starts at the pipe just before it. A `||` spelling never needs a
    /// sentence and is skipped.
    public static func first(
        label: String,
        in parse: CaptureParseResponse
    ) -> CaptureUndescribedRelation? {
        let wanted = key(label)
        let bytes = Array(parse.input.utf8)
        for marker in parse.relations + parse.items.flatMap(\.relations) {
            guard !marker.hidden, let direction = marker.direction,
                let spelled = marker.label, key(spelled) == wanted,
                let range = marker.range, let bare = marker.labelRange,
                range.start < bare.start, bare.end <= range.end, range.end <= bytes.count
            else { continue }
            var pipe = bare.start - 1
            if bytes[pipe] == UInt8(ascii: "\"") {
                pipe -= 1
            }
            guard pipe > range.start, bytes[pipe] == UInt8(ascii: "|") else { continue }
            return CaptureUndescribedRelation(
                label: spelled,
                direction: direction,
                tokenRange: CaptureRange(start: range.start, end: pipe),
                labelRange: CaptureRange(start: pipe, end: range.end)
            )
        }
        return nil
    }
}
