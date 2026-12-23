import Foundation

/// Trigger matching rule for one Snipstop export spelling.
public enum SnipstopMatchMode: String, Codable, Sendable, Equatable {
    case word
    case suffix
}

/// Direct-`Tab` activation policy from the `capture` settings block.
public enum SnipstopCaptureTabMode: String, Codable, Sendable, Equatable {
    case all
    case allowlist
    case off
}

/// Export selector used to load either Capture's prose catalog or the
/// SASE-scoped catalog for opaque recipe payloads.
public enum SnipstopExportScope: Sendable, Equatable {
    case capture
    case sase

    var profile: String {
        switch self {
        case .capture: "capture"
        case .sase: "sase"
        }
    }

    var arguments: [String] {
        switch self {
        case .capture:
            ["export", "--profile", "capture", "--format", "json", "--offsets", "utf16"]
        case .sase:
            ["export", "--scope", "sase", "--format", "json", "--offsets", "utf16"]
        }
    }
}

/// One planned tabstop selection in expanded text (UTF-16 offsets).
public struct SnipstopPlannedStop: Codable, Sendable, Equatable {
    public let index: Int
    public let location: Int
    public let length: Int

    public init(index: Int, location: Int, length: Int) {
        self.index = index
        self.location = location
        self.length = length
    }
}

/// One trigger spelling in the versioned Capture JSON export document.
public struct SnipstopExportEntry: Codable, Sendable, Equatable {
    public let trigger: String
    public let canonical: String
    public let match: SnipstopMatchMode
    public let text: String
    public let stopsUTF16: [SnipstopPlannedStop]
    public let exitUTF16: Int
    public let directTab: Bool
    public let description: String?

    public init(
        trigger: String,
        canonical: String,
        match: SnipstopMatchMode,
        text: String,
        stopsUTF16: [SnipstopPlannedStop],
        exitUTF16: Int,
        directTab: Bool,
        description: String? = nil
    ) {
        self.trigger = trigger
        self.canonical = canonical
        self.match = match
        self.text = text
        self.stopsUTF16 = stopsUTF16
        self.exitUTF16 = exitUTF16
        self.directTab = directTab
        self.description = description
    }

    private enum CodingKeys: String, CodingKey {
        case trigger
        case canonical
        case match
        case text
        case stopsUTF16 = "stops_utf16"
        case exitUTF16 = "exit_utf16"
        case directTab = "direct_tab"
        case description
    }
}

/// Versioned (`schema_version: 1`) JSON export document for Bob Mac Capture.
public struct SnipstopExportDocument: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let profile: String
    public let revision: String
    public let tabMode: SnipstopCaptureTabMode
    public let entries: [SnipstopExportEntry]
    /// The version of the replies this snipstop gives when it saves a snippet. A snipstop
    /// that cannot save one for the app leaves it out.
    public let authoring: Int?

    public init(
        schemaVersion: Int,
        profile: String,
        revision: String,
        tabMode: SnipstopCaptureTabMode,
        entries: [SnipstopExportEntry],
        authoring: Int? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.profile = profile
        self.revision = revision
        self.tabMode = tabMode
        self.entries = entries
        self.authoring = authoring
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case authoring
        case profile
        case revision
        case tabMode = "tab_mode"
        case entries
    }

    /// Validates the wire document and returns an immutable indexed snapshot.
    public func validatedSnapshot(
        source: SnipstopSnapshotSource = .snipstop,
        expectedProfile: String = "capture"
    ) throws -> SnipstopCatalogSnapshot {
        try SnipstopCatalogValidator.validate(
            document: self, source: source, expectedProfile: expectedProfile)
    }
}

/// Where a catalog snapshot came from.
public enum SnipstopSnapshotSource: Sendable, Equatable {
    case snipstop
    case fallback
}

