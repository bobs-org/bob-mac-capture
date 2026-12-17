import Foundation

/// Additive per-item `past_record` offer on dry-run whole-item `!note:id` closes.
/// Older Bob omits the field; clients never invent an offer.
public struct CapturePastRecord: Codable, Equatable, Sendable {
    public let supported: Bool
    public let eligible: Bool
    public let reason: String?
    public let task: CapturePastRecordTask?
    public let source: CapturePastRecordSource?
    public let name: String?
    public let clock: String?
    public let hue: CapturePomodoroThemeRef?
    public let asOf: String?
    public let defaultChoice: CapturePastRecordDefault?
    public let slots: [CapturePastRecordSlot]?
    public let ribbon: CapturePastRecordRibbon?

    public init(
        supported: Bool,
        eligible: Bool,
        reason: String? = nil,
        task: CapturePastRecordTask? = nil,
        source: CapturePastRecordSource? = nil,
        name: String? = nil,
        clock: String? = nil,
        hue: CapturePomodoroThemeRef? = nil,
        asOf: String? = nil,
        defaultChoice: CapturePastRecordDefault? = nil,
        slots: [CapturePastRecordSlot]? = nil,
        ribbon: CapturePastRecordRibbon? = nil
    ) {
        self.supported = supported
        self.eligible = eligible
        self.reason = reason
        self.task = task
        self.source = source
        self.name = name
        self.clock = clock
        self.hue = hue
        self.asOf = asOf
        self.defaultChoice = defaultChoice
        self.slots = slots
        self.ribbon = ribbon
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        supported = try container.decodeIfPresent(Bool.self, forKey: .supported) ?? false
        eligible = try container.decodeIfPresent(Bool.self, forKey: .eligible) ?? false
        reason = try container.decodeIfPresent(String.self, forKey: .reason)
        task = (try? container.decodeIfPresent(CapturePastRecordTask.self, forKey: .task)) ?? nil
        source =
            (try? container.decodeIfPresent(CapturePastRecordSource.self, forKey: .source)) ?? nil
        name = try container.decodeIfPresent(String.self, forKey: .name)
        clock = try container.decodeIfPresent(String.self, forKey: .clock)
        hue = (try? container.decodeIfPresent(CapturePomodoroThemeRef.self, forKey: .hue)) ?? nil
        asOf = try container.decodeIfPresent(String.self, forKey: .asOf)
        defaultChoice =
            (try? container.decodeIfPresent(
                CapturePastRecordDefault.self, forKey: .defaultChoice)) ?? nil
        slots =
            (try? container.decodeIfPresent([CapturePastRecordSlot].self, forKey: .slots)) ?? nil
        ribbon =
            (try? container.decodeIfPresent(CapturePastRecordRibbon.self, forKey: .ribbon)) ?? nil
    }

    private enum CodingKeys: String, CodingKey {
        case supported
        case eligible
        case reason
        case task
        case source
        case name
        case clock
        case hue
        case asOf = "as_of"
        case defaultChoice = "default"
        case slots
        case ribbon
    }
}

public struct CapturePastRecordTask: Codable, Equatable, Sendable {
    public let path: String
    public let blockID: String
    public let title: String

    public init(path: String, blockID: String, title: String) {
        self.path = path
        self.blockID = blockID
        self.title = title
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decodeIfPresent(String.self, forKey: .path) ?? ""
        blockID = try container.decodeIfPresent(String.self, forKey: .blockID) ?? ""
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case blockID = "block_id"
        case title
    }
}

public struct CapturePastRecordSource: Codable, Equatable, Sendable {
    public let line: Int
    public let name: String?
    public let siblings: Int

    public init(line: Int, name: String? = nil, siblings: Int) {
        self.line = line
        self.name = name
        self.siblings = siblings
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        line = try container.decodeIfPresent(Int.self, forKey: .line) ?? 0
        name = try container.decodeIfPresent(String.self, forKey: .name)
        siblings = try container.decodeIfPresent(Int.self, forKey: .siblings) ?? 0
    }
}

