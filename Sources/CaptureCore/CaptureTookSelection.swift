import Foundation

/// Portable Took-card keys. The panel mapper translates `NSEvent`s into these;
/// the state machine never sees AppKit.
public enum CaptureTookKey: Equatable, Sendable {
    /// Return: accept the highlighted option, or validate raw text while editing.
    case acceptHighlighted
    /// Digits `1`–`9`: highlight by `n`, and accept an unannotated `ok`.
    case digit(Int)
    /// `0`: skip recording a session.
    case skip
    /// `~`, Tab, Down (forward) or Shift-Tab, Up (back): cycle Bob's slots.
    case cycleSlot(forward: Bool)
    /// `h`/`l` and Left/Right: move the duration highlight without accepting.
    case moveDuration(Int)
    /// `=`: edit the raw `answer` token.
    case beginRawEdit
    /// A character typed into the raw editor.
    case rawCharacter(Character)
    /// Delete in the raw editor.
    case rawDelete
    /// Esc, `q` (outside the field), or Ctrl+[: one layer back.
    case back
}

/// Standalone Took selection. The card owns highlight, confirmation, and raw
/// editing, and emits `CaptureTookIntent` values. Preview freshness and the
/// write stay with the panel model.
public struct CaptureTookSelectionState: Equatable, Sendable {
    public private(set) var offer: CapturePastRecord
    public private(set) var slotIndex: Int
    public private(set) var optionN: Int
    public private(set) var pendingConfirmation: CaptureTookPendingConfirmation?
    public private(set) var highlightDirty: Bool
    public private(set) var isEditingRaw: Bool
    public private(set) var rawText: String

    public init(offer: CapturePastRecord) {
        self.offer = offer
        let slots = offer.slots ?? []
        let preferredSlot = offer.defaultChoice?.slot ?? 0
        self.slotIndex = slots.indices.contains(preferredSlot) ? preferredSlot : 0
        let preferredN = offer.defaultChoice?.n ?? 1
        if let slot = slots[safe: self.slotIndex],
            slot.options.contains(where: { $0.n == preferredN })
        {
            self.optionN = preferredN
        } else {
            self.optionN = slots[safe: self.slotIndex]?.options.first?.n ?? 1
        }
        self.pendingConfirmation = nil
        self.highlightDirty = false
        self.isEditingRaw = false
        self.rawText = ""
    }

    public var slots: [CapturePastRecordSlot] {
        offer.slots ?? []
    }

    public var currentSlot: CapturePastRecordSlot? {
        slots[safe: slotIndex]
    }

    public var currentOption: CapturePastRecordOption? {
        currentSlot?.options.first(where: { $0.n == optionN })
    }

    public var isDefaultSlot: Bool {
        slotIndex == (offer.defaultChoice?.slot ?? 0)
    }

    public var taskTitle: String {
        let title = offer.task?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? "Task" : title
    }

    public var typeName: String {
        let named = offer.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !named.isEmpty { return named }
        let hueName = offer.hue?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return hueName.isEmpty ? "Pomodoro" : hueName
    }

    /// Non-colour clock label: Worked vs Off-clock.
    public var clockDescription: String {
        offer.clock == "off" ? "Off-clock" : "Worked"
    }

    public var isOffClock: Bool {
        offer.clock == "off"
    }

    public var question: String {
        "How long did it take?"
    }

    public var teachingText: String? {
        nonempty(currentOption?.manual)
    }

    public var warningText: String? {
        if let pending = pendingConfirmation {
            return pending.message
        }
        if currentOption?.verdict == "refuse" {
            return nonempty(currentOption?.message)
        }
        return nil
    }

    public var warningIsActive: Bool {
        pendingConfirmation != nil || currentOption?.verdict == "refuse"
    }

    public var canRecordCurrent: Bool {
        guard let option = currentOption else { return false }
        return Self.canSubmit(option)
    }

    /// A digit warning can only be acknowledged by repeating that digit.
    public var canAcceptHighlighted: Bool {
        isEditingRaw || (canRecordCurrent && pendingConfirmation?.requiresDigit != true)
    }

    /// One combined selection announcement for VoiceOver.
    public var selectionAnnouncement: String {
        var parts: [String] = [question, taskTitle, typeName, clockDescription]
        if let slot = currentSlot {
            parts.append(slot.label)
        }
        if let option = currentOption {
            parts.append("\(option.minutes) minutes")
            if let window = option.window {
                parts.append(CaptureTookHHMM.spokenWindow(window))
            }
            if let teaching = nonempty(option.manual) {
                parts.append(teaching)
            }
        }
        if let warning = warningText {
            parts.append("Warning, \(warning)")
        } else if let note = nonempty(currentSlot?.gap?.note),
            currentSlot?.label.contains(note) != true
        {
            parts.append(note)
        }
        return parts.joined(separator: ", ")
    }

    public var cardAccessibilityLabel: String {
        "Took, \(selectionAnnouncement)"
    }

