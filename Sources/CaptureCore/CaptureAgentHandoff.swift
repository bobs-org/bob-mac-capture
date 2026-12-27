import Foundation

/// One task tagged `#agent` that an agent cannot take yet, as `bob capture`
/// reports it in `agent_handoff.needs` and `agent_home_required.items`. Bob
/// decides what is missing, offers the names, and says where the answer goes.
public struct CaptureAgentNeed: Codable, Equatable, Sendable {
    /// 1-based capture item, and the draft line that holds its text.
    public let item: Int
    public let line: Int
    public let title: String
    /// `home`, `block_id`, or both. Unknown values are kept and ignored.
    public let missing: [String]
    /// The route the item already has, when only its name is missing.
    public let home: String?
    /// Bob's name ideas, best first. Empty until the item has a home.
    public let suggestions: [String]
    /// Where the answer goes in this exact draft. Nil when Bob offers no edit
    /// (a template, a `--route` override), so only typing can fix the draft.
    public let splice: CaptureBlockIDSplice?
    /// Bob's words, such as `🤖 Needs a home and a name`.
    public let text: String

    public init(
        item: Int = 1,
        line: Int = 1,
        title: String = "",
        missing: [String] = [],
        home: String? = nil,
        suggestions: [String] = [],
        splice: CaptureBlockIDSplice? = nil,
        text: String = ""
    ) {
        self.item = item
        self.line = line
        self.title = title
        self.missing = missing
        self.home = home
        self.suggestions = suggestions
        self.splice = splice
        self.text = text
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        item = (try? container.decodeIfPresent(Int.self, forKey: .item)) ?? 1
        line = (try? container.decodeIfPresent(Int.self, forKey: .line)) ?? 1
        title = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? ""
        missing = (try? container.decodeIfPresent([String].self, forKey: .missing)) ?? []
        home = (try? container.decodeIfPresent(String.self, forKey: .home)) ?? nil
        suggestions = (try? container.decodeIfPresent([String].self, forKey: .suggestions)) ?? []
        splice = (try? container.decodeIfPresent(CaptureBlockIDSplice.self, forKey: .splice)) ?? nil
        text = (try? container.decodeIfPresent(String.self, forKey: .text)) ?? ""
    }

    private enum CodingKeys: String, CodingKey {
        case item
        case line
        case title
        case missing
        case home
        case suggestions
        case splice
        case text
    }

    public var needsHome: Bool { missing.contains("home") }
    public var needsName: Bool { missing.contains("block_id") }

    /// Whether the card can write an answer into `draft`. Bob's offsets count
    /// its own bytes, so a draft that does not reach Bob byte for byte cannot
    /// take one.
    public func canAnswer(in draft: String) -> Bool {
        (needsHome || needsName) && splice?.applied(id: "", to: draft) != nil
            && BobProcessClient.argumentKeepsItsBytes(draft)
    }
}

/// What Bob will do, or did, about one agent task in today's daily note.
public struct CaptureAgentDayLink: Codable, Equatable, Sendable {
    /// `route:block-id`, the task's locator.
    public let task: String
    /// `linked`, `present`, `blocked`, `deferred`, `settled`, `closed`, or
    /// `missing`. Unknown values are kept.
    public let outcome: String
    public let pomodoro: String?
    public let created: Bool
    /// Bob's words, such as `🍅 links under FIX`. Nil when there is nothing
    /// to say.
    public let text: String?

    public init(
        task: String = "",
        outcome: String = "",
        pomodoro: String? = nil,
        created: Bool = false,
        text: String? = nil
    ) {
        self.task = task
        self.outcome = outcome
        self.pomodoro = pomodoro
        self.created = created
        self.text = text
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        task = (try? container.decodeIfPresent(String.self, forKey: .task)) ?? ""
        outcome = (try? container.decodeIfPresent(String.self, forKey: .outcome)) ?? ""
        pomodoro = (try? container.decodeIfPresent(String.self, forKey: .pomodoro)) ?? nil
        created = (try? container.decodeIfPresent(Bool.self, forKey: .created)) ?? false
        text = (try? container.decodeIfPresent(String.self, forKey: .text)) ?? nil
    }

    private enum CodingKeys: String, CodingKey {
        case task
        case outcome
        case pomodoro
        case created
        case text
    }

    /// The route part of `task`.
    public var home: String {
        task.split(separator: ":", maxSplits: 1).first.map(String.init) ?? ""
    }

    /// A task that gets no link today for an ordinary reason. It is not a
    /// warning, so it reads quieter than a link does.
    public var isQuiet: Bool { outcome == "blocked" || outcome == "deferred" }
}

/// Bob's additive `agent_handoff` on a capture preview or receipt. Older Bob
/// omits it, and the panel then captures as it always has.
public struct CaptureAgentHandoff: Codable, Equatable, Sendable {
    public let supported: Bool
    public let needs: [CaptureAgentNeed]
    public let dayLinks: [CaptureAgentDayLink]

