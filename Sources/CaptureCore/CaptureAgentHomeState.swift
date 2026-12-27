import Foundation

/// Bob's names for one agent task in one home: `capture-complete`'s
/// `block_id` object for the draft with that home written in.
public struct CaptureAgentNames: Equatable, Sendable {
    public let suggestions: [String]
    public let used: [CaptureUsedBlockID]
    /// Bob's character rules. Nil when Bob did not say, and then Bob's own
    /// dry run is the only check.
    public let rules: BlockIDRules?

    public init(
        suggestions: [String] = [],
        used: [CaptureUsedBlockID] = [],
        rules: BlockIDRules? = nil
    ) {
        self.suggestions = suggestions
        self.used = used
        self.rules = rules
    }

    public init(field: CaptureBlockIDField?) {
        self.init(
            suggestions: field?.suggestions ?? [],
            used: field?.used ?? [],
            rules: field.flatMap {
                BlockIDRules(
                    allowedCharacter: $0.allowedCharacter, description: $0.allowedDescription)
            })
    }
}

/// Bob's dry run of the draft with one answer written in.
public enum CaptureAgentOutcome: Equatable, Sendable {
    /// The link line for this task, or nil when Bob has nothing to say.
    case accepted(CaptureAgentLine?)
    /// Bob's own words for why this answer cannot be captured.
    case refused(String)
}

/// The agent half of the File under card. It asks where one `#agent` task
/// lives and what it is called. The card's filter, rows, and highlight choose
/// the home. This holds the name and what Bob said about both.
public struct CaptureAgentHomeState: Equatable, Sendable {
    public enum Field: Equatable, Sendable {
        case home
        case name
    }

    /// What Return does right now.
    public enum Readiness: Equatable, Sendable {
        case ready(answer: String)
        /// Bob's names for this home are still on their way.
        case waiting
        /// The reason Return does nothing.
        case held(String)
    }

    /// The line under the fields.
    public struct StatusLine: Equatable, Sendable {
        public let text: String
        public let isProblem: Bool
        public let isDimmed: Bool

        public init(text: String, isProblem: Bool = false, isDimmed: Bool = false) {
            self.text = text
            self.isProblem = isProblem
            self.isDimmed = isDimmed
        }
    }

    public let need: CaptureAgentNeed
    /// How many more tasks the card will ask about after this one.
    public let moreAfter: Int
    /// Tasks that already had a link line before this answer, so the card can
    /// tell which line belongs to the task it asks about.
    public let linkedBefore: Set<String>
    public private(set) var field: Field
    public private(set) var name: String
    /// True once the name is Bryan's own. A new home then keeps it.
    public private(set) var isNameTyped = false
    private var nameHome: String?
    private var namesByHome: [String: CaptureAgentNames] = [:]
    private var outcomes: [String: CaptureAgentOutcome] = [:]
    /// The last accepted line, held on screen while the next one loads.
    private var lastLine: CaptureAgentLine?

    public init(need: CaptureAgentNeed, moreAfter: Int = 0, linkedBefore: Set<String> = []) {
        self.need = need
        self.moreAfter = moreAfter
        self.linkedBefore = linkedBefore
        field = need.needsHome ? .home : .name
        name = need.needsName ? need.suggestions.first ?? "" : ""
        if !need.needsHome, let home = need.home {
            nameHome = home
        }
    }

    public var headerTitle: String {
        need.needsHome ? "Give this task a home" : "Give this task a name"
    }

    public var contextLine: String {
        moreAfter > 0 ? "\(need.title) · \(moreAfter) more after this" : need.title
    }

    /// The home the answer uses: the highlighted row, or the one the draft
    /// already names.
    func home(highlighted: String?) -> String? {
        need.needsHome ? highlighted : need.home
    }

    /// Bob's names for `home`. A need that already has a home carries its own
    /// ideas, which are enough until Bryan types a name to check.
    func names(for home: String?) -> CaptureAgentNames? {
        guard let home else { return nil }
        if let loaded = namesByHome[home] { return loaded }
        if home == need.home, !isNameTyped, !need.suggestions.isEmpty {
            return CaptureAgentNames(suggestions: need.suggestions)
        }
        return nil
    }

    /// True while the name on screen still belongs to the home before this one.
    func isNameStale(home: String?) -> Bool {
        need.needsName && !isNameTyped && home != nil && nameHome != home
    }

    func answer(home: String?) -> String? {
        switch (need.needsHome, need.needsName) {
        case (true, true):
            guard let home, !name.isEmpty else { return nil }
            return "\(home)^\(name)"
        case (true, false): return home
        case (false, true): return name.isEmpty ? nil : name
        case (false, false): return nil
        }
    }