public struct CapturePastRecordDefault: Codable, Equatable, Sendable {
    public let slot: Int
    public let n: Int
    public let answer: String

    public init(slot: Int, n: Int, answer: String) {
        self.slot = slot
        self.n = n
        self.answer = answer
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        slot = try container.decodeIfPresent(Int.self, forKey: .slot) ?? 0
        n = try container.decodeIfPresent(Int.self, forKey: .n) ?? 0
        answer = try container.decodeIfPresent(String.self, forKey: .answer) ?? ""
    }
}

public struct CapturePastRecordSlot: Codable, Equatable, Sendable {
    public let key: String
    public let kind: String
    public let label: String
    public let edge: String
    public let rounded: Int
    public let gap: CapturePastRecordGap?
    public let options: [CapturePastRecordOption]

    public init(
        key: String,
        kind: String,
        label: String,
        edge: String,
        rounded: Int,
        gap: CapturePastRecordGap? = nil,
        options: [CapturePastRecordOption] = []
    ) {
        self.key = key
        self.kind = kind
        self.label = label
        self.edge = edge
        self.rounded = rounded
        self.gap = gap
        self.options = options
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decodeIfPresent(String.self, forKey: .key) ?? ""
        kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? ""
        label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
        edge = try container.decodeIfPresent(String.self, forKey: .edge) ?? ""
        rounded = try container.decodeIfPresent(Int.self, forKey: .rounded) ?? 0
        gap = (try? container.decodeIfPresent(CapturePastRecordGap.self, forKey: .gap)) ?? nil
        options =
            try container.decodeIfPresent([CapturePastRecordOption].self, forKey: .options) ?? []
    }
}

public struct CapturePastRecordGap: Codable, Equatable, Sendable {
    public let start: String
    public let end: String
    public let minutes: Int
    public let note: String?

    public init(start: String, end: String, minutes: Int, note: String? = nil) {
        self.start = start
        self.end = end
        self.minutes = minutes
        self.note = note
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        start = try container.decodeIfPresent(String.self, forKey: .start) ?? ""
        end = try container.decodeIfPresent(String.self, forKey: .end) ?? ""
        minutes = try container.decodeIfPresent(Int.self, forKey: .minutes) ?? 0
        note = try container.decodeIfPresent(String.self, forKey: .note)
    }
}

public struct CapturePastRecordOption: Codable, Equatable, Sendable {
    public let n: Int
    public let minutes: Int
    public let verdict: String
    public let answer: String?
    public let window: String?
    public let manual: String?
    public let trim: CapturePastRecordTrim?
    public let code: String?
    public let message: String?

    public init(
        n: Int,
        minutes: Int,
        verdict: String,
        answer: String? = nil,
        window: String? = nil,
        manual: String? = nil,
        trim: CapturePastRecordTrim? = nil,
        code: String? = nil,
        message: String? = nil
    ) {
        self.n = n
        self.minutes = minutes
        self.verdict = verdict
        self.answer = answer
        self.window = window
        self.manual = manual
        self.trim = trim
        self.code = code
        self.message = message
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        n = try container.decodeIfPresent(Int.self, forKey: .n) ?? 0
        minutes = try container.decodeIfPresent(Int.self, forKey: .minutes) ?? 0
        verdict = try container.decodeIfPresent(String.self, forKey: .verdict) ?? ""
        answer = try container.decodeIfPresent(String.self, forKey: .answer)
        window = try container.decodeIfPresent(String.self, forKey: .window)
        manual = try container.decodeIfPresent(String.self, forKey: .manual)
        trim = (try? container.decodeIfPresent(CapturePastRecordTrim.self, forKey: .trim)) ?? nil
        code = try container.decodeIfPresent(String.self, forKey: .code)
        message = try container.decodeIfPresent(String.self, forKey: .message)
    }
}

public struct CapturePastRecordTrim: Codable, Equatable, Sendable {
    public let name: String
    public let minutes: Int

    public init(name: String, minutes: Int) {
        self.name = name
        self.minutes = minutes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        minutes = try container.decodeIfPresent(Int.self, forKey: .minutes) ?? 0
    }
}

