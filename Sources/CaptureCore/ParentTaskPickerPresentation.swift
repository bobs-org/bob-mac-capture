import Foundation

/// Whether a parent-task picker session searches one note or every capture
/// note. Wire values match Bob's `picker.scope`.
public enum ParentTaskPickerScope: String, Equatable, Sendable {
    case note
    case vault
}

/// Why the parent-task completion is open. Bob continues to return the
/// shared `task_parent` wire context; capture-parse's merge-in metadata gives
/// the client the distinct presentation role without re-parsing the draft.
public enum ParentTaskPickerRole: Equatable, Sendable {
    case append
    case mergeIn(targetTitle: String)
}

/// Server-authored parent-task picker context: scoped `@route+` vs vault-wide
/// `+`, the capsule token, highlight and Backspace ranges, optional
/// lone-plus operator-continuation keys and aliases, and an optional
/// accept-and-continue suffix. Swift never classifies capture syntax from
/// these fields; it only routes them.
public struct ParentTaskPickerContext: Equatable, Sendable {
    public let role: ParentTaskPickerRole
    public let scope: ParentTaskPickerScope
    public let scopeToken: String
    public let noteTarget: String?
    public let markerRange: CaptureRange
    public let triggerRemovalRange: CaptureRange
    public let actionContinuationKeys: [String]
    public let actionContinuationAliases: [String: String]
    public let continuation: String?
    public let relationship: CapturePickerRelationship?

    public init(
        scope: ParentTaskPickerScope,
        scopeToken: String,
        noteTarget: String? = nil,
        markerRange: CaptureRange,
        triggerRemovalRange: CaptureRange,
        actionContinuationKeys: [String] = [],
        actionContinuationAliases: [String: String] = [:],
        continuation: String? = nil,
        relationship: CapturePickerRelationship? = nil,
        role: ParentTaskPickerRole = .append
    ) {
        self.role = role
        self.scope = scope
        self.scopeToken = scopeToken
        self.noteTarget = noteTarget
        self.markerRange = markerRange
        self.triggerRemovalRange = triggerRemovalRange
        self.actionContinuationKeys = actionContinuationKeys
        self.actionContinuationAliases = actionContinuationAliases
        self.continuation = continuation
        self.relationship = relationship
    }

    public var isVault: Bool {
        scope == .vault
    }

    public var mergeInTargetTitle: String? {
        guard case .mergeIn(let targetTitle) = role else {
            return nil
        }
        return targetTitle
    }

    /// Picker header rendered for merge-in source selection.
    public var pickerTitle: String? {
        guard let mergeInTargetTitle else {
            return nil
        }
        return "⤵ Merge into “\(mergeInTargetTitle)”"
    }

    public func asMergeInSource(targetTitle: String) -> ParentTaskPickerContext {
        ParentTaskPickerContext(
            scope: scope,
            scopeToken: scopeToken,
            noteTarget: noteTarget,
            markerRange: markerRange,
            triggerRemovalRange: triggerRemovalRange,
            actionContinuationKeys: actionContinuationKeys,
            actionContinuationAliases: actionContinuationAliases,
            continuation: continuation,
            relationship: relationship,
            role: .mergeIn(targetTitle: targetTitle)
        )
    }

    /// Dual-use lone `+` only: Bob listed keys that continue a Pomodoro
    /// operator instead of filtering.
    public var isLonePlusOperator: Bool {
        !actionContinuationKeys.isEmpty
    }

    /// Note filename for the scope capsule and empty state (`cash.md`).
    public var noteFileName: String {
        if let noteTarget, !noteTarget.isEmpty {
            return noteTarget
        }
        return "this note"
    }

    public var isOwnerMode: Bool {
        if let relationship, !relationship.isEmpty {
            return true
        }
        return false
    }

