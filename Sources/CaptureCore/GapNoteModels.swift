import Foundation

/// The additive top-level `gap_note` payload returned by a successful capture.
public struct CaptureGapNote: Codable, Equatable, Sendable {
    public let thresholdMinutes: Int?
    public let offer: CaptureGapNoteOffer?
    public let written: CaptureGapNoteWritten?

    public init(
        thresholdMinutes: Int? = nil,
        offer: CaptureGapNoteOffer? = nil,
        written: CaptureGapNoteWritten? = nil
    ) {
        self.thresholdMinutes = thresholdMinutes
        self.offer = offer
        self.written = written
    }

    private enum CodingKeys: String, CodingKey {
        case thresholdMinutes = "threshold_minutes"
        case offer
        case written
    }
}

/// Bob's precomputed offer for one uncovered stretch. Clients display its
/// copy and neighbouring beads; they never derive interval geometry.
public struct CaptureGapNoteOffer: Codable, Equatable, Sendable {
    public let key: String
    public let date: String
    public let pin: String
    public let start: String
    public let end: String
    public let open: Bool
    public let minutes: Int
    public let fill: String?
    public let before: CaptureGapNoteBead?
    public let after: CaptureGapNoteBead?
    public let display: CaptureGapNoteDisplay

    public init(
        key: String,
        date: String,
        pin: String,
        start: String,
        end: String,
        open: Bool,
        minutes: Int,
        fill: String? = nil,
        before: CaptureGapNoteBead? = nil,
        after: CaptureGapNoteBead? = nil,
        display: CaptureGapNoteDisplay
    ) {
        self.key = key
        self.date = date
        self.pin = pin
        self.start = start
        self.end = end
        self.open = open
        self.minutes = minutes
        self.fill = fill
        self.before = before
        self.after = after
        self.display = display
    }
}

public struct CaptureGapNoteBead: Codable, Equatable, Sendable {
    public let name: String?
    public let start: String
    public let end: String
    public let clock: String
    public let hue: String?
    public let running: Bool

    public init(
        name: String? = nil,
        start: String,
        end: String,
        clock: String,
        hue: String? = nil,
        running: Bool = false
    ) {
        self.name = name
        self.start = start
        self.end = end
        self.clock = clock
        self.hue = hue
        self.running = running
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        start = try container.decode(String.self, forKey: .start)
        end = try container.decode(String.self, forKey: .end)
        clock = try container.decode(String.self, forKey: .clock)
        hue = try container.decodeIfPresent(String.self, forKey: .hue)
        running = try container.decodeIfPresent(Bool.self, forKey: .running) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case start
        case end
        case clock
        case hue
        case running
    }
}

public struct CaptureGapNoteDisplay: Codable, Equatable, Sendable {
    public let kicker: String
    public let prompt: String
    public let hint: String

    public init(kicker: String, prompt: String, hint: String) {
        self.kicker = kicker
        self.prompt = prompt
        self.hint = hint
    }
}

public struct CaptureGapNoteWritten: Codable, Equatable, Sendable {
    public let at: String
    public let text: String
    public let line: Int

    public init(at: String, text: String, line: Int) {
        self.at = at
        self.text = text
        self.line = line
    }
}

/// Receipt returned by `bob gaps note` after Bob re-resolves the pinned gap.
public struct GapNoteWriteReceipt: Decodable, Equatable, Sendable {
    public let at: String
    public let text: String
    public let line: Int
    public let start: String
    public let end: String
    public let minutes: Int
    public let open: Bool
}

public struct GapNoteWriteResponse: Decodable, SchemaVersioned, Equatable, Sendable {
    public let schemaVersion: Int
    public let ok: Bool
    public let date: String
    public let note: GapNoteWriteReceipt?
    public let replaced: Bool
    public let cleared: Bool
    public let dryRun: Bool

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case ok
        case date
        case note
        case replaced
        case cleared
        case dryRun = "dry_run"
    }
}