    public init(
        supported: Bool = true,
        needs: [CaptureAgentNeed] = [],
        dayLinks: [CaptureAgentDayLink] = []
    ) {
        self.supported = supported
        self.needs = needs
        self.dayLinks = dayLinks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        supported = (try? container.decodeIfPresent(Bool.self, forKey: .supported)) ?? false
        needs =
            (try? container.decode(
                CaptureLossyArray<CaptureAgentNeed>.self, forKey: .needs
            ))?.values ?? []
        dayLinks =
            (try? container.decode(
                CaptureLossyArray<CaptureAgentDayLink>.self, forKey: .dayLinks
            ))?.values ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case supported
        case needs
        case dayLinks = "day_links"
    }
}

/// Nested `agent_home_required` object on a capture failure with that code.
public struct CaptureAgentHomeRequired: Codable, Equatable, Sendable {
    public static let code = "agent_home_required"

    public let items: [CaptureAgentNeed]

    public init(items: [CaptureAgentNeed] = []) {
        self.items = items
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items =
            (try? container.decode(
                CaptureLossyArray<CaptureAgentNeed>.self, forKey: .items
            ))?.values ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case items
    }
}

/// One quiet preview line about an agent task.
public struct CaptureAgentLine: Equatable, Sendable {
    public let text: String
    /// True for a line that reads quieter than the rest.
    public let isDimmed: Bool

    public init(text: String, isDimmed: Bool = false) {
        self.text = text
        self.isDimmed = isDimmed
    }
}

/// How the panel arranges Bob's words about agent tasks. It adds the task's
/// name when there are several and never rewords a line.
public enum CaptureAgentPresentation {
    /// The needs in draft order, which is the order the card asks in.
    public static func ordered(_ needs: [CaptureAgentNeed]) -> [CaptureAgentNeed] {
        needs.enumerated().sorted {
            ($0.element.line, $0.element.item, $0.offset)
                < ($1.element.line, $1.element.item, $1.offset)
        }
        .map(\.element)
    }

    /// The first need the card can answer in `draft`, with how many answerable
    /// needs follow it.
    public static func firstAnswerable(
        _ needs: [CaptureAgentNeed], in draft: String
    ) -> (need: CaptureAgentNeed, moreAfter: Int)? {
        let answerable = ordered(needs).filter { $0.canAnswer(in: draft) }
        guard let first = answerable.first else { return nil }
        return (first, answerable.count - 1)
    }

    /// `🤖 Needs a home and a name · ↩ choose` under the preview. The hint
    /// shows on the task Return asks about.
    public static func needLines(
        _ needs: [CaptureAgentNeed], in draft: String
    ) -> [CaptureAgentLine] {
        let ordered = ordered(needs).filter { !$0.text.isEmpty }
        var hinted = false
        return ordered.map { need in
            var text = need.text
            if ordered.count > 1, !need.title.isEmpty {
                text += " · \(need.title)"
            }
            if !hinted, need.canAnswer(in: draft) {
                hinted = true
                text += " · ↩ choose"
            }
            return CaptureAgentLine(text: text)
        }
    }

    /// Bob's link lines. Tasks that share a line are counted on it. Different
    /// lines name their task, because the words alone would not say which is
    /// which.
    public static func linkLines(_ links: [CaptureAgentDayLink]) -> [CaptureAgentLine] {
        var order: [String] = []
        var groups: [String: [CaptureAgentDayLink]] = [:]
        for link in links {
            guard let text = link.text, !text.isEmpty else { continue }
            if groups[text] == nil { order.append(text) }
            groups[text, default: []].append(link)
        }
        return order.map { text in
            let group = groups[text] ?? []
            var line = text
            if group.count > 1 {
                line += " · \(group.count) tasks"
            } else if order.count > 1, let task = group.first?.task, !task.isEmpty {
                line += " · \(task)"
            }
            return CaptureAgentLine(text: line, isDimmed: group.allSatisfy(\.isQuiet))
        }
    }

    /// `plan 11 → 12 of 13`, as `bob capture` prints it. Nil when the plan
    /// does not change.
    public static func planText(_ budget: CapturePlanBudget?) -> String? {
        guard let meter = budget?.links, let before = meter.before, before != meter.count else {
            return nil
        }
        return "plan \(before) → \(meter.count) of \(meter.cap)"
    }

    /// A refusal without the shell command Bob ends it with, which is no help
    /// in the panel.
    public static func refusalText(_ error: String) -> String {
        error.split(separator: "\n", omittingEmptySubsequences: false)
            .prefix { !$0.hasPrefix("bob capture ") }
            .joined(separator: "\n")
    }
}
