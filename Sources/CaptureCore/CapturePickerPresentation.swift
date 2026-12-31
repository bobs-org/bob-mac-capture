import Foundation

/// An ordinary routed ID (`.note`) or a bare ` :id` / ` ^id` on a bullet
/// (`.projectTask`, from Bob's `project_task_block_id` context). The latter
/// can name a task, requirement or note and shows no `@route`.
public enum CaptureBlockIDScope: Equatable, Sendable {
    case note
    case projectTask
}

/// Which Block ID position a picker session edits: the decoded `block_id`
/// field (nil for older Bob binaries that send `pomodoro_block_id` without
/// it), the route, the marker (`:` or `^`), the intent, and Bob's ID rules
/// (nil when Bob's grammar is missing or unreadable, which disables
/// type-through and New ID rows).
public struct BlockIDPickerContext: Equatable, Sendable {
    public let field: CaptureBlockIDField?
    public let route: String
    public let marker: String
    public let intent: CaptureBlockIDIntent
    public let rules: BlockIDRules?
    public let scope: CaptureBlockIDScope

    public init(
        field: CaptureBlockIDField?,
        route: String,
        marker: String,
        intent: CaptureBlockIDIntent,
        rules: BlockIDRules?,
        scope: CaptureBlockIDScope = .note
    ) {
        self.field = field
        self.route = route
        self.marker = marker
        self.intent = intent
        self.rules = rules
        self.scope = scope
    }

    /// Link intent, or no field (older Bob): browse the note's tasks.
    /// Anything else is the New ID composer.
    public var isNewIDMode: Bool {
        intent == .new || intent == .projectNote || intent == .unsupported
    }

    /// Note file the picker browses (`sase.md`), from Bob's
    /// `relative_target` when present.
    public var noteTarget: String {
        if let relativeTarget = field?.relativeTarget, !relativeTarget.isEmpty {
            return relativeTarget
        }
        return "\(route).md"
    }

    /// Follow-up keystrokes taught after the first insert. A `^` ID takes `@`
    /// to seal a project note (with `@#name` picking its Pomodoro). A `:` ID on
    /// an item with text (a new Next task) takes `#name`, `=`, or the same `@`
    /// seal, which also lets the user pick which of the project's tasks to link.
    /// A bare `:` link takes `#name` or `=`. Project notes and project-task IDs
    /// need no follow-up.
    public var teachingLine: String? {
        if intent == .projectNote || intent == .unsupported || scope == .projectTask
            || field?.destinationKind == "notebook"
        {
            return nil
        }
        if marker == "^" {
            return "Then type @ for a project note (@#name picks its Pomodoro)"
        }
        if intent == .new {
            return "Then type #name, = to start, or @ for a project note whose tasks you pick"
        }
        return "Then type #name or = to start"
    }

    /// Marker token naming the position (`@sase:` / `@sase^`, or the bare
    /// ` :` / ` ^` project-task sigil with no `@route`).
    public var scopeToken: String {
        if scope == .projectTask {
            return " \(marker)"
        }
        return "@\(route)\(marker)"
    }
}

/// Which picker source a session belongs to. `^`, `:`, `&`, `*`, `~`, `~~`,
/// the Block ID picker, and the two Go To scopes are sources
/// feeding one state machine, routing, focus repair, filter field, sizing,
/// and card.
public enum CapturePickerSource: Equatable, Sendable {
    case activeTask
    case taskLink
    case taskGoto
    /// The Go To card's other verb: the same task list, but Return puts a copy
    /// of the task in the draft.
    case taskDuplicate
    case noteGoto
    case dependency
    case blockedTask
    case linksTo
    case linkedFrom
    case taskComplete
    case wikilinkTask(WikilinkTaskPickerContext)
    case blockID(BlockIDPickerContext)
    case parentTask(ParentTaskPickerContext)
    case projectTaskMove(ProjectTaskMovePickerContext)

    /// True for `~` / `~~` relation pickers.
    public var isRelation: Bool {
        switch self {
        case .linksTo, .linkedFrom:
            return true
        default:
            return false
        }
    }

    /// True for `&` / `*` / `~` / `~~` relationship-modifier pickers.
    public var isRelationshipModifier: Bool {
        switch self {
        case .dependency, .blockedTask, .linksTo, .linkedFrom:
            return true
        default:
            return false
        }
    }

    /// The block-ID scope, so the fuzzy index shapes rows (no `@route`)
    /// for a project-task session. `.note` for the `^` source.
    public var blockIDScope: CaptureBlockIDScope {
        if case .blockID(let context) = self {
            return context.scope
        }
        return .note
    }

    /// Server-authored parent-task context when this source is `.parentTask`.
    public var parentTaskContext: ParentTaskPickerContext? {
        if case .parentTask(let context) = self {
            return context
        }
        return nil
    }

    /// Server-authored move context when this source is `.projectTaskMove`.
    public var projectTaskMoveContext: ProjectTaskMovePickerContext? {
        if case .projectTaskMove(let context) = self {
            return context
        }
        return nil
    }

    /// True when this source is the Task Wikilink (`((`) picker.
    public var isWikilinkTask: Bool {
        if case .wikilinkTask = self {
            return true
        }
        return false
    }

    /// True when Command-X switches this picker between open and closed
    /// tasks: Go To Tasks, Duplicate, Link to Task (`((`), and the `~` / `~~`
    /// relation pickers. `&` Depends On and `*` Blocked stay open-only: a
    /// closed prerequisite never blocks.
    public var supportsClosedTaskScope: Bool {
        gotoScope == .tasks || isWikilinkTask || isRelation
    }

    /// Session-cache source for the closed-scope pickers. Go To Tasks and
    /// Duplicate show one list, so they share its caches.
    public var closedTaskScopeKind: CaptureClosedTaskScopeState.SourceKind? {
        switch self {
        case .taskGoto, .taskDuplicate:
            return .taskGoto
        case .wikilinkTask:
            return .wikilinkTask
        case .linksTo:
            return .linksTo
        case .linkedFrom:
            return .linkedFrom
        default:
            return nil
        }
    }

    /// What a filter miss calls the open tasks of a closed-scope picker.
    public var openTaskNoun: String {
        switch self {
        case .taskGoto: "tasks to open"
        case .taskDuplicate: "tasks to duplicate"
        default: "tasks"
        }
    }

    /// Server-authored wikilink-task context when this source is `.wikilinkTask`.
    public var wikilinkTaskContext: WikilinkTaskPickerContext? {
        if case .wikilinkTask(let context) = self {
            return context
        }
        return nil
    }

    public var dependencyDirection: DependencyPickerDirection? {
        switch self {
        case .dependency:
            return .prerequisite
        case .blockedTask:
            return .blocks
        case .linksTo:
            return .linksTo
        case .linkedFrom:
            return .linkedFrom
        default:
            return nil
        }
    }

    /// Draft byte the picker opened on (`^` for active tasks, `:`, `&`, or `*`
    /// for the pickers, `:` or `^` for block IDs, `+` for parent tasks). Nil
    /// for Go To, which opens on its own keys and holds no byte in the draft.
    /// Backspace on an empty filter removes this byte together with any
    /// fragment it opened on, except parent-task which uses Bob's
    /// `trigger_removal_range` instead of hunting for the marker.
    public var triggerByte: UInt8? {
        switch self {
        case .activeTask:
            return 94 // `^`
        case .taskLink:
            return 58 // `:`
        case .taskGoto, .taskDuplicate, .noteGoto:
            return nil
        case .dependency:
            return 38 // `&`
        case .blockedTask:
            return 42 // `*`
        case .linksTo, .linkedFrom:
            return 126 // `~` (both `~` and `~~` start with this byte)
        case .taskComplete:
            return 33 // `!`
        case .wikilinkTask(_):
            return 40 // `(` (the `((` trigger starts with `(`)
        case .blockID(let context):
            return context.marker == "^" ? 94 : 58 // `^` or `:`
        case .parentTask:
            return 43 // `+`
        case .projectTaskMove(let context):
            return context.scopeToken == "^" ? 94 : 58 // `^` or `:`
        }
    }

    /// Filter-field placeholder while this source is open.
    public var filterPlaceholder: String {
        switch self {
        case .activeTask:
            return "Filter by task, note, ^id, or Pomodoro"
        case .taskLink:
            return "Search tasks by text, note, or ^id"
        case .taskGoto:
            return "Search tasks to open by text, note, or ^id"
        case .taskDuplicate:
            return "Search tasks to duplicate by text, note, or ^id"
        case .noteGoto:
            return "Search notes by title, alias, or path"
        case .dependency:
            return "Search tasks by text, note, or ^id"
        case .blockedTask:
            return "Search tasks to block by text, note, or ^id"
        case .linksTo, .linkedFrom:
            return "Search tasks by text, note, or ^id"
        case .taskComplete:
            return "Search open tasks to complete"
        case .wikilinkTask(_):
            return "Search every task by text, note, or ^id"
        case .blockID(let context):
            if context.isNewIDMode {
                return "Type a new ID for \(context.noteTarget)"
            }
            let suffix = context.field == nil ? "" : ", or type a new ID"
            return "Filter \(context.noteTarget) tasks\(suffix)"
        case .parentTask(let context):
            if context.isVault {
                return "Search tasks by text, note, or +id"
            }
            return "Filter \(context.noteFileName) tasks"
        case .projectTaskMove(let context):
            return "Filter \(context.noteFileName) tasks"
        }
    }

