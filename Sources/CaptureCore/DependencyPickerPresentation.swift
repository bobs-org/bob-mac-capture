import Foundation

/// The shared relationship picker can add prerequisites (`&`), make an
/// existing task depend on the current item (`*`), or author a directed
/// relation (`~` this→that, `~~` that→this).
public enum DependencyPickerDirection: Equatable, Sendable {
    case prerequisite
    case blocks
    case linksTo
    case linkedFrom

    public var leadingSigil: String {
        switch self {
        case .prerequisite:
            return "&"
        case .blocks:
            return "*"
        case .linksTo:
            return "~"
        case .linkedFrom:
            return "~~"
        }
    }

    public var insertionPrefix: String {
        leadingSigil
    }

    public var scopeCaption: String {
        switch self {
        case .prerequisite:
            return "Depends On"
        case .blocks:
            return "Blocks"
        case .linksTo:
            return "Links To"
        case .linkedFrom:
            return "Linked From"
        }
    }

    public var alreadyBadge: String {
        switch self {
        case .prerequisite:
            return "Already added"
        case .blocks:
            return "Already blocked"
        case .linksTo, .linkedFrom:
            return "Already linked"
        }
    }

    public var isRelation: Bool {
        switch self {
        case .linksTo, .linkedFrom:
            return true
        case .prerequisite, .blocks:
            return false
        }
    }
}

/// One fetched `task_dependency` or `blocked_task` snapshot in Bob order, with display text and
/// weighted search fields precomputed so every keystroke filters locally.
/// Presents `CapturePickerPresentation` values for the source-agnostic card.
/// Rows are keyed by `"note_path|ref"` (never by `replacement`, which Bob
/// sends as `""` for ID-less and guarded rows), and the grouped view follows
/// Bob's order and `group` instead of the `^` buckets.
///
/// Grouped sections in Bob precedence: In Progress, Next, per-note Open
/// sections, then one separate Closed history section. `#hide` rows are
/// subdued and ordered last within their section. Query matches are the
/// primary ordering within the open and completed groups; deterministic
/// empty-query (Bob) order breaks ties.
///
/// `in_draft` rows (grammar 53) are the capture's own tasks. They lead every
/// vault section as `In this capture`, keep Bob's previous-first order, and
/// are keyed `draft:<item>`. A leading `^` in the filter narrows to them.
///
/// `includesClosedTasks` marks a closed-only snapshot so empty states can
/// offer the other scope; `omittedClosedTasks` is Bob's `--open-first`
/// omission count for an open snapshot. Both stay default for the
/// open-only `&` and `*` sources, which never offer a scope toggle.
public struct DependencyPickerIndex: Sendable {
    private let entries: [DependencyPickerIndexEntry]
    public let direction: DependencyPickerDirection
    public let includesClosedTasks: Bool
    public let omittedClosedTasks: Int?
    /// Cached candidates from the other scope, used only for exact miss counts.
    private let otherScopeCandidates: [CaptureCompletionCandidate]?

    public init(
        candidates: [CaptureCompletionCandidate],
        direction: DependencyPickerDirection = .prerequisite,
        includesClosedTasks: Bool = false,
        omittedClosedTasks: Int? = nil,
        otherScopeCandidates: [CaptureCompletionCandidate]? = nil
    ) {
        self.direction = direction
        self.includesClosedTasks = includesClosedTasks
        self.omittedClosedTasks = omittedClosedTasks
        self.otherScopeCandidates = otherScopeCandidates
        var seen: Set<String> = []
        var entries: [DependencyPickerIndexEntry] = []
        for candidate in candidates {
            let key = Self.key(for: candidate)
            if seen.contains(key) {
                continue
            }
            seen.insert(key)
            entries.append(DependencyPickerIndexEntry(candidate: candidate, bobIndex: entries.count))
        }
        self.entries = entries
    }

