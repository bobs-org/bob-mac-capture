import Foundation

/// How well a typed term names one of a task's agent IDs. Bob's
/// `docs/agents.md#agent-id-rank` owns the table, and bob, the Obsidian
/// plugins, and this app each run its shared vectors:
///
/// 6 is the ID, 5 the ID plus a child or role suffix, 4 a start that reaches
/// the number, 3 the number, 2 its start, and 1 a start of the project part.
/// Scattered letters never match an ID.
public enum AgentIDMatcher: Sendable {
    public struct Match: Equatable, Sendable {
        public let score: Int
        /// Matched `Character` offsets of the ID: all of it for a score of 5.
        public let range: Range<Int>

        public init(score: Int, range: Range<Int>) {
            self.score = score
            self.range = range
        }
    }

    /// Scores from here up name one agent, so they lead a picker's own order.
    public static let strongScore = 4

    /// The mark that starts an agent link's alias.
    static let robot = "🤖"

    public static func match(term: String, id: String) -> Match? {
        AgentIDField(id).match(Array(FuzzyMatcher.folded(term)))
    }

    /// A query's terms without a lone robot, so a pasted `🤖 sase-281`
    /// searches for `sase-281`.
    static func terms(_ tokens: [String]) -> [String] {
        tokens.filter { $0 != robot }
    }
}

/// One agent ID, folded once per snapshot.
struct AgentIDField: Sendable {
    let text: String
    let field: FuzzyField
    /// Where the number starts: 0 for an ID that is only a number.
    private let numberStart: Int

    init(_ text: String) {
        self.text = text
        let field = FuzzyField(text)
        self.field = field
        let id = field.folded
        var start = 0
        for index in id.indices {
            if id[index] == "." {
                break
            }
            guard id[index] == "-" else {
                continue
            }
            if index + 1 < id.count, id[index + 1] == "-" {
                break
            }
            start = index + 1
        }
        self.numberStart = start
    }

    func match(_ term: [Character]) -> AgentIDMatcher.Match? {
        let id = field.folded
        guard let first = term.first, let idFirst = id.first else {
            return nil
        }
        if first == idFirst {
            if term == id {
                return AgentIDMatcher.Match(score: 6, range: 0..<id.count)
            }
            if term.count > id.count, term.starts(with: id) {
                let rest = term[id.count...]
                let isSuffix = rest.first == "." || rest.starts(with: ["-", "-"]) || rest == ["-"]
                return isSuffix ? AgentIDMatcher.Match(score: 5, range: 0..<id.count) : nil
            }
            if numberStart > 0, id.starts(with: term) {
                return AgentIDMatcher.Match(
                    score: term.count > numberStart ? 4 : 1, range: 0..<term.count)
            }
        }
        let number = id[numberStart...]
        guard number.first == first, number.starts(with: term) else {
            return nil
        }
        return AgentIDMatcher.Match(
            score: number.count == term.count ? 3 : 2,
            range: numberStart..<(numberStart + term.count))
    }
}

/// A task's agent IDs in Bob's order, ready to rank against each keystroke.
struct AgentIDIndex: Sendable {
    /// An ID counts like a block ID beside the title's 100.
    private static let weight = 90

    let fields: [AgentIDField]

    init(_ ids: [String]) {
        self.fields = ids.map(AgentIDField.init)
    }

    /// The best ID for a folded term; Bob's order breaks a tie.
    func best(for term: String) -> (index: Int, match: AgentIDMatcher.Match)? {
        guard !fields.isEmpty else {
            return nil
        }
        let wanted = Array(term)
        var best: (index: Int, match: AgentIDMatcher.Match)?
        for (index, field) in fields.enumerated() {
            if let match = field.match(wanted), match.score > (best?.match.score ?? 0) {
                best = (index, match)
            }
        }
        return best
    }

