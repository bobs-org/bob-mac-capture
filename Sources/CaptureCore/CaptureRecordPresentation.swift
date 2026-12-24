import Foundation

/// Portable Record Card wire types and presentation for Bob's record notes.
///
/// Bob owns capture grammar, field order, validation, insertion points, and
/// replacement bytes (`decisions:mac-capture-is-a-thin-client`). The Mac only
/// decodes what Bob returns and presents it. Every field here decodes
/// tolerantly so missing or malformed additive metadata can never break an
/// otherwise usable ordinary response, and unknown states/kinds stay readable
/// and neutral. Schema-version rejection is unchanged.

/// One `value`/`label` choice Bob offers for a choice-kind record field.
public struct CaptureRecordChoice: Codable, Equatable, Sendable {
    public let value: String
    public let label: String

    public init(value: String = "", label: String = "") {
        self.value = value
        self.label = label
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        value = (try? container.decodeIfPresent(String.self, forKey: .value)) ?? ""
        label = (try? container.decodeIfPresent(String.self, forKey: .label)) ?? value
    }

    private enum CodingKeys: String, CodingKey {
        case value
        case label
    }
}

/// Typed field value Bob reports. Preserves numbers, strings, lists, null,
/// and meaningful false/zero values; never forced into a string dictionary.
public enum CaptureRecordValue: Equatable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case list([CaptureRecordValue])
    case null

    public var stringValue: String? {
        if case .string(let text) = self { return text }
        return nil
    }

    public var displayString: String? {
        switch self {
        case .string(let text):
            return text
        case .number(let number):
            if number.truncatingRemainder(dividingBy: 1) == 0 {
                return String(Int(number))
            }
            return String(number)
        case .bool(let flag):
            return flag ? "true" : "false"
        case .list(let items):
            let parts = items.compactMap(\.displayString)
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        case .null:
            return nil
        }
    }
}

extension CaptureRecordValue: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
            return
        }
        if let flag = try? container.decode(Bool.self) {
            self = .bool(flag)
            return
        }
        if let number = try? container.decode(Double.self) {
            self = .number(number)
            return
        }
        if let text = try? container.decode(String.self) {
            self = .string(text)
            return
        }
        if let items = try? container.decode([CaptureRecordValue].self) {
            self = .list(items)
            return
        }
        self = .null
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let text):
            try container.encode(text)
        case .number(let number):
            try container.encode(number)
        case .bool(let flag):
            try container.encode(flag)
        case .list(let items):
            try container.encode(items)
        case .null:
            try container.encodeNil()
        }
    }
}

/// Which choice rule filled a rule-sourced record field. Bob attaches
/// `rule_by` alongside `source == "rule"`; older Bob omits the key and
/// malformed origins decode as an empty attribution instead of breaking
/// the field. Never drives grammar, ordering, or validity locally.
public struct CaptureRuleOrigin: Codable, Equatable, Sendable {
    public let field: String
    public let fieldLabel: String
    public let choice: String
    public let choiceLabel: String

    public init(
        field: String = "",
        fieldLabel: String = "",
        choice: String = "",
        choiceLabel: String = ""
    ) {
        self.field = field
        self.fieldLabel = fieldLabel
        self.choice = choice
        self.choiceLabel = choiceLabel
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        field = (try? container.decodeIfPresent(String.self, forKey: .field)) ?? ""
        fieldLabel = (try? container.decodeIfPresent(String.self, forKey: .fieldLabel)) ?? field
        choice = (try? container.decodeIfPresent(String.self, forKey: .choice)) ?? ""
        choiceLabel = (try? container.decodeIfPresent(String.self, forKey: .choiceLabel)) ?? choice
    }

    private enum CodingKeys: String, CodingKey {
        case field
        case fieldLabel = "field_label"
        case choice
        case choiceLabel = "choice_label"
    }

    /// Display name of the controlling choice, preferring its label.
    public var displayChoice: String {
        choiceLabel.isEmpty ? choice : choiceLabel
    }
}

/// One rule preview Bob attaches to a `record_value` choice candidate
/// (`rule_effects`): `set` fills and locks a target field, `require`
/// makes it conditionally required. Older Bob omits the array; unknown
/// effects and malformed rows decode tolerantly so the candidate still
/// renders. Never drives grammar or acceptance locally.
public struct CaptureRecordRuleEffect: Codable, Equatable, Sendable {
    public let effect: String
    public let field: String
    public let fieldLabel: String
    public let value: CaptureRecordValue?
    public let display: String?

    public init(
        effect: String = "",
        field: String = "",
        fieldLabel: String = "",
        value: CaptureRecordValue? = nil,
        display: String? = nil
    ) {
        self.effect = effect
        self.field = field
        self.fieldLabel = fieldLabel
        self.value = value
        self.display = display
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        effect = (try? container.decodeIfPresent(String.self, forKey: .effect)) ?? ""
        field = (try? container.decodeIfPresent(String.self, forKey: .field)) ?? ""
        fieldLabel = (try? container.decodeIfPresent(String.self, forKey: .fieldLabel)) ?? field
        value = (try? container.decodeIfPresent(CaptureRecordValue.self, forKey: .value)) ?? nil
        display = (try? container.decodeIfPresent(String.self, forKey: .display)) ?? nil
    }

    private enum CodingKeys: String, CodingKey {
        case effect
        case field
        case fieldLabel = "field_label"
        case value
        case display
    }

    /// Compact display gloss: `→ <value>` for `set`, `✦ <field>` for
    /// `require`. Nil for unknown effects and empty values so malformed
    /// previews leave the row unchanged.
    public var gloss: String? {
        switch effect {
        case "set":
            let text = display ?? value?.displayString ?? ""
            guard !text.isEmpty else { return nil }
            return "→ \(text)"
        case "require":
            let name = fieldLabel.isEmpty ? field : fieldLabel
            guard !name.isEmpty else { return nil }
            return "✦ \(name)"
        default:
            return nil
        }
    }
}