    /// Filter-field accessibility label while this source is open.
    public var filterAccessibilityLabel: String {
        switch self {
        case .activeTask:
            return "Filter active tasks"
        case .taskLink:
            return "Search open tasks"
        case .taskGoto:
            return "Search tasks to open"
        case .taskDuplicate:
            return "Search tasks to duplicate"
        case .noteGoto:
            return "Search notes to open"
        case .dependency:
            return "Search tasks to depend on"
        case .blockedTask:
            return "Search tasks to block"
        case .linksTo:
            return "Search tasks to link to"
        case .linkedFrom:
            return "Search tasks that will link here"
        case .taskComplete:
            return "Search open tasks to complete"
        case .wikilinkTask(_):
            return "Search every task to link"
        case .blockID(let context):
            if context.isNewIDMode {
                return "Type a new block ID for \(context.noteTarget)"
            }
            return "Filter \(context.noteTarget) tasks"
        case .parentTask(let context):
            if context.isVault {
                return "Search open tasks across capture notes"
            }
            return "Filter \(context.noteFileName) tasks"
        case .projectTaskMove(let context):
            return "Filter \(context.noteFileName) tasks to move"
        }
    }

    /// Scope-token symbol text (`^`, `@sase:`) shown in the filter bar
    /// capsule. Go To shows the chord that switches it.
    public var scopeSymbolText: String {
        switch self {
        case .activeTask:
            return "^"
        case .taskLink:
            return ":"
        case .taskGoto, .noteGoto:
            return "⌃F"
        case .taskDuplicate:
            return "⌘D"
        case .dependency:
            return "&"
        case .blockedTask:
            return "*"
        case .linksTo:
            return "~"
        case .linkedFrom:
            return "~~"
        case .taskComplete:
            return "!"
        case .wikilinkTask(_):
            return "(("
        case .blockID(let context):
            return context.scopeToken
        case .parentTask(let context):
            return context.scopeToken
        case .projectTaskMove(let context):
            return context.scopeToken
        }
    }

    /// True for the Block ID picker over a sealed project note's ID. The filter
    /// bar tints its "Project note" caption brown to match the editor chip.
    public var isProjectNoteScope: Bool {
        if case .blockID(let context) = self {
            return context.intent == .projectNote
        }
        return false
    }

    /// Scope-token caption (`Active Tasks`, `Tasks`, `New ID`) shown in the
    /// filter bar capsule.
    public var scopeCaption: String {
        scopeCaption(includesClosedTasks: false)
    }

    public func scopeCaption(
        includesClosedTasks: Bool = false,
        includesArchivedNotes: Bool = false
    ) -> String {
        if self == .taskGoto, includesClosedTasks {
            return "Go To · Closed"
        }
        if self == .taskDuplicate, includesClosedTasks {
            return "Duplicate · Closed"
        }
        if isWikilinkTask, includesClosedTasks {
            return "Link to Task · Closed"
        }
        if self == .linksTo, includesClosedTasks {
            return "Links To · Closed"
        }
        if self == .linkedFrom, includesClosedTasks {
            return "Linked From · Closed"
        }
        if self == .noteGoto, includesArchivedNotes {
            return "Go To · Archive"
        }
        switch self {
        case .activeTask:
            return "Active Tasks"
        case .taskLink:
            return "Open Tasks"
        case .taskGoto:
            return "Go To · Tasks"
        case .taskDuplicate:
            return "Duplicate"
        case .noteGoto:
            return "Go To · Notes"
        case .dependency:
            return "Depends On"
        case .blockedTask:
            return "Blocks"
        case .linksTo:
            return "Links To"
        case .linkedFrom:
            return "Linked From"
        case .taskComplete:
            return "Complete"
        case .wikilinkTask(_):
            return "Link to Task"
        case .blockID(let context):
            if context.intent == .projectNote {
                return "Project note"
            }
            if context.scope == .projectTask {
                return context.marker == ":" ? "Linked task" : "Block ID"
            }
            return context.isNewIDMode ? "New ID" : "Tasks"
        case .parentTask(let context):
            return context.isVault ? "All capture notes" : context.noteFileName
        case .projectTaskMove(let context):
            return context.noteFileName
        }
    }

    /// Reopen-chip label shown instead of the picker.
    public var chipLabel: String {
        switch self {
        case .activeTask:
            return "Browse active tasks"
        case .taskLink:
            return "Browse open tasks"
        case .taskGoto:
            return "Go to a task"
        case .taskDuplicate:
            return "Duplicate a task"
        case .noteGoto:
            return "Go to a note"
        case .dependency:
            return "Choose dependency"
        case .blockedTask:
            return "Choose task to block"
        case .linksTo:
            return "Choose a task to link to"
        case .linkedFrom:
            return "Choose a task that will link here"
        case .taskComplete:
            return "Pick a task to complete"
        case .wikilinkTask(_):
            return "Link a task"
        case .blockID(let context):
            if context.isNewIDMode {
                return "Suggest an ID for \(context.noteTarget)"
            }
            return "Browse \(context.noteTarget) tasks"
        case .parentTask(let context):
            if context.mergeInTargetTitle != nil {
                return "Choose a task to merge in"
            }
            if context.isOwnerMode {
                return CaptureRelationshipCopy.relateStatusText
            }
            return context.isVault ? "Select a parent task" : "Append to a task"
        case .projectTaskMove:
            return "Move a task into the new project"
        }
    }

    /// Reopen-chip SF Symbol name.
    public var chipIcon: String {
        switch self {
        case .activeTask:
            return "list.bullet.rectangle.portrait"
        case .taskLink:
            return "magnifyingglass"
        case .taskGoto:
            return "arrow.up.forward.square"
        case .taskDuplicate:
            return "plus.square.on.square"
        case .noteGoto:
            return "doc.text"
        case .dependency:
            return "link"
        case .blockedTask:
            return "arrow.down.to.line"
        case .linksTo, .linkedFrom:
            return "arrow.left.arrow.right"
        case .taskComplete:
            return "checkmark.circle"
        case .wikilinkTask(_):
            return "link"
        case .blockID(let context):
            return context.isNewIDMode ? "sparkles" : "list.bullet.rectangle.portrait"
        case .parentTask:
            return "plus"
        case .projectTaskMove:
            return "arrow.right.square"
        }
    }

    /// Reopen-chip help text.
    public var chipHelp: String {
        switch self {
        case .activeTask:
            return "Reopen the Active Task Picker for the ^ item (Tab)."
        case .taskLink:
            return "Reopen the Task Link Picker for the : item (Tab)."
        case .taskGoto:
            return "Search tasks to open (Control-Shift-F)."
        case .taskDuplicate:
            return "Search tasks to duplicate (Command-D)."
        case .noteGoto:
            return "Search notes to open (Control-Shift-F then Control-F)."
        case .dependency:
            return "Reopen the dependency picker for the & item (Tab)."
        case .blockedTask:
            return "Reopen the blocks picker for the * item (Tab)."
        case .linksTo:
            return "Reopen the links-to picker for the ~ item (Tab)."
        case .linkedFrom:
            return "Reopen the linked-from picker for the ~~ item (Tab)."
        case .taskComplete:
            return "Reopen the Complete picker for the ! item (Tab)."
        case .wikilinkTask(_):
            return "Reopen the Task Wikilink picker for the (( token (Tab)."
        case .blockID(let context):
            return "Reopen the Block ID picker for \(context.scopeToken) (Tab)."
        case .parentTask(let context):
            return "Reopen the parent-task picker for the \(context.scopeToken) item (Tab)."
        case .projectTaskMove(let context):
            return "Reopen the move picker for the \(context.scopeToken) item (Tab)."
        }
    }

    /// Reopen-chip accessibility label.
    public var chipAccessibilityLabel: String {
        switch self {
        case .activeTask:
            return "Browse active tasks"
        case .taskLink:
            return "Browse open tasks"
        case .taskGoto:
            return "Go to a task"
        case .taskDuplicate:
            return "Duplicate a task"
        case .noteGoto:
            return "Go to a note"
        case .dependency:
            return "Choose dependency"
        case .blockedTask:
            return "Choose task to block"
        case .linksTo:
            return "Choose a task to link to"
        case .linkedFrom:
            return "Choose a task that will link here"
        case .taskComplete:
            return "Pick a task to complete"
        case .wikilinkTask(_):
            return "Link a task"
        case .blockID:
            return chipLabel
        case .parentTask:
            return chipLabel
        case .projectTaskMove:
            return chipLabel
        }
    }