/// Typed validation failure for a Snipstop export document.
public enum SnipstopCatalogError: Error, Equatable, CustomStringConvertible {
    case invalidSchemaVersion(actual: Int)
    case invalidProfile(expected: String, actual: String)
    case emptyTrigger
    case duplicateTrigger(String)
    case negativeStopRange(trigger: String, index: Int, location: Int, length: Int)
    case stopOutOfBounds(trigger: String, location: Int, length: Int, textUTF16Length: Int)
    case exitOutOfBounds(trigger: String, exit: Int, textUTF16Length: Int)
    case surrogateSplit(trigger: String, offset: Int)
    case invalidStopOrdering(trigger: String, reason: String)

    public var description: String {
        switch self {
        case .invalidSchemaVersion(let actual):
            return "Unsupported snipstop export schema: expected 1, got \(actual)"
        case .invalidProfile(let expected, let actual):
            return "Unsupported snipstop export profile: expected \(expected), got \(actual)"
        case .emptyTrigger:
            return "Snipstop export contains an empty trigger"
        case .duplicateTrigger(let trigger):
            return "Snipstop export contains a duplicate trigger: \(trigger)"
        case .negativeStopRange(let trigger, let index, let location, let length):
            return "Snipstop entry \(trigger) has a negative stop range: "
                + "index \(index) location \(location) length \(length)"
        case .stopOutOfBounds(let trigger, let location, let length, let count):
            return "Snipstop entry \(trigger) has an out-of-bounds stop: "
                + "location \(location) length \(length) utf16 count \(count)"
        case .exitOutOfBounds(let trigger, let exit, let count):
            return "Snipstop entry \(trigger) has an out-of-bounds exit: "
                + "\(exit) utf16 count \(count)"
        case .surrogateSplit(let trigger, let offset):
            return "Snipstop entry \(trigger) splits a UTF-16 surrogate pair at \(offset)"
        case .invalidStopOrdering(let trigger, let reason):
            return "Snipstop entry \(trigger) has malformed stop ordering: \(reason)"
        }
    }
}

/// Immutable indexed catalog snapshot used for warm, zero-I/O lookups.
public struct SnipstopCatalogSnapshot: Sendable, Equatable {
    public let entries: [SnipstopExportEntry]
    public let tabMode: SnipstopCaptureTabMode
    public let revision: String
    public let source: SnipstopSnapshotSource
    public let wordEntriesByTrigger: [String: SnipstopExportEntry]
    public let suffixEntries: [SnipstopExportEntry]
    public let maxTriggerUTF16Length: Int
    /// `SnipstopExportDocument.authoring` of the export this came from.
    public let authoring: Int?

    public init(
        entries: [SnipstopExportEntry],
        tabMode: SnipstopCaptureTabMode,
        revision: String,
        source: SnipstopSnapshotSource,
        authoring: Int? = nil
    ) {
        self.authoring = authoring
        self.entries = entries
        self.tabMode = tabMode
        self.revision = revision
        self.source = source
        var wordEntries: [String: SnipstopExportEntry] = [:]
        var suffix: [SnipstopExportEntry] = []
        var maxLength = 0
        for entry in entries {
            maxLength = max(maxLength, entry.trigger.utf16.count)
            switch entry.match {
            case .word:
                wordEntries[entry.trigger] = entry
            case .suffix:
                suffix.append(entry)
            }
        }
        suffix.sort {
            if $0.trigger.utf16.count != $1.trigger.utf16.count {
                return $0.trigger.utf16.count > $1.trigger.utf16.count
            }
            return $0.trigger < $1.trigger
        }
        self.wordEntriesByTrigger = wordEntries
        self.suffixEntries = suffix
        self.maxTriggerUTF16Length = maxLength
    }

    /// Built-in zero-install `--` to `—` fallback snapshot.
    public static var fallback: SnipstopCatalogSnapshot {
        let entry = SnipstopExportEntry(
            trigger: "--",
            canonical: "--",
            match: .suffix,
            text: "—",
            stopsUTF16: [],
            exitUTF16: 1,
            directTab: true,
            description: nil
        )
        return SnipstopCatalogSnapshot(
            entries: [entry],
            tabMode: .all,
            revision: "fallback",
            source: .fallback
        )
    }

    /// Empty fail-closed snapshot used before the SASE-scoped export is
    /// available. It deliberately has no direct-Tab entries.
    public static var emptySaseScope: SnipstopCatalogSnapshot {
        SnipstopCatalogSnapshot(
            entries: [], tabMode: .off, revision: "unavailable", source: .fallback)
    }
}