public struct CapturePastRecordRibbon: Codable, Equatable, Sendable {
    public let before: CaptureGapNoteBead?
    public let after: CaptureGapNoteBead?

    public init(before: CaptureGapNoteBead? = nil, after: CaptureGapNoteBead? = nil) {
        self.before = before
        self.after = after
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        before = (try? container.decodeIfPresent(CaptureGapNoteBead.self, forKey: .before)) ?? nil
        after = (try? container.decodeIfPresent(CaptureGapNoteBead.self, forKey: .after)) ?? nil
    }
}

/// Additive per-item Took receipt from `bob capture -T/--took`.
public struct CaptureTookReceipt: Codable, Equatable, Sendable {
    public let answer: String
    public let outcome: String
    public let row: CaptureTookRow?
    public let source: CaptureTookSource
    public let disposition: String

    public init(
        answer: String,
        outcome: String,
        row: CaptureTookRow? = nil,
        source: CaptureTookSource,
        disposition: String
    ) {
        self.answer = answer
        self.outcome = outcome
        self.row = row
        self.source = source
        self.disposition = disposition
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        answer = try container.decodeIfPresent(String.self, forKey: .answer) ?? ""
        outcome = try container.decodeIfPresent(String.self, forKey: .outcome) ?? ""
        row = (try? container.decodeIfPresent(CaptureTookRow.self, forKey: .row)) ?? nil
        source =
            (try? container.decodeIfPresent(CaptureTookSource.self, forKey: .source))
            ?? CaptureTookSource(line: 0, removed: false)
        disposition = try container.decodeIfPresent(String.self, forKey: .disposition) ?? ""
    }
}

public struct CaptureTookRow: Codable, Equatable, Sendable {
    public let line: Int
    public let name: String
    public let window: String
    public let minutes: Int
    public let clock: String

    public init(line: Int, name: String, window: String, minutes: Int, clock: String) {
        self.line = line
        self.name = name
        self.window = window
        self.minutes = minutes
        self.clock = clock
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        line = try container.decodeIfPresent(Int.self, forKey: .line) ?? 0
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        window = try container.decodeIfPresent(String.self, forKey: .window) ?? ""
        minutes = try container.decodeIfPresent(Int.self, forKey: .minutes) ?? 0
        clock = try container.decodeIfPresent(String.self, forKey: .clock) ?? ""
    }
}

public struct CaptureTookSource: Codable, Equatable, Sendable {
    public let line: Int
    public let name: String?
    public let removed: Bool

    public init(line: Int, name: String? = nil, removed: Bool) {
        self.line = line
        self.name = name
        self.removed = removed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        line = try container.decodeIfPresent(Int.self, forKey: .line) ?? 0
        name = try container.decodeIfPresent(String.self, forKey: .name)
        removed = try container.decodeIfPresent(Bool.self, forKey: .removed) ?? false
    }
}

/// A validated Took offer bound to one normalized capture item.
public struct CaptureTookOfferBinding: Equatable, Sendable {
    public let itemIndex: Int
    public let offer: CapturePastRecord

    public init(itemIndex: Int, offer: CapturePastRecord) {
        self.itemIndex = itemIndex
        self.offer = offer
    }
}

/// Shared selection between presentation and submission. Card emits intents;
/// the model owns preview freshness and continuation.
public enum CaptureTookIntent: Equatable, Sendable {
    case accept(answer: String, window: String)
    case skip
    case validateRaw(String)
    case cancel
}

/// Proof that the current Bob executable advertised `past_record.supported`.
/// Only `BobProcessClient` creates proofs from a decoded positive capability.
public struct CaptureTookCapabilityProof: Equatable, Sendable {
    let executableIdentity: String

    func applies(to identity: String) -> Bool {
        executableIdentity == identity
    }
}

/// Result of walking `normalizedCaptures` once for a Took offer.
public enum CaptureTookOfferAvailability: Equatable, Sendable {
    /// Older Bob, ineligible close, already-done ledger path, or unrelated draft.
    case none
    /// Exactly one usable eligible whole-item completion.
    case eligible(CaptureTookOfferBinding)
    /// Bob advertised an eligible offer that cannot authorize a close.
    case unusable(message: String)
}