    /// Reopen-chip accessibility hint.
    public var chipAccessibilityHint: String {
        switch self {
        case .activeTask:
            return "Opens the Active Task Picker for the current item."
        case .taskLink:
            return "Opens the Task Link Picker for the current item."
        case .taskGoto:
            return "Opens the Go To picker for the current draft."
        case .taskDuplicate:
            return "Opens the Duplicate picker for the current draft."
        case .noteGoto:
            return "Opens the Go To Notes picker for the current draft."
        case .dependency:
            return "Opens the dependency picker for the current item."
        case .blockedTask:
            return "Opens the blocks picker for the current item."
        case .linksTo:
            return "Opens the links-to picker for the current item."
        case .linkedFrom:
            return "Opens the linked-from picker for the current item."
        case .taskComplete:
            return "Opens the Complete picker for the current item."
        case .wikilinkTask(_):
            return "Opens the Task Wikilink picker for the current draft."
        case .blockID(let context):
            return "Opens the Block ID picker for \(context.scopeToken)."
        case .parentTask(let context):
            return "Opens the parent-task picker for \(context.scopeToken)."
        case .projectTaskMove(let context):
            return "Opens the move picker for \(context.scopeToken)."
        }
    }

    /// Card accessibility label.
    public var cardAccessibilityLabel: String {
        switch self {
        case .activeTask:
            return "Active task picker"
        case .taskLink:
            return "Task link picker"
        case .taskGoto:
            return "Go To Tasks picker"
        case .taskDuplicate:
            return "Duplicate Task picker"
        case .noteGoto:
            return "Go To Notes picker"
        case .dependency:
            return "Dependency picker"
        case .blockedTask:
            return "Blocks picker"
        case .linksTo:
            return "Links-to picker"
        case .linkedFrom:
            return "Linked-from picker"
        case .taskComplete:
            return "Complete picker"
        case .wikilinkTask(_):
            return "Task wikilink picker"
        case .blockID(let context):
            if context.isNewIDMode {
                return "New block ID for \(context.noteTarget)"
            }
            return "Task picker for \(context.noteTarget)"
        case .parentTask(let context):
            if context.isVault {
                return "Parent task picker"
            }
            return "Parent task picker for \(context.noteFileName)"
        case .projectTaskMove(let context):
            return "Move picker for \(context.noteFileName)"
        }
    }

    /// Card accessibility hint.
    public var cardAccessibilityHint: String {
        switch self {
        case .activeTask:
            return "Arrow keys move, Return inserts the task, Control-Return inserts, captures, and opens, Escape cancels."
        case .taskLink:
            return "Arrow keys move, Return inserts the task link, Shift-Return inserts it and starts its session, Control-Return inserts, captures, and opens, Escape cancels."
        case .taskGoto:
            return
                "Arrow keys move, Return, Tab, Command-Return, or Control-Return opens the task in Obsidian without writing, Control-F switches to notes, Command-D switches to Duplicate, Escape cancels."
        case .taskDuplicate:
            return
                "Arrow keys move, Return or Tab inserts a copy into your draft, Control-F switches to Go To, Escape cancels."
        case .noteGoto:
            return
                "Arrow keys move, Return, Tab, Command-Return, or Control-Return opens the note in Obsidian without writing, Control-F switches to tasks, Escape cancels."
        case .dependency:
            return "Arrow keys move, Return inserts the prerequisite, Command Return inserts and captures, Control-Return inserts, captures, and opens, Escape cancels."
        case .blockedTask:
            return "Arrow keys move, Return inserts the task to block, Command Return inserts and captures, Control-Return inserts, captures, and opens, Escape cancels."
        case .linksTo, .linkedFrom:
            return "Arrow keys move, Return inserts the relation, Control-Return links with a relation, Command Return inserts and captures, tilde or equals flips direction, Escape cancels."
        case .taskComplete:
            return "Arrow keys move, Return inserts the task, Shift Return inserts it and starts the next, Command Return inserts and captures, Control-Return completes and opens, Escape cancels."
        case .wikilinkTask(_):
            return "Arrow keys move, Return inserts the link, Command Return inserts and captures, Control Return inserts, captures, and opens, Escape cancels."
        case .blockID(let context):
            if context.isNewIDMode {
                return "Arrow keys move, Return inserts the ID, Control-Return inserts, captures, and opens, Escape cancels."
            }
            return "Arrow keys move, Return inserts the task, Control-Return inserts, captures, and opens, Escape cancels."
        case .parentTask:
            return "Arrow keys move, Return inserts the parent task, Control-Return inserts, captures, and opens, Escape cancels."
        case .projectTaskMove:
            return "Arrow keys move, Return inserts the task, Shift-Return inserts it and moves another, Escape cancels."
        }
    }

    /// Announcement prefix when the card appears (`"Active tasks, 72 tasks"`).
    public var appearedAnnouncementPrefix: String {
        switch self {
        case .activeTask:
            return "Active tasks"
        case .taskLink:
            return "Open tasks"
        case .taskGoto:
            return "Go To Tasks"
        case .taskDuplicate:
            return "Tasks to duplicate"
        case .noteGoto:
            return "Go To Notes"
        case .dependency:
            return "Prerequisites"
        case .blockedTask:
            return "Tasks to block"
        case .linksTo:
            return "Tasks to link to"
        case .linkedFrom:
            return "Tasks that will link here"
        case .taskComplete:
            return "Tasks to complete"
        case .wikilinkTask(_):
            return "Task wikilinks"
        case .blockID(let context):
            if context.isNewIDMode {
                return "New ID for \(context.noteTarget)"
            }
            return "\(context.noteTarget) tasks"
        case .parentTask(let context):
            return context.isVault ? "All capture notes" : "\(context.noteFileName) tasks"
        case .projectTaskMove(let context):
            return "\(context.noteFileName) tasks"
        }
    }

    /// Footer key hints in display order. Control-Return sits just before
    /// Escape so ViewThatFits can drop it first.
    public func keyHintItems(
        includesClosedTasks: Bool = false,
        includesArchivedNotes: Bool = false
    ) -> [(keys: String, action: String)] {
        insertingControlReturnHint(
            into: coreKeyHintItems(
                includesClosedTasks: includesClosedTasks,
                includesArchivedNotes: includesArchivedNotes
            )
        )
    }

    /// Full hints, then the same list without the hint that goes first when
    /// space is tight: Control-Return *open*, or Go To's `⌘D`. Relation pickers keep their `⌃↩` link-with-a-relation hint in every
    /// variant, including narrow layouts.
    public func keyHintVariants(
        includesClosedTasks: Bool = false,
        includesArchivedNotes: Bool = false
    ) -> [[(
        keys: String, action: String
    )]] {
        let items = keyHintItems(
            includesClosedTasks: includesClosedTasks,
            includesArchivedNotes: includesArchivedNotes
        )
        guard let expendable = self == .taskGoto ? Self.duplicateHint : controlReturnHint else {
            return [items]
        }
        let compact = items.filter {
            $0.keys != expendable.keys || $0.action != expendable.action
        }
        if compact.count == items.count {
            return [items]
        }
        return [items, compact]
    }

    private static let duplicateHint = (keys: "⌘D", action: "Duplicate")

    private var controlReturnHint: (keys: String, action: String)? {
        switch self {
        case .taskGoto, .taskDuplicate, .noteGoto, .linksTo, .linkedFrom:
            return nil
        case .blockID(let context) where context.field?.goto?.eligible == true:
            // Control-Return lands exactly like Return in the Go To browse:
            // nothing is captured, so there is no capture-and-open hint.
            return nil
        case .taskComplete:
            return ("⌃↩", "Complete & Open")
        default:
            return ("⌃↩", "Capture & Open")
        }
    }

    private func insertingControlReturnHint(
        into items: [(keys: String, action: String)]
    ) -> [(keys: String, action: String)] {
        guard let hint = controlReturnHint else {
            return items
        }
        var items = items
        let insertAt = items.last?.keys == "esc" ? items.count - 1 : items.count
        items.insert(hint, at: insertAt)
        return items
    }

