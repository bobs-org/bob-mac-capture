import Foundation

/// `bob templates list -f json`: the named templates in Bob's config, with what
/// each would add today.
public struct CaptureTaskTemplatesResponse: Decodable, Equatable, SchemaVersioned, Sendable,
    CaptureTemplateProtocolResponse
{
    public let ok: Bool
    public let schemaVersion: Int
    public let templates: [CaptureTaskTemplate]
    public let error: String?

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? container.decodeIfPresent(Bool.self, forKey: .ok)) ?? false
        schemaVersion = (try? container.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 0
        templates =
            (try? container.decodeIfPresent([CaptureTaskTemplate].self, forKey: .templates)) ?? []
        error = (try? container.decodeIfPresent(String.self, forKey: .error)) ?? nil
    }

    private enum CodingKeys: String, CodingKey {
        case ok
        case schemaVersion = "schema_version"
        case templates
        case error
    }
}

/// `bob templates show ID -f json`: one template as Bob would add it now.
public struct CaptureTaskTemplateShowResponse: Decodable, Equatable, SchemaVersioned, Sendable,
    CaptureTemplateProtocolResponse
{
    public let ok: Bool
    public let schemaVersion: Int
    /// Nil when Bob refused, and `error` says why.
    public let shown: CaptureShownTaskTemplate?
    public let error: String?

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? container.decodeIfPresent(Bool.self, forKey: .ok)) ?? false
        schemaVersion = (try? container.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 0
        shown =
            (try? container.decodeIfPresent(CaptureShownTaskTemplate.self, forKey: .template))
            ?? nil
        error = (try? container.decodeIfPresent(String.self, forKey: .error)) ?? nil
    }

    private enum CodingKeys: String, CodingKey {
        case ok
        case schemaVersion = "schema_version"
        case template
        case error
    }
}

/// A named capture draft from `task_templates` in Bob's config.
public struct CaptureTaskTemplate: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    /// The letter that picks it, or nil for a template only the arrows reach.
    public let key: String?
    /// Why Bob can't add it, in Bob's words. Usually empty.
    public let problems: [String]
    public let tasks: [CaptureTaskTemplateTask]

    public init(
        id: String,
        name: String,
        key: String? = nil,
        problems: [String] = [],
        tasks: [CaptureTaskTemplateTask] = []
    ) {
        self.id = id
        self.name = name
        self.key = key
        self.problems = problems
        self.tasks = tasks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? id
        key = (try? container.decodeIfPresent(String.self, forKey: .key)) ?? nil
        problems =
            ((try? container.decodeIfPresent([Problem].self, forKey: .problems)) ?? [])
            .map(\.message)
        tasks =
            (try? container.decodeIfPresent([CaptureTaskTemplateTask].self, forKey: .tasks)) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case key
        case problems
        case tasks
    }

    private struct Problem: Decodable {
        let message: String
    }
}

/// One task of a named template, and whether it exists.
public struct CaptureTaskTemplateTask: Decodable, Equatable, Sendable {
    public let title: String
    /// Whether using the template adds this task.
    public let isAdded: Bool

    public init(title: String, isAdded: Bool) {
        self.title = title
        self.isAdded = isAdded
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        let state = try container.decode(String.self, forKey: .state)
        // `always` is a task without a block ID, which is new every time.
        isAdded = state == "missing" || state == "always"
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case state
    }
}

/// A named template with the draft that adds what is missing.
public struct CaptureShownTaskTemplate: Decodable, Equatable, Sendable {
    public let template: CaptureTaskTemplate
    /// Empty when every task exists.
    public let draft: String
    /// The last of its tasks that exists.
    public let open: CaptureTaskTemplatePlace?

