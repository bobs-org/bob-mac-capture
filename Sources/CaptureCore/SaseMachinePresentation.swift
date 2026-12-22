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

    /// Reads the item holding `caretUTF8`. Bob refuses extra text beside a
    /// recipe edit on an existing task, so a block ID with no body is the
    /// parse's own sign of an existing target.
    public static func atCaret(
        _ caretUTF8: Int,
        parse: CaptureParseResponse,
        preview: CaptureCommandSuccess?
    ) -> Self {
        let blockID: String?
        let route: String?
        let body: String?
        if parse.items.isEmpty {
            (blockID, route, body) = (parse.blockID, parse.route, parse.body)
        } else {
            guard
                let item = parse.items.first(where: {
                    $0.range.start <= caretUTF8 && caretUTF8 <= $0.range.end
                })
            else { return .unknown }
            (blockID, route, body) = (item.blockID, item.route, item.body)
        }
        let text = (body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let blockID, !blockID.isEmpty, text.isEmpty else { return .absent }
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

/// The preview's one line about where a recipe runs: `runs on ● apollo` when
/// the draft names the machine, `stays on ● apollo` when a recipe edit
/// leaves the task's stored machine alone. Bob reports both names.
public struct SaseMachinePreviewLine: Equatable, Sendable {
    public enum Verb: String, Equatable, Sendable {
        case runs = "runs on"
        case stays = "stays on"
    }

    public let verb: Verb
    public let machine: String
    /// Bob's hue for the machine, when a span or menu row has shown it.
    public let hue: PomodoroHomeHue?

    public var accessibilityLabel: String { "\(verb.rawValue) \(machine)" }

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
            hue = payload?.machine?.hue ?? hues[machine]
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
    }
}