    /// Deduped row key: exact note path plus the stale-safe task ref.
    /// ID-less and guarded rows share Bob's empty replacement, so keying on
    /// it would collapse them. Falls back to the display route for rows
    /// from older Bob binaries that predate `note_path`.
    static func key(for candidate: CaptureCompletionCandidate) -> String {
        if let draftKey = CaptureDraftTaskRows.key(for: candidate) {
            return draftKey
        }
        let note = candidate.notePath ?? candidate.route ?? ""
        return "\(note)|\(candidate.taskRef ?? "")"
    }

    public var count: Int {
        entries.count
    }

    /// Presents the snapshot for `filter`: grouped sections for an empty
    /// query, one ranked flat section otherwise. The filter may carry the
    /// `&` seed from the draft; it is stripped before matching.
    public func presentation(filter: String, at now: Date? = nil) -> CapturePickerPresentation {
        let query = FuzzyQuery(filter, leadingSigil: direction.leadingSigil)
        let draftTokens = CaptureDraftTaskRows.narrowedTokens(
            for: query, hasDraftRows: entries.contains { $0.group == .inDraft })
        let usesGrouped = query.isEmpty || draftTokens?.isEmpty == true
        let groupedSections = groupedRows(at: usesGrouped ? now : nil)
        let groupedRowCount = groupedSections.reduce(0) { $0 + $1.rows.count }
        let budget: Int
        if entries.isEmpty {
            budget = 4
        } else {
            budget = min(max(groupedRowCount + groupedSections.count, 4), 11)
        }

        if let draftTokens {
            return draftPresentation(
                tokens: draftTokens,
                filter: filter,
                groupedSections: groupedSections,
                budget: budget,
                at: now
            )
        }
        if query.isEmpty {
            let ids = groupedSections.flatMap { $0.rows.map { $0.id } }
            let byID = Dictionary(uniqueKeysWithValues: groupedSections.flatMap { $0.rows }.map { ($0.id, $0) })
            let countText = entries.count == 1 ? "1 task" : "\(entries.count) tasks"
            return CapturePickerPresentation(
                mode: .grouped,
                sections: groupedSections,
                orderedRowIDs: ids,
                rowsByID: byID,
                totalCount: entries.count,
                matchCount: entries.count,
                countText: countText,
                emptyState: entries.isEmpty ? groupedEmptyState : nil,
                visibleRowBudget: budget
            )
        }

        return filteredPresentation(
            rows: rank(tokens: query.tokens, in: entries),
            budget: budget,
            emptyState: missEmptyState(query: filter),
            at: now
        )
    }

