import Foundation

/// One validated Took answer the model may submit.
///
/// `window` is nil for the explicit no-session (`0`) answer, which consumes
/// the link without recording and adds no window to the guard.
public struct CaptureTookAcceptedAnswer: Equatable, Sendable {
    public let answer: String
    public let window: String?
    public let isSkip: Bool
    public let isRaw: Bool

    public init(answer: String, window: String?, isSkip: Bool = false, isRaw: Bool = false) {
        self.answer = answer
        self.window = window
        self.isSkip = isSkip
        self.isRaw = isRaw
    }
}

/// One `pomodoro_past` window in normalized item order, so the submit guard
/// can interleave the selected Took window at the close index.
public struct CaptureTookPastWindow: Equatable, Sendable {
    public let itemIndex: Int
    public let window: String

    public init(itemIndex: Int, window: String) {
        self.itemIndex = itemIndex
        self.window = window
    }
}

/// Single bound Took context: a validated offer plus the accepted answer,
/// pinned to the exact draft, executable, vault, analysis generation, request
/// and seed that produced the preview. The card emits intents; the model owns
/// preview freshness, subprocesses and continuation.
public struct CaptureTookSubmitContext: Equatable, Sendable {
    public let binding: CaptureTookOfferBinding
    public let draft: String
    public let clientIdentity: String
    public let proofIdentity: String
    public let vaultDirectoryIdentity: String
    public let generation: UInt64
    public let seed: String
    public let requestID: String?
    public let pastWindows: [CaptureTookPastWindow]
    public let moveInSelection: String?
    public let accepted: CaptureTookAcceptedAnswer?

    public init(
        binding: CaptureTookOfferBinding,
        draft: String,
        clientIdentity: String,
        proofIdentity: String,
        vaultDirectoryIdentity: String,
        generation: UInt64,
        seed: String,
        requestID: String? = nil,
        pastWindows: [CaptureTookPastWindow] = [],
        moveInSelection: String? = nil,
        accepted: CaptureTookAcceptedAnswer? = nil
    ) {
        self.binding = binding
        self.draft = draft
        self.clientIdentity = clientIdentity
        self.proofIdentity = proofIdentity
        self.vaultDirectoryIdentity = vaultDirectoryIdentity
        self.generation = generation
        self.seed = seed
        self.requestID = requestID
        self.pastWindows = pastWindows
        self.moveInSelection = moveInSelection
        self.accepted = accepted
    }

    public func isCurrent(
        draft: String,
        clientIdentity: String,
        vaultDirectoryIdentity: String,
        generation: UInt64
    ) -> Bool {
        self.draft == draft
            && self.clientIdentity == clientIdentity
            && self.proofIdentity == clientIdentity
            && self.vaultDirectoryIdentity == vaultDirectoryIdentity
            && self.generation == generation
    }

    public func accepting(_ answer: CaptureTookAcceptedAnswer?) -> CaptureTookSubmitContext {
        CaptureTookSubmitContext(
            binding: binding,
            draft: draft,
            clientIdentity: clientIdentity,
            proofIdentity: proofIdentity,
            vaultDirectoryIdentity: vaultDirectoryIdentity,
            generation: generation,
            seed: seed,
            requestID: requestID,
            pastWindows: pastWindows,
            moveInSelection: moveInSelection,
            accepted: answer
        )
    }

    /// Ordered `--expect-past-windows` for the accepted answer, or
    /// `.incomplete` when the guard cannot be built and nothing may be sent.
    public func guardWindows() -> CaptureTookWindowGuard {
        guard let accepted else { return .incomplete }
        let tookWindow: String? = accepted.isSkip ? nil : accepted.window
        if !accepted.isSkip, (tookWindow ?? "").isEmpty {
            return .incomplete
        }
        var windows: [String] = []
        let ordered = pastWindows.sorted { $0.itemIndex < $1.itemIndex }
        for past in ordered where past.itemIndex < binding.itemIndex {
            guard !past.window.isEmpty else { return .incomplete }
            windows.append(past.window)
        }
        if let tookWindow {
            windows.append(tookWindow)
        }
        for past in ordered where past.itemIndex >= binding.itemIndex {
            guard !past.window.isEmpty else { return .incomplete }
            windows.append(past.window)
        }
        if windows.isEmpty {
            return .empty
        }
        return CaptureTookWindowGuard(
            expectPastWindows: windows.joined(separator: ","), isComplete: true)
    }
}

