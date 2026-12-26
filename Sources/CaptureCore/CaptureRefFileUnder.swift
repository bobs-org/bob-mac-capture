import Foundation

/// Pure File-under parent-picker logic for a queued-reference draft.
///
/// Bob remains the only implementation of capture grammar, preview, and vault
/// mutation: the panel opens this picker on Return when the latest finished
/// analysis for this exact draft is either a `ref_parent_required` refusal
/// or an older Bob's single-item queued-default dry run. Accepting inserts
/// ` @<route>` at Bob's `insert_at` (or the end of the draft on older Bob).
/// Nothing here parses grammar, computes a preview, or writes the vault.
public enum CaptureRefFileUnder {
    /// Routes that are valid parents for queued references in Bob Refs'
    /// Change Parent picker. Notebook, record, and unknown future target
    /// kinds stay out. File under uses `parentPickerEligibleTargets`.
    public static func eligibleTargets(_ targets: [CaptureTarget]) -> [CaptureTarget] {
        targets.filter { ["inbox", "area", "project"].contains($0.kind) }
    }

    /// File-under parent-picker rows: area or project, hiding inboxes.
    /// `isInbox == true` drops the row. Older Bob that omits `is_inbox`
    /// drops only `kind == "inbox"` (area-typed inboxes may still appear).
    public static func parentPickerEligibleTargets(_ targets: [CaptureTarget]) -> [CaptureTarget] {
        targets.filter { target in
            guard target.kind == "area" || target.kind == "project" else {
                return false
            }
            return target.isInbox != true
        }
    }

    /// The picker's header, rendered above the route rows.
    public static let headerTitle = "File under"

    /// Status while a queued URL still needs a named parent.
    public static let needsHomeStatus = "needs a home — ↩ to choose"

    /// Capture failure code that opens the parent picker.
    public static let refusalCode = "ref_parent_required"

    /// Library verdicts whose dry run queues a new ref job (and therefore
    /// need a parent choice). Library hits never open the picker.
    public static let queueableVerdicts: Set<String> = ["not_found", "legacy", "unknown"]

    /// Trigger (a): a new Bob's dry-run or submit refusal.
    public static func shouldOfferRefusal(code: String?) -> Bool {
        code == refusalCode
    }