    public init(from decoder: Decoder) throws {
        template = try CaptureTaskTemplate(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        draft = try container.decode(String.self, forKey: .draft)
        open =
            (try? container.decodeIfPresent(CaptureTaskTemplatePlace.self, forKey: .open)) ?? nil
    }

    private enum CodingKeys: String, CodingKey {
        case draft
        case open
    }
}

/// Where an existing task is.
public struct CaptureTaskTemplatePlace: Decodable, Equatable, Sendable {
    /// Relative to the vault.
    public let path: String
    public let blockID: String

    public init(path: String, blockID: String) {
        self.path = path
        self.blockID = blockID
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case blockID = "block_id"
    }
}

/// One row of the Control-T shelf. Named templates come before recent ones.
public enum CaptureTemplateShelfEntry: Equatable, Identifiable, Sendable {
    case named(CaptureTaskTemplate)
    case recent(CaptureSavedTemplate)

    public var id: String {
        switch self {
        // Bob's own IDs have no colon, so the two groups never share one.
        case .named(let template): "named:\(template.id)"
        case .recent(let template): template.id
        }
    }
}

/// The keys of the Control-T shelf.
public enum CaptureTemplateShelfKeys {
    /// One key per row, named rows first. A named template has the letter from
    /// its config, or none. Recent ones take the picker alphabet in order,
    /// without the letters that named templates claim.
    public static func keys(named: [String?], recentCount: Int) -> [String?] {
        let claimed = named.map { $0?.uppercased() }
        let free = (0..<CapturePickerHelpers.maximumAcceleratorCount)
            .compactMap(CapturePickerHelpers.accelerator(for:))
            .filter { !claimed.contains($0) }
        return claimed
            + (0..<max(recentCount, 0)).map { free.indices.contains($0) ? free[$0] : nil }
    }

    public static func index(for characters: String, in keys: [String?]) -> Int? {
        guard characters.count == 1 else {
            return nil
        }
        return keys.firstIndex(of: characters.uppercased())
    }
}

/// What a named template's row on the Control-T shelf says.
public struct CaptureTaskTemplatePresentation: Equatable, Sendable {
    public enum Tone: Equatable, Sendable {
        case adds
        case exists
        case refused
    }

    /// More tasks than this fold into a last line that counts them.
    public static let maximumLineCount = 4

    public let tone: Tone
    /// `＋ 2`, `＋ 1 of 2`, `✓` or `⊘`.
    public let stateText: String
    /// The tasks, each marked as new or existing, or why Bob can't add them.
    public let lines: [String]
    public let accessibilityLabel: String
    public let accessibilityHint: String

    public init(template: CaptureTaskTemplate) {
        let total = template.tasks.count
        let added = template.tasks.filter(\.isAdded).count
        let count = added == total ? "\(added)" : "\(added) of \(total)"
        let spokenState: String
        let result: String
        if let problem = template.problems.first {
            tone = .refused
            stateText = "⊘"
            lines = [problem]
            spokenState = "can't be added, \(problem)"
            result = "check it again"
        } else {
            lines = Self.lines(for: template.tasks)
            let titles = template.tasks.map(\.title).joined(separator: ", ")
            if added == 0 {
                tone = .exists
                stateText = "✓"
                spokenState = "already added, \(titles)"
                result = "find its last task"
            } else {
                tone = .adds
                stateText = "＋ \(count)"
                spokenState = "adds \(count) \(total == 1 ? "task" : "tasks"), \(titles)"
                result = "fill in its draft"
            }
        }
        accessibilityLabel = "Template \(template.name), \(spokenState)"
        let keys = template.key.map { "\($0.uppercased()) or Return" } ?? "Return"
        accessibilityHint = "Press \(keys) to \(result)."
    }

    private static func lines(for tasks: [CaptureTaskTemplateTask]) -> [String] {
        let lines = tasks.map { "\($0.isAdded ? "＋" : "✓") \($0.title)" }
        guard lines.count > maximumLineCount else {
            return lines
        }
        let shown = maximumLineCount - 1
        return lines.prefix(shown) + ["\(lines.count - shown) more tasks"]
    }
}
