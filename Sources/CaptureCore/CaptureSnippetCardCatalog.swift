import Foundation

/// A stored snippet that already answers to the trigger being typed.
public struct CaptureSnippetCollision: Sendable, Equatable {
    public enum Via: Sendable, Equatable {
        /// Stored under the same trigger.
        case trigger
        /// The trigger is the capital form of `canonical`.
        case alias
        /// The trigger's own capital form is already stored.
        case capital
    }

    /// The stored spelling.
    public let trigger: String
    /// The entry to edit.
    public let canonical: String
    public let via: Via
    /// What `trigger` inserts today.
    public let text: String
}

/// The warm catalogs a New snippet card looks triggers up in as they are typed, without
/// starting a process.
///
/// The SASE export lists every trigger and capital form of both scopes, but not which
/// scope an entry is in. The capture export settles that for most global entries. When it
/// cannot, an entry counts as taken until snipstop's own check says otherwise.
public struct CaptureSnippetCardCatalog: Sendable {
    public enum Support: Sendable, Equatable {
        /// The first export has not finished.
        case loading
        case supported
        /// snipstop is missing, or too old to save a snippet safely.
        case unsupported
    }

    /// What a typed trigger meets.
    enum Match: Equatable {
        case none
        case taken(CaptureSnippetCollision)
        /// The same trigger exists, but only in the other scope.
        case otherScope(String)
    }

    /// The authoring replies this app can read.
    static let authoringVersion = 1

    public let support: Support
    let revision: String
    private let capture: SnipstopCatalogSnapshot
    private let all: SnipstopCatalogSnapshot
    private let isComplete: Bool
    private let makesCapitalForms: Bool

    public init(
        capture: SnipstopCatalogSnapshot, sase: SnipstopCatalogSnapshot, isLoading: Bool = false
    ) {
        self.capture = capture
        isComplete = sase.source == .snipstop
        all = isComplete ? sase : capture
        revision = capture.revision + " " + sase.revision
        // The export does not carry the setting, but it lists the forms it generates.
        makesCapitalForms = all.entries.contains { $0.trigger != $0.canonical }
        if capture.authoring == Self.authoringVersion {
            support = .supported
        } else {
            support = isLoading && capture.source == .fallback ? .loading : .unsupported
        }
    }

    public static func isLegalTrigger(_ trigger: String) -> Bool {
        !trigger.isEmpty
            && trigger.unicodeScalars.allSatisfy { scalar in
                scalar == "_"
                    || (scalar.isASCII && scalar.properties.isAlphabetic)
                    || ("0"..."9").contains(scalar)
            }
    }

    /// The capital form snipstop will add for a new `trigger`, if it adds one.
    func capitalForm(of trigger: String) -> String? {
        guard makesCapitalForms, let first = trigger.first, ("a"..."z").contains(first) else {
            return nil
        }
        return first.uppercased() + trigger.dropFirst()
    }

    func match(trigger: String, scope: SnipstopSaveScope) -> Match {
        if let entry = all.wordEntriesByTrigger[trigger] {
            let isAlias = entry.canonical != trigger
            if isTaken(entry.canonical, in: scope) {
                return .taken(
                    CaptureSnippetCollision(
                        trigger: trigger, canonical: entry.canonical,
                        via: isAlias ? .alias : .trigger, text: entry.text))
            }
            if !isAlias {
                return .otherScope(scope == .global ? "sase" : "global")
            }
        }
        if let capital = capitalForm(of: trigger),
            let entry = all.wordEntriesByTrigger[capital], entry.canonical == capital,
            isTaken(capital, in: scope)
        {
            return .taken(
                CaptureSnippetCollision(
                    trigger: capital, canonical: capital, via: .capital, text: entry.text))
        }
        return .none
    }

    func lists(_ trigger: String) -> Bool {
        all.wordEntriesByTrigger[trigger] != nil
    }

    /// Whether `scope` holds this entry, or might.
    private func isTaken(_ canonical: String, in scope: SnipstopSaveScope) -> Bool {
        guard let home = home(of: canonical) else { return true }
        return home == scope
    }

    private func home(of canonical: String) -> SnipstopSaveScope? {
        guard isComplete else { return .global }
        guard capture.revision == all.revision,
            let entry = all.wordEntriesByTrigger[canonical]
        else { return nil }
        if let captured = capture.wordEntriesByTrigger[canonical] {
            // Different text means that one scope overrides another.
            return captured.text == entry.text ? .global : nil
        }
        // The capture export leaves out global entries like these, so they could be either.
        let isOmitted = entry.text.contains(where: \.isNewline) || entry.text.contains("#{")
        return isOmitted ? nil : .sase
    }
}
