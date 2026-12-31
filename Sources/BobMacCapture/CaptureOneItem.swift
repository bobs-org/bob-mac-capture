import CaptureCore
import Foundation

/// Control-G asks Bob where the item at the caret starts and ends. Return takes
/// this one answer; it never asks a second time.
@MainActor
final class CaptureOneItemRequest {
    let draft: String
    let selection: NSRange
    private let client: BobProcessClient
    private let clientIdentity: String
    private let vaultIdentity: String
    let reply: Task<CaptureSplitResponse, Error>
    /// What the spotlight and the footer show while Control-G waits for its key.
    var answer: CaptureSplitResponse?
    /// The caret or the draft moved on, so there is nothing to show any more.
    var isStale = false

    /// Nil when no item can be picked out: a blank draft or a selected range.
    init?(draft: String, selection: NSRange, client: BobProcessClient) {
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            selection.length == 0,
            let cursor = utf8Offset(in: draft, utf16Offset: selection.location)
        else { return nil }
        self.draft = draft
        self.selection = selection
        self.client = client
        clientIdentity = client.identityToken
        vaultIdentity = client.vaultDirectoryIdentity
        reply = Task { try await client.captureSplit(draft, cursor: cursor) }
    }

    func matches(_ draft: String, _ selection: NSRange, _ client: BobProcessClient?) -> Bool {
        client === self.client && self.client.identityToken == clientIdentity
            && self.client.vaultDirectoryIdentity == vaultIdentity
            && selection == self.selection && draft.utf8.elementsEqual(self.draft.utf8)
    }

    /// Bob's item, when there are others to dim.
    var litRange: Range<Int>? {
        let range: CaptureRange?
        switch answer {
        case .success(let split) where split.count > 1: range = split.item.range
        case .refusal(let refusal) where refusal.count > 1: range = refusal.item?.range
        default: range = nil
        }
        return range.map { $0.start..<$0.end }
    }

    func cancel() {
        reply.cancel()
    }
}

/// What one Control-G Return is doing. Keys and edits wait until it is done.
enum CaptureOneItemPhase: Equatable {
    /// Bob is picking out the item. The whole draft is still in the editor.
    case splitting
    /// The item is alone, on its way through the ordinary submit.
    case capturing
    /// Bob is checking that an edited item still fits between the others.
    case rejoining
}

/// How the user left while Bob was writing the item. It waits for Bob's answer.
enum CaptureOneItemLeave {
    case hide
    case stash
}

enum CaptureOneItemText {
    static let updateBob = "Update bob to capture one item with ⌃G ⏎"
    static let needsCaret = "Put the caret in one capture, then press ⌃G ⏎"
    static let nothingToCapture = "There is nothing to capture yet"
    static let stillReading = "Bob is still reading this draft. Press ⌃G ⏎ again"
    static let unfinishedLead = "Finish or delete what Bob just filled in, then press ⌃G ⏎"
    static let draftChanged = "The draft changed, so nothing was captured. Press ⌃G ⏎ again"
    static let canceled = "Nothing was captured"
    static let splitFailed = "Bob couldn’t pick out this capture, so nothing was captured"
    static let bringingBack = "Bringing back the other captures…"
    static let waitForCapture = "Wait for the capture to finish"
    static let escapeFirst = "Press Esc to bring back the other captures first"
    static let becameGoto = "This is a Go To now, so it can’t be captured. Press Esc to go back"
    static let unconfirmed =
        "Bob didn’t confirm this capture. Check the vault before you try again."

    static func progress(_ split: CaptureSplit) -> String {
        "Capturing \(split.item.index) of \(split.count)…"
    }

    static func left(_ count: Int) -> String {
        "\(count) left"
    }

    static func waiting(_ count: Int) -> String {
        "\(count) more waiting"
    }

    /// The footer while Control-G waits for its key. Without a caret in a draft, Return
    /// has nothing to send.
    static func leaderHint(canSend: Bool, answer: CaptureSplitResponse? = nil) -> String {
        var send = canSend ? "⏎ capture" : nil
        var others = ["U toggle line case", "S insert snippet"]
        switch answer {
        case .success(let split) where split.count > 1:
            send = "⏎ capture \(split.item.index) of \(split.count)"
        case .refusal(let refusal):
            send =
                refusal.item.map { "⏎ can’t send \($0.index) of \(refusal.count) alone" }
                ?? refusal.message
            // A refusal is longer, and the narrow panel must still show how to cancel.
            others = ["U line case", "S snippet"]
        default:
            break
        }
        return (["⌃G", send].compactMap { $0 } + others + ["T new snippet", "esc cancel"])
            .joined(separator: " · ")
    }

    static func becameSeveral(_ count: Int) -> String {
        "This is \(count) captures now. Keep one, or press Esc to go back"
    }

    static func stashIsOff(waiting count: Int) -> String {
        "The stash is off. Press ⌃C again to lose this capture and the \(count) waiting"
    }
}

extension BobClientError {
    /// Bob never started, or refused the command line before reading the draft.
    /// Any other lost answer can hide a finished write.
    var provesNothingWasWritten: Bool {
        switch self {
        case .executableOverrideNotAbsolute, .executableNotFound, .executableNotRunnable,
            .unsupportedOption, .unsupportedCommand:
            return true
        default:
            return false
        }
    }
}

/// `draft` with `item` as a new last capture, a blank line below the others.
func captureDraft(_ draft: String, appendingItem item: String) -> String {
    guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return item }
    let newline = draft.contains("\r\n") ? "\r\n" : "\n"
    let others = draft.replacingOccurrences(
        of: "[\\r\\n]+\\z", with: "", options: .regularExpression)
    return others + newline + newline + item
}