    public static func vault(
        markerRange: CaptureRange,
        actionContinuationKeys: [String] = [],
        actionContinuationAliases: [String: String] = [:],
        continuation: String? = nil,
        relationship: CapturePickerRelationship? = nil
    ) -> ParentTaskPickerContext {
        ParentTaskPickerContext(
            scope: .vault,
            scopeToken: "+",
            noteTarget: nil,
            markerRange: markerRange,
            triggerRemovalRange: markerRange,
            actionContinuationKeys: actionContinuationKeys,
            actionContinuationAliases: actionContinuationAliases,
            continuation: continuation,
            relationship: relationship
        )
    }

    public static func note(
        route: String,
        noteTarget: String,
        markerRange: CaptureRange,
        triggerRemovalRange: CaptureRange,
        continuation: String? = nil,
        relationship: CapturePickerRelationship? = nil
    ) -> ParentTaskPickerContext {
        ParentTaskPickerContext(
            scope: .note,
            scopeToken: "@\(route)+",
            noteTarget: noteTarget,
            markerRange: markerRange,
            triggerRemovalRange: triggerRemovalRange,
            continuation: continuation,
            relationship: relationship
        )
    }
}

/// Server-authored move picker context for `project_task_move`: the move
/// sigil (`^` or `:`), the parent note filename (`cash.md`), the new-note
/// destination (`cash_goog_exit.md`), and Bob's shift-return continuation.
/// Swift never parses the draft from these keys; it only routes and inserts.
public struct ProjectTaskMovePickerContext: Equatable, Sendable {
    public let scopeToken: String
    public let noteTarget: String?
    public let destination: String?
    public let continuation: String?
    public let markerRange: CaptureRange
    public let triggerRemovalRange: CaptureRange
    public let openCount: Int?
    /// Bob's keys that extend the move marker instead of filtering. The
    /// `- ^^` choice marker currently advertises a second caret.
    public let actionContinuationKeys: [String]
    /// Bob's alias map for those keys (for example `{".": "^"}` on a lone
    /// `- ^`). Older Bob omits it.
    public let actionContinuationAliases: [String: String]

    public init(
        scopeToken: String,
        noteTarget: String? = nil,
        destination: String? = nil,
        continuation: String? = nil,
        markerRange: CaptureRange,
        triggerRemovalRange: CaptureRange,
        openCount: Int? = nil,
        actionContinuationKeys: [String] = [],
        actionContinuationAliases: [String: String] = [:]
    ) {
        self.scopeToken = scopeToken
        self.noteTarget = noteTarget
        self.destination = destination
        self.continuation = continuation
        self.markerRange = markerRange
        self.triggerRemovalRange = triggerRemovalRange
        self.openCount = openCount
        self.actionContinuationKeys = actionContinuationKeys
        self.actionContinuationAliases = actionContinuationAliases
    }

    /// True when the `:` lane also links (Move & link).
    public var isLinkMove: Bool {
        scopeToken == ":"
    }

    /// Parent filename for the scope capsule and empty state (`cash.md`).
    public var noteFileName: String {
        if let noteTarget, !noteTarget.isEmpty {
            return noteTarget
        }
        return "this note"
    }

    /// Destination filename for the picker title (`cash_goog_exit.md`).
    public var destinationFileName: String? {
        guard let destination, !destination.isEmpty else {
            return nil
        }
        return destination
    }

    /// Picker title: `Move into <destination>` or `Move & link into <destination>`.
    public var pickerTitle: String {
        if let destinationFileName {
            return isLinkMove ? "Move & link into \(destinationFileName)" : "Move into \(destinationFileName)"
        }
        return isLinkMove ? "Move & link" : "Move"
    }

    /// Trailing header: `from <parent> · <open> open` when Bob reported a count.
    public func headerSuffix(openCount: Int?) -> String {
        if let openCount {
            let noun = openCount == 1 ? "1 open" : "\(openCount) open"
            return "from \(noteFileName) · \(noun)"
        }
        return "from \(noteFileName)"
    }