public enum CaptureTookOffer {
    public static let unusableRefreshMessage =
        "Bob's Took offer is incomplete. Refresh the preview."

    /// Select the Took offer from a capture response.
    ///
    /// Uses `normalizedCaptures` once. Requires exactly one whole-item
    /// `task_complete.action == "completed"` whose `past_record` is supported
    /// and eligible. Nested relation closes and the already-done ledger-only
    /// path are ignored. Unrelated items are allowed.
    public static func availability(
        in success: CaptureCommandSuccess
    ) -> CaptureTookOfferAvailability {
        let items = success.normalizedCaptures
        var completed: [(Int, CaptureCommandSuccess)] = []
        for (index, item) in items.enumerated() {
            guard item.taskComplete?.action == "completed" else { continue }
            completed.append((index, item))
        }
        guard completed.count == 1, let (index, item) = completed.first else {
            return .none
        }
        guard let offer = item.pastRecord ?? success.pastRecord, offer.supported else {
            return .none
        }
        guard offer.eligible else {
            return .none
        }
        guard isUsable(offer) else {
            return .unusable(message: unusableRefreshMessage)
        }
        return .eligible(CaptureTookOfferBinding(itemIndex: index, offer: offer))
    }

    static func isUsable(_ offer: CapturePastRecord) -> Bool {
        guard let defaultChoice = offer.defaultChoice, !defaultChoice.answer.isEmpty else {
            return false
        }
        guard let slots = offer.slots, !slots.isEmpty, slots.count <= 6 else {
            return false
        }
        for slot in slots {
            guard slot.options.count <= 9 else { return false }
            for option in slot.options {
                switch option.verdict {
                case "ok", "trim":
                    guard let answer = option.answer, !answer.isEmpty,
                        let window = option.window, !window.isEmpty
                    else {
                        return false
                    }
                case "refuse":
                    if option.answer != nil || option.window != nil {
                        return false
                    }
                default:
                    return false
                }
            }
        }
        return true
    }
}

/// Ordered `--expect-past-windows` list combining `pomodoro_past` windows with
/// a selected Took window at the close item index.
public struct CaptureTookWindowGuard: Equatable, Sendable {
    public let expectPastWindows: String?
    public let isComplete: Bool

    public init(expectPastWindows: String?, isComplete: Bool) {
        self.expectPastWindows = expectPastWindows
        self.isComplete = isComplete
    }

    public static let incomplete = CaptureTookWindowGuard(
        expectPastWindows: nil, isComplete: false)
    public static let empty = CaptureTookWindowGuard(
        expectPastWindows: nil, isComplete: true)
}

public enum CaptureTookWindows {
    /// Combine every `pomodoro_past` window with the selected Took window at
    /// `tookItemIndex`, in original normalized item order.
    ///
    /// Pass `tookWindow: nil` for answer `0`: no Took window is added, and
    /// existing `x=` guards stay. An empty Took window or a missing past
    /// window is incomplete and must not be submitted.
    public static func expectedPastWindows(
        captures: [CaptureCommandSuccess],
        tookItemIndex: Int? = nil,
        tookWindow: String? = nil
    ) -> CaptureTookWindowGuard {
        if let tookItemIndex, tookItemIndex < 0 || tookItemIndex >= captures.count {
            return .incomplete
        }
        var windows: [String] = []
        for (index, capture) in captures.enumerated() {
            if capture.kind == "pomodoro_past" {
                guard let window = capture.pomodoroPast?.window,
                    !window.start.isEmpty,
                    !window.end.isEmpty
                else {
                    return .incomplete
                }
                windows.append("\(window.start)-\(window.end)")
            }
            if tookItemIndex == index {
                if let tookWindow {
                    let trimmed = tookWindow.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else {
                        return .incomplete
                    }
                    windows.append(trimmed)
                }
            }
        }
        if windows.isEmpty {
            return .empty
        }
        return CaptureTookWindowGuard(
            expectPastWindows: windows.joined(separator: ","),
            isComplete: true
        )
    }
}