    /// The matched part's ordinary fuzzy score, so an ID term adds to a row's
    /// total on the same scale as its other fields.
    func fuzzyScore(index: Int, match: AgentIDMatcher.Match) -> Int {
        let field = fields[index].field
        let matched = String(field.folded[match.range])
        let score = FuzzyMatcher.matchPreFolded(token: matched, in: field)?.score ?? 0
        return score * Self.weight / 100
    }
}

/// The agent ID a filter matched on one row, with the `Character` ranges of
/// `id` to highlight.
public struct CaptureAgentIDMatch: Equatable, Sendable {
    public let id: String
    public let ranges: [Range<Int>]

    public init(id: String, ranges: [Range<Int>]) {
        self.id = id
        self.ranges = ranges
    }

    /// Heard after the title.
    public var spokenText: String {
        "agent \(id)"
    }
}

/// Which of a query's terms a row's agent IDs won.
struct AgentMatchTally: Sendable {
    /// The strongest ID score of 4 to 6, or 0. It decides a row's place
    /// before the term total.
    private(set) var strongest = 0
    private var wins: [(index: Int, match: AgentIDMatcher.Match)] = []

    /// The score `term` earns through an ID, or nil when the row's ordinary
    /// field keeps it. A field wins a tie with a weak ID match.
    mutating func take(
        _ term: String,
        from ids: AgentIDIndex,
        against fieldScore: Int?
    ) -> Int? {
        guard let best = ids.best(for: term) else {
            return nil
        }
        let score = ids.fuzzyScore(index: best.index, match: best.match)
        let isStrong = best.match.score >= AgentIDMatcher.strongScore
        if !isStrong, let fieldScore, fieldScore >= score {
            return nil
        }
        if isStrong {
            strongest = max(strongest, best.match.score)
        }
        wins.append(best)
        return max(score, fieldScore ?? 0)
    }

    /// The strongest ID that won a term, with every part of it that matched.
    func shownMatch(in ids: AgentIDIndex) -> CaptureAgentIDMatch? {
        guard
            let shown = wins.min(by: {
                ($1.match.score, $0.index) < ($0.match.score, $1.index)
            })
        else {
            return nil
        }
        let offsets = wins.filter { $0.index == shown.index }.flatMap { Array($0.match.range) }
        return CaptureAgentIDMatch(
            id: ids.fields[shown.index].text,
            ranges: ActiveTaskMatchHighlights.coalesced(offsets))
    }
}

/// The agent beside a picker row's title. Its link is out of the title, so
/// a long title can shrink without hiding the ID that matched.
public struct CapturePickerRowAgent: Equatable, Sendable {
    /// The link's own words (`🤖 sase-281`), shown at rest.
    public let label: String?
    /// The title with its agent link in place, for text that must not change
    /// because of a search.
    public let fullTitle: String?
    /// The ID the filter matched. It takes the label's place.
    public let match: CaptureAgentIDMatch?

    public init(
        label: String? = nil,
        fullTitle: String? = nil,
        match: CaptureAgentIDMatch? = nil
    ) {
        self.label = label
        self.fullTitle = fullTitle
        self.match = match
    }
}

/// A task title as every task picker shows and searches it: the agent links
/// Bob named in `agent_ids` come out, and the IDs get a field of their own.
/// An older Bob sends no IDs, so its links stay searchable in the title; when
/// `marks` are present without `agent_ids`, agent mark labels are indexed once
/// per snapshot as a low-priority fallback below title matches.
struct TaskPickerTitle: Sendable {
    /// Weight for the agent-mark label fallback (used only when `agent_ids` is
    /// empty), strictly below title, block ID, route, and section matches.
    static let agentLabelWeight = 35

    let display: TaskDisplayText
    let field: FuzzyField
    let agentIDs: AgentIDIndex
    /// Indexed once per snapshot from drawable `.agent` mark labels only when
    /// `agent_ids` is empty. Never supplies `CaptureAgentIDMatch` IDs.
    let agentLabelField: FuzzyField?
    let rawMarks: [CaptureTaskMark]
    private let label: String?
    private let fullTitle: String?