    /// Calm Esc status text that leaves the lone sigil in the draft.
    public var escStatusText: String {
        "Pick a task to move from \(noteFileName), or delete the \(scopeToken)"
    }
}

/// One fetched parent-task snapshot in Bob order, with display text and
/// weighted search fields precomputed so every keystroke filters locally.
/// Vault empty-query rows keep the colon groups; scoped empty-query rows
/// keep document order. Rows are keyed by `"route|ref"` because ID-less
/// rows share Bob's empty replacement.
public struct ParentTaskPickerIndex: Sendable {
    private let entries: [ParentTaskPickerIndexEntry]
    private let pomodoroOrdinals: [Int: Int]
    private let context: ParentTaskPickerContext

    public init(candidates: [CaptureCompletionCandidate], context: ParentTaskPickerContext) {
        self.context = context
        var seen: Set<String> = []
        var entries: [ParentTaskPickerIndexEntry] = []
        for candidate in candidates {
            let key = Self.key(for: candidate)
            if seen.contains(key) {
                continue
            }
            seen.insert(key)
            entries.append(ParentTaskPickerIndexEntry(candidate: candidate, bobIndex: entries.count))
        }
        self.entries = entries
        var ordinals: [Int: Int] = [:]
        for entry in entries {
            guard let line = entry.pomodoroLine, ordinals[line] == nil else {
                continue
            }
            ordinals[line] = ordinals.count + 1
        }
        self.pomodoroOrdinals = ordinals
    }

    static func key(for candidate: CaptureCompletionCandidate) -> String {
        "\(candidate.route ?? "")|\(candidate.taskRef ?? "")"
    }

    public var count: Int {
        entries.count
    }

    public func presentation(filter: String, at now: Date? = nil) -> CapturePickerPresentation {
        let query = FuzzyQuery(filter, leadingSigil: "+")
        let groupedSections =
            context.isVault
            ? groupedRows(at: query.isEmpty ? now : nil)
            : documentOrderRows(at: query.isEmpty ? now : nil)
        let groupedRowCount = groupedSections.reduce(0) { $0 + $1.rows.count }
        let budget: Int
        if entries.isEmpty {
            budget = 4
        } else {
            budget = min(max(groupedRowCount + groupedSections.count, 4), 11)
        }

        if query.isEmpty {
            let ids = groupedSections.flatMap { $0.rows.map(\.id) }
            let byID = Dictionary(
                uniqueKeysWithValues: groupedSections.flatMap(\.rows).map { ($0.id, $0) }
            )
            let countText = countText(for: entries)
            return CapturePickerPresentation(
                mode: .grouped,
                sections: groupedSections,
                orderedRowIDs: ids,
                rowsByID: byID,
                totalCount: entries.count,
                matchCount: entries.count,
                countText: countText,
                emptyState: entries.isEmpty ? emptyCatalogState : nil,
                visibleRowBudget: budget
            )
        }

        let ranked = rank(tokens: query.tokens)
        let rows = ranked.map { scored in
            self.filteredRow(
                for: scored.entry,
                highlights: scored.highlights,
                agent: scored.agent,
                at: now
            )
        }
        let section = CapturePickerSection(
            id: "matches",
            kind: .matches,
            title: "",
            rows: rows
        )
        let ids = rows.map(\.id)
        let byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        let emptyNoun = !entries.isEmpty && entries.allSatisfy {
            $0.candidate.itemKind == "note"
        } ? "notes" : "open tasks"
        return CapturePickerPresentation(
            mode: .filtered,
            sections: [section],
            orderedRowIDs: ids,
            rowsByID: byID,
            totalCount: entries.count,
            matchCount: rows.count,
            countText: "\(rows.count) of \(entries.count)",
            emptyState: rows.isEmpty
                ? .noMatches(query: filter, noun: emptyNoun)
                : nil,
            visibleRowBudget: budget
        )
    }