    public var ribbonInput: CaptureTookRibbonInput {
        CaptureTookRibbonInput(
            before: isDefaultSlot ? offer.ribbon?.before : nil,
            after: isDefaultSlot ? offer.ribbon?.after : nil,
            gap: currentSlot?.gap,
            window: currentOption?.window,
            clock: offer.clock,
            hue: offer.hue
        )
    }

    /// Apply a mapped key. Auto-repeat never confirms, skips, or backs out of
    /// Took; it may still cycle slots and move the duration highlight.
    @discardableResult
    public mutating func apply(_ key: CaptureTookKey, isRepeat: Bool = false) -> CaptureTookIntent?
    {
        if isRepeat {
            switch key {
            case .acceptHighlighted, .digit, .skip, .beginRawEdit, .back:
                return nil
            case .cycleSlot, .moveDuration, .rawCharacter, .rawDelete:
                break
            }
        }
        switch key {
        case .acceptHighlighted:
            return acceptHighlighted()
        case .digit(let n):
            return selectDigit(n)
        case .skip:
            return skip()
        case .cycleSlot(let forward):
            cycleSlot(forward: forward)
            return nil
        case .moveDuration(let delta):
            moveDuration(by: delta)
            return nil
        case .beginRawEdit:
            beginRawEdit()
            return nil
        case .rawCharacter(let character):
            guard isEditingRaw else { return nil }
            rawText.append(character)
            clearWarning()
            return nil
        case .rawDelete:
            guard isEditingRaw, !rawText.isEmpty else { return nil }
            rawText.removeLast()
            clearWarning()
            return nil
        case .back:
            return back()
        }
    }

    @discardableResult
    public mutating func acceptHighlighted() -> CaptureTookIntent? {
        if isEditingRaw {
            return .validateRaw(rawText)
        }
        guard canAcceptHighlighted else { return nil }
        return commitCurrent(viaDigit: false)
    }

    @discardableResult
    public mutating func selectDigit(_ n: Int) -> CaptureTookIntent? {
        guard (1...9).contains(n), let slot = currentSlot,
            slot.options.contains(where: { $0.n == n })
        else {
            return nil
        }
        if isEditingRaw {
            rawText.append(String(n))
            clearWarning()
            return nil
        }
        if n != optionN { clearWarning() }
        optionN = n
        highlightDirty = false
        return commitCurrent(viaDigit: true)
    }

    @discardableResult
    public mutating func skip() -> CaptureTookIntent? {
        if isEditingRaw {
            rawText.append("0")
            clearWarning()
            return nil
        }
        clearWarning()
        return .skip
    }

    public mutating func cycleSlot(forward: Bool) {
        guard slots.count > 1 else { return }
        let next = (slotIndex + (forward ? 1 : slots.count - 1)) % slots.count
        slotIndex = next
        if let slot = currentSlot, !slot.options.contains(where: { $0.n == optionN }) {
            optionN = slot.options.first?.n ?? optionN
        }
        highlightDirty = false
        clearWarning()
    }

    public mutating func moveDuration(by delta: Int) {
        guard delta != 0, let slot = currentSlot else { return }
        let ordered = slot.options.map(\.n).sorted()
        guard let index = ordered.firstIndex(of: optionN) else { return }
        let next = index + (delta > 0 ? 1 : -1)
        guard ordered.indices.contains(next) else { return }
        optionN = ordered[next]
        highlightDirty = true
        clearWarning()
    }

    public mutating func beginRawEdit() {
        isEditingRaw = true
        rawText = currentOption?.answer ?? ""
        highlightDirty = false
        clearWarning()
    }

    public mutating func updateRawText(_ text: String) {
        rawText = text
        if isEditingRaw {
            clearWarning()
        }
    }

    public mutating func highlight(slotIndex: Int, optionN: Int) {
        guard slots.indices.contains(slotIndex) else { return }
        self.slotIndex = slotIndex
        if slots[slotIndex].options.contains(where: { $0.n == optionN }) {
            self.optionN = optionN
        } else {
            self.optionN = slots[slotIndex].options.first?.n ?? self.optionN
        }
        highlightDirty =
            self.slotIndex != (offer.defaultChoice?.slot ?? 0)
            || self.optionN != (offer.defaultChoice?.n ?? 1)
        clearWarning()
    }

    /// Replace the offer. Selection returns to Bob's default and warnings clear.
    public mutating func reseed(offer: CapturePastRecord) {
        self = CaptureTookSelectionState(offer: offer)
    }

    @discardableResult
    public mutating func back() -> CaptureTookIntent? {
        clearWarning()
        if isEditingRaw {
            isEditingRaw = false
            return nil
        }
        return .cancel
    }

    public static func canSubmit(_ option: CapturePastRecordOption) -> Bool {
        switch option.verdict {
        case "ok", "trim":
            guard let answer = option.answer, !answer.isEmpty,
                let window = option.window, !window.isEmpty
            else {
                return false
            }
            return true
        default:
            return false
        }
    }