    init(text: String, agentIDs: [String], marks: [CaptureTaskMark] = []) {
        let split = AgentLinkSplit(text, agentIDs: agentIDs)
        let display = TaskDisplayText(parsing: split.title)
        self.display = display
        self.field = FuzzyField(display.text, limit: FuzzyMatcher.maxTaskTitleLength)
        self.agentIDs = AgentIDIndex(agentIDs)
        self.rawMarks = marks
        self.label = split.label
        self.fullTitle = split.label == nil ? nil : TaskDisplayText(parsing: text).text
        if agentIDs.isEmpty {
            let labels = marks.compactMap { mark -> String? in
                guard mark.kind == .agent, mark.isDrawable, !mark.label.isEmpty else {
                    return nil
                }
                return mark.label
            }
            self.agentLabelField = labels.isEmpty ? nil : FuzzyField(labels.joined(separator: " "))
        } else {
            self.agentLabelField = nil
        }
    }

    /// Drawable marks resolved at `now`, sorted stably by catalog `order`.
    func displayMarks(at now: Date?) -> [CaptureTaskMark] {
        CaptureTaskMark.resolveForDisplay(rawMarks, at: now)
    }

    /// The row's agent, or nil when the row has nothing to show for one.
    /// When a drawable `.agent` mark is present, it takes the place of a raw
    /// text link label while preserving any matched ID.
    func rowAgent(
        _ tally: AgentMatchTally,
        marks: [CaptureTaskMark] = []
    ) -> CapturePickerRowAgent? {
        let match = tally.shownMatch(in: agentIDs)
        let hasAgentMark = marks.contains { $0.kind == .agent && $0.isDrawable }
        let effectiveLabel = hasAgentMark ? nil : label
        let effectiveFullTitle = hasAgentMark ? nil : fullTitle
        guard effectiveLabel != nil || match != nil else {
            return nil
        }
        return CapturePickerRowAgent(
            label: effectiveLabel, fullTitle: effectiveFullTitle, match: match)
    }

    /// The title for VoiceOver, then any matched agent ID, then each drawable
    /// mark's label in display order.
    func spokenParts(
        _ agent: CapturePickerRowAgent?,
        marks: [CaptureTaskMark] = []
    ) -> [String] {
        var parts: [String]
        if let match = agent?.match {
            parts = [display.text, match.spokenText]
        } else {
            parts = [agent?.fullTitle ?? display.text]
        }
        for mark in marks where mark.isDrawable {
            parts.append(mark.label)
        }
        return parts
    }
}

/// Task text without the links to its agents.
struct AgentLinkSplit: Equatable, Sendable {
    let title: String
    /// The removed links' display words, nil when none were removed.
    let label: String?

    init(_ text: String, agentIDs: [String]) {
        guard !agentIDs.isEmpty, text.contains("[[") else {
            self.title = text
            self.label = nil
            return
        }
        let known = Set(agentIDs.map { FuzzyMatcher.folded($0) })
        let chars = Array(text)
        var title: [Character] = []
        var labels: [String] = []
        var index = 0
        while index < chars.count {
            if chars[index] == "`" {
                let end = Self.codeSpanEnd(in: chars, from: index)
                title += chars[index..<end]
                index = end
                continue
            }
            guard chars[index] == "[", index + 1 < chars.count, chars[index + 1] == "[",
                let close = Self.linkClose(in: chars, from: index + 2)
            else {
                title.append(chars[index])
                index += 1
                continue
            }
            let isEmbed = index > 0 && chars[index - 1] == "!"
            if !isEmbed, let label = Self.agentLabel(String(chars[(index + 2)..<close]), known) {
                labels.append(label)
                if title.last == " " {
                    title.removeLast()
                }
            } else {
                title += chars[index..<(close + 2)]
            }
            index = close + 2
        }
        let trimmed = String(title).trimmingCharacters(in: .whitespaces)
        guard !labels.isEmpty, !trimmed.isEmpty else {
            self.title = text
            self.label = nil
            return
        }
        self.title = trimmed
        self.label = labels.joined(separator: " ")
    }