    private func coreKeyHintItems(
        includesClosedTasks: Bool,
        includesArchivedNotes: Bool = false
    ) -> [(keys: String, action: String)] {
        switch self {
        case .activeTask:
            return [
                ("↑↓", "Move"),
                ("↩", "Insert"),
                ("⌘↩", "Insert & Capture"),
                ("esc", "Clear / Cancel"),
            ]
        case .taskLink:
            return [
                ("↑↓", "Move"),
                ("↩", "Link"),
                ("⇧↩", "Link & Start"),
                ("⌘↩", "Link & Capture"),
                ("esc", "Clear / Cancel"),
            ]
        case .taskGoto:
            var items: [(keys: String, action: String)] = [
                ("↑↓", "Move"),
                ("↩", "Open"),
                ("⌃F", "Notes"),
                ("esc", "Clear / Cancel"),
            ]
            let toggleHint = ("⌘X", includesClosedTasks ? "Show Open" : "Show Closed")
            items.insert(toggleHint, at: items.count - 1)
            items.insert(Self.duplicateHint, at: items.count - 1)
            return items
        case .taskDuplicate:
            return [
                ("↑↓", "Move"),
                ("↩", "Insert Copy"),
                ("⌘X", includesClosedTasks ? "Show Open" : "Show Closed"),
                ("⌃F", "Go To"),
                ("esc", "Clear / Cancel"),
            ]
        case .noteGoto:
            var items: [(keys: String, action: String)] = [
                ("↑↓", "Move"),
                ("↩", "Open"),
                ("⌃F", "Tasks"),
                ("esc", "Clear / Cancel"),
            ]
            let toggleHint = ("⌘X", includesArchivedNotes ? "Show Notes" : "Show Archive")
            items.insert(toggleHint, at: items.count - 1)
            return items
        case .dependency:
            // Shift-Return has no start-session behavior on this source:
            // dependencies never smuggle a Pomodoro start into the capture.
            return [
                ("↑↓", "Move"),
                ("↩", "Use task"),
                ("⌘↩", "Capture"),
                ("esc", "Clear / Cancel"),
            ]
        case .blockedTask:
            return [
                ("↑↓", "Move"),
                ("↩", "Block task"),
                ("⌘↩", "Capture"),
                ("esc", "Clear / Cancel"),
            ]
        case .linksTo, .linkedFrom:
            var items = [
                ("↑↓", "Move"),
                ("↩", "Link"),
                ("⌃↩", "Link with a relation"),
                ("~", "Flip direction"),
                ("⌘↩", "Capture"),
                ("esc", "Clear / Cancel"),
            ]
            items.insert(
                ("⌘X", includesClosedTasks ? "Show Open" : "Show Closed"),
                at: items.count - 1
            )
            return items
        case .taskComplete:
            return [
                ("↑↓", "Move"),
                ("↩", "Insert"),
                ("⇧↩", "Insert & next"),
                ("⌘↩", "Complete"),
                ("esc", "Clear / Cancel"),
            ]
        case .wikilinkTask(_):
            return [
                ("↑↓", "Move"),
                ("↩", "Insert link"),
                ("⌘↩", "Insert & Capture"),
                ("⌘X", includesClosedTasks ? "Show Open" : "Show Closed"),
                ("esc", "Clear / Cancel"),
            ]
        case .blockID(let context):
            if context.field?.goto?.eligible == true {
                return [
                    ("↑↓", "Move"),
                    ("↩", "Open"),
                    ("⇥", "Complete"),
                    ("esc", "Clear / Cancel"),
                ]
            }
            if context.isNewIDMode {
                return [
                    ("↑↓", "Move"),
                    ("↩", "Insert"),
                    ("⌘↩", "Insert & Capture"),
                    ("␣", "Insert & keep typing"),
                    ("esc", "Clear / Cancel"),
                ]
            }
            return [
                ("↑↓", "Move"),
                ("↩", "Insert"),
                ("⌘↩", "Insert & Capture"),
                ("esc", "Clear / Cancel"),
            ]
        case .parentTask:
            // Shift-Return never starts a plus-selected task; it is consumed
            // like the other non-link sources.
            return [
                ("↑↓", "Move"),
                ("↩", "Select Task"),
                ("⌘↩", "Select & Capture"),
                ("esc", "Clear / Cancel"),
            ]
        case .projectTaskMove:
            return [
                ("↑↓", "Move"),
                ("↩", "Move"),
                ("⇧↩", "Move & add another"),
                ("esc", "Close"),
            ]
        }
    }

    /// Footer key-hints accessibility label.
    public var keyHintsAccessibilityLabel: String {
        keyHintsAccessibilityLabel(includesClosedTasks: false)
    }

    public func keyHintsAccessibilityLabel(
        includesClosedTasks: Bool = false,
        includesArchivedNotes: Bool = false
    ) -> String {
        switch self {
        case .activeTask:
            return "Picker keys: up and down to move, Return to insert, Command Return to insert and capture, Control Return to insert, capture, and open, Escape to clear or cancel."
        case .taskLink:
            return "Picker keys: up and down to move, Return to link, Shift Return to link and start, Command Return to link and capture, Control Return to link, capture, and open, Escape to clear or cancel."
        case .taskGoto:
            let toggle =
                includesClosedTasks
                ? "Command X to show open tasks"
                : "Command X to show closed tasks"
            return
                "Picker keys: up and down to move, Return, Tab, Command Return, or Control Return to open the task in Obsidian without writing, Control F to switch to notes, \(toggle), Command D to duplicate a task, Escape to clear or cancel."
        case .taskDuplicate:
            let toggle =
                includesClosedTasks
                ? "Command X to show open tasks"
                : "Command X to show closed tasks"
            return
                "Picker keys: up and down to move, Return or Tab to insert a copy, \(toggle), Control F to switch to Go To, Escape to clear or cancel."
        case .noteGoto:
            let toggle =
                includesArchivedNotes
                ? "Command X to show notes"
                : "Command X to show archived notes"
            return
                "Picker keys: up and down to move, Return, Tab, Command Return, or Control Return to open the note in Obsidian without writing, Control F to switch to tasks, \(toggle), Escape to clear or cancel."
        case .dependency:
            return "Picker keys: up and down to move, Return to use the task, Command Return to use it and capture, Control Return to use it, capture, and open, Escape to clear or cancel."
        case .blockedTask:
            return "Picker keys: up and down to move, Return to block the task, Command Return to block it and capture, Control Return to block it, capture, and open, Escape to clear or cancel."
        case .linksTo, .linkedFrom:
            let toggle =
                includesClosedTasks
                ? "Command X to show open tasks"
                : "Command X to show closed tasks"
            return
                "Picker keys: up and down to move, Return to link, Shift Return to link with a relation, tilde to flip direction, Command Return to link and capture, \(toggle), Escape to clear or cancel."
        case .taskComplete:
            return "Picker keys: up and down to move, Return to insert, Shift Return to insert and start the next, Command Return to insert and capture, Control Return to complete and open, Escape to clear or cancel."
        case .wikilinkTask(_):
            let toggle =
                includesClosedTasks
                ? "Command X to show open tasks"
                : "Command X to show closed tasks"
            return
                "Picker keys: up and down to move, Return to insert the link, Command Return to insert and capture, \(toggle), Control Return to insert, capture, and open, Escape to clear or cancel."
        case .blockID(let context):
            if context.field?.goto?.eligible == true {
                return "Picker keys: up and down to move, Return or Control Return to open in Obsidian without writing, Tab to complete the ID, Escape to clear or cancel."
            }
            if context.isNewIDMode {
                return "Picker keys: up and down to move, Return to insert, Command Return to insert and capture, Control Return to insert, capture, and open, Space to insert and keep typing, Escape to clear or cancel."
            }
            return "Picker keys: up and down to move, Return to insert, Command Return to insert and capture, Control Return to insert, capture, and open, Escape to clear or cancel."
        case .parentTask:
            return "Picker keys: up and down to move, Return to select the task, Command Return to select and capture, Control Return to select, capture, and open, Escape to clear or cancel."
        case .projectTaskMove:
            return "Picker keys: up and down to move, Return to move, Shift Return to move and add another, Escape to close."
        }
    }

    /// UserDefaults key recording that an insert happened, so the detail
    /// strip can teach follow-up keystrokes after the first use.
    public var pickerUsedDefaultsKey: String {
        switch self {
        case .activeTask:
            return "org.bobs.bob-mac-capture.active-task-picker-used"
        case .taskLink:
            return "org.bobs.bob-mac-capture.task-link-picker-used"
        case .taskGoto:
            return "org.bobs.bob-mac-capture.task-goto-picker-used"
        case .taskDuplicate:
            return "org.bobs.bob-mac-capture.task-duplicate-picker-used"
        case .noteGoto:
            return "org.bobs.bob-mac-capture.note-goto-picker-used"
        case .dependency:
            return "org.bobs.bob-mac-capture.dependency-picker-used"
        case .blockedTask:
            return "org.bobs.bob-mac-capture.blocked-task-picker-used"
        case .linksTo:
            return "org.bobs.bob-mac-capture.links-to-picker-used"
        case .linkedFrom:
            return "org.bobs.bob-mac-capture.linked-from-picker-used"
        case .taskComplete:
            return "org.bobs.bob-mac-capture.task-complete-picker-used"
        case .wikilinkTask(_):
            return "org.bobs.bob-mac-capture.wikilink-task-picker-used"
        case .blockID:
            return "org.bobs.bob-mac-capture.block-id-picker-used"
        case .parentTask:
            return "org.bobs.bob-mac-capture.parent-task-picker-used"
        case .projectTaskMove:
            return "org.bobs.bob-mac-capture.project-task-move-picker-used"
        }
    }