/// Display-only join of a candidate's rule previews (`→ Ramen · ✦ Location`).
/// Nil when no effect carries a gloss, so older and gloss-free candidates
/// render exactly as before.
public enum CaptureRuleGloss {
    public static func line(for effects: [CaptureRecordRuleEffect]) -> String? {
        let parts = effects.compactMap(\.gloss)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// One declared record field from `capture-parse`.
/// Update items carry Bob's snapshot `before`/`before_display` alongside
/// the planned `value`/`display`; create items omit them.
public struct CaptureRecordField: Codable, Equatable, Sendable {
    public let key: String
    public let label: String
    public let kind: String
    public let required: Bool
    public let list: Bool
    public let state: String
    public let value: CaptureRecordValue?
    public let display: String?
    public let before: CaptureRecordValue?
    public let beforeDisplay: String?
    public let source: String?
    public let ruleBy: CaptureRuleOrigin?
    public let range: CaptureRange?
    public let valueRanges: [CaptureRange]
    public let choices: [CaptureRecordChoice]

    public init(
        key: String = "",
        label: String = "",
        kind: String = "",
        required: Bool = false,
        list: Bool = false,
        state: String = "",
        value: CaptureRecordValue? = nil,
        display: String? = nil,
        before: CaptureRecordValue? = nil,
        beforeDisplay: String? = nil,
        source: String? = nil,
        ruleBy: CaptureRuleOrigin? = nil,
        range: CaptureRange? = nil,
        valueRanges: [CaptureRange] = [],
        choices: [CaptureRecordChoice] = []
    ) {
        self.key = key
        self.label = label
        self.kind = kind
        self.required = required
        self.list = list
        self.state = state
        self.value = value
        self.display = display
        self.before = before
        self.beforeDisplay = beforeDisplay
        self.source = source
        self.ruleBy = ruleBy
        self.range = range
        self.valueRanges = valueRanges
        self.choices = choices
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = (try? container.decodeIfPresent(String.self, forKey: .key)) ?? ""
        label = (try? container.decodeIfPresent(String.self, forKey: .label)) ?? key
        kind = (try? container.decodeIfPresent(String.self, forKey: .kind)) ?? ""
        required = (try? container.decodeIfPresent(Bool.self, forKey: .required)) ?? false
        list = (try? container.decodeIfPresent(Bool.self, forKey: .list)) ?? false
        state = (try? container.decodeIfPresent(String.self, forKey: .state)) ?? ""
        value = (try? container.decodeIfPresent(CaptureRecordValue.self, forKey: .value)) ?? nil
        display = (try? container.decodeIfPresent(String.self, forKey: .display)) ?? nil
        before =
            (try? container.decodeIfPresent(CaptureRecordValue.self, forKey: .before)) ?? nil
        beforeDisplay =
            (try? container.decodeIfPresent(String.self, forKey: .beforeDisplay)) ?? nil
        source = (try? container.decodeIfPresent(String.self, forKey: .source)) ?? nil
        ruleBy = (try? container.decodeIfPresent(CaptureRuleOrigin.self, forKey: .ruleBy)) ?? nil
        range = (try? container.decodeIfPresent(CaptureRange.self, forKey: .range)) ?? nil
        valueRanges =
            (try? container.decodeIfPresent([CaptureRange].self, forKey: .valueRanges)) ?? []
        choices =
            (try? container.decodeIfPresent([CaptureRecordChoice].self, forKey: .choices)) ?? []
    }

    /// True for `set`, `default`, `missing`, and `invalid` display states.
    public var isVisibleRow: Bool {
        if required { return true }
        return state != "none"
    }

    private enum CodingKeys: String, CodingKey {
        case key
        case label
        case kind
        case required
        case list
        case state
        case value
        case display
        case before
        case beforeDisplay = "before_display"
        case source
        case ruleBy = "rule_by"
        case range
        case valueRanges = "value_ranges"
        case choices
    }

    /// Resolved current value for an update row. Bob's `before_display`
    /// wins; otherwise the canonical value. Nil when Bob sent neither.
    public var resolvedBeforeDisplay: String? {
        if let beforeDisplay, !beforeDisplay.isEmpty {
            return beforeDisplay
        }
        if let before, let text = before.displayString, !text.isEmpty {
            return text
        }
        return nil
    }
}

/// Album identity Bob attaches to album-backed record payloads
/// (`capture-parse` record, per-item `record_note`, `note_files[]`).
/// Present only for album kinds; config kinds and older Bob omit it.
/// Every field decodes tolerantly so a partial payload never breaks
/// an otherwise usable response.
public struct CaptureAlbumIdentity: Codable, Equatable, Sendable {
    public let stem: String
    public let title: String
    public let owner: String?
    public let breadcrumb: [String]

    public init(
        stem: String = "",
        title: String = "",
        owner: String? = nil,
        breadcrumb: [String] = []
    ) {
        self.stem = stem
        self.title = title
        self.owner = owner
        self.breadcrumb = breadcrumb
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stem = (try? container.decodeIfPresent(String.self, forKey: .stem)) ?? ""
        title = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? ""
        owner = (try? container.decodeIfPresent(String.self, forKey: .owner)) ?? nil
        breadcrumb =
            (try? container.decodeIfPresent([String].self, forKey: .breadcrumb)) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case stem
        case title
        case owner
        case breadcrumb
    }

    /// Owner chain above the album, mirroring the notebook row's parents:
    /// the breadcrumb without its album-title tail.
    public var ownerTrail: [String] {
        breadcrumb.dropLast().filter { !$0.isEmpty }
    }
}

/// Record creation metadata from `capture-parse` (top-level and per-item).
/// One resolved record-note link Bob reports on parse, dry-run, or commit.
public struct CaptureRecordLink: Codable, Equatable, Sendable {
    public let stem: String
    public let path: String
    public let title: String
    public let span: CaptureRange?

    public init(
        stem: String = "",
        path: String = "",
        title: String = "",
        span: CaptureRange? = nil
    ) {
        self.stem = stem
        self.path = path
        self.title = title
        self.span = span
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stem = (try? container.decodeIfPresent(String.self, forKey: .stem)) ?? ""
        path = (try? container.decodeIfPresent(String.self, forKey: .path)) ?? ""
        title = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? ""
        span = (try? container.decodeIfPresent(CaptureRange.self, forKey: .span)) ?? nil
    }

    private enum CodingKeys: String, CodingKey {
        case stem
        case path
        case title
        case span
    }
}

/// Display-only Links row on the Record Card and committed preview.
public struct CaptureRecordLinksRow: Equatable, Sendable {
    public let display: String
    public let successCopy: String?
    public let refused: Bool
    public let chips: [String]

    public var accessibilityLabel: String {
        var parts = [display]
        if refused, !chips.isEmpty {
            parts.append(chips.joined(separator: ", "))
        }
        if let successCopy, !successCopy.isEmpty, successCopy != display {
            parts.append(successCopy)
        }
        return parts.joined(separator: ". ")
    }
}

/// Display helpers for Bob-authored record link data and copy.
public enum CaptureRecordLinksCopy {
    public static func cardDisplay(titles: [String]) -> String {
        let names = titles.map { "⚓ \($0)" }.joined(separator: ", ")
        return "🔗 Links → \(names)"
    }

    public static func refusalMessages(from diagnostics: [CaptureDiagnostic]) -> [String] {
        diagnostics.compactMap { diagnostic in
            diagnostic.code.hasPrefix("record_ref_") ? diagnostic.message : nil
        }
    }

    public static func makeRow(
        links: [CaptureRecordLink],
        linksCopy: String? = nil,
        diagnostics: [CaptureDiagnostic]
    ) -> CaptureRecordLinksRow? {
        let titles = links.map(\.title).filter { !$0.isEmpty }
        let messages = refusalMessages(from: diagnostics)
        let successCopy = linksCopy.flatMap { $0.isEmpty ? nil : $0 }
        if titles.isEmpty && messages.isEmpty {
            return nil
        }
        let display = titles.isEmpty ? "🔗 Links" : cardDisplay(titles: titles)
        return CaptureRecordLinksRow(
            display: display,
            successCopy: successCopy,
            refused: !messages.isEmpty,
            chips: messages
        )
    }
}

public struct CaptureRecord: Codable, Equatable, Sendable {
    public let action: String
    public let recordType: String
    public let label: String
    public let emoji: String?
    public let dir: String
    public let path: String?
    public let stem: String?
    public let stemSource: String?
    public let title: String
    public let missing: [String]
    public let notes: Int
    public let fields: [CaptureRecordField]
    public let assistVersion: Int?
    /// Album identity for album-backed kinds. Config kinds and older
    /// Bob omit it; missing decodes as nil.
    public let album: CaptureAlbumIdentity?
    /// Additive resolved record-note links. Older Bob omits the key;
    /// malformed rows are dropped independently.
    public let links: [CaptureRecordLink]
    /// Bob-authored success copy for the record's resolved links. Older Bob
    /// omits it; the client leaves the copy line absent in that case.
    public let linksCopy: String?

    public init(
        action: String = "",
        recordType: String = "",
        label: String = "",
        emoji: String? = nil,
        dir: String = "",
        path: String? = nil,
        stem: String? = nil,
        stemSource: String? = nil,
        title: String = "",
        missing: [String] = [],
        notes: Int = 0,
        fields: [CaptureRecordField] = [],
        assistVersion: Int? = nil,
        album: CaptureAlbumIdentity? = nil,
        links: [CaptureRecordLink] = [],
        linksCopy: String? = nil
    ) {
        self.action = action
        self.recordType = recordType
        self.label = label
        self.emoji = emoji
        self.dir = dir
        self.path = path
        self.stem = stem
        self.stemSource = stemSource
        self.title = title
        self.missing = missing
        self.notes = notes
        self.fields = fields
        self.assistVersion = assistVersion
        self.album = album
        self.links = links
        self.linksCopy = linksCopy
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        action = (try? container.decodeIfPresent(String.self, forKey: .action)) ?? ""
        recordType = (try? container.decodeIfPresent(String.self, forKey: .recordType)) ?? ""
        label = (try? container.decodeIfPresent(String.self, forKey: .label)) ?? ""
        emoji = (try? container.decodeIfPresent(String.self, forKey: .emoji)) ?? nil
        dir = (try? container.decodeIfPresent(String.self, forKey: .dir)) ?? ""
        path = (try? container.decodeIfPresent(String.self, forKey: .path)) ?? nil
        stem = (try? container.decodeIfPresent(String.self, forKey: .stem)) ?? nil
        stemSource = (try? container.decodeIfPresent(String.self, forKey: .stemSource)) ?? nil
        title = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? ""
        missing = (try? container.decodeIfPresent([String].self, forKey: .missing)) ?? []
        notes = (try? container.decodeIfPresent(Int.self, forKey: .notes)) ?? 0
        fields =
            (try? container.decodeIfPresent([CaptureRecordField].self, forKey: .fields)) ?? []
        assistVersion = (try? container.decodeIfPresent(Int.self, forKey: .assistVersion)) ?? nil
        album = (try? container.decodeIfPresent(CaptureAlbumIdentity.self, forKey: .album)) ?? nil
        links =
            (try? container.decode(
                CaptureLossyArray<CaptureRecordLink>.self,
                forKey: .links
            ))?.values ?? []
        linksCopy = (try? container.decodeIfPresent(String.self, forKey: .linksCopy)) ?? nil
    }

    private enum CodingKeys: String, CodingKey {
        case action
        case recordType = "type"
        case label
        case emoji
        case dir
        case path
        case stem
        case stemSource = "stem_source"
        case title
        case missing
        case notes
        case fields
        case assistVersion = "assist_version"
        case album
        case links
        case linksCopy = "links_copy"
    }
}

/// Follow-up request Bob authors on an accepted record candidate.
/// Distinct from the generic picker `continuation` string.
public struct CaptureRecordContinuation: Codable, Equatable, Sendable {
    public let cursor: Int
    public let nextMissingField: Bool
    /// The "Expand now" row (`%c*`): once it is inserted, ask Bob to expand the
    /// clip that ends at `cursor`.
    public let rewrite: Bool

    public init(cursor: Int = 0, nextMissingField: Bool = false, rewrite: Bool = false) {
        self.cursor = cursor
        self.nextMissingField = nextMissingField
        self.rewrite = rewrite
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        cursor = (try? container.decodeIfPresent(Int.self, forKey: .cursor)) ?? 0
        nextMissingField =
            (try? container.decodeIfPresent(Bool.self, forKey: .nextMissingField)) ?? false
        rewrite = (try? container.decodeIfPresent(Bool.self, forKey: .rewrite)) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case cursor
        case nextMissingField = "next_missing_field"
        case rewrite
    }
}

/// Explicit "edit in draft" action Bob authors on a named-field request.
/// Never auto-advances; its continuation is ordinary value completion.
public struct CaptureRecordEdit: Codable, Equatable, Sendable {
    public let replacementRange: CaptureRange
    public let replacement: String
    public let cursorAfter: Int
    public let continuation: CaptureRecordContinuation

    public init(
        replacementRange: CaptureRange = CaptureRange(start: 0, end: 0),
        replacement: String = "",
        cursorAfter: Int = 0,
        continuation: CaptureRecordContinuation = CaptureRecordContinuation()
    ) {
        self.replacementRange = replacementRange
        self.replacement = replacement
        self.cursorAfter = cursorAfter
        self.continuation = continuation
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        replacementRange =
            (try? container.decodeIfPresent(CaptureRange.self, forKey: .replacementRange))
            ?? CaptureRange(start: 0, end: 0)
        replacement = (try? container.decodeIfPresent(String.self, forKey: .replacement)) ?? ""
        cursorAfter = (try? container.decodeIfPresent(Int.self, forKey: .cursorAfter)) ?? 0
        continuation =
            (try? container.decodeIfPresent(
                CaptureRecordContinuation.self,
                forKey: .continuation
            )) ?? CaptureRecordContinuation()
    }

    private enum CodingKeys: String, CodingKey {
        case replacementRange = "replacement_range"
        case replacement
        case cursorAfter = "cursor_after"
        case continuation
    }
}

/// Record metadata Bob attaches to `record_field`/`record_value` completion.
public struct CaptureRecordCompletionMeta: Codable, Equatable, Sendable {
    public let recordType: String
    public let dir: String
    public let label: String
    public let emoji: String?
    public let field: String?
    /// Bob's field description for the active field. Older Bob omits it.
    public let fieldDescription: String?
    public let title: String?
    public let assistVersion: Int?
    public let edit: CaptureRecordEdit?

    public init(
        recordType: String = "",
        dir: String = "",
        label: String = "",
        emoji: String? = nil,
        field: String? = nil,
        fieldDescription: String? = nil,
        title: String? = nil,
        assistVersion: Int? = nil,
        edit: CaptureRecordEdit? = nil
    ) {
        self.recordType = recordType
        self.dir = dir
        self.label = label
        self.emoji = emoji
        self.field = field
        self.fieldDescription = fieldDescription
        self.title = title
        self.assistVersion = assistVersion
        self.edit = edit
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        recordType = (try? container.decodeIfPresent(String.self, forKey: .recordType)) ?? ""
        dir = (try? container.decodeIfPresent(String.self, forKey: .dir)) ?? ""
        label = (try? container.decodeIfPresent(String.self, forKey: .label)) ?? ""
        emoji = (try? container.decodeIfPresent(String.self, forKey: .emoji)) ?? nil
        field = (try? container.decodeIfPresent(String.self, forKey: .field)) ?? nil
        fieldDescription = (try? container.decodeIfPresent(String.self, forKey: .fieldDescription)) ?? nil
        title = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? nil
        assistVersion = (try? container.decodeIfPresent(Int.self, forKey: .assistVersion)) ?? nil
        edit = (try? container.decodeIfPresent(CaptureRecordEdit.self, forKey: .edit)) ?? nil
    }

    private enum CodingKeys: String, CodingKey {
        case recordType = "type"
        case dir
        case label
        case emoji
        case field
        case fieldDescription = "field_description"
        case title
        case assistVersion = "assist_version"
        case edit
    }
}

// MARK: - Portable Record Card presentation and focus reducer

/// One projected card row in Bob's schema order.
/// Update rows keep Bob's snapshot `beforeDisplay` so the card can show
/// `before → after` for changed fields and the current value otherwise.
public struct CaptureRecordRow: Equatable, Sendable {
    public let key: String
    public let label: String
    public let kind: String
    public let required: Bool
    public let list: Bool
    public let state: String
    public let display: String?
    public let beforeDisplay: String?
    public let source: String?
    public let ruleBy: CaptureRuleOrigin?
    public let choices: [CaptureRecordChoice]

    /// Bob lists every value this field takes, so the card shows the list.
    public var picksFromList: Bool {
        kind == "choices" || kind == "area" || kind == "root"
    }

    public init(field: CaptureRecordField) {
        key = field.key
        label = field.label
        kind = field.kind
        required = field.required
        list = field.list
        state = field.state
        display = field.display
        beforeDisplay = field.resolvedBeforeDisplay
        source = field.source
        ruleBy = field.ruleBy
        choices = field.choices
    }

    public init(
        key: String,
        label: String,
        kind: String = "",
        required: Bool = false,
        list: Bool = false,
        state: String = "",
        display: String? = nil,
        beforeDisplay: String? = nil,
        source: String? = nil,
        ruleBy: CaptureRuleOrigin? = nil,
        choices: [CaptureRecordChoice] = []
    ) {
        self.key = key
        self.label = label
        self.kind = kind
        self.required = required
        self.list = list
        self.state = state
        self.display = display
        self.beforeDisplay = beforeDisplay
        self.source = source
        self.ruleBy = ruleBy
        self.choices = choices
    }

    /// True when Bob filled this row from a choice rule (`source == "rule"`).
    /// Unknown sources stay neutral; only the exact rule source qualifies.
    public var isRuleFilled: Bool {
        source == "rule"
    }

    /// `from <Choice>` attribution for rule-filled rows, preferring the
    /// choice label Bob reports. Nil when Bob sent no usable origin.
    public var ruleAttribution: String? {
        guard isRuleFilled, let ruleBy else { return nil }
        let choice = ruleBy.displayChoice
        guard !choice.isEmpty else { return nil }
        return "from \(choice)"
    }

    /// True when a rule makes this row required even though the schema
    /// leaves it optional (`require` effect): Bob reports the row as
    /// required with a rule source.
    public var isConditionallyRequired: Bool {
        source == "rule" && required && state != "set"
    }

    /// True when Bob sent both sides and they differ. Unchanged update
    /// rows and create rows keep the single-value presentation.
    public var isChanged: Bool {
        guard let before = beforeDisplay, !before.isEmpty,
            let after = display, !after.isEmpty
        else {
            return false
        }
        return before != after
    }

    /// `before → after` for changed rows, else the single display value.
    public var changeText: String? {
        if isChanged {
            return "\(beforeDisplay ?? "") → \(display ?? "")"
        }
        return display
    }

    public var stateLabel: String {
        switch state {
        case "set": return "set"
        case "default": return "default"
        case "missing": return "missing"
        case "invalid": return "invalid"
        default: return "none"
        }
    }

    public var isOptionalHidden: Bool {
        !required && state == "none"
    }

    /// VoiceOver identity, for example `Status, required, missing` or
    /// `Status, Liked to Not liked`. State is never color alone.
    public var accessibilityLabel: String {
        let requirement = required ? "required" : "optional"
        if isChanged {
            return "\(label), \(beforeDisplay ?? "") to \(display ?? "")"
        }
        if let display, !display.isEmpty {
            return "\(label), \(display), \(requirement), \(stateLabel)"
        }
        return "\(label), \(requirement), \(stateLabel)"
    }

    /// SF Symbol for the persistent state mark. Color is supplemental.
    public var stateSymbolName: String {
        switch state {
        case "set":
            return "checkmark.circle.fill"
        case "default":
            return "checkmark.circle"
        case "missing":
            return required ? "circle.inset.filled" : "circle"
        case "invalid":
            return "exclamationmark.circle.fill"
        default:
            return "circle.dashed"
        }
    }

    /// Which value-column branch to draw. Live candidates win; a nonempty
    /// Bob display wins over schema choice capsules. Copy is never reformatted.
    public func valueMode(
        hasCandidates: Bool,
        hasDiagnostic: Bool
    ) -> CaptureRecordRowValueMode {
        if hasCandidates {
            return .candidates
        }
        if isChanged {
            return .changed
        }
        if let display, !display.isEmpty {
            return .display
        }
        if kind == "choices", !choices.isEmpty {
            return .choices
        }
        if hasDiagnostic {
            return .diagnostic
        }
        if state == "missing" {
            return .fillHint
        }
        return .empty
    }
}

/// Record Card value-column branch. The card never invents copy or validity.
public enum CaptureRecordRowValueMode: Equatable, Sendable {
    case candidates
    case changed
    case display
    case choices
    case diagnostic
    case fillHint
    case empty
}

/// Portable card state derived from Bob's parse. Schema order is preserved;
/// validity is never judged locally.
public struct CaptureRecordPresentation: Equatable, Sendable {
    public let record: CaptureRecord
    public let itemIndex: Int?
    public let rows: [CaptureRecordRow]
    public let activeFieldKey: String?
    public let selectedRowKey: String?
    public let showsMore: Bool
    /// Display-only Links row from Bob's `record.links` and `record_ref_*`
    /// diagnostics. Never mixed into `rows` / `displayedRows`.
    public let linksRow: CaptureRecordLinksRow?

    public init(
        record: CaptureRecord,
        itemIndex: Int? = nil,
        rows: [CaptureRecordRow]? = nil,
        activeFieldKey: String? = nil,
        selectedRowKey: String? = nil,
        showsMore: Bool = false,
        linksRow: CaptureRecordLinksRow? = nil
    ) {
        self.record = record
        self.itemIndex = itemIndex
        let projected = rows ?? record.fields.map(CaptureRecordRow.init(field:))
        self.rows = projected
        self.activeFieldKey = activeFieldKey
        self.selectedRowKey = selectedRowKey
        self.showsMore = showsMore
        self.linksRow = linksRow
    }

    /// Selects the caret's parsed item; falls back to the top-level record
    /// only when item data is absent. Never scans capture syntax.
    public static func make(
        parse: CaptureParseResponse,
        cursor: Int,
        showsMore: Bool = false,
        selectedRowKey: String? = nil
    ) -> CaptureRecordPresentation? {
        if parse.items.isEmpty {
            guard let record = parse.record else { return nil }
            let rows = record.fields.map(CaptureRecordRow.init(field:))
            let cursorKey = fieldKeyContaining(cursor: cursor, fields: record.fields)
            let active = activeField(for: record, cursorFieldKey: cursorKey)
            return CaptureRecordPresentation(
                record: record,
                itemIndex: nil,
                rows: rows,
                activeFieldKey: active,
                selectedRowKey: selectedRowKey ?? cursorKey ?? active,
                showsMore: showsMore,
                linksRow: CaptureRecordLinksCopy.makeRow(
                    links: record.links,
                    linksCopy: record.linksCopy,
                    diagnostics: parse.diagnostics
                )
            )
        }
        guard let item = itemContaining(cursor: cursor, in: parse.items) else {
            return nil
        }
        guard let record = item.record else { return nil }
        let rows = record.fields.map(CaptureRecordRow.init(field:))
        let cursorKey = fieldKeyContaining(cursor: cursor, fields: record.fields)
        let active = activeField(for: record, cursorFieldKey: cursorKey)
        let index = parse.items.firstIndex(where: { $0.index == item.index })
        return CaptureRecordPresentation(
            record: record,
            itemIndex: index,
            rows: rows,
            activeFieldKey: active,
            selectedRowKey: selectedRowKey ?? cursorKey ?? active,
            showsMore: showsMore,
            linksRow: CaptureRecordLinksCopy.makeRow(
                links: record.links,
                linksCopy: record.linksCopy,
                diagnostics: diagnostics(for: item, in: parse)
            )
        )
    }

    private static func diagnostics(
        for item: CaptureParseItem,
        in parse: CaptureParseResponse
    ) -> [CaptureDiagnostic] {
        let recordItemCount = parse.items.filter { $0.record != nil }.count
        return parse.diagnostics.filter { diagnostic in
            guard let range = diagnostic.range else {
                return recordItemCount <= 1
            }
            return range.start < item.range.end && range.end > item.range.start
        }
    }

    private static func itemContaining(
        cursor: Int,
        in items: [CaptureParseItem]
    ) -> CaptureParseItem? {
        for item in items {
            if cursor >= item.range.start && cursor <= item.range.end {
                return item
            }
        }
        return nil
    }

    private static func fieldKeyContaining(
        cursor: Int,
        fields: [CaptureRecordField]
    ) -> String? {
        for field in fields {
            if let range = field.range, cursor >= range.start && cursor <= range.end {
                return field.key
            }
            for valueRange in field.valueRanges
            where cursor >= valueRange.start && cursor <= valueRange.end {
                return field.key
            }
        }
        return nil
    }

    private static func activeField(
        for record: CaptureRecord,
        cursorFieldKey: String?
    ) -> String? {
        if let cursorFieldKey { return cursorFieldKey }
        return record.missing.first
    }

    /// Required, set, default, invalid, and missing rows stay visible.
    /// Unset optional (`none`) rows hide under More unless it is expanded
    /// explicitly or to reveal the active field.
    public var visibleRows: [CaptureRecordRow] {
        rows.filter { !$0.isOptionalHidden }
    }

    public var hiddenOptionalRows: [CaptureRecordRow] {
        rows.filter(\.isOptionalHidden)
    }

    /// Keep More open while the active field would otherwise be hidden.
    /// Caret-driven expansion does not change the explicit disclosure state.
    public var isMoreExpanded: Bool {
        showsMore || rows.contains { $0.isOptionalHidden && $0.key == activeFieldKey }
    }

    public var displayedRows: [CaptureRecordRow] {
        isMoreExpanded ? rows : visibleRows
    }

    /// First missing field key in schema order, if any.
    public var firstMissingFieldKey: String? {
        record.missing.first
    }

    /// Intent for plain Tab with no open list: first missing field, if any.
    public var tabIntent: CaptureRecordIntent? {
        guard let key = firstMissingFieldKey else { return nil }
        return .requestField(key: key, nextMissing: true)
    }

    /// Intent for Return with no open list: submit when complete, else first
    /// missing field with a human "Needs <label>" hint.
    public var returnIntent: CaptureRecordIntent {
        if record.missing.isEmpty {
            return .submit
        }
        let key = record.missing[0]
        let label = rows.first(where: { $0.key == key })?.label ?? key
        return .requestField(key: key, nextMissing: false, needsLabel: label)
    }

    /// Named-field intent for Shift-Tab backward navigation.
    public func shiftTabIntent(from key: String) -> CaptureRecordIntent? {
        let order = record.missing
        guard let position = order.firstIndex(of: key), position > 0 else {
            return nil
        }
        return .requestField(key: order[position - 1], nextMissing: false)
    }

    /// Header title from Bob's action and label. Never invents a filename.
    public var headerTitle: String {
        let label = record.label.isEmpty ? "record" : record.label
        if record.action == "create" {
            return "New \(label.lowercased())"
        }
        return label
    }

    /// Bob's path when known. Empty when Bob omitted it; never derived.
    public var headerPath: String? {
        guard let path = record.path, !path.isEmpty else {
            return nil
        }
        return path
    }

    /// True for `@dir/stem` updates. Bob's `notes` counts the new dated
    /// notes this draft appends.
    public var isUpdate: Bool {
        record.action == "update"
    }

    /// Changed rows in schema order. Unchanged update rows keep their
    /// single-value presentation.
    public var changedRows: [CaptureRecordRow] {
        rows.filter(\.isChanged)
    }

    public var notesLabel: String {
        if isUpdate {
            switch record.notes {
            case 0:
                return "no new notes"
            case 1:
                return "+1 note"
            default:
                return "+\(record.notes) notes"
            }
        }
        return record.notes == 1 ? "1 note" : "\(record.notes) notes"
    }

    /// More disclosure, listing hidden optional keys.
    public var moreLabel: String {
        let keys = hiddenOptionalRows.map(\.key)
        if keys.isEmpty {
            return "More"
        }
        return "More (\(keys.joined(separator: ", ")))"
    }

    /// Footer copy from Bob's missing-field order and readiness. A caller
    /// may replace this with Bob's diagnostic or status text.
    public var footerHint: String {
        if let key = firstMissingFieldKey {
            let label = rows.first(where: { $0.key == key })?.label ?? key
            return "⇥ next field · ⏎ Needs \(label) · Esc back to draft"
        }
        let action = record.action == "create" ? "create" : "accept"
        return "⇥ next field · ⏎ \(action) · Esc back to draft"
    }

    /// Record whose item range contains `span`. Falls back to the top-level
    /// record only when item data is absent. Never uses the first record
    /// globally when items exist.
    public static func record(
        matching span: CaptureSpan,
        in parse: CaptureParseResponse
    ) -> CaptureRecord? {
        if !parse.items.isEmpty {
            return parse.items.first { item in
                span.start >= item.range.start && span.start <= item.range.end
            }?.record
        }
        return parse.record
    }

    /// Field Bob associated with this span, by `key` or by range overlap.
    public static func field(
        matching span: CaptureSpan,
        in record: CaptureRecord
    ) -> CaptureRecordField? {
        if let key = span.key, !key.isEmpty {
            return record.fields.first { $0.key == key }
        }
        return record.fields.first { field in
            if let range = field.range, span.start >= range.start, span.end <= range.end {
                return true
            }
            return field.valueRanges.contains {
                span.start >= $0.start && span.end <= $0.end
            }
        }
    }
}

/// Card intent without invented text: every field request names a
/// server-provided missing key.
public enum CaptureRecordIntent: Equatable, Sendable {
    case requestField(key: String, nextMissing: Bool, needsLabel: String? = nil)
    case submit
}

/// Focus retained by item and field key across a same-draft refresh.
/// Stale generations and sequences are rejected so an older reply can never
/// steal focus or reopen a dismissed list.
public struct CaptureRecordFocusState: Equatable, Sendable {
    public let draft: String
    public let generation: UInt64
    public let sequence: UInt64
    public let clientIdentity: String
    public let itemIndex: Int?
    public let fieldKey: String?
    public let showsMore: Bool
    public let selectedRowKey: String?

    public init(
        draft: String = "",
        generation: UInt64 = 0,
        sequence: UInt64 = 0,
        clientIdentity: String = "",
        itemIndex: Int? = nil,
        fieldKey: String? = nil,
        showsMore: Bool = false,
        selectedRowKey: String? = nil
    ) {
        self.draft = draft
        self.generation = generation
        self.sequence = sequence
        self.clientIdentity = clientIdentity
        self.itemIndex = itemIndex
        self.fieldKey = fieldKey
        self.showsMore = showsMore
        self.selectedRowKey = selectedRowKey
    }

    /// Whether an incoming response may update this state. Rejects older
    /// generations, older sequences, and other process clients. Item switches
    /// are accepted; they re-key focus rather than sharing field state.
    public func accepts(
        draft: String,
        generation: UInt64,
        sequence: UInt64,
        clientIdentity: String
    ) -> Bool {
        guard clientIdentity == self.clientIdentity else { return false }
        if generation != self.generation {
            return generation > self.generation && draft != self.draft
                ? true : generation > self.generation
        }
        if draft != self.draft { return false }
        return sequence >= self.sequence
    }

    /// Refreshes focus for the same draft: keeps the field key when the field
    /// still exists, otherwise falls to the presentation's active field.
    /// Field removal clears the retained key rather than pointing at a gone
    /// row. Item switches re-key by item identity.
    public func refreshed(
        with presentation: CaptureRecordPresentation?,
        draft: String,
        generation: UInt64,
        sequence: UInt64,
        clientIdentity: String
    ) -> CaptureRecordFocusState? {
        guard let presentation else { return nil }
        guard
            accepts(
                draft: draft,
                generation: generation,
                sequence: sequence,
                clientIdentity: clientIdentity
            )
        else { return nil }
        let sameItem = itemIndex == presentation.itemIndex
        let sameDraft = draft == self.draft
        let stillExists =
            sameItem && sameDraft
            && presentation.rows.contains(where: { $0.key == fieldKey })
        let nextKey: String? =
            if let fieldKey, stillExists {
                fieldKey
            } else {
                presentation.activeFieldKey
            }
        let nextSelected: String? =
            if sameItem, sameDraft, let selectedRowKey,
                presentation.rows.contains(where: { $0.key == selectedRowKey })
            {
                selectedRowKey
            } else {
                nextKey
            }
        // Keep the disclosure state with this item; a different item starts
        // from its presentation default even when it shares the record type.
        return CaptureRecordFocusState(
            draft: draft,
            generation: generation,
            sequence: sequence,
            clientIdentity: clientIdentity,
            itemIndex: presentation.itemIndex,
            fieldKey: nextKey,
            showsMore: sameItem && sameDraft ? showsMore : presentation.showsMore,
            selectedRowKey: nextSelected
        )
    }
}

// MARK: - Cached route-completion preservation

public enum CaptureRecordRouteCache {
    /// Insertion text for a cached target. Item-leading record rows use the
    /// bare route to open Bob's record list; title-bearing rows keep the
    /// trailing space that starts the guided field walk.
    public static func insertion(for target: CaptureTarget, itemLeading: Bool) -> String {
        if target.kind == "record", !itemLeading {
            return target.route + " "
        }
        return target.route
    }

    /// Bob's route-menu label for a cached record target. Ordinary rows keep
    /// their target label.
    public static func label(for target: CaptureTarget) -> String {
        guard target.kind == "record" else {
            return target.label
        }
        let base = target.label.lowercased()
        let count = target.count ?? 0
        if let emoji = target.emoji, !emoji.isEmpty {
            return "\(emoji) New \(base) · \(count)"
        }
        return "New \(base) · \(count)"
    }

    /// Follow-up request for a cached record row. Ordinary rows have none.
    public static func continuation(
        for target: CaptureTarget,
        replacementStart: Int,
        itemLeading: Bool
    ) -> CaptureRecordContinuation? {
        guard target.kind == "record" else {
            return nil
        }
        let insertion = insertion(for: target, itemLeading: itemLeading)
        return CaptureRecordContinuation(
            cursor: replacementStart + insertion.utf8.count,
            nextMissingField: !itemLeading
        )
    }
}

// MARK: - Bare-album refusal rewrite

/// The `album_holds_no_tasks` refusal's one-key `@<stem>/` rewrite.
/// Bob authors the diagnostic (and its rewrite) on a bare album task
/// home such as `Blaze @eat`; the footer offers the rewrite as a
/// button, mirroring the merge-in refusal card's one-button-per-rewrite
/// shape. Nil unless the current parse carries that exact error with
/// a nonempty replacement, so unrelated diagnostics and older Bob
/// keep the plain status text.
public enum CaptureBareAlbumRefusal {
    public static let code = "album_holds_no_tasks"

    public static func rewrite(
        in parse: CaptureParseResponse?
    ) -> CaptureDiagnosticRewrite? {
        guard
            let rewrite = parse?.diagnostics.first(where: {
                $0.code == code && $0.severity == "error"
            })?.rewrite,
            !rewrite.replacement.isEmpty
        else {
            return nil
        }
        return rewrite
    }
}

// MARK: - Completion surface and editor route adornments

/// Where a completion on a record draft may be accepted. Card value/field
/// lists render on the Record Card; editor lists take its slot and accept
/// Tab and Return. Other record contexts (especially `record_target`) use
/// the generic list, but keep Tab for the first missing field.
public enum CaptureRecordCompletionSurface: Equatable, Sendable {
    case none
    case cardValue
    case cardField
    case recordRefList
    case genericFallback
    case editorList

    public static func make(
        context: String?,
        candidateCount: Int,
        snapshotCurrent: Bool,
        isRecordCompletion: Bool,
        editorListVisible: Bool = false
    ) -> CaptureRecordCompletionSurface {
        // Ordinary lists follow editor visibility, including while refreshed
        // analysis is pending; they have no record completion snapshot.
        if !isRecordCompletion {
            return editorListVisible ? .editorList : .none
        }
        guard snapshotCurrent, candidateCount > 0 else {
            return .none
        }
        switch context {
        case "record_value":
            return .cardValue
        case "record_field":
            return .cardField
        case "record_ref":
            return .recordRefList
        default:
            return .genericFallback
        }
    }

    public var listVisibleOnCard: Bool {
        self == .cardValue || self == .cardField
    }

    public var showsGenericFallback: Bool {
        self == .recordRefList || self == .genericFallback || self == .editorList
    }

    public var tabAcceptsVisibleList: Bool {
        listVisibleOnCard || self == .recordRefList || self == .editorList
    }
}

/// Parse-apply helpers for resetting panel status to Ready. They do not
/// decide Record Card footer refusal color; the model flag does.
public enum CaptureRecordFooterMessage: Equatable, Sendable {
    public static func isOrdinaryStatus(_ text: String) -> Bool {
        if text.isEmpty { return true }
        if text == "Ready" { return true }
        if text == "Target cache stale" { return true }
        if text.hasSuffix("\u{2026}") { return true }
        return false
    }

    public static func isSupersedable(_ text: String) -> Bool {
        if isOrdinaryStatus(text) { return true }
        if text.hasPrefix("Needs ") { return true }
        if text.hasSuffix(" is stale") { return true }
        return false
    }

    public static func copy(
        statusText: String,
        statusIsRefusal: Bool,
        errorDiagnostic: String?,
        footerHint: String
    ) -> (text: String, isRefusal: Bool) {
        if statusIsRefusal, !statusText.isEmpty {
            return (statusText, true)
        }
        if let errorDiagnostic {
            return (errorDiagnostic, true)
        }
        return (footerHint, false)
    }
}

/// Presentation-only type emoji for a `record_route` span. Never inserted
/// into the draft; the editor overlays it at the route-start glyph.
public struct CaptureRecordRouteAdornment: Equatable, Sendable, Identifiable {
    public let start: Int
    public let end: Int
    public let emoji: String

    public var id: Int { start }

    public init(start: Int, end: Int, emoji: String) {
        self.start = start
        self.end = end
        self.emoji = emoji
    }

    /// One adornment per `record_route` whose owning item reports an emoji.
    /// Absent metadata yields no overlay. Two record types in one draft
    /// yield two adornments.
    public static func all(in parse: CaptureParseResponse) -> [CaptureRecordRouteAdornment] {
        parse.spans.compactMap { span in
            guard span.kind == "record_route" else {
                return nil
            }
            guard let emoji = CaptureRecordPresentation.record(matching: span, in: parse)?.emoji,
                !emoji.isEmpty
            else {
                return nil
            }
            return CaptureRecordRouteAdornment(start: span.start, end: span.end, emoji: emoji)
        }
    }
}

/// Wrapping monospace (line, column) for a UTF-8 byte offset, used to
/// place route-emoji overlays without mutating the draft.
public struct CaptureMonospaceGlyphOrigin: Equatable, Sendable {
    public let line: Int
    public let column: Int

    public init(line: Int, column: Int) {
        self.line = line
        self.column = column
    }

    /// Walks whole characters so a mid-character offset returns nil.
    public static func wrappingOrigin(
        utf8Offset: Int,
        in draft: String,
        charsPerLine: Int
    ) -> CaptureMonospaceGlyphOrigin? {
        guard utf8Offset >= 0, charsPerLine > 0 else {
            return nil
        }
        var remaining = utf8Offset
        var line = 0
        var column = 0
        var index = draft.startIndex
        while remaining > 0, index < draft.endIndex {
            let character = draft[index]
            let width = String(character).utf8.count
            guard width <= remaining else {
                return nil
            }
            remaining -= width
            if character == "\n" {
                line += 1
                column = 0
            } else {
                column += 1
                if column >= charsPerLine {
                    line += 1
                    column = 0
                }
            }
            index = draft.index(after: index)
        }
        return remaining == 0 ? CaptureMonospaceGlyphOrigin(line: line, column: column) : nil
    }
}