    public func actionLine(for row: CapturePickerRow) -> String {
        if let insertion = row.insertion {
            return "Inserts \(insertion)"
        }
        if let pending = row.pendingBlockID {
            if let first = pending.suggestions.first {
                let noun = row.glyph == .note ? "note" : "task"
                return "↩ adds ^\(first) to \(pending.route).md, then inserts @\(pending.route)+\(first) for the \(noun)"
            }
            return row.glyph == .note
                ? "↩ names this note, then inserts @route+id"
                : "↩ names this task, then inserts @route+id"
        }
        if let badge = row.badgeText, !badge.isEmpty {
            return badge
        }
        return row.glyph == .note
            ? "↩ names this note, then inserts @route+id"
            : "↩ names this task, then inserts @route+id"
    }

    public static func headerTitle(relationship: CapturePickerRelationship) -> String {
        CaptureRelationshipCopy.parentPickerTitle(relationship: relationship)
    }

    private var emptyCatalogState: CapturePickerEmptyState {
        if context.isVault {
            return .noCaptureNoteTasks
        }
        return .noTasksInNote(context.noteFileName)
    }

    private func documentOrderRows(at now: Date?) -> [CapturePickerSection] {
        let rows = entries.map { groupedNoteRow(for: $0, at: now) }
        return [
            CapturePickerSection(
                id: "document",
                kind: .matches,
                title: "",
                rows: rows
            ),
        ]
    }

    private func groupedRows(at now: Date?) -> [CapturePickerSection] {
        var pomodoroOrder: [Int] = []
        var pomodoroRows: [Int: [CapturePickerRow]] = [:]
        var inProgress: [CapturePickerRow] = []
        var next: [CapturePickerRow] = []
        var noteOrder: [String] = []
        var noteRows: [String: [CapturePickerRow]] = [:]
        var noteEntries: [String: [ParentTaskPickerIndexEntry]] = [:]
        var noteKinds: [String: String?] = [:]
        for entry in entries {
            switch entry.group {
            case .queued where entry.pomodoroLine != nil:
                let line = entry.pomodoroLine!
                if pomodoroRows[line] == nil {
                    pomodoroOrder.append(line)
                    pomodoroRows[line] = []
                }
                pomodoroRows[line]!.append(groupedRow(for: entry, at: now))
            case .inProgress:
                inProgress.append(groupedRow(for: entry, at: now))
            case .next:
                next.append(groupedRow(for: entry, at: now))
            case .queued, .note:
                let route = entry.route ?? "Unknown"
                noteEntries[route, default: []].append(entry)
                if noteRows[route] == nil {
                    noteOrder.append(route)
                    noteRows[route] = []
                    noteKinds[route] = entry.candidate.noteKind
                }
                noteRows[route]!.append(groupedNoteRow(for: entry, at: now))
            }
        }
        var sections: [CapturePickerSection] = []
        for line in pomodoroOrder {
            let ordinal = pomodoroOrdinals[line] ?? 0
            let pomodoro = entries.first { $0.pomodoroLine == line }?.pomodoro
            let name = pomodoro?.name.flatMap { $0.isEmpty ? nil : $0 }
            sections.append(CapturePickerSection(
                id: "pomodoro-\(line)",
                kind: .pomodoro,
                title: name ?? "Unnamed Pomodoro",
                timeRangeText: pomodoro?.timeRange.map { ActiveTaskPickerIndex.formattedTimeRange($0) },
                ordinal: ordinal,
                isCurrent: pomodoro?.isCurrent ?? false,
                rows: pomodoroRows[line] ?? []
            ))
        }
        if !inProgress.isEmpty {
            sections.append(CapturePickerSection(
                id: "unqueued-in-progress",
                kind: .unqueuedInProgress,
                title: "In Progress",
                rows: inProgress
            ))
        }
        if !next.isEmpty {
            sections.append(CapturePickerSection(
                id: "unqueued-next",
                kind: .unqueuedNext,
                title: "Next",
                rows: next
            ))
        }
        for route in noteOrder {
            let routeEntries = noteEntries[route] ?? []
            sections.append(CapturePickerSection(
                id: "note-\(route)",
                kind: .note,
                title: "\(route).md",
                subtitle: Self.noteKindSubtitle(noteKinds[route] ?? nil),
                countText: countText(for: routeEntries),
                rows: noteRows[route] ?? []
            ))
        }
        return sections
    }

