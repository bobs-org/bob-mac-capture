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

    /// One clip site's destination row on a grouped card: Bob's verbatim
    /// `target` label plus what the site holds
    /// (`"2 lines → under “Fix issue”"`).
    public struct Destination: Equatable, Sendable {
        /// Bob's site ordinal (`clips[].site`).
        public let site: Int
        /// Bob's display label for where the clip lands, verbatim; empty when
        /// Bob named no destination.
        public let target: String
        /// What the site holds: `"2 lines"`, `"1 image"`, `"Snippet · 3 lines"`,
        /// `"Last 3 clips"`, or `"3 clips"` while unread.
        public let summaryText: String
        /// `"2 lines → under “Fix issue”"`, or the summary alone without a target.
        public let text: String
        /// VoiceOver wording without the arrow (`"2 lines, under “Fix issue”"`).
        public let spokenText: String

        public init(site: Int, target: String, summaryText: String) {
            self.site = site
            self.target = target
            self.summaryText = summaryText
            text = target.isEmpty ? summaryText : "\(summaryText) → \(target)"
            spokenText = target.isEmpty ? summaryText : "\(summaryText), \(target)"
        }
    }

    /// Kind header: `"Clipboard · 3 lines"`, `"2 files · 1 image"`,
    /// `"Snippet · 42 lines → file/clip-…md"`, `"Last 3 clips"`, or
    /// `"Clipboard"` beside the quiet placeholder when unread. When Bob names
    /// the site's destination (`clips[].target`) the header names it too
    /// (`"Clipboard · 1 image → under “Fix issue”"`), and several sites share
    /// one grouped header (`"Clipboard · 2 places"`).
    public let headerText: String
    /// Bob's exact child lines, as they will be written. The item's verbatim
    /// `previewBlockLines` stack (Bob's `preview_rows` when present, else the
    /// stitched stack) carries the same bytes as the write block; the
    /// task-block dedup keeps matching them there, so this card never feeds
    /// lines into a task block. Empty when Bob's preview or block rows
    /// already show the text in place.
    public let childLines: [String]
    /// Snippet-mode note destination (`snippet`), nil otherwise.
    public let snippetDestination: String?
    /// One summary row per saved clipboard file, deduped by Bob's saved vault
    /// path so a file several sites share shows one thumbnail or poster.
    public let attachmentRows: [AttachmentRow]
    /// History-mode entries in Bob's newest-first order; empty otherwise.
    public let historyEntries: [HistoryEntry]
    public let isHistory: Bool
    /// True when Bob did not read the clipboard (`status == "not_read"` or
    /// an unknown status): the card shows only the quiet placeholder.
    public let showsPlaceholder: Bool
    /// One row per `%c` site when several lines carry `%c`, in draft order;
    /// empty for a single site (its header names the target) and for an
    /// older Bob without `clips[]`.
    public let destinations: [Destination]
    /// Lines shown above the card's attachment and history sections. History
    /// lines appear only inside their entry dividers.
    public var topLevelChildLines: [String] {
        isHistory ? [] : childLines
    }
    /// Quiet placeholder copy (`"Clipboard not read"`), nil when read.
    public let placeholderText: String?
    public let accessibilitySummary: String

    /// The card for one capture item, listing its text as well.
    public init?(capture: CaptureCommandSuccess) {
        self.init(capture: capture, textShownInPlace: false)
    }

    /// The card for one capture item. `textShownInPlace` is true when Bob's
    /// `preview_rows` or block rows already show this item's clip text where
    /// it lands (see `textShownInPlace(capture:itemIndex:previewStackShown:blockClipItems:)`):
    /// the card then keeps the provenance and media but drops the repeated
    /// text list.
    public init?(capture: CaptureCommandSuccess, textShownInPlace: Bool) {
        if capture.clips.count > 1 {
            self.init(
                sites: capture.clips, aggregate: capture.clip,
                textShownInPlace: textShownInPlace)
            return
        }
        let site = capture.clips.first
        guard let clip = capture.clip ?? site?.clip else {
            return nil
        }
        self.init(clip: clip, target: site?.target, textShownInPlace: textShownInPlace)
    }

    /// True when Bob's exact rows already show this item's clip text where it
    /// lands: the item's own `preview_rows` carry `clip` rows and the panel
    /// renders that stack (`previewStackShown`), or a batch-level task,
    /// Pomodoro, or section block row names this item in its `clip`
    /// provenance. An older Bob without either keeps the text on the card.
    public static func textShownInPlace(
        capture: CaptureCommandSuccess,
        itemIndex: Int,
        previewStackShown: Bool,
        blockClipItems: Set<Int>
    ) -> Bool {
        if blockClipItems.contains(itemIndex) {
            return true
        }
        return previewStackShown && capture.previewRows.contains(where: \.isClip)
    }

    /// Batch items (indexes into `captures[]`) whose clip rows the
    /// batch-level task, Pomodoro, and section blocks show in place.
    public static func blockClipItems(
        in batch: CaptureCommandSuccess,
        pomodoroBlocks: [CapturePomodoroBlock]? = nil
    ) -> Set<Int> {
        var items = Set<Int>()
        for block in batch.taskBlocks {
            items.formUnion(block.lines.compactMap { $0.clip?.item })
        }
        for block in pomodoroBlocks ?? batch.pomodoroBlocks {
            items.formUnion(block.lines.compactMap { $0.clip?.item })
        }
        for block in batch.sectionBlocks {
            items.formUnion(block.lines.compactMap { $0.clip?.item })
        }
        return items
    }

    /// One clip object: the legacy card, or a single `%c` site whose header
    /// names Bob's target.
    private init(clip: CaptureClipOutput, target: String?, textShownInPlace: Bool) {
        let arrow = target.flatMap { $0.isEmpty ? nil : " → \($0)" } ?? ""
        let spokenTarget = target.flatMap { $0.isEmpty ? nil : ", \($0)" } ?? ""
        let targeted = !arrow.isEmpty
        guard clip.wasRead else {
            self.init(
                headerText: "Clipboard" + arrow,
                childLines: [],
                snippetDestination: nil,
                attachmentRows: [],
                historyEntries: [],
                isHistory: false,
                showsPlaceholder: true,
                destinations: [],
                placeholderText: "Clipboard not read",
                accessibilitySummary: "Clipboard not read"
                    + (clip.count.map { ", \($0) requested" } ?? "") + spokenTarget
            )
            return
        }
        let mode = clip.mode ?? "clip"
        var seenSaved = Set<String>()
        let attachmentRows = Self.dedupedRows(clip.attachments, seen: &seenSaved)
        let childLines = textShownInPlace ? [] : clip.lines
        switch mode {
        case "history":
            // History flattens its entries' files onto the top-level list,
            // which this card never shows; dedupe across the entries alone.
            seenSaved.removeAll()
            let total = clip.entries.count
            let history = clip.history
            let entries = clip.entries.enumerated().map { index, entry in
                HistoryEntry(
                    dividerText: Self.historyDividerText(
                        index: index, total: total, history: history),
                    modeText: entry.mode ?? "clip",
                    lines: textShownInPlace ? [] : entry.lines,
                    snippetDestination: entry.snippet,
                    attachmentRows: Self.dedupedRows(entry.attachments, seen: &seenSaved)
                )
            }
            let count = total == 1 ? "Last 1 clip" : "Last \(total) clips"
            let provenance = Self.historyProvenanceText(history)
            let header = count + arrow + provenance
            self.init(
                headerText: header,
                childLines: childLines,
                snippetDestination: nil,
                attachmentRows: [],
                historyEntries: entries,
                isHistory: true,
                showsPlaceholder: false,
                destinations: [],
                placeholderText: nil,
                accessibilitySummary: targeted
                    ? "\(count)\(spokenTarget)\(provenance): \(pluralCount(clip.lines.count, unit: "line"))"
                    : "\(header): \(pluralCount(clip.lines.count, unit: "line"))"
            )
        case "attachments":
            let parts = Self.attachmentKindText(clip.attachments)
            let header: String
            if targeted {
                header = "Clipboard · " + (parts ?? "attachments") + arrow
            } else {
                header = parts ?? "Clipboard · attachments"
            }
            self.init(
                headerText: header,
                childLines: childLines,
                snippetDestination: nil,
                attachmentRows: attachmentRows,
                historyEntries: [],
                isHistory: false,
                showsPlaceholder: false,
                destinations: [],
                placeholderText: nil,
                accessibilitySummary: targeted
                    ? "Clipboard, \(parts ?? "attachments")\(spokenTarget)"
                    : "Clipboard, \(header)"
            )
        case "snippet":
            let count = pluralCount(clip.lines.count, unit: "line")
            let header: String
            if targeted {
                header = "Snippet · \(count)" + arrow
            } else if let destination = clip.snippet {
                header = "Snippet · \(count) → \(destination)"
            } else {
                header = "Snippet · \(count)"
            }
            self.init(
                headerText: header,
                childLines: childLines,
                snippetDestination: clip.snippet,
                attachmentRows: attachmentRows,
                historyEntries: [],
                isHistory: false,
                showsPlaceholder: false,
                destinations: [],
                placeholderText: nil,
                accessibilitySummary: "Clipboard snippet\(clip.snippet.map { " to \($0)" } ?? "")"
                    + spokenTarget
            )
        case "inline", "lines":
            let kind = "Clipboard · \(pluralCount(clip.lines.count, unit: "line"))"
            self.init(
                headerText: kind + arrow,
                childLines: childLines,
                snippetDestination: nil,
                attachmentRows: attachmentRows,
                historyEntries: [],
                isHistory: false,
                showsPlaceholder: false,
                destinations: [],
                placeholderText: nil,
                accessibilitySummary: kind + spokenTarget
            )
        default:
            let kind = "Clipboard · \(mode)"
            self.init(
                headerText: kind + arrow,
                childLines: childLines,
                snippetDestination: clip.snippet,
                attachmentRows: attachmentRows,
                historyEntries: [],
                isHistory: false,
                showsPlaceholder: false,
                destinations: [],
                placeholderText: nil,
                accessibilitySummary: kind + spokenTarget
            )
        }
    }

    /// Several `%c` sites on one item: one grouped card listing each target
    /// with its count, the text once in draft order (Bob's aggregate), and
    /// every saved file once.
    private init(
        sites: [CaptureClipSite], aggregate: CaptureClipOutput?, textShownInPlace: Bool
    ) {
        let destinations = sites.map { site in
            Destination(
                site: site.site, target: site.target,
                summaryText: Self.siteSummaryText(site.clip))
        }
        let provenance = Self.historyProvenanceText(
            sites.lazy.compactMap(\.clip.history).first)
        let header = "Clipboard · \(sites.count) places" + provenance
        let spoken = "\(header): " + destinations.map(\.spokenText).joined(separator: "; ")
        guard sites.contains(where: \.clip.wasRead) else {
            self.init(
                headerText: header,
                childLines: [],
                snippetDestination: nil,
                attachmentRows: [],
                historyEntries: [],
                isHistory: false,
                showsPlaceholder: true,
                destinations: destinations,
                placeholderText: "Clipboard not read",
                accessibilitySummary: "Clipboard not read. " + spoken
            )
            return
        }
        var seenSaved = Set<String>()
        var attachmentRows: [AttachmentRow] = []
        for site in sites {
            attachmentRows += Self.dedupedRows(site.clip.attachments, seen: &seenSaved)
            for entry in site.clip.entries {
                attachmentRows += Self.dedupedRows(entry.attachments, seen: &seenSaved)
            }
        }
        let lines = aggregate?.lines ?? sites.flatMap(\.clip.lines)
        self.init(
            headerText: header,
            childLines: textShownInPlace ? [] : lines,
            snippetDestination: nil,
            attachmentRows: attachmentRows,
            historyEntries: [],
            isHistory: false,
            showsPlaceholder: false,
            destinations: destinations,
            placeholderText: nil,
            accessibilitySummary: spoken
        )
    }

    private init(
        headerText: String,
        childLines: [String],
        snippetDestination: String?,
        attachmentRows: [AttachmentRow],
        historyEntries: [HistoryEntry],
        isHistory: Bool,
        showsPlaceholder: Bool,
        destinations: [Destination],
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
        self.destinations = destinations
        self.placeholderText = placeholderText
        self.accessibilitySummary = accessibilitySummary
    }

    /// What one site holds, for its grouped-card destination row.
    private static func siteSummaryText(_ clip: CaptureClipOutput) -> String {
        guard clip.wasRead else {
            return pluralCount(clip.count ?? 1, unit: "clip")
        }
        switch clip.mode ?? "clip" {
        case "history":
            return clip.entries.count == 1 ? "Last 1 clip" : "Last \(clip.entries.count) clips"
        case "attachments":
            return attachmentKindText(clip.attachments) ?? "attachments"
        case "snippet":
            return "Snippet · \(pluralCount(clip.lines.count, unit: "line"))"
        case "inline", "lines":
            return pluralCount(clip.lines.count, unit: "line")
        case let mode:
            return mode
        }
    }

    /// `"1 file · 1 image"`, `"2 videos"`; nil when Bob listed no file.
    private static func attachmentKindText(_ attachments: [CaptureAttachmentOutput]) -> String? {
        let images = attachments.filter { $0.kind == "image" }.count
        let videos = attachments.filter { $0.kind == "video" }.count
        let files = attachments.count - images - videos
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
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// `" · Alfred · newest 3s · oldest 2h"` for a `%c<N>` read, or `""`.
    private static func historyProvenanceText(_ history: CaptureClipHistory?) -> String {
        guard let history else {
            return ""
        }
        var text = " · \(providerDisplayName(history.provider))"
        if let newest = history.entries.first?.ageSeconds,
            let oldest = history.entries.last?.ageSeconds
        {
            text += " · newest \(clipAgeText(newest)) · oldest \(clipAgeText(oldest))"
        }
        return text
    }

    /// Attachment rows for files not yet shown on this card, keyed by Bob's
    /// saved vault path (first wins), so one saved image shows one thumbnail.
    private static func dedupedRows(
        _ attachments: [CaptureAttachmentOutput], seen: inout Set<String>
    ) -> [AttachmentRow] {
        attachments.compactMap { attachment in
            seen.insert(attachment.saved).inserted ? attachmentRow(for: attachment) : nil
        }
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

/// The quiet notice after Bob refuses a submit with `clip_changed`: the
/// clipboard moved since the preview the user saw, so Bob wrote nothing. The
/// panel keeps the draft, refreshes the preview against the new clipboard,
/// and shows this notice while the draft is unchanged.
public struct CaptureClipChangedNotice: Equatable, Sendable {
    /// Bob's refusal code for a stale clipboard preview.
    public static let code = "clip_changed"
    public static let text = "Clipboard changed since the preview — review and capture again"

    /// The draft the refused submit carried; the notice hides once it changes.
    public let draft: String

    public init(draft: String) {
        self.draft = draft
    }
}