    /// Quiet hints for Bob-authored picker continuation keys. Nil when the
    /// current picker has no continuation action.
    public var operatorContinuationHint: String? {
        switch self {
        case .parentTask(let context) where context.isLonePlusOperator:
            return "Type a number or + to adjust; Esc to extend +5m"
        case .projectTaskMove(let context) where context.actionContinuationKeys.contains("^"):
            return "Type ^ again to choose tasks from \(context.noteFileName)"
        default:
            return nil
        }
    }

    /// Locator separator between route and block ID (`:` for `:`/`^`/`&`/Go To,
    /// `+` for parent-task, the session marker for block IDs, `#^` for the
    /// Task Wikilink picker which renders the link it will insert).
    public var locatorMarker: String {
        switch self {
        case .parentTask:
            return "+"
        case .projectTaskMove(let context):
            return context.scopeToken
        case .blockID(let context):
            return context.marker
        case .wikilinkTask(_):
            return "#^"
        case .activeTask, .taskLink, .taskGoto, .taskDuplicate, .noteGoto, .dependency,
            .blockedTask, .linksTo, .linkedFrom,
            .taskComplete:
            return ":"
        }
    }
}

/// Which incomplete picker need a parse reports. Each need carries the calm
/// status line shown instead of the doomed live dry run. Precedence is
/// `activeTask`, then `taskLink`, then `taskGoto`, then `noteGoto`, then
/// `mergeInSource`, then `taskParent`, then `dependency`, then `blockedTask`,
/// then `relationTarget`, then `relationLabel`, then `taskComplete`, then
/// `wikilinkTask`, then `pomodoroID`, then `pomodoroSplitType`, then
/// `pomodoroMergeDestination`, then `blockID`, then `projectTaskMove`, then
/// `templateRow`, then `listItem`, then `section`, then `dependencyTarget`,
/// then `pomodoroStart`, then `sasePayload`, then `saseBlockClose`, then
/// `notebookNote`.
/// Bob also reports `dependency_target` beside an unfinished marker. That
/// marker's own need wins, so the list or the ID prompt opens instead of the
/// owner hint.
public enum CapturePickerNeed: Equatable, Sendable {
    case activeTask
    case taskLink
    /// A Bob older than grammar 60 still parses a leading `/` or `//` as Go
    /// To. The draft opens no picker for it; the status names the Go To keys.
    case taskGoto
    case noteGoto
    case taskParent
    case mergeInSource
    case dependency
    case blockedTask
    case relationTarget
    case relationLabel
    case taskComplete
    case wikilinkTask
    case dependencyTarget
    case pomodoroID
    case blockID
    case pomodoroStart
    case pomodoroSplitType
    case pomodoroMergeDestination
    case templateRow
    /// A lone `@file` or `@file#section` header with no bullet under it yet.
    case listItem
    /// An unterminated quoted section selector (`@route#"…`): finish the
    /// quoted name instead of flashing Bob's `incomplete_section` refusal.
    case section
    /// A notebook route with no note text yet (`@python`). Nothing to pick:
    /// the next step is typing, so it yields to every other need.
    case notebookNote
    case sasePayload
    case saseBlockClose
    /// A lone `^` / `:` move bullet in a sealed project-note item.
    case projectTaskMove

    /// True when analysis should fetch the unfiltered pool at the token
    /// start and filter locally. Inline lists (section, `=#` names,
    /// list-item, templates, Pomodoro id/split/merge) keep the caret, and so
    /// do a new block ID, which has no pool, and `dependencyTarget`, which
    /// describes the task and not the caret's token.
    public var usesTokenStartPool: Bool {
        switch self {
        case .activeTask, .taskLink, .taskParent,
            .mergeInSource, .dependency, .blockedTask, .relationTarget,
            .taskComplete, .wikilinkTask, .projectTaskMove:
            return true
        case .taskGoto, .noteGoto, .relationLabel, .dependencyTarget, .pomodoroID, .blockID,
            .pomodoroStart, .pomodoroSplitType, .pomodoroMergeDestination, .templateRow,
            .listItem, .section, .notebookNote, .sasePayload, .saseBlockClose:
            return false
        }
    }

    public var statusText: String {
        switch self {
        case .activeTask:
            return "Pick an active task — press Tab to browse"
        case .taskLink:
            return "Pick any open task — press Tab to browse"
        case .taskGoto:
            return "Press ⌃⇧F to search tasks"
        case .noteGoto:
            return "Press ⌃⇧F then ⌃F to search notes"
        case .taskParent:
            return "Choose a task to append to — press Tab to browse"
        case .mergeInSource:
            return "Pick tasks to merge in — press Tab to browse"
        case .dependency:
            return "Pick a prerequisite — press Tab to browse"
        case .blockedTask:
            return "Pick a task to block — press Tab to browse"
        case .relationTarget:
            return "Pick a task to link — press Tab to browse"
        case .relationLabel:
            return "Type a relation label, or pick a suggestion"
        case .taskComplete:
            return "Pick a task to complete — press Tab to browse"
        case .wikilinkTask:
            return "Pick a task to link — press Tab to browse"
        case .dependencyTarget:
            return "Type a new task, or + for an existing one"
        case .pomodoroID:
            return "Pick a task or type a new ID — press Tab to browse"
        case .blockID:
            return "Type a new block ID — press Tab for suggestions"
        case .pomodoroStart:
            return "Pick a Pomodoro to start, or type a new name"
        case .pomodoroSplitType:
            return "Pick a type to split out — press Tab to browse"
        case .pomodoroMergeDestination:
            return "Pick a Pomodoro to merge in — press Tab to browse"
        case .templateRow:
            return "Add a blank line, then one row per capture"
        case .listItem:
            return "Add a bullet under the header \u{2014} Shift-Return starts one"
        case .section:
            return "Finish the quoted section name \u{2014} pick a section"
        case .sasePayload:
            return "Add a recipe after %sase:"
        case .saseBlockClose:
            return "Close the ```sase fence"
        case .notebookNote:
            return "Type the note for this notebook"
        case .projectTaskMove:
            return "Pick a task to move — press Tab to browse"
        }
    }
}

/// The status line for a `pomodoro_start_name` completion list: while a
/// session runs, Bob's top-level `override` object names the running
/// session the pick would displace, so the line says what the pick does
/// with it — a ledger-keeping `=#` takes over its range, a fresh `=<X>#`
/// starts now and returns it to first future. With no running session
/// (idle) or no override object (an older Bob), the existing text stands.
/// Every string is built from Bob's JSON; Swift never parses the draft or
/// the ledger itself.
public func pomodoroStartPickerStatus(override: CaptureCompleteOverride?) -> String {
    let plain = CapturePickerNeed.pomodoroStart.statusText
    guard let running = override?.running else {
        return plain
    }
    let range = running.timeRange.flatMap { $0.isEmpty ? nil : $0 } ?? ""
    let authoredName = running.pomodoroName.flatMap { $0.isEmpty ? nil : $0 }
    let derivedName: String? = {
        guard let homes = running.homes,
              let chip = homes.chip, !chip.isEmpty,
              !homes.label.isEmpty else {
            return nil
        }
        return homes.label
    }()
    let name = authoredName ?? derivedName
    if override?.keepsLedger == true, !range.isEmpty {
        if let name {
            return "Pick a Pomodoro to take over \(name)'s \(enDashRange(range))"
        }
        return "Pick a Pomodoro to take over \(enDashRange(range))"
    }
    if override?.keepsLedger == false, !range.isEmpty {
        if let name {
            return "Pick a Pomodoro to start now \u{00B7} \(name) returns to first future"
        }
        return "Pick a Pomodoro to start now \u{00B7} the running session returns to first future"
    }
    return plain
}

/// Task status derived from the candidate's status symbol: `/` is In
/// Progress, `*` is Next, space is Todo, `?` is Blocked, `x`/`X` is Done,
/// `-` is Canceled, and anything else keeps its status name (or symbol) for
/// display.
public enum CapturePickerTaskStatus: Equatable, Sendable {
    case inProgress
    case next
    case todo
    case blocked
    case done
    case canceled
    case other(String)

    public init(symbol: String?, name: String?) {
        switch symbol {
        case "/":
            self = .inProgress
        case "*":
            self = .next
        case " ":
            self = .todo
        case "?":
            self = .blocked
        case "x", "X":
            self = .done
        case "-":
            self = .canceled
        default:
            let label = name.flatMap { $0.isEmpty ? nil : $0 }
                ?? symbol.flatMap { $0.isEmpty ? nil : $0 }
                ?? "Other"
            self = .other(label)
        }
    }

    /// Canonical display name, used when the candidate carries no status
    /// name of its own.
    public var displayName: String {
        switch self {
        case .inProgress:
            return "In Progress"
        case .next:
            return "Next"
        case .todo:
            return "Todo"
        case .blocked:
            return "Blocked"
        case .done:
            return "Done"
        case .canceled:
            return "Canceled"
        case .other(let name):
            return name
        }
    }
}

