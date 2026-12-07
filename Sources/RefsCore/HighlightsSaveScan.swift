import CaptureCore
import Foundation

/// The narrow key rule used to notice a user's Highlights save without
/// taking or changing the event.
public enum HighlightsSaveKey {
    /// Returns true for a non-repeating Command-S with no other primary
    /// modifier. Caps Lock, Fn, and keypad flags are intentionally omitted.
    public static func matches(
        charactersIgnoringModifiers: String?,
        command: Bool,
        shift: Bool,
        option: Bool,
        control: Bool,
        isARepeat: Bool
    ) -> Bool {
        guard let charactersIgnoringModifiers,
            charactersIgnoringModifiers.lowercased() == "s",
            command,
            !shift,
            !option,
            !control,
            !isARepeat
        else {
            return false
        }
        return true
    }
}

/// Classifies a saved PDF against the vault's `lib/` and `xlib/` trees.
/// A nil or empty path is unknown: Accessibility did not name a document.
public enum HighlightsSaveScanScope {
    public enum Kind: Equatable, Sendable {
        case library
        case intake
        case outside
        case unknown
    }

    /// What ⌘S should do with a set of candidate paths.
    public enum Decision: Equatable, Sendable {
        case targeted(pdfs: [String])
        case fullFallback
        case skip(reason: String)
    }

    public static func classify(path: String?, vaultRoot: String) -> Kind {
        guard let path, !path.isEmpty else {
            return .unknown
        }
        let document = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            .standardizedFileURL.path
        let configuredRoot = URL(fileURLWithPath: vaultRoot).standardizedFileURL.path
        let resolvedRoot = URL(fileURLWithPath: vaultRoot).resolvingSymlinksInPath()
            .standardizedFileURL.path

        for root in Set([configuredRoot, resolvedRoot]) {
            let prefix = root.hasSuffix("/") ? root : root + "/"
            guard document.hasPrefix(prefix) else {
                continue
            }
            let relative = document.dropFirst(prefix.count)
            let components = relative.split(separator: "/")
            guard !components.contains(where: { $0.hasPrefix(".") }),
                let first = components.first
            else {
                return .outside
            }
            if first == "lib" {
                return .library
            }
            if first == "xlib" {
                return .intake
            }
            return .outside
        }
        return .outside
    }

    public static func isLibraryDocument(path: String?, vaultRoot: String) -> Bool? {
        switch classify(path: path, vaultRoot: vaultRoot) {
        case .library, .intake:
            return true
        case .outside:
            return false
        case .unknown:
            return nil
        }
    }

    /// `xlib/` wins over `lib/` so queued intake still files from the Mac.
    /// An empty list, or only unknown paths, skips (unknown_path = skip).
    public static func decision(for paths: [String], vaultRoot: String) -> Decision {
        var libraryPDFs: [String] = []
        var sawIntake = false
        var sawOutside = false
        for path in paths {
            switch classify(path: path, vaultRoot: vaultRoot) {
            case .library:
                let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
                if !libraryPDFs.contains(standardized) {
                    libraryPDFs.append(standardized)
                }
            case .intake:
                sawIntake = true
            case .outside:
                sawOutside = true
            case .unknown:
                continue
            }
        }
        if sawIntake {
            return .fullFallback
        }
        if !libraryPDFs.isEmpty {
            return .targeted(pdfs: libraryPDFs)
        }
        if sawOutside {
            return .skip(reason: "outside")
        }
        return .skip(reason: "unknown")
    }
}

/// A value-only trigger for a scan following a user's save in Highlights.
/// The caller owns its timer and supplies every event time explicitly.
public struct HighlightsSaveScanTrigger: Equatable, Sendable {
    public static let quietInterval: TimeInterval = 1.0
    public static let fallbackInterval: TimeInterval = 2.5
    public static let maximumInterval: TimeInterval = 10.0

    private let vaultRoot: String
    private var firstKeyAt: Date?
    private var latestKeyAt: Date?
    private var lastLibraryChangeAt: Date?
    private var savedPDFPaths: [String] = []

    public init(vaultRoot: String) {
        self.vaultRoot = vaultRoot
    }

    public var isArmed: Bool {
        firstKeyAt != nil
    }

    /// The next time at which a poll may fire the one scan for this cycle.
    public var nextDeadline: Date? {
        guard let firstKeyAt else {
            return nil
        }
        let cap = firstKeyAt.addingTimeInterval(Self.maximumInterval)
        let settle = lastLibraryChangeAt.map {
            $0.addingTimeInterval(Self.quietInterval)
        } ?? latestKeyAt?.addingTimeInterval(Self.fallbackInterval)
        guard let settle else {
            return cap
        }
        return min(settle, cap)
    }

    /// Arms a cycle or coalesces another save into the existing cycle.
    /// Repeated saves extend only the no-change fallback, never the cap.
    public mutating func keyPressed(at date: Date) {
        if firstKeyAt == nil {
            firstKeyAt = date
        }
        latestKeyAt = date
    }

    /// Records a visible library edit while a save cycle is armed and
    /// collects library `.pdf` paths from the batch for a targeted scan.
    public mutating func libraryChanged(_ batch: VaultChangeBatch, at date: Date) {
        guard isArmed,
            RefsWatcherRelevance.isLibraryRelevant(batch, vaultRoot: vaultRoot)
        else {
            return
        }
        lastLibraryChangeAt = date
        collectLibraryPDFs(from: batch)
    }

    /// Clears the cycle without firing it.
    public mutating func disarm() {
        firstKeyAt = nil
        latestKeyAt = nil
        lastLibraryChangeAt = nil
        savedPDFPaths = []
    }

    /// Fires once when the quiet period, fallback, or hard cap is reached.
    /// An empty `pdfPaths` means no FSEvents PDF arrived; the caller may
    /// fall back to one Accessibility read.
    public mutating func poll(at date: Date) -> HighlightsSaveScanFire? {
        guard let deadline = nextDeadline, date >= deadline else {
            return nil
        }
        let paths = savedPDFPaths
        disarm()
        return HighlightsSaveScanFire(pdfPaths: paths)
    }

    private mutating func collectLibraryPDFs(from batch: VaultChangeBatch) {
        for path in batch.paths {
            let url = URL(fileURLWithPath: path)
            guard url.pathExtension.lowercased() == "pdf" else {
                continue
            }
            switch HighlightsSaveScanScope.classify(path: path, vaultRoot: vaultRoot) {
            case .library, .intake:
                let standardized = url.standardizedFileURL.path
                if !savedPDFPaths.contains(standardized) {
                    savedPDFPaths.append(standardized)
                }
            case .outside, .unknown:
                continue
            }
        }
    }

}

/// The paths FSEvents named while a Highlights save cycle was armed.
public struct HighlightsSaveScanFire: Equatable, Sendable {
    public let pdfPaths: [String]

    public init(pdfPaths: [String]) {
        self.pdfPaths = pdfPaths
    }
}
