import Foundation

/// What Bob has said about the recipe already stored on the task an item
/// targets. The MACHINE menu and the typed chain act only on a proven
/// `absent`, so neither can move a stored recipe to another machine.
public enum SaseStoredRecipe: Equatable, Sendable {
    /// The item creates a task, or there is no block to disturb.
    case absent
    case present
    /// An existing target whose preview has not reported its block yet.
    case unknown

    /// Bob's spans over the block ID in `@route+id`, with and without notes.
    private static let existingTaskSpanKinds: Set<String> = [
        "sub_bullet_block_id", "task_toggle_block_id",
    ]

    /// Reads the item holding `caretUTF8`. Bob's span over the block ID says
    /// whether the item names an existing task: notes can sit beside a recipe
    /// edit, so the item's text cannot tell, and an unfinished `%sase:` reports
    /// no mode of its own.
    public static func atCaret(
        _ caretUTF8: Int,
        parse: CaptureParseResponse,
        preview: CaptureCommandSuccess?
    ) -> Self {
        let blockID: String?
        let route: String?
        let bytes: ClosedRange<Int>
        if parse.items.isEmpty {
            (blockID, route) = (parse.blockID, parse.route)
            bytes = 0...parse.input.utf8.count
        } else {
            guard
                let item = parse.items.first(where: {
                    $0.range.start <= caretUTF8 && caretUTF8 <= $0.range.end
                })
            else { return .unknown }
            (blockID, route) = (item.blockID, item.route)
            bytes = item.range.start...item.range.end
        }
        let namesExistingTask = parse.spans.contains {
            existingTaskSpanKinds.contains($0.kind)
                && bytes.contains($0.start) && bytes.contains($0.end)
        }
        guard namesExistingTask, let blockID, !blockID.isEmpty else { return .absent }
        let settled = preview?.normalizedCaptures.first {
            $0.blockID == blockID && $0.existingSaseBlock != nil
                && (route == nil || route == $0.inferredRoute || route == $0.route)
        }
        switch settled?.existingSaseBlock?.state {
        case .absent: return .absent
        case .present, .invalid: return .present
        case .unknown, nil: return .unknown
        }
    }
}

extension SaseStoredRecipe {
    /// The stored recipe of the task that `%sa` was just typed on. Bob expands
    /// the shortcut before its parse of those letters lands, so `parse` may
    /// still describe the draft without some of them, or without the Space in
    /// front. Everything else must be the same text.
    public static func atShortcut(
        endingAt caretUTF8: Int, in draft: String,
        parse: CaptureParseResponse, preview: CaptureCommandSuccess?
    ) -> Self {
        let bytes = Array(draft.utf8)
        let parsed = Array(parse.input.utf8)
        let missing = bytes.count - parsed.count
        let start = caretUTF8 - missing
        guard caretUTF8 <= bytes.count, start >= 0, (0...4).contains(missing),
            " %sa".utf8.suffix(missing).elementsEqual(bytes[start..<caretUTF8]),
            parsed.prefix(start).elementsEqual(bytes.prefix(start)),
            parsed.dropFirst(start).elementsEqual(bytes.dropFirst(caretUTF8))
        else { return .unknown }
        return atCaret(start, parse: parse, preview: preview)
    }
}

/// Bob's reason for the machine `%sase:auto` picked (grammar 69).
public struct CaptureMachinePick: Codable, Equatable, Sendable {
    public let source: String
    public let reason: String?
    public let hue: PomodoroHomeHue?
    /// Bob's words, such as `auto · 40% free`.
    public let summary: String

    public init(
        source: String, reason: String? = nil, hue: PomodoroHomeHue? = nil, summary: String
    ) {
        self.source = source
        self.reason = reason
        self.hue = hue
        self.summary = summary
    }
}

/// What a finished capture says about the machines `%sase:auto` picked. It
/// reads the saved reply, because Bob picks again when it saves. Names and
/// reasons stay in Bob's words.
public struct CaptureMachinePickNotice: Equatable, Sendable {
    /// Every picked machine once, such as `🟠 apollo 🔵 athena`.
    public let label: String
    /// Bob's reasons, one per line. Each names its machine when the lines
    /// would otherwise be ambiguous.
    public let reasonLines: [String]
    /// The panel's words, without the circle: `runs on apollo · auto · 40% free`.
    public let statusText: String

    private struct Pick {
        let machine: String
        /// Nil when Bob gave no reason.
        let summary: String?
        let label: String