    /// The words an agent link shows, or nil for any other link. The link
    /// must sit in a folder and name one of the task's IDs, by file or alias.
    private static func agentLabel(_ inner: String, _ known: Set<String>) -> String? {
        let parts = inner.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        let target = parts[0].prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces)
        let path = target.split(separator: "/")
        guard path.count > 1, var stem = path.last.map(String.init) else {
            return nil
        }
        if stem.hasSuffix(".md") {
            stem.removeLast(3)
        }
        let alias = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
        var name = alias
        if name.hasPrefix(AgentIDMatcher.robot) {
            name.removeFirst()
        }
        name = name.trimmingCharacters(in: .whitespaces)
        guard known.contains(FuzzyMatcher.folded(stem)) || known.contains(FuzzyMatcher.folded(name))
        else {
            return nil
        }
        return alias.isEmpty ? target : alias
    }

    private static func linkClose(in chars: [Character], from start: Int) -> Int? {
        var index = start
        while index + 1 < chars.count {
            if chars[index] == "]", chars[index + 1] == "]" {
                return index
            }
            index += 1
        }
        return nil
    }

    /// Just past the code span that opens at `start`, or past its backticks
    /// when nothing closes them.
    private static func codeSpanEnd(in chars: [Character], from start: Int) -> Int {
        func runEnd(_ from: Int) -> Int {
            var end = from
            while end < chars.count, chars[end] == "`" {
                end += 1
            }
            return end
        }
        let open = runEnd(start)
        var index = open
        while index < chars.count {
            guard chars[index] == "`" else {
                index += 1
                continue
            }
            let end = runEnd(index)
            if end - index == open - start {
                return end
            }
            index = end
        }
        return open
    }
}

/// How one row answers a filter that is compared with each field as a whole,
/// as the Move and Pull-In cards do. A filter that names one of the task's
/// agent IDs is read term by term instead, and every term must match.
struct AgentFilterMatch: Equatable, Sendable {
    /// The strongest ID score of 4 to 6, or 0.
    let strongest: Int
    /// What the row shows for an ID match.
    let agent: CaptureAgentIDMatch?
    /// `Character` ranges of the title to highlight.
    let titleRanges: [Range<Int>]

    /// Nil when the row does not match. `title` is searched and highlighted;
    /// `fields` are only searched.
    init?(
        filter: String,
        title: String,
        fields: [String],
        ids: AgentIDIndex
    ) {
        let terms = AgentIDMatcher.terms(
            filter.split(whereSeparator: { $0.isWhitespace }).map(String.init))
        // Only a pasted robot needs the filter rebuilt from its terms.
        let whole =
            filter.contains(AgentIDMatcher.robot) ? terms.joined(separator: " ") : filter
        func contains(_ text: String) -> Bool {
            title.localizedCaseInsensitiveContains(text)
                || fields.contains { $0.localizedCaseInsensitiveContains(text) }
        }
        var tally = AgentMatchTally()
        var titleTerms: [String] = []
        var namesID = false
        var matchesEveryTerm = true
        for term in terms {
            let folded = FuzzyMatcher.folded(term)
            namesID = namesID || ids.best(for: folded) != nil
            // Any ordinary field beats a weak ID match.
            let inField = contains(term)
            if tally.take(folded, from: ids, against: inField ? Int.max : nil) != nil {
                continue
            }
            if inField {
                titleTerms.append(term)
            } else {
                matchesEveryTerm = false
                break
            }
        }
        if namesID, matchesEveryTerm {
            self.strongest = tally.strongest
            self.agent = tally.shownMatch(in: ids)
            self.titleRanges = titleTerms.compactMap { Self.range(of: $0, in: title) }
        } else if whole.isEmpty || (terms == [whole] ? matchesEveryTerm : contains(whole)) {
            self.strongest = 0
            self.agent = nil
            self.titleRanges = Self.range(of: whole, in: title).map { [$0] } ?? []
        } else {
            return nil
        }
    }

