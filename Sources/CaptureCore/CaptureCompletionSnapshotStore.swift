import Foundation

/// Empty-query capture completion pools that the app can keep in memory.
/// Bob still owns each row; the key only says which Bob response is reusable.
public enum CaptureCompletionSnapshotKind: String, CaseIterable, Hashable, Sendable {
    case parentTask
    case taskLink
    case taskGoto
    case taskType
    case pomodoroStartName
    case pomodoroName

    public var context: String {
        switch self {
        case .parentTask: "task_parent"
        case .taskLink: "task_link"
        case .taskGoto: "task_goto"
        case .taskType: "task_type"
        case .pomodoroStartName: "pomodoro_start_name"
        case .pomodoroName: "pomodoro_name"
        }
    }
}

public struct CaptureCompletionSnapshot: Equatable, Sendable {
    public let response: CaptureCompletionResponse
    public let fetchedAt: Date
    /// Approximation of the retained object graph, derived from the JSON
    /// payload and a conservative allowance for Swift strings and arrays.
    public let estimatedResidentBytes: Int

    public init(
        response: CaptureCompletionResponse,
        fetchedAt: Date,
        estimatedResidentBytes: Int
    ) {
        self.response = response
        self.fetchedAt = fetchedAt
        self.estimatedResidentBytes = estimatedResidentBytes
    }
}

/// Bounded, process-local snapshots for completion menus and picker pools.
/// Entries are separated by Bob executable, vault, semantic context, and
/// local day. Dirty snapshots may still render while a refresh runs.
public struct CaptureCompletionSnapshotStore: Sendable {
    private struct Key: Hashable, Sendable {
        let kind: CaptureCompletionSnapshotKind
        let bobIdentity: String
        let vaultIdentity: String
        let localDay: String
    }

    private var entries: [Key: CaptureCompletionSnapshot] = [:]
    private var lastRefreshAt: Date?
    private var lastRefreshBobIdentity: String?
    private var lastRefreshVaultIdentity: String?
    private var lastRefreshLocalDay: String?
    private var dirty = true
    private var invalidationGeneration: UInt64 = 0

    public let refreshInterval: TimeInterval
    public let maximumEstimatedResidentBytes: Int

    public init(
        refreshInterval: TimeInterval = 5,
        maximumEstimatedResidentBytes: Int = 8 * 1024 * 1024
    ) {
        self.refreshInterval = refreshInterval
        self.maximumEstimatedResidentBytes = max(0, maximumEstimatedResidentBytes)
    }

    public var isEmpty: Bool { entries.isEmpty }
    public var isDirty: Bool { dirty }
    public var currentInvalidationGeneration: UInt64 { invalidationGeneration }
    public var estimatedResidentBytes: Int {
        entries.values.reduce(0) { $0 + $1.estimatedResidentBytes }
    }

    public func snapshot(
        for kind: CaptureCompletionSnapshotKind,
        bobIdentity: String,
        vaultIdentity: String,
        localDay: String
    ) -> CaptureCompletionSnapshot? {
        entries[Key(
            kind: kind,
            bobIdentity: bobIdentity,
            vaultIdentity: vaultIdentity,
            localDay: localDay
        )]
    }

    @discardableResult
    public mutating func store(
        _ response: CaptureCompletionResponse,
        for kind: CaptureCompletionSnapshotKind,
        bobIdentity: String,
        vaultIdentity: String,
        localDay: String,
        fetchedAt: Date = Date()
    ) -> Bool {
        guard response.context == kind.context,
              let encodedSize = try? JSONEncoder().encode(response).count
        else {
            return false
        }
        let estimatedSize = encodedSize.multipliedReportingOverflow(by: 3)
        guard !estimatedSize.overflow,
              estimatedSize.partialValue <= maximumEstimatedResidentBytes
        else {
            return false
        }

        let key = Key(
            kind: kind,
            bobIdentity: bobIdentity,
            vaultIdentity: vaultIdentity,
            localDay: localDay
        )
        while entries[key] == nil,
              estimatedResidentBytes + estimatedSize.partialValue > maximumEstimatedResidentBytes,
              let oldest = entries.min(by: { $0.value.fetchedAt < $1.value.fetchedAt })?.key
        {
            entries.removeValue(forKey: oldest)
        }
        if let previous = entries[key] {
            let withoutPrevious = estimatedResidentBytes - previous.estimatedResidentBytes
            guard withoutPrevious + estimatedSize.partialValue <= maximumEstimatedResidentBytes else {
                return false
            }
        }
        entries[key] = CaptureCompletionSnapshot(
            response: response,
            fetchedAt: fetchedAt,
            estimatedResidentBytes: estimatedSize.partialValue
        )
        return true
    }

    public func needsRefresh(
        bobIdentity: String,
        vaultIdentity: String,
        localDay: String,
        now: Date = Date()
    ) -> Bool {
        guard !dirty,
              lastRefreshBobIdentity == bobIdentity,
              lastRefreshVaultIdentity == vaultIdentity,
              lastRefreshLocalDay == localDay,
              let lastRefreshAt
        else {
            return true
        }
        return now.timeIntervalSince(lastRefreshAt) >= refreshInterval
    }

    public mutating func finishRefresh(
        bobIdentity: String,
        vaultIdentity: String,
        localDay: String,
        at date: Date = Date(),
        expectedInvalidationGeneration: UInt64? = nil
    ) {
        if let expected = expectedInvalidationGeneration,
           expected != invalidationGeneration
        {
            return
        }
        lastRefreshBobIdentity = bobIdentity
        lastRefreshVaultIdentity = vaultIdentity
        lastRefreshLocalDay = localDay
        lastRefreshAt = date
        dirty = false
    }

    public mutating func markDirty() {
        invalidationGeneration &+= 1
        dirty = true
    }

    public mutating func invalidate() {
        entries.removeAll(keepingCapacity: false)
        lastRefreshAt = nil
        lastRefreshBobIdentity = nil
        lastRefreshVaultIdentity = nil
        lastRefreshLocalDay = nil
        invalidationGeneration &+= 1
        dirty = true
    }

    /// Catalog-affecting files only. Hidden paths and editor metadata do not
    /// churn the in-memory candidate pools.
    public static func isRelevant(
        _ batch: VaultChangeBatch,
        vaultRoot: String
    ) -> Bool {
        if batch.flags.contains(.mustScanSubDirs)
            || batch.flags.contains(.rootChanged)
            || batch.flags.contains(.kernelDropped)
            || batch.flags.contains(.userDropped)
        {
            return true
        }
        let prefix = vaultRoot.hasSuffix("/") ? vaultRoot : vaultRoot + "/"
        let relevantExtensions: Set<String> = ["md", "base", "yaml", "yml", "json", "toml"]
        for path in batch.paths {
            let relative = path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
            let components = relative.split(separator: "/")
            guard !components.isEmpty,
                  !components.contains(where: { $0.hasPrefix(".") }),
                  let last = components.last
            else {
                continue
            }
            let ext = String(last.split(separator: ".").last ?? "").lowercased()
            if relevantExtensions.contains(ext) {
                return true
            }
        }
        return false
    }
}
