import Foundation

/// Pure presentation model for Bob's `clip` object on one capture, built once
/// from `CaptureCommandSuccess` so the SwiftUI layer never branches on clip
/// JSON fields or spells a clip string literal itself. Works equally for a
/// live-preview dry run that read the clipboard and a committed capture — the
/// card always describes the same `clip` object.
///
/// A `%c` Bob read has `status == "read"`, a `mode` (`inline`, `lines`,
/// `attachments`, `snippet`, or `history`), and the rendered child `lines`,
/// `attachments`, optional `snippet` destination, and history `entries` (each
/// entry is itself a read clip object). A `%c` Bob was told not to read has
/// only `status` and `count`, and renders as a quiet placeholder. Nil when
/// the capture carries no `clip` object at all (a draft without `%c`).
public struct CaptureClipPresentation: Equatable, Sendable {
    /// One clipboard file Bob saved: its `saved` vault path, `kind`
    /// (`image`, `video`, or `file`), the pasteboard `source` it was read
    /// from, optional `size_bytes`, and whether Bob reused an earlier save.
    /// Kind comes from Bob, never the file extension. The card renders one
    /// summary row per attachment, plus a thumbnail for images and a poster
    /// for videos whose source is readable. A missing or unreadable source
    /// keeps its summary row.
    public struct AttachmentRow: Equatable, Sendable {
        /// `"vid/x.mp4 · video · 242.8 KiB"` (`" · reused"` appended when reused).
        public let summaryText: String
        /// Pasteboard path Bob read the bytes from; the thumbnail/poster source.
        public let source: String
        /// Bob's `saved` vault path.
        public let savedPath: String
        public let kind: String
        public let isImage: Bool
        public let isVideo: Bool
        public let reused: Bool
        /// Bob's additive `size_bytes`; nil when an older Bob omitted it.
        public let sizeBytes: UInt64?

        public init(
            summaryText: String,
            source: String,
            savedPath: String,
            kind: String,
            isImage: Bool,
            reused: Bool,
            isVideo: Bool = false,
            sizeBytes: UInt64? = nil
        ) {
            self.summaryText = summaryText
            self.source = source
            self.savedPath = savedPath
            self.kind = kind
            self.isImage = isImage
            self.isVideo = isVideo
            self.reused = reused
            self.sizeBytes = sizeBytes
        }

        /// VoiceOver for a video row once duration is known
        /// (`"Video, 6 seconds, vid/x.mp4"`).
        public func videoAccessibilityLabel(durationSeconds: Double) -> String {
            Self.videoAccessibilityLabel(
                savedPath: savedPath, durationSeconds: durationSeconds)
        }

        public static func videoAccessibilityLabel(
            savedPath: String, durationSeconds: Double
        ) -> String {
            let seconds = max(0, Int(durationSeconds.rounded()))
            let unit = seconds == 1 ? "second" : "seconds"
            return "Video, \(seconds) \(unit), \(savedPath)"
        }

        /// Compact duration badge (`0:06`, `1:01:06` from an hour up).
        public static func videoDurationBadge(seconds: Double) -> String {
            let total = max(0, Int(seconds.rounded()))
            let hours = total / 3600
            let minutes = (total % 3600) / 60
            let remainder = total % 60
            if hours > 0 {
                return String(format: "%d:%02d:%02d", hours, minutes, remainder)
            }
            return String(format: "%d:%02d", minutes, remainder)
        }
    }

    /// One `%c<N>` history entry: its divider plus the entry's own mode,
    /// exact child lines, snippet destination, and attachments. Entry lines
    /// are Bob's exact bytes, the same lines flattened onto the top-level
    /// `lines` for the written block.
    public struct HistoryEntry: Equatable, Sendable {
        /// `"Entry 1 of 3"`.
        public let dividerText: String
        /// The entry's own mode (`inline`, `attachments`, …).
        public let modeText: String
        public let lines: [String]
        public let snippetDestination: String?
        public let attachmentRows: [AttachmentRow]

        public init(
            dividerText: String,
            modeText: String,
            lines: [String],
            snippetDestination: String?,
            attachmentRows: [AttachmentRow]
        ) {
            self.dividerText = dividerText
            self.modeText = modeText
            self.lines = lines
            self.snippetDestination = snippetDestination
            self.attachmentRows = attachmentRows
        }
    }

