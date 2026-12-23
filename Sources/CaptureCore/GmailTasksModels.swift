import Foundation

/// Bob's `gmail_tasks` in the `bob walks` report: the two counts behind
/// Obsidian's envelope, with its wording. A list with nothing to count is
/// nil, and so are both when the scan failed (`available` is false).
public struct GmailTasksReport: Decodable, Equatable, Sendable {
    /// One pill. `label` is the count in words and `lines` name the tasks.
    public struct Pill: Decodable, Equatable, Sendable {
        public let count: Int
        public let label: String
        public let lines: [String]

        public init(count: Int, label: String, lines: [String] = []) {
            self.count = count
            self.label = label
            self.lines = lines
        }
    }

    public let available: Bool
    public let news: Pill?
    public let due: Pill?

    public init(available: Bool = true, news: Pill? = nil, due: Pill? = nil) {
        self.available = available
        self.news = news
        self.due = due
    }
}

/// One title-row Gmail mark, Obsidian's envelope pill. Bob owns the count and
/// every word; nothing is computed here.
public struct CaptureAgendaGmailMark: Hashable, Equatable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// New or replied: the red sealed envelope.
        case news
        /// Due again: the orange opened envelope.
        case due
    }

    public let kind: Kind
    public let count: Int
    /// The count in words, which is all VoiceOver reads.
    public let label: String
    /// The hover text, line by line, starting with `label`.
    public let help: [String]

    public init(kind: Kind, count: Int, label: String, help: [String]) {
        self.kind = kind
        self.count = count
        self.label = label
        self.help = help
    }

    /// The marks of a same-day report, red before orange. Empty when the
    /// report is absent, from another day, unavailable, or from an older bob.
    /// A pill without a positive count and a label is left out.
    public static func make(
        walks: WalkAttentionSnapshot?,
        today: String
    ) -> [CaptureAgendaGmailMark] {
        guard let walks, walks.date == today,
            let tasks = walks.gmailTasks, tasks.available
        else {
            return []
        }
        let pills: [(Kind, GmailTasksReport.Pill?)] = [(.news, tasks.news), (.due, tasks.due)]
        return pills.compactMap { kind, pill in
            guard let pill, pill.count > 0,
                !pill.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                return nil
            }
            return CaptureAgendaGmailMark(
                kind: kind,
                count: pill.count,
                label: pill.label,
                help: [pill.label] + pill.lines
            )
        }
    }
}