    private static func noteKindSubtitle(_ noteKind: String?) -> String? {
        switch noteKind {
        case "inbox":
            return "Inbox"
        case "area":
            return "Area"
        case "project":
            return "Project"
        case "notebook":
            return "Notebook"
        default:
            return nil
        }
    }

    private func countText(for entries: [ParentTaskPickerIndexEntry]) -> String {
        guard !entries.isEmpty else {
            return "0 tasks"
        }
        let allNotes = entries.allSatisfy { $0.candidate.itemKind == "note" }
        let noun = allNotes ? "note" : (entries.allSatisfy { $0.candidate.itemKind != "note" } ? "task" : "item")
        return entries.count == 1 ? "1 \(noun)" : "\(entries.count) \(noun)s"
    }

    private struct RankedEntry {
        let entry: ParentTaskPickerIndexEntry
        let score: Int
        let highlights: ParentTaskMatchHighlights
        let agent: AgentMatchTally
    }

    private func rank(tokens: [String]) -> [RankedEntry] {
        let tokens = AgentIDMatcher.terms(tokens)
        var ranked: [RankedEntry] = []
        for entry in entries {
            var total = 0
            var highlights = ParentTaskMatchHighlights()
            var matchesAll = true
            var agent = AgentMatchTally()
            for token in tokens {
                let fieldMatch = entry.bestFieldMatch(for: token)
                if let score = agent.take(
                    token, from: entry.title.agentIDs, against: fieldMatch?.weightedScore)
                {
                    total += score
                } else if let fieldMatch {
                    total += fieldMatch.weightedScore
                    highlights.add(fieldMatch)
                } else {
                    matchesAll = false
                    break
                }
            }
            if matchesAll {
                ranked.append(
                    RankedEntry(entry: entry, score: total, highlights: highlights, agent: agent))
            }
        }
        return ranked.sorted {
            if $0.agent.strongest != $1.agent.strongest {
                return $0.agent.strongest > $1.agent.strongest
            }
            if $0.score != $1.score {
                return $0.score > $1.score
            }
            return $0.entry.bobIndex < $1.entry.bobIndex
        }
    }

    private func groupedRow(
        for entry: ParentTaskPickerIndexEntry,
        at now: Date?
    ) -> CapturePickerRow {
        baseRow(for: entry, depth: 0, chipText: nil, at: now)
    }

    private func groupedNoteRow(
        for entry: ParentTaskPickerIndexEntry,
        at now: Date?
    ) -> CapturePickerRow {
        baseRow(for: entry, depth: entry.candidate.depth ?? 0, chipText: nil, at: now)
    }

    private func filteredRow(
        for entry: ParentTaskPickerIndexEntry,
        highlights: ParentTaskMatchHighlights,
        agent: AgentMatchTally,
        at now: Date?
    ) -> CapturePickerRow {
        baseRow(
            for: entry,
            depth: 0,
            chipText: chipText(for: entry),
            textMatchRanges: highlights.textRanges,
            routeMatchRanges: highlights.routeRanges,
            blockIDMatchRanges: highlights.blockRanges,
            agent: agent,
            at: now
        )
    }

