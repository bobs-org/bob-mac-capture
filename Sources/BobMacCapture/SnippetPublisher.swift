import CaptureCore
import Foundation
import SwiftUI

/// Publishes saved snippets in the background, one run at a time, and owns the receipt.
///
/// `CaptureSnippetPublishQueue` decides what runs next and what the receipt says.
@MainActor
final class SnippetPublisher: ObservableObject {
    @Published private(set) var queue = CaptureSnippetPublishQueue()

    /// A run ended, so what the next save would publish can have changed.
    var didFinishRun: (() -> Void)?

    // Replaced by hosted tests.
    var makeClient: () throws -> any SnipstopAuthoringClient
    var fadeNanoseconds: UInt64 = 4_000_000_000
    var announce: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }

    private var fadeTask: Task<Void, Never>?

    init(makeClient: @escaping () throws -> any SnipstopAuthoringClient) {
        self.makeClient = makeClient
    }

    var receipt: CaptureSnippetReceipt? { queue.receipt }

    func saved(_ trigger: String, isLive: Bool) {
        run(change { $0.saved(trigger, isLive: isLive) })
    }

    func pressAction() {
        run(change { $0.pressAction() })
    }

    func dismissReceipt() {
        change { $0.dismissReceipt() }
    }

    /// Success goes away on the next key. Anything that still needs the user stays.
    func noteKeystroke() {
        if receipt?.fades == true {
            dismissReceipt()
        }
    }

    private func run(_ request: SnipstopPublishRequest?) {
        guard let request else { return }
        let makeClient = makeClient
        // Holds on to the publisher until snipstop answers, which it always does.
        Task {
            let result: Result<SnipstopPublishReply, any Error>
            do {
                result = .success(
                    try await CaptureSignpost.measure(CaptureSignpost.snippetPublish) {
                        try await makeClient().publish(request)
                    })
            } catch {
                result = .failure(error)
            }
            let next = change { $0.finish(result) }
            run(next)
            if next == nil {
                didFinishRun?()
            }
        }
    }

    @discardableResult
    private func change<Reply>(_ body: (inout CaptureSnippetPublishQueue) -> Reply) -> Reply {
        let before = receipt
        let reply = body(&queue)
        if let receipt, receipt != before {
            announce(receipt.sentence)
            scheduleFade(of: receipt)
        }
        return reply
    }

    private func scheduleFade(of receipt: CaptureSnippetReceipt) {
        fadeTask?.cancel()
        guard receipt.fades else { return }
        fadeTask = Task { [weak self, fadeNanoseconds] in
            try? await Task.sleep(nanoseconds: fadeNanoseconds)
            guard !Task.isCancelled, let self, self.receipt == receipt else { return }
            dismissReceipt()
        }
    }
}
