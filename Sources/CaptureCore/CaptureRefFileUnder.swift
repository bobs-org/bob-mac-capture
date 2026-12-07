import Foundation

/// Pure File-under picker logic for a bare-URL reference draft (`mode == "ref"`).
///
/// Bob remains the only implementation of capture grammar, preview, and vault
/// mutation: the panel opens this picker only when `bob capture-parse` reports
/// `ref_parent.source == "default"` for a single-item draft whose dry-run
/// library verdict will queue the link, inserts the chosen canonical route as
/// ` @<route>` through the existing draft/analysis pattern, and renders the
/// destination Bob's dry run reports. Nothing here parses grammar, computes a
/// preview, or writes the vault.
public enum CaptureRefFileUnder {
    /// Only routes that are valid parents for queued references. Notebook,
    /// record, and unknown future target kinds stay out of File-under.
    public static func eligibleTargets(_ targets: [CaptureTarget]) -> [CaptureTarget] {
        targets.filter { ["inbox", "area", "project"].contains($0.kind) }
    }

    /// The picker's header, rendered above the route rows.
    public static let headerTitle = "File under"

    /// Library verdicts whose dry run queues a new ref job (and therefore
    /// need a parent choice). Library hits never open the picker.
    public static let queueableVerdicts: Set<String> = ["not_found", "legacy", "unknown"]

    /// Whether the File-under list opens on its own for this analysis.
    ///
    /// - `parseMode`: `capture-parse` top-level `mode` (`"ref"` for a bare URL).
    /// - `refParentSource`: `capture-parse` `ref_parent.source`
    ///   (`"explicit"`|`"global"`|`"default"`, nil for older Bob).
    /// - `itemCount`: number of capture items Bob reports (1 for a single
    ///   bare URL; batches never auto-open, including blank-line-free
    ///   multi-URL pastes, which Bob splits one item per line).
    /// - `verdict`: the dry-run `ref.library.verdict` (nil while the dry run
    ///   is still in flight, which never auto-opens).
    /// - `urlChangedSinceDismissal`: false after Esc dismissed the list for
    ///   this exact URL (the list does not reopen until the URL changes).
    public static func shouldAutoOpen(
        parseMode: String,
        refParentSource: String?,
        itemCount: Int,
        verdict: String?,
        urlChangedSinceDismissal: Bool
    ) -> Bool {
        guard parseMode == "ref" else {
            return false
        }
        guard refParentSource == "default" else {
            return false
        }
        guard itemCount == 1 else {
            return false
        }
        guard let verdict, queueableVerdicts.contains(verdict) else {
            return false
        }
        return urlChangedSinceDismissal
    }

    /// Whether one query string matches a target, aliases included.
    /// Case-insensitive; `-` and `_` stay distinct characters.
    public static func matches(target: CaptureTarget, query: String) -> Bool {
        let folded = query.lowercased()
        guard !folded.isEmpty else {
            return true
        }
        if target.route.lowercased().contains(folded) {
            return true
        }
        if target.label.lowercased().contains(folded) {
            return true
        }
        if target.name.lowercased().contains(folded) {
            return true
        }
        return target.projectNameAliases.contains { $0.lowercased().contains(folded) }
    }

    /// Display name for a File-under row: `"bob · aka bob-cli"` when the
    /// note claims aliases, else the plain route.
    public static func displayName(for target: CaptureTarget) -> String {
        let aliases = target.projectNameAliases.filter { !$0.isEmpty }
        guard !aliases.isEmpty else {
            return target.route
        }
        return "\(target.route) · aka \(aliases.joined(separator: ", "))"
    }

    /// The draft splice accepting a row performs: ` @<route>` appended at
    /// the end of the draft (the canonical route, never the alias).
    public static func insertionText(route: String) -> String {
        " @\(route)"
    }

    /// Order the cached inbox, area, and project targets for the picker:
    /// the last-used parent first, then `mac_inbox`, then the cache order.
    /// Missing entries are skipped, never duplicated.
    public static func orderedTargets(
        _ targets: [CaptureTarget],
        lastUsedParent: String?
    ) -> [CaptureTarget] {
        let eligible = eligibleTargets(targets)
        var ordered: [CaptureTarget] = []
        var seen = Set<String>()
        func append(_ route: String) {
            guard !route.isEmpty, seen.insert(route).inserted,
                  let target = eligible.first(where: { $0.route == route })
            else {
                return
            }
            ordered.append(target)
        }
        if let lastUsedParent, !lastUsedParent.isEmpty {
            append(lastUsedParent)
        }
        append("mac_inbox")
        for target in eligible where seen.insert(target.route).inserted {
            ordered.append(target)
        }
        return ordered
    }