    private func baseRow(
        for entry: ParentTaskPickerIndexEntry,
        depth: Int,
        chipText: String?,
        textMatchRanges: [Range<Int>] = [],
        routeMatchRanges: [Range<Int>] = [],
        blockIDMatchRanges: [Range<Int>] = [],
        agent tally: AgentMatchTally = AgentMatchTally(),
        at now: Date? = nil
    ) -> CapturePickerRow {
        let marks = entry.title.displayMarks(at: now)
        let agent = entry.title.rowAgent(tally, marks: marks)
        let candidate = entry.candidate
        let pending: CapturePickerPendingBlockID?
        let insertion: String?
        let badge: String?
        if candidate.disabledReason != nil {
            pending = nil
            insertion = nil
            badge = candidate.disabledReason
        } else if candidate.requiresBlockID {
            pending = CapturePickerPendingBlockID(
                route: candidate.route ?? "",
                taskRef: candidate.taskRef ?? "",
                suggestions: candidate.blockIDSuggestions
            )
            insertion = nil
            badge = nil
        } else {
            pending = nil
            insertion = candidate.replacement.isEmpty ? nil : candidate.replacement
            badge = nil
        }
        return CapturePickerRow(
            id: Self.key(for: candidate),
            bobIndex: entry.bobIndex,
            glyph: candidate.itemKind == "note" ? .note : .task(entry.status),
            displayText: entry.display.text,
            textSegments: entry.display.segments,
            textMatchRanges: textMatchRanges,
            agent: agent,
            marks: marks,
            route: candidate.route,
            blockID: entry.effectiveBlockID,
            routeMatchRanges: routeMatchRanges,
            blockIDMatchRanges: blockIDMatchRanges,
            chipText: chipText,
            badgeText: badge,
            depth: depth,
            insertion: insertion,
            pendingBlockID: pending,
            scheduledText: nil,
            pullsForward: false,
            detail: CapturePickerRowDetail(
                statusText: candidate.itemKind == "note" ? "" : entry.status.displayName,
                route: candidate.route,
                section: candidate.section,
                summary: summary(for: entry),
                insertionPrefix: "@"
            ),
            accessibilityLabel: accessibilityLabel(for: entry, agent: agent, marks: marks)
        )
    }

    private func chipText(for entry: ParentTaskPickerIndexEntry) -> String? {
        guard entry.candidate.itemKind != "note" else {
            return nil
        }
        guard let pomodoro = entry.pomodoro else {
            return nil
        }
        let name = pomodoro.name.flatMap { $0.isEmpty ? nil : $0 }
        if pomodoro.isCurrent {
            let label = "Now · \(name ?? "Unnamed Pomodoro")"
            if let raw = pomodoro.timeRange, !raw.isEmpty {
                return "\(label) \(ActiveTaskPickerIndex.formattedTimeRange(raw))"
            }
            return label
        }
        return name ?? "Planned"
    }

    private func summary(for entry: ParentTaskPickerIndexEntry) -> String {
        if let reason = entry.candidate.disabledReason, !reason.isEmpty {
            return reason
        }
        if let detail = entry.candidate.detail, !detail.isEmpty {
            return detail
        }
        if entry.candidate.itemKind == "note" {
            return entry.candidate.summary ?? ""
        }
        return pomodoroSummary(for: entry)
    }

    private func pomodoroSummary(for entry: ParentTaskPickerIndexEntry) -> String {
        guard let pomodoro = entry.pomodoro else {
            return "Not in a Pomodoro"
        }
        let name = pomodoro.name.flatMap { $0.isEmpty ? nil : $0 }
        if pomodoro.isCurrent {
            let label = "Now · \(name ?? "Unnamed Pomodoro")"
            if let raw = pomodoro.timeRange, !raw.isEmpty {
                return "\(label) \(ActiveTaskPickerIndex.formattedTimeRange(raw))"
            }
            return label
        }
        guard let name else {
            return "Queued in an unnamed Pomodoro"
        }
        let ordinal = entry.pomodoroLine.flatMap { pomodoroOrdinals[$0] } ?? 0
        return "Queued in \(name) (#\(ordinal))"
    }