enum SnipstopCatalogValidator {
    static func validate(
        document: SnipstopExportDocument,
        source: SnipstopSnapshotSource,
        expectedProfile: String = "capture"
    ) throws -> SnipstopCatalogSnapshot {
        guard document.schemaVersion == 1 else {
            throw SnipstopCatalogError.invalidSchemaVersion(
                actual: document.schemaVersion)
        }
        guard document.profile == expectedProfile else {
            throw SnipstopCatalogError.invalidProfile(
                expected: expectedProfile, actual: document.profile)
        }
        var seen: Set<String> = []
        for entry in document.entries {
            guard !entry.trigger.isEmpty else {
                throw SnipstopCatalogError.emptyTrigger
            }
            guard seen.insert(entry.trigger).inserted else {
                throw SnipstopCatalogError.duplicateTrigger(entry.trigger)
            }
            try validateEntry(entry)
        }
        return SnipstopCatalogSnapshot(
            entries: document.entries,
            tabMode: document.tabMode,
            revision: document.revision,
            source: source,
            authoring: document.authoring
        )
    }

    private static func validateEntry(_ entry: SnipstopExportEntry) throws {
        let units = Array(entry.text.utf16)
        let count = units.count
        guard entry.exitUTF16 >= 0, entry.exitUTF16 <= count else {
            throw SnipstopCatalogError.exitOutOfBounds(
                trigger: entry.trigger,
                exit: entry.exitUTF16,
                textUTF16Length: count
            )
        }
        if splitsSurrogatePair(units, at: entry.exitUTF16) {
            throw SnipstopCatalogError.surrogateSplit(
                trigger: entry.trigger, offset: entry.exitUTF16)
        }
        for stop in entry.stopsUTF16 {
            guard stop.index >= 0, stop.location >= 0, stop.length >= 0 else {
                throw SnipstopCatalogError.negativeStopRange(
                    trigger: entry.trigger,
                    index: stop.index,
                    location: stop.location,
                    length: stop.length
                )
            }
            guard stop.location + stop.length <= count else {
                throw SnipstopCatalogError.stopOutOfBounds(
                    trigger: entry.trigger,
                    location: stop.location,
                    length: stop.length,
                    textUTF16Length: count
                )
            }
            if splitsSurrogatePair(units, at: stop.location) {
                throw SnipstopCatalogError.surrogateSplit(
                    trigger: entry.trigger, offset: stop.location)
            }
            if splitsSurrogatePair(units, at: stop.location + stop.length) {
                throw SnipstopCatalogError.surrogateSplit(
                    trigger: entry.trigger, offset: stop.location + stop.length)
            }
        }
        try validateStopOrdering(entry)
    }

    private static func validateStopOrdering(_ entry: SnipstopExportEntry) throws {
        let indices = entry.stopsUTF16.map(\.index)
        let zeroCount = indices.filter { $0 == 0 }.count
        guard zeroCount <= 1 else {
            throw SnipstopCatalogError.invalidStopOrdering(
                trigger: entry.trigger,
                reason: "index 0 appears \(zeroCount) times"
            )
        }
        if zeroCount == 1, indices.last != 0 {
            throw SnipstopCatalogError.invalidStopOrdering(
                trigger: entry.trigger,
                reason: "index 0 must appear at most once and only last"
            )
        }
        let positive = indices.filter { $0 > 0 }
        for pair in zip(positive, positive.dropFirst()) where pair.0 >= pair.1 {
            throw SnipstopCatalogError.invalidStopOrdering(
                trigger: entry.trigger,
                reason: "positive indices must strictly ascend"
            )
        }
    }

    private static func splitsSurrogatePair(
        _ units: [UInt16], at offset: Int
    ) -> Bool {
        guard offset > 0, offset < units.count else {
            return false
        }
        let before = units[offset - 1]
        let after = units[offset]
        return (0xD800...0xDBFF).contains(before) && (0xDC00...0xDFFF).contains(after)
    }
}