/// One optional after-write prompt. A dismissal only retires this in-memory
/// card; writing happens in Bob through the stable day and pin.
@MainActor
public final class GapNoteSession {
    public enum Phase: Equatable, Sendable {
        case inactive
        case editing
        case writing
        case refused
        case saved
    }

    public private(set) var phase: Phase = .inactive { didSet { notifyChange() } }
    public private(set) var draft = "" { didSet { notifyChange() } }
    public private(set) var errorMessage: String? { didSet { notifyChange() } }
    public private(set) var receipt: GapNoteWriteReceipt? { didSet { notifyChange() } }
    public private(set) var recall = LogRecallState() { didSet { notifyChange() } }
    public let offer: CaptureGapNoteOffer
    public var onChange: (() -> Void)?

    private let process: BobProcessClient
    private var recallTask: Task<Void, Never>?
    private var writeTask: Task<Void, Never>?

    public init(offer: CaptureGapNoteOffer, process: BobProcessClient) {
        self.offer = offer
        self.process = process
    }

    public var isWriting: Bool { phase == .writing }
    public var isEditing: Bool { phase == .editing || phase == .refused }

    public func open() {
        guard phase == .inactive else { return }
        phase = .editing
        recall.open(draft: "", catalog: [])
        recall.revealed = true
        loadRecall()
    }

    public func setDraft(_ text: String) {
        guard isEditing else { return }
        phase = .editing
        errorMessage = nil
        draft = text
        recall.draftChanged(text)
    }

    @discardableResult
    public func moveRecallNext() -> Bool {
        guard isEditing else { return false }
        guard recall.moveNext() != nil else { return false }
        fillFromRecall()
        return true
    }

    @discardableResult
    public func moveRecallPrevious() -> Bool {
        guard isEditing else { return false }
        guard recall.movePrevious() != nil else { return false }
        if let text = recall.filledText() {
            draft = text
        } else {
            draft = recall.draft
        }
        return true
    }

    public func selectRecallRow(key: String) {
        guard isEditing, recall.select(key: key) else { return }
        fillFromRecall()
    }

    /// Esc from a selected recall row first restores the typed draft. The
    /// caller dismisses the card only when this returns false.
    @discardableResult
    public func backOutRecall() -> Bool {
        guard recall.backOut() else { return false }
        draft = recall.draft
        return true
    }

    public func save() {
        guard isEditing, !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        phase = .writing
        errorMessage = nil
        let text = draft
        let date = offer.date
        let pin = offer.pin
        writeTask?.cancel()
        writeTask = Task { [weak self, process] in
            do {
                let response = try await process.gapNoteSave(text: text, date: date, pin: pin)
                guard let self, self.phase == .writing else { return }
                guard response.ok, let receipt = response.note else {
                    self.refuse("Bob did not return a saved Gap Note.")
                    return
                }
                self.receipt = receipt
                self.phase = .saved
            } catch {
                guard let self, self.phase == .writing else { return }
                self.refuse(String(describing: error))
            }
        }
    }

    public func leave() {
        guard phase != .writing else { return }
        recallTask?.cancel()
        recallTask = nil
        writeTask?.cancel()
        writeTask = nil
        phase = .inactive
    }

    private func fillFromRecall() {
        if let text = recall.filledText() {
            draft = text
        }
    }

    private func loadRecall() {
        let generation = recall.generation
        recallTask?.cancel()
        recallTask = Task { [weak self, process] in
            guard let catalog = try? await process.logHistory(kinds: ["gap"]),
                let self,
                self.phase == .editing || self.phase == .refused
            else {
                return
            }
            let phrases = catalog.logs.first(where: { $0.kind == "gap" })?.phrases ?? []
            _ = self.recall.applyCatalog(phrases, generation: generation)
        }
    }

    private func refuse(_ message: String) {
        errorMessage = message
        phase = .refused
    }

    private func notifyChange() {
        onChange?()
    }
}