/// Outcome of applying a card intent to a validated offer.
public enum CaptureTookAcceptResult: Equatable, Sendable {
    case accepted(CaptureTookAcceptedAnswer)
    case needsRawValidation(answer: String)
    case cancelled
    case refused(message: String)
}

public enum CaptureTookSubmission {
    /// Bob-side refusal when the close no longer takes a Took answer.
    public static let notApplicableCode = "took_not_applicable"
    public static let notApplicableMessage =
        "Bob no longer takes a duration for this close. Review the preview."

    public static func requiresReview(_ code: String) -> Bool {
        switch code {
        case "pomodoro_past_windows_changed", notApplicableCode,
            "took_ambiguous", "took_needs_close":
            return true
        default:
            return false
        }
    }

    public static let staleMessage =
        "The Took answer is stale. Review the preview."

    public static let incompleteGuardMessage =
        "Bob's Took guard is incomplete. Review the preview."

    /// Validate one card intent against the bound offer without subprocess work.
    /// Raw text always needs an explicit dry run; refusals and unknown verdicts
    /// never submit.
    public static func apply(
        _ intent: CaptureTookIntent,
        to offer: CapturePastRecord
    ) -> CaptureTookAcceptResult {
        switch intent {
        case .cancel:
            return .cancelled
        case .skip:
            return .accepted(CaptureTookAcceptedAnswer(answer: "0", window: nil, isSkip: true))
        case .validateRaw(let raw):
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return .refused(message: "Type a duration answer first.")
            }
            return .needsRawValidation(answer: raw)
        case .accept(let answer, let window):
            return acceptDirect(answer: answer, window: window, offer: offer)
        }
    }

    public static func acceptDirect(
        answer: String,
        window: String,
        offer: CapturePastRecord
    ) -> CaptureTookAcceptResult {
        guard !answer.isEmpty, !window.isEmpty else {
            return .refused(message: CaptureTookOffer.unusableRefreshMessage)
        }
        guard let slots = offer.slots else {
            return .refused(message: CaptureTookOffer.unusableRefreshMessage)
        }
        for slot in slots {
            for option in slot.options {
                switch option.verdict {
                case "ok", "trim":
                    if option.answer == answer, option.window == window {
                        return .accepted(
                            CaptureTookAcceptedAnswer(answer: answer, window: window))
                    }
                case "refuse":
                    if option.answer == answer || option.window == window {
                        return .refused(
                            message: option.message ?? "Bob refused that duration.")
                    }
                default:
                    continue
                }
            }
        }
        return .refused(message: CaptureTookOffer.unusableRefreshMessage)
    }

    /// Accept a raw answer from Bob's explicit dry-run receipt. Only a
    /// recorded row or a skipped receipt validates; anything else is a
    /// teaching error with the text retained.
    public static func acceptRawReceipt(
        answer: String,
        success: CaptureCommandSuccess,
        itemIndex: Int = 0
    ) -> CaptureTookAcceptResult {
        let items = success.normalizedCaptures
        guard items.indices.contains(itemIndex),
            items[itemIndex].taskComplete?.action == "completed",
            let took = items[itemIndex].took, took.answer == answer
        else {
            return .refused(message: "Bob did not confirm that duration. Edit the answer.")
        }
        switch took.outcome {
        case "recorded" where answer != "0":
            guard let window = took.row?.window, !window.isEmpty else {
                return .refused(
                    message: "Bob confirmed the duration without a window. Review the preview.")
            }
            return .accepted(
                CaptureTookAcceptedAnswer(answer: answer, window: window, isRaw: true))
        case "skipped" where answer == "0" && took.row == nil:
            return .accepted(
                CaptureTookAcceptedAnswer(answer: answer, window: nil, isSkip: true, isRaw: true))
        default:
            return .refused(message: "Bob did not confirm that duration. Edit the answer.")
        }
    }

    /// Collect `pomodoro_past` windows in normalized order for a snapshot.
    public static func pastWindows(
        in captures: [CaptureCommandSuccess]
    ) -> [CaptureTookPastWindow]? {
        var windows: [CaptureTookPastWindow] = []
        for (index, capture) in captures.enumerated() where capture.kind == "pomodoro_past" {
            guard let window = capture.pomodoroPast?.window,
                !window.start.isEmpty, !window.end.isEmpty
            else { return nil }
            windows.append(
                CaptureTookPastWindow(
                    itemIndex: index, window: "\(window.start)-\(window.end)"))
        }
        return windows
    }
}