    /// Order the cached inbox, area, and project targets for Bob Refs'
    /// Change Parent picker, relative to the reference's current parent:
    ///
    /// 1. direct child projects of the current parent (`target.parent`),
    /// 2. siblings that share the current parent's own non-nil `parent`,
    /// 3. the reparent last-used route,
    /// 4. every remaining target in cache order.
    ///
    /// Routes are deduplicated (first occurrence wins). Two absent parents
    /// never make targets siblings. The current parent itself stays in the
    /// list so Bob can report a repair or no-op for it. Comparison folds
    /// case only; this is ordering, never residence resolution, which Bob
    /// owns. Capture's File-under order (`orderedTargets`) is unchanged.
    public static func reparentOrderedTargets(
        _ targets: [CaptureTarget],
        currentParent: String?,
        lastUsedRoute: String?
    ) -> [CaptureTarget] {
        let eligible = eligibleTargets(targets)
        let current = reparentRouteKey(currentParent)
        var ordered: [CaptureTarget] = []
        ordered.reserveCapacity(eligible.count)
        var seen = Set<String>()
        func append(_ target: CaptureTarget) {
            guard !target.route.isEmpty, seen.insert(target.route).inserted else {
                return
            }
            ordered.append(target)
        }
        if let current {
            for target in eligible
            where target.kind == "project" && reparentRouteKey(target.parent) == current
                && target.route.lowercased() != current
            {
                append(target)
            }
            let grandparent = eligible.first { $0.route.lowercased() == current }
                .flatMap { reparentRouteKey($0.parent) }
            if let grandparent {
                for target in eligible
                where reparentRouteKey(target.parent) == grandparent
                    && target.route.lowercased() != current
                {
                    append(target)
                }
            }
        }
        if let lastUsed = reparentRouteKey(lastUsedRoute),
            let target = eligible.first(where: { $0.route.lowercased() == lastUsed })
        {
            append(target)
        }
        for target in eligible {
            append(target)
        }
        return ordered
    }

    /// Rank Change Parent rows for a typed query: the reparent order from
    /// `reparentOrderedTargets`, then the same canonical-prefix,
    /// alias-prefix, and substring buckets as File under. Equally matching
    /// rows keep their hierarchy order.
    public static func reparentRankedTargets(
        _ targets: [CaptureTarget],
        query: String,
        currentParent: String?,
        lastUsedRoute: String?
    ) -> [CaptureTarget] {
        rankedSuppliedTargets(
            reparentOrderedTargets(
                targets, currentParent: currentParent, lastUsedRoute: lastUsedRoute),
            query: query
        )
    }

    /// A lowercased, trimmed route key, or nil for an absent or blank value.
    static func reparentRouteKey(_ route: String?) -> String? {
        guard let route else {
            return nil
        }
        let trimmed = route.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Rank the supplied targets for a typed query, preserving the input
    /// order inside each bucket: canonical prefix matches (route, label,
    /// or name) first, then alias-prefix matches, then every other
    /// substring match (aliases included). An empty query keeps the input
    /// order. Typed `@` route completion ranks Bob's targets directly
    /// with this helper so record rows survive; File under ranks only
    /// its restricted parents through `rankedTargets`.
    public static func rankedSuppliedTargets(
        _ targets: [CaptureTarget],
        query: String
    ) -> [CaptureTarget] {
        let folded = query.lowercased()
        guard !folded.isEmpty else {
            return targets
        }
        // One linear pass: each matching target lands in exactly one bucket
        // (equal targets share predicates), so this matches the old
        // filter-and-`contains` buckets without their quadratic cost.
        var prefix: [CaptureTarget] = []
        var alias: [CaptureTarget] = []
        var rest: [CaptureTarget] = []
        for target in targets where matches(target: target, query: query) {
            if target.route.lowercased().hasPrefix(folded)
                || target.label.lowercased().hasPrefix(folded)
                || target.name.lowercased().hasPrefix(folded)
            {
                prefix.append(target)
            } else if target.projectNameAliases.contains(where: {
                $0.lowercased().hasPrefix(folded)
            }) {
                alias.append(target)
            } else {
                rest.append(target)
            }
        }
        return prefix + alias + rest
    }

    /// Rank filtered targets for a typed query, preserving the input
    /// order inside each bucket: canonical prefix matches (route, label,
    /// or name) first, then alias-prefix matches, then every other
    /// substring match (aliases included). An empty query keeps the input
    /// order. Callers that reorder (File under's last-used-first list)
    /// sort with `orderedTargets` before calling. Only inbox, area, and
    /// project targets are ranked; notebooks, records, and unknown kinds
    /// stay out of File under.
    public static func rankedTargets(
        _ targets: [CaptureTarget],
        query: String
    ) -> [CaptureTarget] {
        rankedSuppliedTargets(eligibleTargets(targets), query: query)
    }

    /// Whether a typed query names an alias of exactly one target (used to
    /// hint the canonical route before accept).
    public static func aliasOwner(
        _ targets: [CaptureTarget],
        query: String
    ) -> CaptureTarget? {
        let folded = query.lowercased()
        guard !folded.isEmpty else {
            return nil
        }
        let owners = eligibleTargets(targets).filter { target in
            target.projectNameAliases.contains { $0.lowercased() == folded }
        }
        return owners.count == 1 ? owners[0] : nil
    }
}