    private static func range(of text: String, in title: String) -> Range<Int>? {
        guard !text.isEmpty, let range = title.range(of: text, options: .caseInsensitive) else {
            return nil
        }
        let start = title.distance(from: title.startIndex, to: range.lowerBound)
        return start..<(start + title.distance(from: range.lowerBound, to: range.upperBound))
    }
}

/// One Move or Pull-In card row under the card's filter: whether it matches,
/// its title without the agent link, and the agent beside it.
public struct AgentFilterRow: Equatable, Sendable {
    public let title: String
    public let segments: [TaskDisplaySegment]
    /// `Character` ranges of `title` to highlight.
    public let titleRanges: [Range<Int>]
    public let agent: CapturePickerRowAgent?
    /// True for an empty filter, too.
    public let matches: Bool
    /// The strongest ID score of 4 to 6, or 0. The best one leads.
    public let strongest: Int

    /// The title for VoiceOver, then the agent that matched.
    public var spokenTitle: String {
        guard let match = agent?.match else {
            return agent?.fullTitle ?? title
        }
        return "\(title), \(match.spokenText)"
    }
}

/// The Move or Pull-In card's rows, read once per snapshot and matched once
/// per filter, so drawing and arrow keys only look a row up.
public struct AgentFilterIndex: Equatable, Sendable {
    private struct Entry: Sendable {
        let key: String
        let title: String
        let segments: [TaskDisplaySegment]
        let label: String?
        let fullTitle: String?
        let fields: [String]
        let ids: AgentIDIndex

        func row(_ filter: String) -> AgentFilterRow {
            let match =
                filter.isEmpty
                ? nil : AgentFilterMatch(filter: filter, title: title, fields: fields, ids: ids)
            let agent = match?.agent
            return AgentFilterRow(
                title: title,
                segments: segments,
                titleRanges: match?.titleRanges ?? [],
                agent: label == nil && agent == nil
                    ? nil : CapturePickerRowAgent(label: label, fullTitle: fullTitle, match: agent),
                matches: filter.isEmpty || match != nil,
                strongest: match?.strongest ?? 0)
        }
    }

    private var entries: [Entry] = []
    private var rows: [String: AgentFilterRow] = [:]

    public init() {}

    /// Adds a row at rest. `fields` are searched beside the title. `styled`
    /// reads links and code in `text` the way the pickers draw them.
    public mutating func add(
        key: String,
        text: String,
        agentIDs: [String],
        fields: [String],
        styled: Bool
    ) {
        let split = AgentLinkSplit(text, agentIDs: agentIDs)
        let display = styled ? TaskDisplayText(parsing: split.title) : nil
        let entry = Entry(
            key: key,
            title: display?.text ?? split.title,
            segments: display?.segments ?? [],
            label: split.label,
            fullTitle: split.label == nil ? nil : text,
            // What a link hides stays searchable.
            fields: (styled ? [split.title] : []) + fields,
            ids: AgentIDIndex(agentIDs))
        entries.append(entry)
        rows[key] = entry.row("")
    }

    public mutating func apply(filter: String) {
        for entry in entries {
            rows[entry.key] = entry.row(filter)
        }
    }

    /// The row under the applied filter. A key never added has only its text.
    public subscript(key: String, text text: String) -> AgentFilterRow {
        rows[key]
            ?? AgentFilterRow(
                title: text, segments: [], titleRanges: [], agent: nil, matches: true, strongest: 0)
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.rows == rhs.rows
    }
}