    func readiness(home: String?) -> Readiness {
        guard let home else { return .held("No matching homes") }
        guard need.needsName else {
            return checked(home)
        }
        guard let names = names(for: home) else { return .waiting }
        guard !name.isEmpty else { return .held("Type a name for this task") }
        if let rules = names.rules, !rules.isValid(name) {
            return .held("^\(name) is not a name Bob can use. Use \(rules.allowedDescription)")
        }
        if let used = names.used.first(where: { $0.id == name }) {
            return .held("^\(name) is already used — \(used.text) · line \(used.line)")
        }
        guard let answer = answer(home: home) else { return .waiting }
        return checked(answer)
    }

    private func checked(_ answer: String) -> Readiness {
        if case .refused(let message) = outcomes[answer] { return .held(message) }
        return .ready(answer: answer)
    }

    func statusLine(home: String?) -> StatusLine? {
        switch readiness(home: home) {
        case .held(let message):
            return StatusLine(text: message, isProblem: true)
        case .ready(let answer):
            guard case .accepted(let line) = outcomes[answer] else { fallthrough }
            return line.map { StatusLine(text: $0.text, isDimmed: $0.isDimmed) }
        case .waiting:
            return lastLine.map { StatusLine(text: $0.text, isDimmed: true) }
        }
    }

    // MARK: Changes

    /// Bob's first idea for a home that just became current, unless the name
    /// is Bryan's own.
    mutating func adoptName(home: String?) {
        guard need.needsName, !isNameTyped, let home, nameHome != home,
            let names = names(for: home)
        else { return }
        name = names.suggestions.first ?? ""
        nameHome = home
    }

    mutating func setNames(_ names: CaptureAgentNames, for home: String) {
        namesByHome[home] = names
    }

    mutating func setOutcome(_ outcome: CaptureAgentOutcome, for answer: String) {
        outcomes[answer] = outcome
        if case .accepted(let line) = outcome { lastLine = line }
    }

    func hasOutcome(for answer: String) -> Bool { outcomes[answer] != nil }

    mutating func typeName(_ text: String) {
        guard text != name else { return }
        name = text
        isNameTyped = true
    }

    mutating func focus(_ field: Field) {
        if field == .home ? need.needsHome : need.needsName { self.field = field }
    }

    /// Bob's next idea after the one on screen, wrapping. A typed name goes
    /// back to his first. False when there is no other idea.
    mutating func cycleName(by delta: Int, home: String?) -> Bool {
        let ideas = names(for: home)?.suggestions ?? []
        guard !ideas.isEmpty else { return false }
        let next: String
        if let index = ideas.firstIndex(of: name) {
            let step = (index + delta) % ideas.count
            next = ideas[step < 0 ? step + ideas.count : step]
        } else {
            next = delta < 0 ? ideas[ideas.count - 1] : ideas[0]
        }
        guard next != name else { return false }
        name = next
        isNameTyped = false
        nameHome = home
        return true
    }
}

/// A question the card has for Bob about the draft with an answer in it.
public enum CaptureAgentRequest: Equatable, Sendable {
    /// `capture-complete` for Bob's names in `home`, at `cursor`.
    case names(home: String, draft: String, cursor: Int)
    /// A dry run, for the link line and for any refusal.
    case outcome(answer: String, draft: String)
}

extension CaptureRefParentPickerState {
    /// The card for one agent task, with the last agent home first.
    public init(
        agent: CaptureAgentHomeState,
        draft: String,
        targets: [CaptureTarget],
        lastUsedHome: String?,
        openAfterCapture: Bool = false,
        copyTaskText: Bool = false
    ) {
        self.init(
            draft: draft,
            items: [],
            orderedTargets: agent.need.needsHome
                ? CaptureRefFileUnder.orderedTargets(targets, lastUsedParent: lastUsedHome) : [],
            openAfterCapture: openAfterCapture,
            copyTaskText: copyTaskText)
        self.agent = agent
        adoptAgentName()
        homeDetails = Self.homeDetails(for: orderedTargets, among: targets)
    }

    public var isAgent: Bool { agent != nil }

    public var agentHome: String? {
        agent?.home(highlighted: highlightedTarget?.route)
    }

    public var agentReadiness: CaptureAgentHomeState.Readiness? {
        agent?.readiness(home: agentHome)
    }

    public var agentStatusLine: CaptureAgentHomeState.StatusLine? {
        agent?.statusLine(home: agentHome)
    }

    public var isAgentNameStale: Bool {
        agent?.isNameStale(home: agentHome) ?? false
    }

    /// The draft with `answer` written where Bob said.
    public func agentDraft(answer: String) -> CaptureBlockIDSplice.Applied? {
        agent?.need.splice?.applied(id: answer, to: draft)
    }

