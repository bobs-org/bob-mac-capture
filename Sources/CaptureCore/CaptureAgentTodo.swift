import Foundation

/// Batch-level `agent_todo` report on dry-run success and confirmation
/// refusals: the capture would put `#agent` on a task that still has TODOs.
/// Every string, row, and digest comes from bob; the Mac renders them
/// verbatim. Older Bob omits the whole object, and malformed values degrade
/// instead of failing the capture response.
public struct CaptureAgentTodoReport: Codable, Equatable, Sendable {
    public static let requiredCode = "agent_todo_confirmation_required"
    public static let mismatchCode = "agent_todo_confirmation_mismatch"

    /// Stands for exactly these tasks and TODOs. Opaque to the Mac.
    public let digest: String
    public let total: Int
    /// Every newly armed task, including the ones without a TODO.
    public let armedCount: Int
    public let title: String
    public let subtitle: String
    public let consequence: String
    /// The newly armed tasks that have a TODO.
    public let tasks: [CaptureAgentTodoTask]

    public init(
        digest: String = "",
        total: Int = 0,
        armedCount: Int = 0,
        title: String = "",
        subtitle: String = "",
        consequence: String = "",
        tasks: [CaptureAgentTodoTask] = []
    ) {
        self.digest = digest
        self.total = total
        self.armedCount = armedCount
        self.title = title
        self.subtitle = subtitle
        self.consequence = consequence
        self.tasks = tasks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        digest = (try? container.decodeIfPresent(String.self, forKey: .digest)) ?? ""
        total = (try? container.decodeIfPresent(Int.self, forKey: .total)) ?? 0
        armedCount = (try? container.decodeIfPresent(Int.self, forKey: .armedCount)) ?? 0
        title = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? ""
        subtitle = (try? container.decodeIfPresent(String.self, forKey: .subtitle)) ?? ""
        consequence = (try? container.decodeIfPresent(String.self, forKey: .consequence)) ?? ""
        tasks = (try? container.decodeIfPresent([CaptureAgentTodoTask].self, forKey: .tasks)) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case digest
        case total
        case armedCount = "armed_count"
        case title
        case subtitle
        case consequence
        case tasks
    }

    /// Enough to ask with. Without a digest there is nothing to confirm, and
    /// without a title or a task there is nothing to review.
    public var isUsable: Bool {
        !digest.isEmpty && !title.isEmpty && !tasks.isEmpty
    }
}

/// One newly armed task that has a TODO.
public struct CaptureAgentTodoTask: Codable, Equatable, Sendable {
    public let path: String
    /// One-based line in the note as the write would leave it.
    public let line: Int
    public let title: String
    public let count: Int
    public let excerpts: [String]

    public init(
        path: String = "",
        line: Int = 0,
        title: String = "",
        count: Int = 0,
        excerpts: [String] = []
    ) {
        self.path = path
        self.line = line
        self.title = title
        self.count = count
        self.excerpts = excerpts
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = (try? container.decodeIfPresent(String.self, forKey: .path)) ?? ""
        line = (try? container.decodeIfPresent(Int.self, forKey: .line)) ?? 0
        title = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? ""
        count = (try? container.decodeIfPresent(Int.self, forKey: .count)) ?? 0
        excerpts = (try? container.decodeIfPresent([String].self, forKey: .excerpts)) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case line
        case title
        case count
        case excerpts
    }
}

/// Card content for one `agent_todo` report. Bob owns the words; the Mac only
/// folds long lists and adds the button labels, which bob does not report.
public struct CaptureAgentTodoPresentation: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        /// Nil when one task is armed: the card's subtitle already names it.
        public let title: String?
        public let locator: String?
        public let excerpts: [String]
        /// `+2 more`, when the task has more TODOs than the card shows.
        public let more: String?

        public var accessibilityLabel: String {
            ([title, locator].compactMap { $0 } + excerpts + [more].compactMap { $0 })
                .joined(separator: ". ")
        }
    }

    public static let taskLimit = 5
    /// One task may use the room that several would share.
    public static let soleExcerptLimit = 10
    public static let sharedExcerptLimit = 3

    public let rows: [Row]
    /// `+2 more tasks`, when more tasks have TODOs than the card shows.
    public let moreTasks: String?
    /// The safe choice, which writes nothing.
    public let keepLabel: String
    public let confirmLabel: String

    public init(report: CaptureAgentTodoReport) {
        let namesTasks = report.armedCount > 1 || report.tasks.count > 1
        let limit = report.tasks.count > 1 ? Self.sharedExcerptLimit : Self.soleExcerptLimit
        rows = report.tasks.prefix(Self.taskLimit).map { task in
            let shown = Array(task.excerpts.prefix(limit))
            let hidden = max(task.count, task.excerpts.count) - shown.count
            return Row(
                title: namesTasks ? task.title : nil,
                locator: namesTasks ? "\(task.path):\(task.line)" : nil,
                excerpts: shown,
                more: hidden > 0 ? "+\(hidden) more" : nil
            )
        }
        let hiddenTasks = report.tasks.count - rows.count
        moreTasks =
            hiddenTasks > 0 ? "+\(hiddenTasks) more task\(hiddenTasks == 1 ? "" : "s")" : nil
        (keepLabel, confirmLabel) = Self.labels(forTitle: report.title)
    }

    /// The button pairs of bob's card wording (`docs/task-todos.md#wording`)
    /// for the two gestures a capture can make. A title in any other words
    /// gets labels that are true of every capture.
    private static func labels(forTitle title: String) -> (keep: String, confirm: String) {
        if title.hasPrefix("Arm #agent ") { return ("Keep untagged", "Arm anyway") }
        if title.hasPrefix("Carry into ") { return ("Don't carry", "Carry anyway") }
        return ("Keep the draft", "Capture anyway")
    }
}