/// Leading glyph of a picker row. Only `.task` is used by the `^` source;
/// the other cases are for the Block ID source.
public enum CapturePickerGlyph: Equatable, Sendable {
    case task(CapturePickerTaskStatus)
    case anchor
    case note
    case noteGoto(symbol: String, hue: PomodoroHomeHue?)
    case noteGotoHint
    case newID(CapturePickerAvailability)
    case alternativeID
    case suggestion
}

/// Availability of a candidate block ID. Unused by the `^` source.
public enum CapturePickerAvailability: Equatable, Sendable {
    case available
    case unchecked
    case taken(line: Int?, text: String)
    case invalid(String)
}

/// Which bucket of the picker a section belongs to. The `^` source uses the
/// Pomodoro, unqueued, other, and matches buckets; the Block ID source adds
/// note headings, suggestions, and used IDs; the `:` source reuses the
/// Pomodoro and unqueued buckets and adds per-note sections. The
/// filtered view uses a single header-less `.matches` section, except the
/// Complete picker, which uses header-bearing `.taskCompleteFiltered`
/// sections for its Today / All open tasks split.
public enum CapturePickerSectionKind: Equatable, Sendable {
    case pomodoro
    case unqueuedInProgress
    case unqueuedNext
    case other
    case matches
    case taskCompleteFiltered
    case noteHeading
    case suggestions
    case usedIDs
    case note
    case thisNote
    /// The draft's own tasks, above every vault section.
    case inDraft
    case noteGotoGroup
    case noteGotoHint
}

/// One picker section: a queued Pomodoro entry, an unqueued status bucket, or
/// the flat filtered match list.
public struct CapturePickerSection: Equatable, Sendable {
    public let id: String
    public let kind: CapturePickerSectionKind
    public let title: String
    /// Extra caption under the title. Unused by the `^` source.
    public let subtitle: String?
    /// `0900-0930` rendered as `09:00–09:30`; anything else shown raw.
    public let timeRangeText: String?
    /// 1-based position among the Pomodoro sections; 0 for other sections.
    public let ordinal: Int
    public let isCurrent: Bool
    /// Overrides the `"N task(s)"` header count when set. Unset for `^`.
    public let countText: String?
    /// Shows the `Done` capsule in the section header. Set only for
    /// completed Pomodoro sections in the Complete picker.
    public let showsDoneCapsule: Bool
    public let rows: [CapturePickerRow]

    public init(
        id: String,
        kind: CapturePickerSectionKind,
        title: String,
        subtitle: String? = nil,
        timeRangeText: String? = nil,
        ordinal: Int = 0,
        isCurrent: Bool = false,
        countText: String? = nil,
        showsDoneCapsule: Bool = false,
        rows: [CapturePickerRow] = []
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.timeRangeText = timeRangeText
        self.ordinal = ordinal
        self.isCurrent = isCurrent
        self.countText = countText
        self.showsDoneCapsule = showsDoneCapsule
        self.rows = rows
    }
}

/// How the row's locator reads: `route:block-id` for `^`, `^block-id` for
/// block IDs.
public enum CapturePickerLocatorStyle: Equatable, Sendable {
    case routeBlock
    case blockOnly
}

/// Detail-strip content for one row: the outcome line of accepting it.
public struct CapturePickerRowDetail: Equatable, Sendable {
    /// Status wording (`In Progress`, `Queued in SASE (#1)`, ...).
    public let statusText: String
    public let route: String?
    public let section: String?
    /// Pomodoro wording (`Queued in SASE (#1)`, `Not in a Pomodoro`, ...).
    public let summary: String
    public let childCount: Int
    /// Literal prefix of the insertion before the locator (`^` for `^`).
    public let insertionPrefix: String

    public init(
        statusText: String,
        route: String? = nil,
        section: String? = nil,
        summary: String,
        childCount: Int = 0,
        insertionPrefix: String
    ) {
        self.statusText = statusText
        self.route = route
        self.section = section
        self.summary = summary
        self.childCount = childCount
        self.insertionPrefix = insertionPrefix
    }
}

/// Read-only destination for a task Go To row. `target` is the absolute
/// filesystem path Bob supplied; `notePath` is its vault-relative display
/// path. The ref and optional block ID let the protocol handler re-find the
/// task safely after the picker snapshot becomes stale.
public struct CaptureTaskGotoDestination: Equatable, Sendable {
    public let target: String
    public let notePath: String
    public let line: Int
    public let ref: String
    public let blockID: String?

    public init(target: String, notePath: String, line: Int, ref: String, blockID: String? = nil) {
        self.target = target
        self.notePath = notePath
        self.line = line
        self.ref = ref
        self.blockID = blockID
    }

    public var actionLine: String {
        let anchor = blockID.map { "^\($0)" } ?? "line \(line)"
        return "↩ Opens \(notePath) at \(anchor)"
    }
}

/// Read-only destination for a Go To Notes row. The app never writes this
/// path; `openURL()` builds the established one-note, line-less Bob protocol.
public struct CaptureNoteGotoDestination: Equatable, Sendable {
    public let vaultRoot: String
    public let notePath: String
    public let absolutePath: String

    public init?(vaultRoot: String, notePath: String) {
        guard vaultRoot.hasPrefix("/"),
            !notePath.isEmpty,
            !notePath.hasPrefix("/"),
            !notePath.split(separator: "/").contains("..")
        else {
            return nil
        }
        let rootURL = URL(fileURLWithPath: vaultRoot, isDirectory: true).standardizedFileURL
        let noteURL = rootURL.appendingPathComponent(notePath).standardizedFileURL
        let rootPath = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"
        guard noteURL.path.hasPrefix(rootPath) else {
            return nil
        }
        self.vaultRoot = rootURL.path
        self.notePath = notePath
        self.absolutePath = noteURL.path
    }

    public func openURL() -> URL? {
        let note = CaptureOpenNote(
            path: absolutePath,
            relativePath: notePath,
            role: .note,
            label: URL(fileURLWithPath: notePath).lastPathComponent
        )
        let plan = CaptureOpenPlan(openNotes: [note], captures: [])
        return ObsidianOpenURL.openNotesURL(for: plan)
    }
}

/// An ID-less `:` row's pending block-ID assignment: the routed note, the
/// stale-safe task ref for `bob capture-task-id`, and Bob's ID suggestions
/// (possibly empty). Nil on every other row.
public struct CapturePickerPendingBlockID: Equatable, Sendable {
    public let route: String
    public let taskRef: String
    public let suggestions: [String]

    public init(route: String, taskRef: String, suggestions: [String]) {
        self.route = route
        self.taskRef = taskRef
        self.suggestions = suggestions
    }
}

/// One pickable row. `id` is Bob's `replacement`, so accepting a row inserts
/// exactly what Bob offered — except on the `:` source, where rows are keyed
/// by `"route|ref"` because ID-less rows share Bob's empty replacement.
/// Match ranges are `Character` offsets into `displayText`, `route`, and
/// `blockID`.
public struct CapturePickerRow: Equatable, Sendable {
    public let id: String
    public let bobIndex: Int
    public let glyph: CapturePickerGlyph
    public let displayText: String
    public let textSegments: [TaskDisplaySegment]
    public let textMatchRanges: [Range<Int>]
    /// The agent beside the title. Nil when the row has none to show.
    public let agent: CapturePickerRowAgent?
    /// Bob's drawable task marks resolved for display, in catalog order.
    public let marks: [CaptureTaskMark]
    public let route: String?
    public let blockID: String?
    public let routeMatchRanges: [Range<Int>]
    public let blockIDMatchRanges: [Range<Int>]
    public let locatorStyle: CapturePickerLocatorStyle
    /// Small Pomodoro chip for filtered rows; nil in grouped mode (the header
    /// already says it) and for unqueued tasks. For the Task Wikilink picker
    /// grouped rows also carry it so Hidden and Done/Cancelled capsules show.
    public let chipText: String?
    /// True when Bob marked this task hidden (`#hide`); the row renders
    /// subdued and sorts last within its section. Only set by the Task
    /// Wikilink picker today, so other sources behave byte-identically.
    public let isHidden: Bool
    /// Trailing badge capsule: Bob's `disabled_reason`, already-added, or
    /// already-blocked copy. Nil when the row inserts or opens Add block ID.
    public let badgeText: String?
    /// What the label in an `Already linked · label` badge means, shown on
    /// hover. Nil on every other row.
    public let badgeHelp: String?
    /// `↑ above` / `↓ below` for a task in this capture; nil on every vault
    /// row. It sits beside `badgeText`, never instead of it.
    public let positionText: String?
    /// Nesting depth; the row indents 14pt per depth (max 2). Always 0 for
    /// `^`, and nonzero only in grouped `:` note sections.
    public let depth: Int
    /// False for informational rows navigation must skip. Always true for
    /// `^` and `:`.
    public let isSelectable: Bool
    /// The exact string an accept places into Bob's replacement range; nil
    /// for ID-less `:` rows (the Add block ID prompt names them first) and
    /// when not selectable.
    public let insertion: String?
    /// Bob's edits for an unnamed draft task. When set, every accept applies
    /// this splice; writing `insertion` alone would leave the reference
    /// pointing at an ID no line carries.
    public let draftSplice: CaptureDraftSplice?
    /// Pending block-ID assignment for ID-less `:` rows. Nil everywhere
    /// else, so other sources behave byte-identically.
    public let pendingBlockID: CapturePickerPendingBlockID?
    /// Formatted schedule capsule (`Oct 3`, with the year appended outside
    /// the current year). Nil when Bob sent no schedule, so other sources
    /// behave byte-identically.
    public let scheduledText: String?
    /// Whether linking pulls a future schedule forward. Only set on `:`
    /// rows with a schedule; false everywhere else.
    public let pullsForward: Bool
    /// Destination present only for rows in the read-only Go To picker.
    public let taskGotoDestination: CaptureTaskGotoDestination?
    /// Destination present only for rows in the read-only Go To Notes picker.
    public let noteGotoDestination: CaptureNoteGotoDestination?
    /// Bob-authored secondary line for a Go To Notes row.
    public let noteGotoSecondaryText: String?
    public let detail: CapturePickerRowDetail
    public let accessibilityLabel: String