    /// Trigger (b): an older Bob's successful single-item dry run that
    /// would queue a new ref under the default parent.
    public static func shouldOfferQueuedDefault(
        kind: String,
        placement: String,
        refParentSource: String?,
        itemCount: Int,
        verdict: String?
    ) -> Bool {
        guard kind.lowercased() == "ref" else {
            return false
        }
        guard placement == "queued" else {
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
        return true
    }

    /// Whether a remembered or accepted parent is an inbox and must be
    /// skipped. `isInbox == true`, `kind == "inbox"`, or the route equals
    /// the `kind == "inbox"` target's route.
    public static func isInboxParent(
        _ target: CaptureTarget,
        among targets: [CaptureTarget]
    ) -> Bool {
        if target.isInbox == true {
            return true
        }
        if target.kind == "inbox" {
            return true
        }
        if let inboxRoute = targets.first(where: { $0.kind == "inbox" })?.route,
            target.route == inboxRoute
        {
            return true
        }
        return false
    }

    public static func isInboxParent(route: String, among targets: [CaptureTarget]) -> Bool {
        guard let target = targets.first(where: { $0.route == route }) else {
            if let inboxRoute = targets.first(where: { $0.kind == "inbox" })?.route {
                return route == inboxRoute
            }
            return false
        }
        return isInboxParent(target, among: targets)
    }

    /// Last-used parent when it is still a non-inbox eligible row; nil
    /// when missing, stale, or an inbox.
    public static func rememberedParent(
        lastUsed: String?,
        targets: [CaptureTarget]
    ) -> String? {
        guard let lastUsed, !lastUsed.isEmpty else {
            return nil
        }
        guard let target = targets.first(where: { $0.route == lastUsed }) else {
            return nil
        }
        guard !isInboxParent(target, among: targets) else {
            return nil
        }
        guard parentPickerEligibleTargets([target]).isEmpty == false else {
            return nil
        }
        return lastUsed
    }

    /// Splice `insertion` at a UTF-8 byte offset. Nil when the offset is
    /// not a character boundary.
    public static func splice(
        insertion: String,
        atUTF8Offset offset: Int,
        into draft: String
    ) -> String? {
        guard let range = stringRange(in: draft, start: offset, end: offset) else {
            return nil
        }
        return draft.replacingCharacters(in: range, with: insertion)
    }

    /// Splice the same insertion at several UTF-8 offsets, highest first
    /// so earlier offsets stay valid.
    public static func spliceDescending(
        insertion: String,
        atUTF8Offsets offsets: [Int],
        into draft: String
    ) -> String? {
        var result = draft
        for offset in offsets.sorted(by: >) {
            guard let next = splice(insertion: insertion, atUTF8Offset: offset, into: result)
            else {
                return nil
            }
            result = next
        }
        return result
    }

    public static func pickerItems(
        from payload: CaptureRefParentRequired
    ) -> [CaptureRefParentPickerItem] {
        payload.items.map { item in
            CaptureRefParentPickerItem(
                item: item.item,
                url: item.url,
                display: item.display.isEmpty ? item.url : item.display,
                verdict: item.verdict,
                line: item.line,
                insertAt: item.insertAt,
                spliceAtEnd: false
            )
        }
    }

    public static func queuedDefaultPickerItem(
        from capture: CaptureCommandSuccess
    ) -> CaptureRefParentPickerItem? {
        guard shouldOfferQueuedDefault(
            kind: capture.kind,
            placement: capture.placement,
            refParentSource: capture.ref?.parent?.source,
            itemCount: 1,
            verdict: capture.ref?.library.verdict
        ) else {
            return nil
        }
        let ref = capture.ref
        return CaptureRefParentPickerItem(
            item: 1,
            url: ref?.url ?? capture.text,
            display: ref?.display.isEmpty == false ? ref!.display : (ref?.url ?? capture.text),
            verdict: ref?.library.verdict ?? "",
            line: 1,
            insertAt: nil,
            spliceAtEnd: true
        )
    }

    /// Trigger (b) for a finished dry run: a single queued-default capture.
    public static func pickerOffer(
        fromSuccess captures: [CaptureCommandSuccess]
    ) -> CaptureRefParentPickerItem? {
        guard captures.count == 1, let capture = captures.first else {
            return nil
        }
        return queuedDefaultPickerItem(from: capture)
    }

    /// Trigger (a): a `ref_parent_required` failure with at least one item.
    public static func pickerOffer(
        fromFailure failure: CaptureCommandFailure
    ) -> (items: [CaptureRefParentPickerItem], message: String)? {
        guard shouldOfferRefusal(code: failure.code) else {
            return nil
        }
        let items = pickerItems(from: failure.refParentRequired ?? CaptureRefParentRequired())
        guard !items.isEmpty else {
            return nil
        }
        return (items, failure.error)
    }

    /// Trigger (a) for the draft on screen. `sent` is the text Bob was asked
    /// about. Its `insert_at` offsets count Bob's own bytes, so when Bob read
    /// other bytes than `draft` holds (Swift calls composed and decomposed
    /// accents equal, and macOS decomposes process arguments), no row can be
    /// picked and the card shows Bob's message on adding a route by hand.
    public static func pickerOffer(
        fromFailure failure: CaptureCommandFailure,
        sent: String,
        draft: String
    ) -> (items: [CaptureRefParentPickerItem], message: String)? {
        guard let offer = pickerOffer(fromFailure: failure) else {
            return nil
        }
        guard sent.utf8.elementsEqual(draft.utf8), BobProcessClient.argumentKeepsItsBytes(sent)
        else {
            return (offer.items.map(\.withoutInsertOffset), offer.message)
        }
        return offer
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

    /// Order parent-picker rows: last-used non-inbox parent first, then
    /// cache order. Inbox rows never appear. Missing entries are skipped,
    /// never duplicated.
    public static func orderedTargets(
        _ targets: [CaptureTarget],
        lastUsedParent: String?
    ) -> [CaptureTarget] {
        let eligible = parentPickerEligibleTargets(targets)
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
        if let remembered = rememberedParent(lastUsed: lastUsedParent, targets: targets) {
            append(remembered)
        }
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
    /// sort with `orderedTargets` before calling. Only area and project
    /// non-inbox targets are ranked; notebooks, records, inboxes, and
    /// unknown kinds stay out of File under.
    public static func rankedTargets(
        _ targets: [CaptureTarget],
        query: String
    ) -> [CaptureTarget] {
        rankedSuppliedTargets(parentPickerEligibleTargets(targets), query: query)
    }

    /// Whether a cached `capture-targets` row is an inbox for reference
    /// empty-query filtering. `isInbox == true` drops the row; an older
    /// Bob that omits `is_inbox` drops only `kind == "inbox"`.
    public static func isReferenceHiddenInbox(_ target: CaptureTarget) -> Bool {
        if target.isInbox == true {
            return true
        }
        if target.isInbox == nil && target.kind == "inbox" {
            return true
        }
        return false
    }

    /// Cached route-completion pool for a reference item with an empty
    /// `@` query: inbox rows omitted, every other kind kept in cache
    /// order. Typed queries keep inboxes so `@mac` still finds the hatch.
    public static func referenceEmptyQueryTargets(
        _ targets: [CaptureTarget]
    ) -> [CaptureTarget] {
        targets.filter { !isReferenceHiddenInbox($0) }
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
        let owners = parentPickerEligibleTargets(targets).filter { target in
            target.projectNameAliases.contains { $0.lowercased() == folded }
        }
        return owners.count == 1 ? owners[0] : nil
    }
}