    private func accessibilityLabel(
        for entry: ParentTaskPickerIndexEntry,
        agent: CapturePickerRowAgent?,
        marks: [CaptureTaskMark]
    ) -> String {
        if entry.candidate.itemKind == "note" {
            var parts = [entry.display.text]
            if let route = entry.candidate.route, entry.candidate.requiresBlockID {
                parts.append("Note \(route), needs a block ID")
            } else if let route = entry.candidate.route, let blockID = entry.effectiveBlockID {
                parts.append("Note \(route), block \(blockID)")
            } else if let route = entry.candidate.route {
                parts.append("Note \(route)")
            }
            if let breadcrumb = entry.candidate.breadcrumb, !breadcrumb.isEmpty {
                parts.append(breadcrumb.joined(separator: " › "))
            }
            if let detail = nonempty(entry.candidate.detail) ?? nonempty(entry.candidate.summary) {
                parts.append(detail)
            }
            return parts.joined(separator: ". ") + "."
        }
        let name = entry.candidate.statusName.flatMap { $0.isEmpty ? nil : $0 }
        let statusText = name ?? entry.status.displayName
        var parts = [statusText] + entry.title.spokenParts(agent, marks: marks)
        if let route = entry.candidate.route, let blockID = entry.effectiveBlockID {
            if entry.candidate.requiresBlockID {
                parts.append("Note \(route), suggested block \(blockID)")
            } else {
                parts.append("Note \(route), block \(blockID)")
            }
        } else if let route = entry.candidate.route {
            parts.append("Note \(route)")
        }
        parts.append(summary(for: entry))
        return parts.joined(separator: ". ") + "."
    }

    private func nonempty(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return value
    }
}

private enum ParentTaskGroup: Sendable {
    case queued
    case inProgress
    case next
    case note

    init(wireValue: String?) {
        switch wireValue {
        case "queued":
            self = .queued
        case "in_progress":
            self = .inProgress
        case "next":
            self = .next
        default:
            self = .note
        }
    }
}

private final class ParentTaskPickerIndexEntry: Sendable {
    let candidate: CaptureCompletionCandidate
    let bobIndex: Int
    let title: TaskPickerTitle
    let display: TaskDisplayText
    let status: CapturePickerTaskStatus
    let group: ParentTaskGroup
    let pomodoro: ActiveTaskPomodoro?
    let pomodoroLine: Int?
    let route: String?
    let effectiveBlockID: String?
    let textField: FuzzyField
    let blockField: FuzzyField?
    let combinedField: FuzzyField?
    let combinedRouteLength: Int
    let pomodoroField: FuzzyField?
    let routeField: FuzzyField?
    let sectionField: FuzzyField?
    let statusField: FuzzyField?

    init(candidate: CaptureCompletionCandidate, bobIndex: Int) {
        self.candidate = candidate
        self.bobIndex = bobIndex
        let title = TaskPickerTitle(
            text: candidate.text ?? candidate.replacement,
            agentIDs: candidate.agentIDs,
            marks: candidate.itemKind == "note" ? [] : candidate.marks
        )
        self.title = title
        self.display = title.display
        self.status = CapturePickerTaskStatus(
            symbol: candidate.statusSymbol,
            name: candidate.statusName
        )
        self.group = candidate.itemKind == "note"
            ? .note
            : ParentTaskGroup(wireValue: candidate.group)
        self.pomodoro = candidate.pomodoro
        self.pomodoroLine = candidate.pomodoro?.line
        self.route = candidate.route
        if let blockID = candidate.blockID, !blockID.isEmpty {
            self.effectiveBlockID = blockID
        } else {
            self.effectiveBlockID = candidate.blockIDSuggestions.first
        }
        self.textField = title.field
        if let effectiveBlockID, !effectiveBlockID.isEmpty {
            self.blockField = FuzzyField(effectiveBlockID)
        } else {
            self.blockField = nil
        }
        if let route = candidate.route, !route.isEmpty,
           let effectiveBlockID, !effectiveBlockID.isEmpty
        {
            self.combinedField = FuzzyField("\(route)+\(effectiveBlockID)")
            self.combinedRouteLength = route.count
        } else {
            self.combinedField = nil
            self.combinedRouteLength = 0
        }
        if let name = candidate.pomodoro?.name, !name.isEmpty {
            self.pomodoroField = FuzzyField(name)
        } else {
            self.pomodoroField = nil
        }
        if let route = candidate.route, !route.isEmpty {
            self.routeField = FuzzyField(route)
        } else {
            self.routeField = nil
        }
        if let section = candidate.section, !section.isEmpty {
            self.sectionField = FuzzyField(section)
        } else {
            self.sectionField = nil
        }
        if candidate.itemKind == "note" {
            self.statusField = nil
        } else if let statusName = candidate.statusName, !statusName.isEmpty {
            self.statusField = FuzzyField(statusName)
        } else {
            self.statusField = nil
        }
    }