        /// Nil unless Bob picked this item's machine itself.
        init?(_ capture: CaptureCommandSuccess) {
            guard let machine = capture.machine, !machine.isBlank,
                let pick = capture.machinePick, pick.source == "auto"
            else { return nil }
            self.machine = machine
            summary = pick.summary.isBlank ? nil : pick.summary
            label = "\(pick.hue?.circle ?? PomodoroHomeHue.unknownCircle) \(machine)"
        }
    }

    /// Nil when Bob picked no machine for any item.
    public init?(captures: [CaptureCommandSuccess]) {
        let picks = captures.compactMap(Pick.init)
        guard !picks.isEmpty else { return nil }
        var labels: [String: String] = [:]
        var machines: [String] = []
        var reasons: [(machine: String, summary: String)] = []
        for pick in picks {
            if labels[pick.machine] == nil {
                labels[pick.machine] = pick.label
                machines.append(pick.machine)
            }
            if let summary = pick.summary,
                !reasons.contains(where: { $0 == (pick.machine, summary) })
            {
                reasons.append((pick.machine, summary))
            }
        }
        label = machines.compactMap { labels[$0] }.joined(separator: " ")
        let isPlain = machines.count == 1 && reasons.count <= 1
        reasonLines = reasons.map { reason in
            isPlain
                ? reason.summary
                : "\(labels[reason.machine] ?? reason.machine) · \(reason.summary)"
        }
        let detail = isPlain ? reasons.first?.summary : "auto"
        statusText =
            "runs on \(machines.joined(separator: ", "))" + (detail.map { " · \($0)" } ?? "")
    }

    /// The machines first, where a shortened banner still shows them.
    public func title(_ title: String) -> String {
        "\(label) · \(title)"
    }

    /// Bob's reasons above everything else the notification says.
    public func body(_ body: String) -> String {
        (reasonLines + [body]).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// One item of a batch, unchanged when Bob picked no machine for it.
    public static func batchLine(_ line: String, for capture: CaptureCommandSuccess) -> String {
        guard let pick = Pick(capture) else { return line }
        return "\(pick.label) · \(line)" + (pick.summary.map { " (\($0))" } ?? "")
    }
}

extension PomodoroHomeHue {
    /// The closest circle emoji, for places that show only plain text.
    public var circle: String {
        switch self {
        case .blue, .aqua: return "🔵"
        case .orange: return "🟠"
        case .yellow: return "🟡"
        case .green: return "🟢"
        case .violet, .magenta: return "🟣"
        case .red: return "🔴"
        case .other: return Self.unknownCircle
        }
    }

    /// For a color Bob did not send, or one this build does not know.
    static let unknownCircle = "⚪️"
}

extension String {
    fileprivate var isBlank: Bool { allSatisfy(\.isWhitespace) }
}

/// The preview's one line about where a recipe runs: `runs on ● apollo` when
/// the draft names the machine, `stays on ● apollo` when a recipe edit
/// leaves the task's stored machine alone. Bob reports both names, and adds
/// its reason when `%sase:auto` let it pick: `runs on ● apollo · auto · 40% free`.
public struct SaseMachinePreviewLine: Equatable, Sendable {
    public enum Verb: String, Equatable, Sendable {
        case runs = "runs on"
        case stays = "stays on"
    }

    public let verb: Verb
    public let machine: String
    /// Bob's hue for the machine, when a span or menu row has shown it.
    public let hue: PomodoroHomeHue?

    /// Bob's words about its pick, when it made one.
    public let pickSummary: String?

    public var accessibilityLabel: String {
        "\(verb.rawValue) \(machine)" + (pickSummary.map { ", \($0)" } ?? "")
    }

    /// Nil when Bob names no machine for this item. `ordinal` is the item's
    /// one-based position; `parse` must be the parse of the previewed draft.
    public init?(
        capture: CaptureCommandSuccess,
        ordinal: Int,
        parse: CaptureParseResponse,
        hues: [String: PomodoroHomeHue]
    ) {
        let payload = SasePayload.all(in: parse).first { $0.itemIndex == ordinal }
        if let machine = capture.machine, !machine.isEmpty {
            verb = .runs
            self.machine = machine
            let pick = capture.machinePick
            hue = pick?.hue ?? payload?.machine?.hue ?? hues[machine]
            pickSummary = pick.flatMap { $0.summary.isEmpty ? nil : $0.summary }
            return
        }
        // Only a `%sase:` recipe edit keeps the stored machine. A bare fence
        // replaces the block, and `%sase!` removes it.
        guard let payload, payload.isTail, payload.machine == nil,
            let block = capture.existingSaseBlock, block.state == .present,
            let machine = block.machine, !machine.isEmpty
        else { return nil }
        verb = .stays
        self.machine = machine
        hue = hues[machine]
        pickSummary = nil
    }
}