    /// Kind header: `"Clipboard · 3 lines"`, `"2 files · 1 image"`,
    /// `"Snippet · 42 lines → file/clip-…md"`, `"Last 3 clips"`, or
    /// `"Clipboard"` beside the quiet placeholder when unread.
    public let headerText: String
    /// Bob's exact child lines, as they will be written. The item's verbatim
    /// `previewBlockLines` stack (Bob's `preview_rows` when present, else the
    /// stitched stack) carries the same bytes as the write block; the
    /// task-block dedup keeps matching them there, so this card never feeds
    /// lines into a task block.
    public let childLines: [String]
    /// Snippet-mode note destination (`snippet`), nil otherwise.
    public let snippetDestination: String?
    public let attachmentRows: [AttachmentRow]
    /// History-mode entries in Bob's newest-first order; empty otherwise.
    public let historyEntries: [HistoryEntry]
    public let isHistory: Bool
    /// True when Bob did not read the clipboard (`status == "not_read"` or
    /// an unknown status): the card shows only the quiet placeholder.
    public let showsPlaceholder: Bool
    /// Lines shown above the card's attachment and history sections. History
    /// lines appear only inside their entry dividers.
    public var topLevelChildLines: [String] {
        isHistory ? [] : childLines
    }
    /// Quiet placeholder copy (`"Clipboard not read"`), nil when read.
    public let placeholderText: String?
    public let accessibilitySummary: String

    public init?(capture: CaptureCommandSuccess) {
        guard let clip = capture.clip else {
            return nil
        }
        guard clip.wasRead else {
            self.init(
                headerText: "Clipboard",
                childLines: [],
                snippetDestination: nil,
                attachmentRows: [],
                historyEntries: [],
                isHistory: false,
                showsPlaceholder: true,
                placeholderText: "Clipboard not read",
                accessibilitySummary: "Clipboard not read"
                    + (clip.count.map { ", \($0) requested" } ?? "")
            )
            return
        }
        let mode = clip.mode ?? "clip"
        let attachmentRows = clip.attachments.map(Self.attachmentRow(for:))
        switch mode {
        case "history":
            let total = clip.entries.count
            let history = clip.history
            let entries = clip.entries.enumerated().map { index, entry in
                HistoryEntry(
                    dividerText: Self.historyDividerText(
                        index: index, total: total, history: history),
                    modeText: entry.mode ?? "clip",
                    lines: entry.lines,
                    snippetDestination: entry.snippet,
                    attachmentRows: entry.attachments.map(Self.attachmentRow(for:))
                )
            }
            var header = total == 1 ? "Last 1 clip" : "Last \(total) clips"
            if let history {
                header += " · \(Self.providerDisplayName(history.provider))"
                if let newest = history.entries.first?.ageSeconds,
                    let oldest = history.entries.last?.ageSeconds
                {
                    header +=
                        " · newest \(Self.clipAgeText(newest)) · oldest \(Self.clipAgeText(oldest))"
                }
            }
            self.init(
                headerText: header,
                childLines: clip.lines,
                snippetDestination: nil,
                attachmentRows: [],
                historyEntries: entries,
                isHistory: true,
                showsPlaceholder: false,
                placeholderText: nil,
                accessibilitySummary: "\(header): \(pluralCount(clip.lines.count, unit: "line"))"
            )
        case "attachments":
            let images = clip.attachments.filter { $0.kind == "image" }.count
            let videos = clip.attachments.filter { $0.kind == "video" }.count
            let files = clip.attachments.count - images - videos
            var parts: [String] = []
            if files > 0 {
                parts.append(pluralCount(files, unit: "file"))
            }
            if images > 0 {
                parts.append(pluralCount(images, unit: "image"))
            }
            if videos > 0 {
                parts.append(pluralCount(videos, unit: "video"))
            }
            let header = parts.isEmpty ? "Clipboard · attachments" : parts.joined(separator: " · ")
            self.init(
                headerText: header,
                childLines: clip.lines,
                snippetDestination: nil,
                attachmentRows: attachmentRows,
                historyEntries: [],
                isHistory: false,
                showsPlaceholder: false,
                placeholderText: nil,
                accessibilitySummary: "Clipboard, \(header)"
            )
        case "snippet":
            let count = pluralCount(clip.lines.count, unit: "line")
            let header: String
            if let destination = clip.snippet {
                header = "Snippet · \(count) → \(destination)"
            } else {
                header = "Snippet · \(count)"
            }
            self.init(
                headerText: header,
                childLines: clip.lines,
                snippetDestination: clip.snippet,
                attachmentRows: attachmentRows,
                historyEntries: [],
                isHistory: false,
                showsPlaceholder: false,
                placeholderText: nil,
                accessibilitySummary: "Clipboard snippet\(clip.snippet.map { " to \($0)" } ?? "")"
            )
        case "inline", "lines":
            let header = "Clipboard · \(pluralCount(clip.lines.count, unit: "line"))"
            self.init(
                headerText: header,
                childLines: clip.lines,
                snippetDestination: nil,
                attachmentRows: attachmentRows,
                historyEntries: [],
                isHistory: false,
                showsPlaceholder: false,
                placeholderText: nil,
                accessibilitySummary: "\(header)"
            )
        default:
            let header = "Clipboard · \(mode)"
            self.init(
                headerText: header,
                childLines: clip.lines,
                snippetDestination: clip.snippet,
                attachmentRows: attachmentRows,
                historyEntries: [],
                isHistory: false,
                showsPlaceholder: false,
                placeholderText: nil,
                accessibilitySummary: header
            )
        }
    }