    func bestFieldMatch(for token: String) -> ParentTaskFieldMatch? {
        var best: ParentTaskFieldMatch?
        func consider(weight: Int, field: FuzzyField?, target: ParentTaskMatchTarget) {
            guard let field,
                  let match = FuzzyMatcher.matchPreFolded(token: token, in: field)
            else {
                return
            }
            let weighted = match.score * weight / 100
            if best == nil || weighted > best!.weightedScore {
                best = ParentTaskFieldMatch(
                    weightedScore: weighted,
                    target: target,
                    positions: match.positions,
                    combinedRouteLength: combinedRouteLength
                )
            }
        }
        consider(weight: 100, field: textField, target: .text)
        consider(weight: 90, field: combinedField, target: .combined)
        consider(weight: 90, field: blockField, target: .blockID)
        consider(weight: 80, field: routeField, target: .route)
        consider(weight: 70, field: pomodoroField, target: .pomodoroName)
        consider(weight: 50, field: statusField, target: .status)
        consider(weight: 40, field: sectionField, target: .section)
        consider(
            weight: TaskPickerTitle.agentLabelWeight,
            field: title.agentLabelField,
            target: .agentLabel
        )
        return best
    }
}

private enum ParentTaskMatchTarget: Sendable {
    case text
    case combined
    case blockID
    case route
    case pomodoroName
    case section
    case status
    case agentLabel
}

private struct ParentTaskFieldMatch: Sendable {
    let weightedScore: Int
    let target: ParentTaskMatchTarget
    let positions: [Int]
    let combinedRouteLength: Int
}

private struct ParentTaskMatchHighlights: Sendable {
    var textPositions: [Int] = []
    var routePositions: [Int] = []
    var blockPositions: [Int] = []

    mutating func add(_ match: ParentTaskFieldMatch) {
        switch match.target {
        case .text:
            textPositions += match.positions
        case .combined:
            for position in match.positions {
                if position < match.combinedRouteLength {
                    routePositions.append(position)
                } else if position > match.combinedRouteLength {
                    blockPositions.append(position - match.combinedRouteLength - 1)
                }
            }
        case .blockID:
            blockPositions += match.positions
        case .route:
            routePositions += match.positions
        case .pomodoroName, .section, .status, .agentLabel:
            break
        }
    }

    var textRanges: [Range<Int>] {
        Self.coalesced(textPositions)
    }

    var routeRanges: [Range<Int>] {
        Self.coalesced(routePositions)
    }

    var blockRanges: [Range<Int>] {
        Self.coalesced(blockPositions)
    }

    static func coalesced(_ positions: [Int]) -> [Range<Int>] {
        let sorted = Array(Set(positions)).sorted()
        var ranges: [Range<Int>] = []
        var start = 0
        while start < sorted.count {
            var end = start
            while end + 1 < sorted.count, sorted[end + 1] == sorted[end] + 1 {
                end += 1
            }
            ranges.append(sorted[start]..<sorted[end] + 1)
            start = end + 1
        }
        return ranges
    }
}
