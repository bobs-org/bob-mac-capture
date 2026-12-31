import Foundation

/// Pure presentation model for one batch-level Pomodoro block
/// (`pomodoro_blocks` on a `bob capture --format json` success), built once
/// from `CapturePomodoroBlock` so the SwiftUI layer never branches on
/// block JSON fields. The preview's only source of truth is Bob's resolved
/// block — which itself comes from `bob capture --dry-run [--no-clip]
/// --format json` for live preview (`--no-clip` is omitted only for a `%c`
/// draft) and the same command resolving the clipboard for submission — so
/// there is no Swift-side ledger logic here, only wording. Works for
/// dry-run previews and committed captures alike; `dryRun` only changes
/// the created badge.
public struct CapturePomodoroBlockPresentation: Equatable, Sendable {
    /// Shared with the parent-task presentation: one display-only diff row.
    public typealias Row = CaptureBlockDiffRow

    /// The deepest rendered indent step; deeper Bob depths still show,
    /// clamped to this level.
    public static let maxDepth = 8

    public let status: CapturePomodoroBlockStatus
    public let isRemoved: Bool
    /// The SF Symbol for the caption row: `play.circle.fill` while running,
    /// `checkmark.circle.fill` when completed, `circle.dashed` otherwise.
    public let statusSymbolName: String
    /// `"Running · line 27"`.
    public let captionText: String
    /// `"New"` on a dry run that creates the entry, `"Created"` once
    /// committed, nil unless the block is created. Rendered as a small
    /// pink capsule in the start card's `createdBadgeText` style.
    public let badgeText: String?
    public let rows: [Row]
    public let accessibilitySummary: String

    public init(
        block: CapturePomodoroBlock,
        dryRun: Bool,
        keepMovingRows: [TaskCompleteUnblocked] = [],
        now: Date? = nil
    ) {
        status = block.status
        isRemoved = block.removed
        let statusText: String
        if block.removed {
            statusText = "Removed"
            statusSymbolName = "trash.fill"
        } else {
            switch block.status {
            case .running:
                statusText = "Running"
                statusSymbolName = "play.circle.fill"
            case .completed:
                statusText = "Completed"
                statusSymbolName = "checkmark.circle.fill"
            case .queued:
                statusText = "Queued"
                statusSymbolName = "circle.dashed"
            case .other:
                statusText = "Pomodoro"
                statusSymbolName = "circle.dashed"
            }
        }
        captionText = "\(statusText) · line \(block.line)"
        badgeText = block.created ? (dryRun ? "New" : "Created") : nil
        rows = block.lines.enumerated().map { index, line in
            let content = Self.stripped(line.text)
            let strippedBytes = line.text.utf8.count - content.utf8.count
            let depth = min(max(line.depth, 0), Self.maxDepth)
            let isHeadline = depth == 0 && !content.isEmpty
            let tokens =
                line.req == nil
                ? CapturePomodoroLineTokens.tokenize(content, isHeadline: isHeadline)
                : CapturePomodoroLineTokens.tokenizeTaskRow(content, isHeadline: isHeadline)
            let resolvedMarks: [CaptureTaskMark]
            let linkSplit: CapturePomodoroLineTokens.LinkSplit?
            if line.change != .removed,
                line.req == nil,
                line.drawer == nil,
                line.answer == nil,
                let rawRange = line.linkRange,
                rawRange.lowerBound >= strippedBytes
            {
                let candidateMarks = CaptureTaskMark.resolveForDisplay(line.marks, at: now)
                let shifted =
                    (rawRange.lowerBound - strippedBytes)..<(rawRange.upperBound - strippedBytes)
                if !candidateMarks.isEmpty,
                    let split = CapturePomodoroLineTokens.split(
                        tokens,
                        of: content,
                        at: shifted
                    )
                {
                    resolvedMarks = candidateMarks
                    linkSplit = split
                } else {
                    resolvedMarks = []
                    linkSplit = nil
                }
            } else {
                resolvedMarks = []
                linkSplit = nil
            }
            return Row(
                content: content,
                depth: depth,
                change: line.change,
                beforeContent: line.before.map(Self.stripped),
                isHeadline: isHeadline,
                tokens: tokens,
                isUnblocked: line.change == .added && line.reason == "unblocked",
                isKeepMoving: line.change == .added && line.reason == "keep_moving",
                isRelationSuccessor: line.change == .added && line.reason == "relation",
                keepMovingProjectName: Self.keepMovingProjectName(
                    in: line,
                    rows: keepMovingRows
                ),
                clip: line.clip,
                clipRunStart: CaptureBlockDiffRow.startsClipRun(
                    line.clip, after: index > 0 ? block.lines[index - 1].clip : nil),
                req: line.req,
                drawer: line.drawer,
                marks: resolvedMarks,
                linkSplit: linkSplit
            )
        }

        var summary = "\(block.name ?? "Unnamed"), \(statusText), line \(block.line)"
        if let badgeText {
            summary += ", \(badgeText)"
        }
        let spokenRows = rows.map { row -> String in
            switch row.change {
            case .added:
                if row.isUnblocked {
                    return row.spoken("added \(row.content), unblocked successor")
                }
                if row.isKeepMoving {
                    return row.spoken("added \(row.content), keep-moving offer")
                }
                return row.spoken("added \(row.spokenContent)")
            case .removed:
                return "removed \(row.content)"
            case .changed:
                if let before = row.beforeContent, !before.isEmpty {
                    return row.spoken("changed from \(before) to \(row.content)")
                }
                return row.spoken("changed \(row.content)")
            case .unchanged:
                return row.spoken(row.content)
            }
        }
        if !spokenRows.isEmpty {
            summary += ": " + spokenRows.joined(separator: "; ")
        }
        accessibilitySummary = summary
    }

    private static func keepMovingProjectName(
        in line: CapturePomodoroBlockLine,
        rows: [TaskCompleteUnblocked]
    ) -> String? {
        guard line.reason == "keep_moving",
              let row = rows.first(where: { !$0.text.isEmpty && line.text.contains($0.text) })
        else {
            return nil
        }
        let path = row.offer?.project ?? row.notePath
        guard !path.isEmpty else {
            return nil
        }
        return URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    }

    /// True when the blocks already show every verbatim preview line, so the
    /// standard item can omit its `previewBlockLines` stack: blocks is
    /// non-empty and every preview line equals the text of a non-removed
    /// line in a block filed under the capture's own `relativeTarget`.
    public static func covers(
        _ capture: CaptureCommandSuccess,
        blocks: [CapturePomodoroBlock]
    ) -> Bool {
        guard !blocks.isEmpty else {
            return false
        }
        return capture.previewBlockLines.allSatisfy { preview in
            blocks.contains { block in
                block.relativeTarget == capture.relativeTarget
                    && block.lines.contains { line in
                        line.change != .removed && line.text == preview
                    }
            }
        }
    }

    static func stripped(_ value: String) -> String {
        var result = value
        while result.hasPrefix(" ") || result.hasPrefix("\t") {
            result.removeFirst()
        }
        return result
    }
}