    private init(
        headerText: String,
        childLines: [String],
        snippetDestination: String?,
        attachmentRows: [AttachmentRow],
        historyEntries: [HistoryEntry],
        isHistory: Bool,
        showsPlaceholder: Bool,
        placeholderText: String?,
        accessibilitySummary: String
    ) {
        self.headerText = headerText
        self.childLines = childLines
        self.snippetDestination = snippetDestination
        self.attachmentRows = attachmentRows
        self.historyEntries = historyEntries
        self.isHistory = isHistory
        self.showsPlaceholder = showsPlaceholder
        self.placeholderText = placeholderText
        self.accessibilitySummary = accessibilitySummary
    }

    /// `%c<N>` provider key as Bob reports it (`alfred`, `clipy`,
    /// `command`, …): known keys render with house capitalization, unknown
    /// keys render verbatim so a future provider never blanks the card.
    private static func providerDisplayName(_ provider: String) -> String {
        switch provider {
        case "alfred":
            return "Alfred"
        case "clipy":
            return "Clipy"
        case "command":
            return "command"
        default:
            return provider
        }
    }

    /// Compact age matching bob's `age_unit` buckets (`3s`, `4m`, `2h`, `5d`,
    /// `1w`, `2mo`, `1y`); negative values clamp to zero.
    private static func clipAgeText(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        switch clamped {
        case 0..<60:
            return "\(clamped)s"
        case 0..<3_600:
            return "\(clamped / 60)m"
        case 0..<86_400:
            return "\(clamped / 3_600)h"
        case 0..<604_800:
            return "\(clamped / 86_400)d"
        case 0..<2_419_200:
            return "\(clamped / 604_800)w"
        case 0..<31_536_000:
            return "\(clamped / 2_419_200)mo"
        default:
            return "\(clamped / 31_536_000)y"
        }
    }

    /// History entry divider with the entry's age and app when Bob knows
    /// them (`"Entry 2 of 3 · 4m ago · Safari"`); provenance entries align
    /// with the aggregate clip's entries, and a missing row leaves the plain
    /// divider so a short `history.entries` never breaks the card.
    private static func historyDividerText(
        index: Int, total: Int, history: CaptureClipHistory?
    ) -> String {
        var divider = "Entry \(index + 1) of \(total)"
        guard let provenanceEntries = history?.entries,
            provenanceEntries.indices.contains(index)
        else {
            return divider
        }
        let provenance = provenanceEntries[index]
        if let ageSeconds = provenance.ageSeconds {
            divider += " · \(clipAgeText(ageSeconds)) ago"
        }
        if let app = provenance.app, !app.isEmpty {
            divider += " · \(app)"
        }
        return divider
    }

    private static func attachmentRow(for attachment: CaptureAttachmentOutput) -> AttachmentRow {
        var summary = "\(attachment.saved) · \(attachment.kind)"
        if let sizeBytes = attachment.sizeBytes {
            summary += " · \(humanBytes(sizeBytes))"
        }
        if attachment.reused {
            summary += " · reused"
        }
        return AttachmentRow(
            summaryText: summary,
            source: attachment.source,
            savedPath: attachment.saved,
            kind: attachment.kind,
            isImage: attachment.kind == "image",
            reused: attachment.reused,
            isVideo: attachment.kind == "video",
            sizeBytes: attachment.sizeBytes
        )
    }

    /// Bob's one-decimal binary units (`242.8 KiB`, `2.0 MiB`, `512 B`).
    static func humanBytes(_ bytes: UInt64) -> String {
        let mib = 1024.0 * 1024.0
        if bytes >= 1024 * 1024 {
            return String(format: "%.1f MiB", Double(bytes) / mib)
        }
        if bytes >= 1024 {
            return String(format: "%.1f KiB", Double(bytes) / 1024.0)
        }
        return "\(bytes) B"
    }
}

/// House pluralization: `"1 line"`, `"3 lines"`.
private func pluralCount(_ count: Int, unit: String) -> String {
    count == 1 ? "1 \(unit)" : "\(count) \(unit)s"
}