    public static func needsConfirmation(
        slot: CapturePastRecordSlot,
        option: CapturePastRecordOption
    ) -> Bool {
        if option.verdict == "trim" { return true }
        if let note = slot.gap?.note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return true
        }
        return false
    }

    private mutating func commitCurrent(viaDigit: Bool) -> CaptureTookIntent? {
        guard let slot = currentSlot, let option = currentOption else { return nil }
        switch option.verdict {
        case "ok", "trim":
            guard Self.canSubmit(option), let answer = option.answer, let window = option.window
            else {
                return nil
            }
            if Self.needsConfirmation(slot: slot, option: option) {
                if let pending = pendingConfirmation, pending.slotIndex == slotIndex,
                    pending.n == option.n
                {
                    pendingConfirmation = nil
                    highlightDirty = false
                    return .accept(answer: answer, window: window)
                }
                pendingConfirmation = CaptureTookPendingConfirmation(
                    slotIndex: slotIndex,
                    n: option.n,
                    message: confirmationMessage(slot: slot, option: option),
                    requiresDigit: viaDigit
                )
                highlightDirty = false
                return nil
            }
            highlightDirty = false
            pendingConfirmation = nil
            return .accept(answer: answer, window: window)
        case "refuse":
            pendingConfirmation = nil
            return nil
        default:
            return nil
        }
    }

    private func confirmationMessage(
        slot: CapturePastRecordSlot,
        option: CapturePastRecordOption
    ) -> String {
        let message = nonempty(option.message) ?? ""
        var parts: [String] = []
        if !message.isEmpty { parts.append(message) }
        if option.verdict == "trim", let trim = option.trim {
            let cost = "takes \(trim.minutes)m from \(trim.name)"
            if !message.contains(cost) { parts.append(cost) }
        }
        if let note = nonempty(slot.gap?.note), !message.contains(note) {
            parts.append(note)
        }
        if message.isEmpty {
            parts.append("press \(option.n) again to confirm")
        }
        return parts.joined(separator: " · ")
    }

    private mutating func clearWarning() {
        pendingConfirmation = nil
    }

    private func nonempty(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }
}

public struct CaptureTookPendingConfirmation: Equatable, Sendable {
    public let slotIndex: Int
    public let n: Int
    public let message: String
    public let requiresDigit: Bool

    public init(slotIndex: Int, n: Int, message: String, requiresDigit: Bool = false) {
        self.slotIndex = slotIndex
        self.n = n
        self.message = message
        self.requiresDigit = requiresDigit
    }
}

/// Neighbours, selected gap, and ghost window for the reusable ribbon.
public struct CaptureTookRibbonInput: Equatable, Sendable {
    public var before: CaptureGapNoteBead?
    public var after: CaptureGapNoteBead?
    public var gap: CapturePastRecordGap?
    public var window: String?
    public var clock: String?
    public var hue: CapturePomodoroThemeRef?

    public init(
        before: CaptureGapNoteBead? = nil,
        after: CaptureGapNoteBead? = nil,
        gap: CapturePastRecordGap? = nil,
        window: String? = nil,
        clock: String? = nil,
        hue: CapturePomodoroThemeRef? = nil
    ) {
        self.before = before
        self.after = after
        self.gap = gap
        self.window = window
        self.clock = clock
        self.hue = hue
    }

    public var isOffClock: Bool {
        clock == "off"
    }
}

public enum CaptureTookHHMM {
    public static func minutes(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count == 4, trimmed.allSatisfy(\.isNumber), let value = Int(trimmed) {
            let hour = value / 100
            let minute = value % 100
            guard minute >= 0, minute < 60 else { return nil }
            if hour == 24 { return minute == 0 ? 1440 : nil }
            guard hour >= 0, hour < 24 else { return nil }
            return hour * 60 + minute
        }
        let parts = trimmed.split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else {
            return nil
        }
        guard minute >= 0, minute < 60 else { return nil }
        if hour == 24 { return minute == 0 ? 1440 : nil }
        guard hour >= 0, hour < 24 else { return nil }
        return hour * 60 + minute
    }

    public static func display(_ raw: String) -> String {
        guard raw.count == 4, minutes(raw) != nil else { return raw }
        return "\(raw.prefix(2)):\(raw.suffix(2))"
    }

    public static func window(_ raw: String?) -> (
        start: String, end: String, startMinutes: Int, endMinutes: Int
    )? {
        guard let raw else { return nil }
        let parts = raw.split(separator: "-")
        guard parts.count == 2 else { return nil }
        let start = String(parts[0])
        let end = String(parts[1])
        guard let startMinutes = minutes(start), let endMinutes = minutes(end),
            endMinutes > startMinutes
        else {
            return nil
        }
        return (start, end, startMinutes, endMinutes)
    }

    public static func spokenWindow(_ raw: String) -> String {
        guard let parsed = window(raw) else { return raw }
        return "\(display(parsed.start)) to \(display(parsed.end))"
    }
}

extension Array {
    fileprivate subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