    public init(
        id: String,
        bobIndex: Int,
        glyph: CapturePickerGlyph,
        displayText: String,
        textSegments: [TaskDisplaySegment] = [],
        textMatchRanges: [Range<Int>] = [],
        agent: CapturePickerRowAgent? = nil,
        marks: [CaptureTaskMark] = [],
        route: String? = nil,
        blockID: String? = nil,
        routeMatchRanges: [Range<Int>] = [],
        blockIDMatchRanges: [Range<Int>] = [],
        locatorStyle: CapturePickerLocatorStyle = .routeBlock,
        chipText: String? = nil,
        isHidden: Bool = false,
        badgeText: String? = nil,
        badgeHelp: String? = nil,
        positionText: String? = nil,
        depth: Int = 0,
        isSelectable: Bool = true,
        insertion: String?,
        draftSplice: CaptureDraftSplice? = nil,
        pendingBlockID: CapturePickerPendingBlockID? = nil,
        scheduledText: String? = nil,
        pullsForward: Bool = false,
        taskGotoDestination: CaptureTaskGotoDestination? = nil,
        noteGotoDestination: CaptureNoteGotoDestination? = nil,
        noteGotoSecondaryText: String? = nil,
        detail: CapturePickerRowDetail,
        accessibilityLabel: String
    ) {
        self.id = id
        self.bobIndex = bobIndex
        self.glyph = glyph
        self.displayText = displayText
        self.textSegments = textSegments
        self.textMatchRanges = textMatchRanges
        self.agent = agent
        self.marks = marks
        self.route = route
        self.blockID = blockID
        self.routeMatchRanges = routeMatchRanges
        self.blockIDMatchRanges = blockIDMatchRanges
        self.locatorStyle = locatorStyle
        self.chipText = chipText
        self.isHidden = isHidden
        self.badgeText = badgeText
        self.badgeHelp = badgeHelp
        self.positionText = positionText
        self.depth = depth
        self.isSelectable = isSelectable
        self.insertion = insertion
        self.draftSplice = draftSplice
        self.pendingBlockID = pendingBlockID
        self.scheduledText = scheduledText
        self.pullsForward = pullsForward
        self.taskGotoDestination = taskGotoDestination
        self.noteGotoDestination = noteGotoDestination
        self.noteGotoSecondaryText = noteGotoSecondaryText
        self.detail = detail
        self.accessibilityLabel = accessibilityLabel
    }

    /// The title with its agent link in place. Names remembered or announced
    /// after an accept use it, so the row's layout never changes them.
    public var fullDisplayText: String {
        agent?.fullTitle ?? displayText
    }

    /// Guarded rows stay selectable so Return announces Bob's reason, but
    /// they never insert and never open Add block ID.
    public var isGuarded: Bool {
        insertion == nil && pendingBlockID == nil && !(badgeText ?? "").isEmpty
    }
}

/// Grouped (empty filter) or filtered (non-empty filter) presentation.
public enum CapturePickerMode: Equatable, Sendable {
    case grouped
    case filtered
}

/// What the list shows when there is nothing to pick.
public struct CapturePickerEmptyState: Equatable, Sendable {
    public let title: String
    public let message: String

    public init(title: String, message: String) {
        self.title = title
        self.message = message
    }

    public static var noActiveTasks: Self {
        Self(
            title: "No active tasks",
            message: "No In Progress or Next tasks — a task needs `[/]` or `[*]` with a `^block-id` to appear here."
        )
    }

    public static var noOpenTasks: Self {
        Self(
            title: "No open tasks",
            message: "No open tasks in your area or project notes."
        )
    }

    public static var noTasksToOpen: Self {
        Self(
            title: "No tasks to open",
            message: "No open tasks in your capture notes."
        )
    }

    public static var noTasksToDuplicate: Self {
        Self(
            title: "No tasks to duplicate",
            message: "No open tasks in your capture notes."
        )
    }

    public static var noNotesToOpen: Self {
        Self(
            title: "No notes to open",
            message: "No living notes are available in this vault."
        )
    }

    public static var noArchivedNotes: Self {
        Self(
            title: "No archived notes",
            message: "No archived notes are available in this vault."
        )
    }

    public static var noClosedTasks: Self {
        Self(
            title: "No closed tasks",
            message: "No closed tasks in your capture notes."
        )
    }

    /// Alias for closed-scope empty pools; row badges still say Done or Cancelled.
    public static var noCompletedTasks: Self { noClosedTasks }

    /// Quiet placeholder while a Go To scope with no warm rows is fetching:
    /// the card stays mounted and never shows a spinner.
    public static func loadingGoto(_ scope: CaptureGotoScope) -> Self {
        switch scope {
        case .tasks:
            Self(
                title: "Loading tasks…",
                message: "Fetching open tasks from bob."
            )
        case .notes:
            Self(
                title: "Loading notes…",
                message: "Fetching the living-notes catalog from bob."
            )
        }
    }

    /// Bob could not list the scope. Kept distinct from "No matches" (a
    /// successful empty search) so a failure never reads as an empty vault.
    /// Every new card starts in Tasks, so trying Notes again takes both keys.
    public static func gotoUnavailable(
        _ scope: CaptureGotoScope, duplicates: Bool = false
    ) -> Self {
        let retry =
            "Bob couldn't list \(scope.rawValue) — press Escape until "
            + (duplicates
                ? "Duplicate closes, then Command-D to try again."
                : "Go To closes, then Control-Shift-F to try again.")
        return Self(
            title: "Couldn't load \(scope.rawValue)",
            message: scope == .notes
                ? retry + " Press Control-F to switch to notes." : retry
        )
    }

    /// The resolved Bob is older than `capture-complete --goto`.
    public static func gotoUnsupported(
        _ scope: CaptureGotoScope, duplicates: Bool = false
    ) -> Self {
        if duplicates {
            return Self(
                title: CaptureTaskDuplicate.unsupportedText,
                message: "This bob is too old to copy a task. Your draft is safe."
            )
        }
        return Self(
            title: scope.unsupportedText,
            message: "This bob is too old for Go To search. Your draft is safe."
        )
    }

    public static var noCaptureNoteTasks: Self {
        Self(
            title: "No open tasks",
            message: "No open tasks in your capture notes."
        )
    }

    public static func noTasksInNote(_ note: String) -> Self {
        Self(
            title: "No tasks in \(note)",
            message: "No open tasks in \(note)."
        )
    }

    public static func noMatches(query: String, noun: String = "active tasks") -> Self {
        Self(
            title: "No matches",
            message: "No \(noun) match “\(query)” — Esc clears the filter."
        )
    }

    /// Zero-match miss under a leading `^`, which lists only the draft's own
    /// tasks. Closed history cannot hold one, so this never offers it.
    public static func noDraftTasksMatch(query: String) -> Self {
        Self(
            title: "No matching tasks in this capture",
            message: "Nothing here matches “\(query)” — Esc clears the filter."
        )
    }

    /// Zero-match miss on the open scope of a closed-scope picker. Names
    /// the closed scope without spawning a subprocess; the ⌘X half toggles.
    /// `otherScopeMatchCount` is the cached closed list's local-filter hit
    /// count and is omitted until that snapshot exists.
    public static func noOpenTasksMatch(
        query: String,
        otherScopeMatchCount: Int? = nil
    ) -> Self {
        Self(
            title: "No open tasks match “\(query)”",
            message: closedScopeToggleMessage(showClosed: true, matchCount: otherScopeMatchCount)
        )
    }

