import Foundation

/// Writes Bob-rendered capture strings as separate clipboard history entries.
/// Writes run newest-first so history is left in draft order and the first
/// draft item remains on the live clipboard.
@MainActor
public final class CaptureCopyTextSequence {
    public static let historyEntryIntervalNanoseconds: UInt64 = 1_000_000_000

    private var sequenceID: UInt64 = 0
    private var task: Task<Void, Never>?

    public init() {}

    public func cancel() {
        sequenceID &+= 1
        task?.cancel()
        task = nil
    }

    public func copy(
        _ texts: [String],
        changeCount: @escaping () -> Int,
        write: @escaping (String) -> Bool,
        sleep: @escaping (UInt64) async throws -> Void = {
            try await Task.sleep(nanoseconds: $0)
        }
    ) {
        cancel()
        guard let first = texts.last, write(first) else {
            return
        }
        let remaining = texts.dropLast().reversed()
        guard !remaining.isEmpty else {
            return
        }

        let sequenceID = self.sequenceID
        var expectedChangeCount = changeCount()
        task = Task { @MainActor [weak self] in
            for text in remaining {
                do {
                    try await sleep(Self.historyEntryIntervalNanoseconds)
                } catch {
                    return
                }
                guard !Task.isCancelled,
                    let self,
                    self.sequenceID == sequenceID,
                    changeCount() == expectedChangeCount
                else {
                    return
                }
                guard write(text) else {
                    self.task = nil
                    return
                }
                expectedChangeCount = changeCount()
            }
            self?.task = nil
        }
    }
}