    /// What to ask Bob next, or nil when the card already knows.
    public var agentRequest: CaptureAgentRequest? {
        guard let agent, let home = agentHome, let splice = agent.need.splice else { return nil }
        switch agent.readiness(home: home) {
        case .waiting:
            let answer = agent.need.needsHome ? "\(home)^" : ""
            guard let applied = splice.applied(id: answer, to: draft) else { return nil }
            return .names(
                home: home, draft: applied.draft,
                cursor: splice.range.start + (splice.before + answer).utf8.count)
        case .ready(let answer):
            guard !agent.hasOutcome(for: answer), let applied = agentDraft(answer: answer)
            else { return nil }
            return .outcome(answer: answer, draft: applied.draft)
        case .held:
            return nil
        }
    }

    public mutating func acceptAgentNames(_ names: CaptureAgentNames, home: String) {
        agent?.setNames(names, for: home)
        adoptAgentName()
    }

    /// Shows Bob's first idea for the home on screen.
    private mutating func adoptAgentName() {
        let home = agentHome
        agent?.adoptName(home: home)
    }

    public mutating func acceptAgentOutcome(_ outcome: CaptureAgentOutcome, answer: String) {
        agent?.setOutcome(outcome, for: answer)
    }

    /// Reads Bob's dry run of `answer`. The link lines there cover the whole
    /// draft, so only tasks that had none before belong to this answer.
    public func agentOutcome(from response: CaptureCommandResponse) -> CaptureAgentOutcome {
        switch response {
        case .failure(let failure):
            return .refused(CaptureAgentPresentation.refusalText(failure.error))
        case .success(let success):
            let before = agent?.linkedBefore ?? []
            let links = (success.agentHandoff?.dayLinks ?? []).filter {
                !before.contains($0.task)
            }
            guard var line = CaptureAgentPresentation.linkLines(links).first else {
                return .accepted(nil)
            }
            if let plan = CaptureAgentPresentation.planText(success.planBudget) {
                line = CaptureAgentLine(text: "\(line.text) · \(plan)", isDimmed: line.isDimmed)
            }
            return .accepted(line)
        }
    }

    /// Filters the homes. `^` can never be part of a home, so typing one moves
    /// to the name and takes what follows with it.
    public mutating func applyAgentHomeFilter(_ query: String) {
        guard agent?.need.needsHome == true else { return }
        agent?.focus(.home)
        guard let caret = query.firstIndex(of: "^") else {
            applyFilter(query)
            adoptAgentName()
            return
        }
        applyFilter(String(query[..<caret]))
        adoptAgentName()
        let name = String(query[query.index(after: caret)...])
        if agent?.need.needsName == true {
            if !name.isEmpty { agent?.typeName(name) }
            agent?.focus(.name)
        }
    }

    /// Takes a typed name. `@` can never be part of one, so typing it goes
    /// back to the homes.
    public mutating func applyAgentName(_ text: String) {
        guard agent?.need.needsName == true else { return }
        agent?.focus(.name)
        guard agent?.need.needsHome == true, let at = text.firstIndex(of: "@") else {
            agent?.typeName(text)
            return
        }
        agent?.typeName(String(text[..<at]))
        let query = String(text[text.index(after: at)...])
        applyAgentHomeFilter(query)
    }

    public mutating func focusAgentField(_ field: CaptureAgentHomeState.Field) {
        agent?.focus(field)
    }

    /// Moves to the next home. A card that only wants a name steps through
    /// Bob's ideas instead.
    public mutating func moveAgentHighlight(by delta: Int) {
        guard agent?.need.needsHome == true else {
            cycleAgentName(by: delta)
            return
        }
        moveHighlight(by: delta)
        adoptAgentName()
    }

    public mutating func highlightAgentHome(_ route: String) {
        highlightedRoute = route
        adoptAgentName()
    }

    @discardableResult
    public mutating func cycleAgentName(by delta: Int) -> Bool {
        guard agent?.need.needsName == true else { return false }
        let home = agentHome
        return agent?.cycleName(by: delta, home: home) ?? false
    }

    /// `project · dev › sase` for each home: its kind, then the notes above it.
    static func homeDetails(
        for homes: [CaptureTarget], among targets: [CaptureTarget]
    ) -> [String: String] {
        let parents = Dictionary(
            targets.map { ($0.route.lowercased(), $0.parent) },
            uniquingKeysWith: { first, _ in first })
        var details: [String: String] = [:]
        for home in homes {
            var above: [String] = []
            var next = home.parent
            while let route = next, !route.isEmpty, route != home.route, !above.contains(route),
                above.count < 6
            {
                above.insert(route, at: 0)
                next = parents[route.lowercased()] ?? nil
            }
            let path = above.isEmpty ? [] : [above.joined(separator: " › ")]
            details[home.route] = ([home.kind] + path).joined(separator: " · ")
        }
        return details
    }
}
