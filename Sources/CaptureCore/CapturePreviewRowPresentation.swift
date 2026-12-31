import Foundation

/// Pure presentation facts for one Bob `preview_rows` entry, built once from
/// `CaptureCommandSuccess.previewRows` so the SwiftUI layer never branches
/// on preview role strings itself. Covers the exact staged block an item
/// will write: `text` is Bob's verbatim line with its indentation, `depth`
/// is Bob's block depth, and `style` decides the row treatment — clip rows
/// carry the Clip-card tint with a clipboard glyph opening each contiguous
/// clip run, `log` rows read secondary, and `managed` drawer headers render
/// as headers. `spokenText` prefixes clip rows with "clipboard:" for
/// VoiceOver. A row with Bob's TODO marks also carries `todoTokens`, and a
/// task's own row its count. Unknown future roles render as plain authored rows.
public struct CapturePreviewRowPresentation: Equatable, Sendable {
    public enum Style: Equatable, Sendable {
        case parent
        case authored
        case clip(runStart: Bool)
        case log
        case managedHeader
        case managed
    }

    /// Bob's verbatim staged line, with its indentation.
    public let text: String
    /// Bob's block depth for the row.
    public let depth: Int
    /// The row treatment the preview stack paints.
    public let style: Style
    /// VoiceOver text: clip rows gain a "clipboard:" prefix, and a task's own
    /// row ends with its TODO count.
    public let spokenText: String
    /// The row cut into its TODOs and everything else, joining to `text`. Empty
    /// when Bob marked nothing in it.
    public let todoTokens: [CapturePomodoroLineToken]
    public let todo: CaptureTodoPill?
    /// Resolved drawable task marks in Bob's draw order.
    public let marks: [CaptureTaskMark]

    /// True for the row carrying the clipboard glyph.
    public var showsClipGlyph: Bool {
        if case .clip(let runStart) = style {
            return runStart
        }
        return false
    }

    /// The stack shows its alignment gutter while any row carries the glyph,
    /// so clipless stacks render exactly as before.
    public static func showsGutter(for rows: [CapturePreviewRow]) -> Bool {
        rows.contains(where: \.isClip)
    }

    /// One presentation per row in Bob's order. The clipboard glyph opens
    /// each contiguous `clip` run, like the block diff gutter's per-change
    /// mark.
    public static func present(
        rows: [CapturePreviewRow],
        at now: Date? = nil
    ) -> [Self] {
        rows.enumerated().map { offset, row in
            let runStart = row.isClip && (offset == 0 || !rows[offset - 1].isClip)
            return Self(row: row, runStart: runStart, now: now)
        }
    }

    public init(row: CapturePreviewRow, runStart: Bool, now: Date? = nil) {
        text = row.text
        depth = row.depth
        spokenText = row.spokenText(at: now)
        todoTokens = CapturePomodoroLineTokens.todoLine(row.text, marks: row.todoMarks)
        todo = row.todo
        marks = CaptureTaskMark.resolveForDisplay(row.marks, at: now)
        if row.isClip {
            style = .clip(runStart: runStart)
        } else if row.isLog {
            style = .log
        } else if row.isManaged {
            style = Self.isDrawerHeader(row.text) ? .managedHeader : .managed
        } else if row.role == "parent" {
            style = .parent
        } else {
            style = .authored
        }
    }

    /// Bob's canonicalized drawer headers (`- **Notes**`) read as headers.
    public static func isDrawerHeader(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("- **"), trimmed.hasSuffix("**") {
            return true
        }
        return trimmed.hasPrefix("- #")
    }
}

/// Which parts of the standard preview item the batch blocks already show,
/// built once per item so the item's verbatim stack and its Clip card agree
/// on whether Bob's rows are on screen. `showsStack` is false when the
/// Pomodoro or task blocks cover every preview line, the item is a created
/// merge target, a covered sub-bullet switches to the compact header, or a
/// task-dependency owner header stands in for the stack.
public struct CaptureStandardPreviewCoverage: Equatable, Sendable {
    public let covered: Bool
    public let taskCovered: Bool
    public let createdMergeTarget: Bool
    public let compactSubBullet: Bool
    public let taskDependencyCovered: Bool

    public var showsStack: Bool {
        !covered && !createdMergeTarget && !compactSubBullet && !taskDependencyCovered
    }

    public init(
        capture: CaptureCommandSuccess,
        blocks: [CapturePomodoroBlock],
        taskBlocks: [CaptureTaskBlock],
        hasSubBullet: Bool,
        hasOwnerHeader: Bool
    ) {
        covered = CapturePomodoroBlockPresentation.covers(capture, blocks: blocks)
        taskCovered = CaptureTaskBlockPresentation.covers(capture, blocks: taskBlocks)
        createdMergeTarget = CaptureTaskBlockPresentation.isCreatedMergeTarget(
            capture, blocks: taskBlocks)
        compactSubBullet = taskCovered && hasSubBullet
        taskDependencyCovered = hasOwnerHeader && taskCovered
    }

    public init(
        capture: CaptureCommandSuccess,
        blocks: [CapturePomodoroBlock],
        taskBlocks: [CaptureTaskBlock]
    ) {
        self.init(
            capture: capture,
            blocks: blocks,
            taskBlocks: taskBlocks,
            hasSubBullet: CaptureSubBulletPresentation(capture: capture) != nil,
            hasOwnerHeader: CaptureRelationshipPresentation(capture: capture).ownerHeader != nil
        )
    }
}