    /// Zero-match miss on the closed scope of a closed-scope picker. The
    /// ⌘X half toggles back to the open scope.
    public static func noClosedTasksMatch(
        query: String,
        otherScopeMatchCount: Int? = nil
    ) -> Self {
        Self(
            title: "No closed tasks match “\(query)”",
            message: closedScopeToggleMessage(showClosed: false, matchCount: otherScopeMatchCount)
        )
    }

    /// Filter miss for Go To Tasks, Duplicate, `((`, `~`, and `~~`. Exact other-scope counts
    /// appear only from a cached snapshot; an open miss offers ⌘X only
    /// while Bob omitted closed rows or that cache has matches. A closed
    /// miss always names Closed and offers Show Open — a zero open-cache
    /// count omits the number instead of collapsing to "No matches".
    public static func closedScopeFilterMiss(
        query: String,
        includesClosedTasks: Bool,
        omittedClosedTasks: Int?,
        otherScopeMatchCount: Int?,
        linkedFromClosed: Bool = false,
        openNoun: String = "tasks"
    ) -> Self {
        if includesClosedTasks {
            if linkedFromClosed {
                return .noEditableClosedTasksMatch(query: query)
            }
            let counted = otherScopeMatchCount.flatMap { $0 > 0 ? $0 : nil }
            return .noClosedTasksMatch(
                query: query,
                otherScopeMatchCount: counted
            )
        }
        if let count = otherScopeMatchCount {
            if count == 0 {
                return .noMatches(query: query, noun: openNoun)
            }
            return .noOpenTasksMatch(query: query, otherScopeMatchCount: count)
        }
        if (omittedClosedTasks ?? 0) > 0 {
            return .noOpenTasksMatch(query: query)
        }
        return .noMatches(query: query, noun: openNoun)
    }

    private static func closedScopeToggleMessage(
        showClosed: Bool,
        matchCount: Int?
    ) -> String {
        let action = showClosed ? "Show Closed" : "Show Open"
        guard let matchCount else {
            return "⌘X \(action)"
        }
        let noun = matchCount == 1 ? "match" : "matches"
        return "⌘X \(action) · \(matchCount) \(noun)"
    }

    /// Zero-match miss on Linked From Closed. Archived tasks are
    /// read-only, so the miss names the flip back to Links To instead of a
    /// scope toggle.
    public static func noEditableClosedTasksMatch(query: String) -> Self {
        Self(
            title: "No editable closed tasks match “\(query)”",
            message: "Archived tasks are read-only — ~ flips to Links To"
        )
    }

    /// True when the empty-state message offers the ⌘X scope toggle. The
    /// card renders the ⌘X half as a focus-safe toggle that never leaves
    /// the filter field.
    public var offersClosedScopeToggle: Bool {
        message.hasPrefix("⌘X Show Closed") || message.hasPrefix("⌘X Show Open")
    }
}

/// Done / Cancelled / Archived / Hidden capsules shared by Go To Tasks,
/// `((`, `~`, and `~~`. Close dates use the same `Oct 3` / `Oct 3, 2025` rendering as
/// scheduled dates. `done/` and archive paths wear quiet `Archived`.
public enum CaptureClosedTaskBadge: Sendable {
    public static func chipText(
        hidden: Bool,
        archived: Bool,
        groupIsCompleted: Bool,
        status: CapturePickerTaskStatus,
        closed: String?
    ) -> String? {
        if hidden {
            return "Hidden"
        }
        if archived {
            return "Archived"
        }
        guard groupIsCompleted else {
            return nil
        }
        let word = status == .canceled ? "Cancelled" : "Done"
        if let closed, !closed.isEmpty {
            return "\(word) \(TaskLinkPickerIndex.formattedScheduledDate(closed))"
        }
        return word
    }

    public static func isArchived(notePath: String?) -> Bool {
        let path = notePath ?? ""
        return path.hasPrefix("done/") || path.contains("/archive")
    }

    public static func isQuiet(_ chip: String) -> Bool {
        chip == "Hidden"
            || chip == "Archived"
            || chip == "Done"
            || chip == "Cancelled"
            || chip.hasPrefix("Done ")
            || chip.hasPrefix("Cancelled ")
    }
}

/// The picker's view of one fetched snapshot for one filter string.
public struct CapturePickerPresentation: Equatable, Sendable {
    public let mode: CapturePickerMode
    public let sections: [CapturePickerSection]
    /// Selectable row IDs in display order (section order grouped, ranked
    /// flat filtered).
    public let orderedRowIDs: [String]
    public let rowsByID: [String: CapturePickerRow]
    /// Deduped snapshot size.
    public let totalCount: Int
    public let matchCount: Int
    /// `"72 tasks"`, `"1 task"`, or `"5 of 72"`.
    public let countText: String
    public private(set) var emptyState: CapturePickerEmptyState?
    /// Rows plus headers of the grouped view, clamped to 4...11 (4 when
    /// empty). The panel fixes its height from this once at open; filtering
    /// never resizes it.
    public let visibleRowBudget: Int
    /// Block-ID badge/detail-strip status for the current filter. Nil for
    /// the `^` source and older Bob responses without a `block_id` object.
    public let blockIDStatus: CapturePickerBlockIDStatus?

    public init(
        mode: CapturePickerMode,
        sections: [CapturePickerSection],
        orderedRowIDs: [String],
        rowsByID: [String: CapturePickerRow],
        totalCount: Int,
        matchCount: Int,
        countText: String,
        emptyState: CapturePickerEmptyState?,
        visibleRowBudget: Int,
        blockIDStatus: CapturePickerBlockIDStatus? = nil
    ) {
        self.mode = mode
        self.sections = sections
        self.orderedRowIDs = orderedRowIDs
        self.rowsByID = rowsByID
        self.totalCount = totalCount
        self.matchCount = matchCount
        self.countText = countText
        self.emptyState = emptyState
        self.visibleRowBudget = visibleRowBudget
        self.blockIDStatus = blockIDStatus
    }

    public func row(id: String) -> CapturePickerRow? {
        rowsByID[id]
    }

    /// Grouped and draft-only results must never trigger a history read.
    public func isTaskFilterMiss(filter: String) -> Bool {
        mode == .filtered && matchCount == 0 && emptyState != nil
            && emptyState != .noDraftTasksMatch(query: filter)
    }

    public mutating func showClosedMatchCount(_ count: Int, filter: String, openNoun: String) {
        guard isTaskFilterMiss(filter: filter) else { return }
        emptyState = .closedScopeFilterMiss(
            query: filter, includesClosedTasks: false, omittedClosedTasks: nil,
            otherScopeMatchCount: count, openNoun: openNoun)
    }

    /// Earliest future `then.at` instant among drawable marks on rows in this
    /// presentation, or nil when none remains.
    public func nextMarkTransition(after now: Date) -> Date? {
        var earliest: Date?
        for row in rowsByID.values where !row.marks.isEmpty {
            guard let candidate = CaptureTaskMark.nextTransition(in: row.marks, after: now) else {
                continue
            }
            if let current = earliest {
                if candidate < current {
                    earliest = candidate
                }
            } else {
                earliest = candidate
            }
        }
        return earliest
    }
}

/// Pure navigation helpers over `orderedRowIDs`.
public enum CapturePickerNavigation: Sendable {
    /// The next row, wrapping around. Nil for an empty list or unknown ID.
    public static func next(after id: String, in orderedRowIDs: [String]) -> String? {
        guard let index = orderedRowIDs.firstIndex(of: id) else {
            return nil
        }
        return orderedRowIDs[(index + 1) % orderedRowIDs.count]
    }

    /// The previous row, wrapping around. Nil for an empty list or unknown ID.
    public static func previous(before id: String, in orderedRowIDs: [String]) -> String? {
        guard let index = orderedRowIDs.firstIndex(of: id) else {
            return nil
        }
        return orderedRowIDs[(index + orderedRowIDs.count - 1) % orderedRowIDs.count]
    }

    /// Moves `offset` rows from `id`, clamped to the ends. Nil for an empty
    /// list or unknown ID.
    public static func page(from id: String, by offset: Int, in orderedRowIDs: [String]) -> String? {
        guard let index = orderedRowIDs.firstIndex(of: id) else {
            return nil
        }
        let clamped = min(max(index + offset, 0), orderedRowIDs.count - 1)
        return orderedRowIDs[clamped]
    }

    public static func first(in orderedRowIDs: [String]) -> String? {
        orderedRowIDs.first
    }

    public static func last(in orderedRowIDs: [String]) -> String? {
        orderedRowIDs.last
    }

    /// Keeps the preferred row when still visible, else the first row, else
    /// nil.
    public static func resolvedSelection(
        preferred: String?,
        in orderedRowIDs: [String]
    ) -> String? {
        if let preferred, orderedRowIDs.contains(preferred) {
            return preferred
        }
        return orderedRowIDs.first
    }
}