    private func draftPresentation(
        tokens: [String],
        filter: String,
        groupedSections: [CapturePickerSection],
        budget: Int,
        at now: Date?
    ) -> CapturePickerPresentation {
        guard tokens.isEmpty else {
            return filteredPresentation(
                rows: rank(tokens: tokens, in: entries.filter { $0.group == .inDraft }),
                budget: budget,
                emptyState: .noDraftTasksMatch(query: filter),
                at: now
            )
        }
        let sections = groupedSections.filter { $0.kind == .inDraft }
        let rows = sections.flatMap(\.rows)
        return CapturePickerPresentation(
            mode: .grouped,
            sections: sections,
            orderedRowIDs: rows.map(\.id),
            rowsByID: Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) }),
            totalCount: entries.count,
            matchCount: rows.count,
            countText: "\(rows.count) of \(entries.count)",
            emptyState: nil,
            visibleRowBudget: budget
        )
    }

    private func filteredPresentation(
        rows ranked: [RankedEntry],
        budget: Int,
        emptyState: @autoclosure () -> CapturePickerEmptyState,
        at now: Date?
    ) -> CapturePickerPresentation {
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
        let ids = rows.map { $0.id }
        let byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        return CapturePickerPresentation(
            mode: .filtered,
            sections: [section],
            orderedRowIDs: ids,
            rowsByID: byID,
            totalCount: entries.count,
            matchCount: rows.count,
            countText: "\(rows.count) of \(entries.count)",
            emptyState: rows.isEmpty ? emptyState() : nil,
            visibleRowBudget: budget
        )
    }

    /// Empty-pool state for this snapshot's scope. Closed relation pools
    /// share the closed-tasks state with `/` and `((`.
    private var groupedEmptyState: CapturePickerEmptyState {
        if direction.isRelation, includesClosedTasks {
            return .noClosedTasks
        }
        return .noOpenTasks
    }

    /// Zero-match state for `filter`. Relation scopes offer the other scope
    /// without spawning a subprocess; the open offer appears only while
    /// Bob omits closed rows, and `~~` Closed names the read-only archive.
    /// Open-only sources keep the scope-free miss row.
    private func missEmptyState(query filter: String) -> CapturePickerEmptyState {
        guard direction.isRelation else {
            return .noMatches(query: filter, noun: "tasks")
        }
        return .closedScopeFilterMiss(
            query: filter,
            includesClosedTasks: includesClosedTasks,
            omittedClosedTasks: omittedClosedTasks,
            otherScopeMatchCount: otherScopeMatchCount(filter: filter),
            linkedFromClosed: direction == .linkedFrom && includesClosedTasks
        )
    }

    func closedMatchCount(filter: String) -> Int {
        entries.closedMatchCount(FuzzyQuery(filter, leadingSigil: direction.leadingSigil))
    }

    private func otherScopeMatchCount(filter: String) -> Int? {
        guard let otherScopeCandidates else {
            return nil
        }
        return DependencyPickerIndex(
            candidates: otherScopeCandidates,
            direction: direction,
            includesClosedTasks: !includesClosedTasks
        ).presentation(filter: filter).matchCount
    }

    // MARK: - Grouped view

    private func groupedRows(at now: Date?) -> [CapturePickerSection] {
        if direction.isRelation, includesClosedTasks {
            return [
                CapturePickerSection(
                    id: "closed",
                    kind: .matches,
                    title: "",
                    rows: entries.map { groupedRow(for: $0, at: now) }
                )
            ]
        }
        var inDraft: [CapturePickerRow] = []
        var thisNote: [CapturePickerRow] = []
        var inProgress: [CapturePickerRow] = []
        var next: [CapturePickerRow] = []
        var noteOrder: [String] = []
        var noteRows: [String: [CapturePickerRow]] = [:]
        var completed: [CapturePickerRow] = []
        for entry in entries {
            switch entry.group {
            case .inDraft:
                inDraft.append(groupedRow(for: entry, at: now))
            case .thisNote:
                thisNote.append(groupedNoteRow(for: entry, at: now))
            case .inProgress:
                inProgress.append(groupedRow(for: entry, at: now))
            case .next:
                next.append(groupedRow(for: entry, at: now))
            case .completed:
                completed.append(groupedRow(for: entry, at: now))
            case .open:
                let note = entry.noteTitle
                if noteRows[note] == nil {
                    noteOrder.append(note)
                    noteRows[note] = []
                }
                noteRows[note]!.append(groupedNoteRow(for: entry, at: now))
            }
        }
        // Hidden rows render subdued and sort last within their section.
        thisNote = Self.hiddenLast(thisNote, entries: entries)
        inProgress = Self.hiddenLast(inProgress, entries: entries)
        next = Self.hiddenLast(next, entries: entries)
        completed = Self.hiddenLast(completed, entries: entries)
        var sections: [CapturePickerSection] = []
        if !inDraft.isEmpty {
            sections.append(
                CapturePickerSection(
                    id: "dependency-in-draft",
                    kind: .inDraft,
                    title: CaptureDraftTaskRows.sectionTitle,
                    rows: inDraft
                )
            )
        }
        if !thisNote.isEmpty {
            sections.append(CapturePickerSection(
                id: "dependency-this-note",
                kind: .thisNote,
                title: "This note",
                rows: thisNote
            ))
        }
        if !inProgress.isEmpty {
            sections.append(CapturePickerSection(
                id: "dependency-in-progress",
                kind: .unqueuedInProgress,
                title: "In Progress",
                rows: inProgress
            ))
        }
        if !next.isEmpty {
            sections.append(CapturePickerSection(
                id: "dependency-next",
                kind: .unqueuedNext,
                title: "Next",
                rows: next
            ))
        }
        for note in noteOrder {
            sections.append(CapturePickerSection(
                id: "dependency-note-\(note)",
                kind: .note,
                title: note,
                rows: Self.hiddenLast(noteRows[note] ?? [], entries: entries)
            ))
        }
        if !completed.isEmpty {
            sections.append(CapturePickerSection(
                id: "dependency-completed",
                kind: .other,
                title: "Closed history",
                subtitle: "Non-blocking",
                rows: completed
            ))
        }
        return sections
    }

    private static func hiddenLast(
        _ rows: [CapturePickerRow],
        entries: [DependencyPickerIndexEntry]
    ) -> [CapturePickerRow] {
        let hiddenIDs = Set(entries.filter { $0.candidate.hidden }.map { key(for: $0.candidate) })
        let visible = rows.filter { !hiddenIDs.contains($0.id) }
        let hidden = rows.filter { hiddenIDs.contains($0.id) }
        return visible + hidden
    }

    // MARK: - Filtered view

    private struct RankedEntry {
        let entry: DependencyPickerIndexEntry
        let score: Int
        let highlights: DependencyMatchHighlights
        let agent: AgentMatchTally
    }

    private func rank(
        tokens: [String],
        in entries: [DependencyPickerIndexEntry]
    ) -> [RankedEntry] {
        let tokens = AgentIDMatcher.terms(tokens)
        var ranked: [RankedEntry] = []
        for entry in entries {
            // `-` finishes `&-`: the previous task outranks every row that
            // merely contains a hyphen.
            if tokens == ["-"], entry.candidate.inDraft?.isPrevious == true {
                ranked.append(
                    RankedEntry(
                        entry: entry, score: .max, highlights: DependencyMatchHighlights(),
                        agent: AgentMatchTally())
                )
                continue
            }
            var total = 0
            var highlights = DependencyMatchHighlights()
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

    // MARK: - Rows

    private func groupedRow(
        for entry: DependencyPickerIndexEntry,
        at now: Date?
    ) -> CapturePickerRow {
        baseRow(
            for: entry,
            depth: 0,
            chipText: includesClosedTasks ? chipText(for: entry) : nil,
            at: now
        )
    }

    private func groupedNoteRow(
        for entry: DependencyPickerIndexEntry,
        at now: Date?
    ) -> CapturePickerRow {
        baseRow(
            for: entry,
            depth: entry.candidate.depth ?? 0,
            chipText: includesClosedTasks ? chipText(for: entry) : nil,
            at: now
        )
    }

    private func filteredRow(
        for entry: DependencyPickerIndexEntry,
        highlights: DependencyMatchHighlights,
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
        for entry: DependencyPickerIndexEntry,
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
        let alreadyPresent: Bool
        switch direction {
        case .blocks:
            alreadyPresent = candidate.alreadyBlocked
        case .prerequisite:
            alreadyPresent = candidate.alreadyDependency
        case .linksTo, .linkedFrom:
            alreadyPresent = candidate.alreadyLinked
        }
        if candidate.disabledReason != nil {
            // Guarded rows never supply an insertable replacement and never
            // open the Add block ID flow: accepting one changes nothing and
            // the detail strip carries the backend's explanation.
            pending = nil
            insertion = nil
            badge = candidate.disabledReason
        } else if candidate.requiresBlockID {
            // ID-less rows never supply an insertable empty replacement:
            // they resolve through the explicit Add block ID flow, keyed by
            // the exact note path so quoting and case survive.
            pending = CapturePickerPendingBlockID(
                route: candidate.notePath ?? candidate.route ?? "",
                taskRef: candidate.taskRef ?? "",
                suggestions: candidate.blockIDSuggestions
            )
            insertion = nil
            badge = nil
        } else {
            pending = nil
            // Bob still sends the replacement for an already-present row, so
            // drop it here: a redundant accept must never splice a duplicate.
            insertion = candidate.replacement.isEmpty || alreadyPresent
                ? nil : candidate.replacement
            badge = alreadyPresent ? alreadyLinkedBadge(for: candidate) : nil
        }
        // Accepting an already-present or guarded row is a harmless no-op:
        // both carry a nil insertion above, so the accept keeps the draft
        // unchanged with the explanation. Backend idempotence is the last
        // defense for typed duplicates.
        return CapturePickerRow(
            id: Self.key(for: candidate),
            bobIndex: entry.bobIndex,
            glyph: .task(entry.status),
            displayText: entry.display.text,
            textSegments: entry.display.segments,
            textMatchRanges: textMatchRanges,
            agent: agent,
            marks: marks,
            route: entry.locatorText,
            blockID: entry.effectiveBlockID,
            routeMatchRanges: routeMatchRanges,
            blockIDMatchRanges: blockIDMatchRanges,
            chipText: chipText,
            badgeText: badge,
            badgeHelp: linkedLabelDescription(for: candidate),
            positionText: candidate.inDraft?.badgeText,
            depth: depth,
            insertion: insertion,
            draftSplice: insertion == nil ? nil : CaptureDraftTaskRows.splice(for: candidate),
            pendingBlockID: pending,
            scheduledText: nil,
            pullsForward: false,
            detail: CapturePickerRowDetail(
                statusText: CaptureDraftTaskRows.positionDetail(for: candidate)
                    ?? entry.status.displayName,
                route: candidate.locator ?? candidate.route,
                section: candidate.section,
                summary: summary(for: entry),
                insertionPrefix: direction.insertionPrefix
            ),
            accessibilityLabel: accessibilityLabel(for: entry, agent: agent, marks: marks)
        )
    }

    // MARK: - Detail lines

    /// The detail-strip action line for `row`: the insertion for identified
    /// rows, the Add block ID outcome for ID-less rows, or the guard reason
    /// for disabled rows.
    public func actionLine(for row: CapturePickerRow) -> String {
        if let summary = row.draftSplice?.summary, !summary.isEmpty {
            // Two lines change, so Bob's own summary replaces the hint.
            return direction.isRelation ? "↩ \(summary) · ⌃↩ adds a relation" : "↩ \(summary)"
        }
        if let insertion = row.insertion {
            if direction.isRelation {
                return "↩ link · ⌃↩ link with a relation · ~ or = flips direction"
            }
            return "↩ inserts \(insertion) · space adds another \(direction.leadingSigil)"
        }
        if let pending = row.pendingBlockID {
            if let first = pending.suggestions.first {
                let locator = row.route ?? pending.route
                return "↩ adds ^\(first), then inserts \(direction.insertionPrefix)\(locator):\(first)"
            }
            return "↩ names this task, then inserts its link"
        }
        if let badge = row.badgeText, !badge.isEmpty {
            return badge
        }
        return "↩ names this task, then inserts its link"
    }

    private func chipText(for entry: DependencyPickerIndexEntry) -> String? {
        if entry.group == .inDraft {
            // The position badge already says where the task is.
            return nil
        }
        if direction == .blocks, entry.candidate.alreadyBlocked {
            return "Already blocked"
        }
        if direction == .prerequisite, entry.candidate.alreadyDependency {
            return "Already added"
        }
        if direction.isRelation, entry.candidate.alreadyLinked {
            return alreadyLinkedBadge(for: entry.candidate)
        }
        if direction == .prerequisite, entry.candidate.plainLink != nil {
            return "Linked · & replaces the link"
        }
        if direction == .blocks, entry.candidate.plainLink != nil {
            return "Linked · * replaces the link"
        }
        if direction.isRelation, entry.candidate.dependencyTie == "prerequisite" {
            return "Prerequisite · ~ needs a label"
        }
        if direction.isRelation, entry.candidate.dependencyTie == "dependent" {
            return "Waits on this · ~ needs a label"
        }
        if direction.isRelation, entry.candidate.alsoPrerequisite {
            return "Prerequisite · ~ needs a label"
        }
        if !direction.isRelation, entry.candidate.hidden {
            return "Hidden"
        }
        if direction.isRelation {
            return CaptureClosedTaskBadge.chipText(
                hidden: entry.candidate.hidden,
                archived: isArchivedLocator(entry),
                groupIsCompleted: entry.group == .completed,
                status: entry.status,
                closed: entry.candidate.closed
            )
        }
        switch entry.group {
        case .completed:
            return "Done"
        default:
            return nil
        }
    }

    private func alreadyLinkedBadge(for candidate: CaptureCompletionCandidate) -> String {
        if let label = candidate.existingLabel, !label.isEmpty {
            return "Already linked · \(label)"
        }
        return direction.alreadyBadge
    }

    /// The sentence behind an `Already linked · label` badge.
    private func linkedLabelDescription(for candidate: CaptureCompletionCandidate) -> String? {
        guard direction.isRelation, candidate.alreadyLinked,
            let description = candidate.labelDescription, !description.isEmpty
        else { return nil }
        return description
    }

    private func isArchivedLocator(_ entry: DependencyPickerIndexEntry) -> Bool {
        let path = entry.candidate.notePath ?? entry.candidate.locator ?? ""
        return path.hasPrefix("done/") || path.contains("/archive")
    }

    private func summary(for entry: DependencyPickerIndexEntry) -> String {
        if let reason = entry.candidate.disabledReason, !reason.isEmpty {
            return reason
        }
        if direction == .blocks, entry.candidate.alreadyBlocked {
            return "Already blocked — accepting changes nothing"
        }
        if direction == .prerequisite, entry.candidate.alreadyDependency {
            return "Already a prerequisite — accepting changes nothing"
        }
        if direction.isRelation, entry.candidate.alreadyLinked {
            let base: String
            if let label = entry.candidate.existingLabel, !label.isEmpty {
                base = "Already linked · \(label) — accepting changes nothing"
            } else {
                base = "Already linked — accepting changes nothing"
            }
            if let tie = tieNoun(for: entry.candidate) {
                return "\(base) · tied as a \(tie)"
            }
            return base
        }
        if direction.isRelation, tieNoun(for: entry.candidate) != nil {
            return "Already tied by a dependency · a plain ~ adds nothing; "
                + "add a |label to relate them"
        }
        switch entry.group {
        case .completed:
            return prefixedWithPlainLinkReplacement(
                direction.isRelation
                    ? "Closed history"
                    : "Closed history — selecting never blocks",
                candidate: entry.candidate
            )
        case .inDraft, .thisNote, .inProgress, .next, .open:
            switch direction {
            case .blocks:
                return prefixedWithPlainLinkReplacement(
                    "Becomes Blocked until this is done",
                    candidate: entry.candidate
                )
            case .prerequisite:
                return prefixedWithPlainLinkReplacement(
                    "Open · will block the dependent until finished",
                    candidate: entry.candidate
                )
            case .linksTo:
                return "Adds a LINKS line from the owner to this task"
            case .linkedFrom:
                return "Adds a LINKS line from this task to the owner"
            }
        }
    }

    /// "prerequisite" when the owner waits on the candidate, "dependent"
    /// when the candidate waits on the owner, nil when the pair is untied.
    /// The deprecated `alsoPrerequisite` alias counts as a prerequisite tie
    /// for older Bob payloads that predate `dependency_tie`.
    private func tieNoun(for candidate: CaptureCompletionCandidate) -> String? {
        if candidate.dependencyTie == "prerequisite" || candidate.alsoPrerequisite {
            return "prerequisite"
        }
        if candidate.dependencyTie == "dependent" {
            return "dependent"
        }
        return nil
    }

    /// Prefixes the base copy when accepting would absorb the pair's plain
    /// link into the new dependency.
    private func prefixedWithPlainLinkReplacement(
        _ base: String,
        candidate: CaptureCompletionCandidate
    ) -> String {
        guard candidate.plainLink != nil else {
            return base
        }
        switch direction {
        case .prerequisite, .blocks:
            return "Replaces the plain link · \(base)"
        case .linksTo, .linkedFrom:
            return base
        }
    }

    private func accessibilityLabel(
        for entry: DependencyPickerIndexEntry,
        agent: CapturePickerRowAgent?,
        marks: [CaptureTaskMark]
    ) -> String {
        if let position = CaptureDraftTaskRows.positionDetail(for: entry.candidate) {
            var parts = [CaptureDraftTaskRows.sectionTitle, position, entry.display.text]
            if let route = entry.candidate.route, !route.isEmpty {
                parts.append("Note \(route)")
            }
            if let blockID = entry.effectiveBlockID, !blockID.isEmpty {
                parts.append("Block \(blockID)")
            }
            parts.append(entry.candidate.actionSummary ?? summary(for: entry))
            return parts.joined(separator: ". ") + "."
        }
        let name = entry.candidate.statusName.flatMap { $0.isEmpty ? nil : $0 }
        let statusText = name ?? entry.status.displayName
        var parts = [statusText] + entry.title.spokenParts(agent, marks: marks)
        let note = entry.candidate.notePath ?? entry.candidate.route ?? ""
        if !note.isEmpty {
            if let blockID = entry.effectiveBlockID, !blockID.isEmpty {
                if entry.candidate.requiresBlockID {
                    parts.append("Note \(note), suggested block \(blockID)")
                } else {
                    parts.append("Note \(note), block \(blockID)")
                }
            } else {
                parts.append("Note \(note)")
            }
        }
        parts.append(summary(for: entry))
        if let description = linkedLabelDescription(for: entry.candidate) {
            // A sentence brings its own full stop.
            parts.append(description.hasSuffix(".") ? String(description.dropLast()) : description)
        }
        return parts.joined(separator: ". ") + "."
    }

    // MARK: - Owner header

    /// Picker header for the dependent: owner name and direction, else the
    /// ownerless prompt. Choosing a prerequisite stays allowed before the
    /// dependent exists.
    public static func headerTitle(
        owner: DependencyOwner?,
        dependentText: String? = nil,
        direction: DependencyPickerDirection = .prerequisite
    ) -> String {
        _ = dependentText
        return CaptureRelationshipCopy.dependencyPickerTitle(owner: owner, direction: direction)
    }

    /// Existing-owner location line, or the ownerless next-step prompt.
    public static func headerSubtitle(
        owner: DependencyOwner?,
        dependentText: String? = nil,
        direction: DependencyPickerDirection = .prerequisite
    ) -> String? {
        _ = dependentText
        return CaptureRelationshipCopy.dependencyPickerSubtitle(owner: owner, direction: direction)
    }
}

// MARK: - Index entries

/// Bob's dependency `group` wire value, in precedence order. Missing or
/// unknown groups fall back to `open` so the row still appears.
private enum DependencyGroup: Sendable {
    case inDraft
    case thisNote
    case inProgress
    case next
    case open
    case completed

    init(wireValue: String?) {
        switch wireValue {
        case "in_draft":
            self = .inDraft
        case "in_this_note":
            self = .thisNote
        case "in_progress":
            self = .inProgress
        case "next":
            self = .next
        case "completed":
            self = .completed
        default:
            self = .open
        }
    }
}

/// One deduped candidate with its display text and weighted search fields.
/// Weights mirror the `:` picker: display text 100%, agent ID 90%,
/// `locator:block-id` 90%, block ID 90%, locator/note path 80%, section 40%. For ID-less rows
/// the block-ID and combined fields use the first suggestion, so the
/// locator stays searchable.
private final class DependencyPickerIndexEntry: Sendable, ClosedTaskMatchEntry {
    let candidate: CaptureCompletionCandidate
    let bobIndex: Int
    let title: TaskPickerTitle
    let display: TaskDisplayText
    let status: CapturePickerTaskStatus
    let group: DependencyGroup
    /// The locator's block ID: Bob's ID, or the first suggestion on
    /// ID-less rows so `locator plus suggestion` renders and matches.
    let effectiveBlockID: String?
    /// The row's trailing locator: the note, or `N · <route>` for a task in
    /// this capture.
    let locatorText: String?
    /// Short per-note section title: the exact note path including
    /// extension, falling back to the display route for older Bob rows.
    let noteTitle: String
    let textField: FuzzyField
    let blockField: FuzzyField?
    let combinedField: FuzzyField?
    let combinedRouteLength: Int
    let routeField: FuzzyField?
    let sectionField: FuzzyField?

    init(candidate: CaptureCompletionCandidate, bobIndex: Int) {
        self.candidate = candidate
        self.bobIndex = bobIndex
        let title = TaskPickerTitle(
            text: candidate.text ?? candidate.replacement,
            agentIDs: candidate.agentIDs,
            marks: candidate.marks
        )
        self.title = title
        self.display = title.display
        self.status = CapturePickerTaskStatus(
            symbol: candidate.statusSymbol,
            name: candidate.statusName
        )
        self.group = DependencyGroup(wireValue: candidate.group)
        if let blockID = candidate.blockID, !blockID.isEmpty {
            self.effectiveBlockID = blockID
        } else {
            self.effectiveBlockID = candidate.blockIDSuggestions.first
        }
        if let notePath = candidate.notePath, !notePath.isEmpty {
            self.noteTitle = notePath
        } else {
            self.noteTitle = "\(candidate.route ?? "Unknown").md"
        }
        self.textField = title.field
        if let effectiveBlockID, !effectiveBlockID.isEmpty {
            self.blockField = FuzzyField(effectiveBlockID)
        } else {
            self.blockField = nil
        }
        let locator = candidate.locator ?? candidate.route
        if let inDraft = candidate.inDraft {
            self.locatorText = ["\(inDraft.item)", locator ?? ""]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
        } else {
            self.locatorText = locator
        }
        if let locatorText, !locatorText.isEmpty, let effectiveBlockID, !effectiveBlockID.isEmpty {
            self.combinedField = FuzzyField("\(locatorText):\(effectiveBlockID)")
            self.combinedRouteLength = locatorText.count
        } else {
            self.combinedField = nil
            self.combinedRouteLength = 0
        }
        let routeText = [
            candidate.inDraft == nil ? candidate.locator : locatorText,
            candidate.notePath, candidate.route,
        ]
        .compactMap { $0 }
        .first(where: { !$0.isEmpty })
        if let routeText {
            self.routeField = FuzzyField(routeText)
        } else {
            self.routeField = nil
        }
        if let section = candidate.section, !section.isEmpty {
            self.sectionField = FuzzyField(section)
        } else {
            self.sectionField = nil
        }
    }

    /// The token's best weighted field match (`score * weight / 100`), or nil
    /// when the token matches no field. Preference order breaks weighted ties
    /// toward highlightable fields (display text first).
    func bestFieldMatch(for token: String) -> DependencyFieldMatch? {
        var best: DependencyFieldMatch?
        func consider(weight: Int, field: FuzzyField?, target: DependencyMatchTarget) {
            guard let field,
                  let match = FuzzyMatcher.matchPreFolded(token: token, in: field)
            else {
                return
            }
            let weighted = match.score * weight / 100
            if best == nil || weighted > best!.weightedScore {
                best = DependencyFieldMatch(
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
        consider(weight: 40, field: sectionField, target: .section)
        consider(
            weight: TaskPickerTitle.agentLabelWeight,
            field: title.agentLabelField,
            target: .agentLabel
        )
        return best
    }
}

private enum DependencyMatchTarget: Sendable {
    case text
    case combined
    case blockID
    case route
    case section
    case agentLabel
}

private struct DependencyFieldMatch: Sendable {
    let weightedScore: Int
    let target: DependencyMatchTarget
    let positions: [Int]
    let combinedRouteLength: Int
}

/// Coalesced highlight positions gathered from every token's best field.
/// Section matches raise the rank without highlighting.
private struct DependencyMatchHighlights: Sendable {
    var textPositions: [Int] = []
    var routePositions: [Int] = []
    var blockPositions: [Int] = []

    mutating func add(_ match: DependencyFieldMatch) {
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
        case .section, .agentLabel:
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

    /// Merges sorted unique positions into ranges of consecutive offsets.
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
