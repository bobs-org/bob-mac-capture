import AppKit
import CaptureCore
import Combine
import Foundation
import RefsCore
import SwiftUI

/// Where an open dispatches: Highlights, the reference note in Obsidian,
/// the reading task's file in Obsidian, the PDF revealed in Finder, or
/// the PDF in its default app. Only Highlights and default-app opens
/// count as opens.
public enum RefsOpenTarget: Equatable, Sendable {
    case highlights
    case note
    case task
    case reveal
    case defaultApp
    /// The reference's source URL (Watch on YouTube for videos) in the
    /// default browser: ⇧Return.
    case sourceURL
}

/// The source requested when the Refs panel is shown.
public enum RefsPresentationSource: Equatable, Sendable {
    /// Show the ordinary reference library.
    case library
    /// Show the current Highlights tabs from fresh-launch defaults, as
    /// after Ctrl-C.
    case highlightsTabs
    /// A Highlights copy chord: the same fresh Tabs show, then a pending
    /// Copy card on the focused PDF with its entry key pre-pressed.
    case highlightsCopy(RefsCopyEntry)
    /// Show the default view after the user opens a scan notification.
    case scanResults
    /// Show the library via a Ctrl+Tab panel switch. Restores the
    /// remembered view like `.library` but never resets for a pending
    /// arrival: the fresh listing already contains the new reference at
    /// its ranked place.
    case panelSwitch

    /// The headless Control-Return fallback: the same fresh Tabs show
    /// with an optional warning banner naming why the task did not open.
    /// A nil message (untrusted reader, unloaded library) shows no banner:
    /// the Tabs permission card or loading state is the explanation.
    case highlightsTaskFallback(String?)

    var isHighlightsKeySession: Bool {
        switch self {
        case .highlightsTabs, .highlightsCopy, .highlightsTaskFallback: true
        default: false
        }
    }

    var isHighlightsCopySession: Bool {
        if case .highlightsCopy = self { return true }
        return false
    }
}

/// The headless Control-Return resolve outcome: the task opened, the
/// press was dropped, or Bob Refs should show the Tabs fallback with an
/// optional warning banner.
public enum RefsHighlightsTaskOutcome: Equatable, Sendable {
    case opened
    case dropped
    case fallback(message: String?)
}

/// A key captured while Command-Y is waiting for the focused PDF.
public struct RefsHighlightsCopyBufferedKey: Equatable, Sendable {
    public var characters: String?
    public var keyCode: UInt16
    public var modifiers: RefsCopyKeyModifiers

    public init(
        characters: String?,
        keyCode: UInt16,
        modifiers: RefsCopyKeyModifiers
    ) {
        self.characters = characters
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

/// A Highlights copy-key session that opens the Copy card on the focused PDF.
public enum RefsHighlightsCopyPending: Equatable, Sendable {
    /// Waiting for the Tabs read; keys are buffered.
    case finding(token: UInt64, entry: RefsCopyEntry)
    /// The Tabs read failed or timed out; the skeleton shows `message`.
    case failed(message: String, entry: RefsCopyEntry)

    public var entry: RefsCopyEntry {
        switch self {
        case .finding(_, let entry), .failed(_, let entry): entry
        }
    }
}

/// The state of the Highlights Tabs filter.
public enum RefsTabsState: Equatable, Sendable {
    /// The Tabs filter is off.
    case off
    /// A Highlights tab snapshot is being read.
    case loading
    /// A snapshot with at least one open document is available.
    case loaded
    /// Accessibility permission is needed before reading tabs.
    case needsPermission(adHoc: Bool)
    /// Highlights is not running.
    case notRunning
    /// Highlights is running with no open documents.
    case noDocuments
    /// A tab read failed; the previous rows may still be shown dimmed.
    case failed(message: String, hasStaleRows: Bool)
}

/// Every panel gesture the key router and the list funnel through.
public enum RefsCommand: Equatable, Sendable {
    case open(RefsOpenTarget)
    case move(RefsMove)
    case setScope(RefScope)
    /// Toggles the Highlights Tabs filter while keeping query and scope.
    case toggleTabs
    /// Sets the Highlights Tabs filter, used by the coordinator.
    case setTabsFilter(Bool)
    /// Resets the Refs view to its fresh-launch defaults.
    case resetView
    /// Toggles Newest order while keeping query and scope.
    case toggleNewest
    /// Sets Newest on or off, used by the token.
    case setNewest(Bool)
    /// Toggles Daily, today's PDFs, while keeping query and scopes.
    case toggleDaily
    /// Sets Daily on or off, used by the token.
    case setDaily(Bool)
    /// Requests Accessibility access after an explicit card action.
    case requestTabsPermission
    /// Closes the selected Highlights tab. A stale dispatch with no
    /// closable row is a consumed no-op and never scrolls the preview.
    case closeSelectedTab
    /// Closes the identified Highlights tab row.
    case closeTab(id: String)
    /// Reopens the most recently closed Highlights tab, when one is available.
    case reopenClosedTab
    case escape
    case deleteBackwardOnEmpty
    case refresh
    case select(id: String)
    case activate(id: String)
    case showActions
    case showCopyCard
    case showCopyEntry(RefsCopyEntry)
    case showRenameCard
    case showTodayLinkCard
    case showChangeParentCard
    /// Opens the ⌘P project/area scope picker. Consumed even when the
    /// older-bob banner shows instead.
    case showScopeFilterCard
    /// Sets the ⌘P scope filter, used by the token's clear button.
    case setScopeFilter(RefsScopeFilter)
    /// Toggle the selected row's NEW state (⌥N). Always consumed.
    case toggleNew
    case scan
    /// Scroll the right-hand inspector by half its viewport.
    case scrollInspector(RefsInspectorScrollDirection)
    /// Swallows the key without acting (Shift-Tab while the panel is up).
    case consume
}

/// The one view the list shows. Query and scopes apply to all four.
public enum RefsViewMode: Equatable, Sendable {
    case library
    case newest
    case tabs
    case daily
}

/// A banner above the list: orange card, callout text, action buttons. A
/// banner dismisses on the next query edit, on Esc, or on a successful
/// open — never on a re-rank alone.
public struct RefsBanner: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case error
        case warning
    }

    public enum Action: Equatable, Hashable, Sendable {
        case tryAgain
        case openInDefaultApp
        case chooseHighlights
        case copyDiagnostic
        case scanAgain
    }

    public var kind: Kind
    public var message: String
    public var actions: [Action]

    public init(kind: Kind, message: String, actions: [Action]) {
        self.kind = kind
        self.message = message
        self.actions = actions
    }
}

/// Everything the list and the inspector need for one frozen row: the item
/// (nil when the row vanished from the snapshot and shows as
/// unavailable), its caption, its why-here line, and its flags.
public struct RefsRowContent: Equatable, Sendable {
    public var item: RefItem?
    /// The open Highlights tab represented by this row, when in Tabs mode.
    public var openTab: RefsOpenTab?
    /// Candidate references for a tab title that matches multiple notes.
    public var candidateItems: [RefItem]
    public var title: String
    public var caption: String
    /// The `Character` range of the matched stem or secondary part
    /// inside `caption`, when search mode appended one. The row renders
    /// it in the accent color.
    public var captionMatch: Range<Int>?
    public var whyHere: String
    public var match: RefsMatch?
    public var section: RefsSectionKind?
    /// The daily-note link behind this row, in Daily only.
    public var dailyRow: RefsDailyRef?
    public var isNew: Bool
    public var isMissingPDF: Bool
    public var isUnavailable: Bool

    public init(
        item: RefItem?,
        openTab: RefsOpenTab? = nil,
        candidateItems: [RefItem] = [],
        title: String,
        caption: String,
        captionMatch: Range<Int>? = nil,
        whyHere: String,
        match: RefsMatch?,
        section: RefsSectionKind?,
        dailyRow: RefsDailyRef? = nil,
        isNew: Bool,
        isMissingPDF: Bool,
        isUnavailable: Bool
    ) {
        self.item = item
        self.openTab = openTab
        self.candidateItems = candidateItems
        self.title = title
        self.caption = caption
        self.captionMatch = captionMatch
        self.whyHere = whyHere
        self.match = match
        self.section = section
        self.dailyRow = dailyRow
        self.isNew = isNew
        self.isMissingPDF = isMissingPDF
        self.isUnavailable = isUnavailable
    }
}

/// Opens dispatched through `NSWorkspace`, behind a protocol so tests
/// inject a fake.
public protocol RefsOpening: Sendable {
    func openInHighlights(_ pdf: URL, app: URL, completion: @escaping (Error?) -> Void)
    func openNote(_ url: URL)
    func openTask(_ url: URL, blockID: String?)
    func reveal(_ url: URL)
    func openWithDefaultApp(_ url: URL, completion: @escaping (Error?) -> Void)
}

/// The concrete opener. It never builds a shell command, and it always
/// opens the library original so Highlights' annotations land where
/// bob's scan reads them.
public struct WorkspaceRefsOpener: RefsOpening, Sendable {
    public init() {}

    public func openInHighlights(
        _ pdf: URL,
        app: URL,
        completion: @escaping (Error?) -> Void
    ) {
        var configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(
            [pdf],
            withApplicationAt: app,
            configuration: configuration
        ) { _, error in
            completion(error)
        }
    }

    public func openNote(_ url: URL) {
        guard let deep = ObsidianOpenURL.url(forAbsolutePath: url.path) else {
            return
        }
        _ = NSWorkspace.shared.open(deep)
    }

    public func openTask(_ url: URL, blockID: String?) {
        guard let deep = Self.taskDeepLink(for: url, blockID: blockID) else {
            return
        }
        _ = NSWorkspace.shared.open(deep)
    }

    /// The `obsidian://bob-goto-task` URL for a reading-task file, falling
    /// back to the no-block URL when the block ID is invalid, then to
    /// `obsidian://open` when even that cannot be built.
    public static func taskDeepLink(for url: URL, blockID: String?) -> URL? {
        if let blockID, !blockID.isEmpty {
            if let deep = ObsidianOpenURL.taskGotoURL(
                path: url.path, line: 1, ref: nil, blockID: blockID
            ) {
                return deep
            }
        }
        if let deep = ObsidianOpenURL.taskGotoURL(
            path: url.path, line: 1, ref: nil, blockID: nil
        ) {
            return deep
        }
        return ObsidianOpenURL.url(forAbsolutePath: url.path)
    }

    public func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public func openWithDefaultApp(_ url: URL, completion: @escaping (Error?) -> Void) {
        var configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(url, configuration: configuration) { _, error in
            completion(error)
        }
    }
}

/// Locates Highlights, behind a protocol so tests inject a fake.
public protocol RefsHighlightsLocating: Sendable {
    func highlightsAppURL() -> URL?
}

/// The concrete locator: the Settings override path when it exists, else
/// Highlights by bundle id, else nil. The override path is injected so
/// Settings can re-point it live in `refs-entry-points`.
public struct HighlightsLocator: RefsHighlightsLocating, Sendable {
    public static let bundleIdentifier = "net.highlightsapp.universal"

    private let overridePath: @Sendable () -> String

    public init(overridePath: @escaping @Sendable () -> String = { "" }) {
        self.overridePath = overridePath
    }

    public func highlightsAppURL() -> URL? {
        let path = overridePath()
        if !path.isEmpty, FileManager.default.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: Self.bundleIdentifier
        )
    }
}

/// One revealed-notes event: the model stored the page and the
/// controller should follow the new batch's tail. Not published: every
/// reveal must arrive, even successive identical ones.
public struct RefsInspectorNotesReveal: Equatable, Sendable {
    public let id: String
    public let generation: Int
    public let range: Range<Int>

    public init(id: String, generation: Int, range: Range<Int>) {
        self.id = id
        self.generation = generation
        self.range = range
    }
}

/// One Highlights-key focus event: the model revealed to the current page's
/// notes and the controller should scroll the focused entry into view.
/// Not published: every focus must arrive, even successive identical ones.
public struct RefsInspectorFocus: Equatable, Sendable {
    public let id: String
    public let index: Int
    public let generation: Int

    public init(id: String, index: Int, generation: Int) {
        self.id = id
        self.index = index
        self.generation = generation
    }
}

/// Applied inputs for one materialized list row. Tests record these
/// through `RefsRowRenderProbe` to see what the lazy stack painted.
struct RefsRowRenderState: Equatable {
    var isSelected: Bool
    var section: RefsSectionKind?
    var caption: String
}

/// Test-only sink of applied row render state. Nil in production.
final class RefsRowRenderProbe {
    private(set) var rows: [String: RefsRowRenderState] = [:]

    func record(_ id: String, _ state: RefsRowRenderState) {
        rows[id] = state
    }
}

/// Drain ticks for the latest-wins Change Parent preview worker.
private enum ReparentPreviewDrainTick: Sendable {
    case stop
    case done
    case request(RefsReparentPreviewRequest)
}

/// Identity box for one preview worker. The lock-protected slot, not
/// MainActor properties, is the live handle: Swift 5 language mode
/// elides hops, so a cancelled opener must not nil a replacement.
private final class ReparentPreviewWorker: @unchecked Sendable {
    var task: Task<Void, Never>?
}

/// Current preview worker and task. Install, invalidate, and release
/// take the lock so they stay correct when MainActor hops are elided.
private final class ReparentPreviewSlot: @unchecked Sendable {
    private let lock = NSLock()
    private var worker: ReparentPreviewWorker?
    private var task: Task<Void, Never>?

    var isOccupied: Bool {
        lock.lock()
        defer { lock.unlock() }
        return worker != nil
    }

    func isCurrent(_ worker: ReparentPreviewWorker) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return self.worker === worker
    }

    func occupy(_ worker: ReparentPreviewWorker) {
        lock.lock()
        let retiringTask = task
        self.worker = worker
        self.task = nil
        lock.unlock()
        retiringTask?.cancel()
    }

    func attach(_ task: Task<Void, Never>, to worker: ReparentPreviewWorker) {
        lock.lock()
        if self.worker === worker {
            worker.task = task
            self.task = task
            lock.unlock()
            return
        }
        lock.unlock()
        task.cancel()
    }

    func invalidate() {
        lock.lock()
        let retiringTask = task
        worker = nil
        task = nil
        lock.unlock()
        retiringTask?.cancel()
    }

    /// True when this worker still occupied the slot and was cleared.
    func release(_ worker: ReparentPreviewWorker) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard self.worker === worker else { return false }
        self.worker = nil
        self.task = nil
        return true
    }
}

/// Real main-queue hop for card mutations. Swift 5 language mode elides
/// `MainActor.run` inside `@MainActor` methods, including `nonisolated`
/// ones. Handle ownership uses `ReparentPreviewSlot` instead of this hop.
private enum ReparentPreviewMainHop {
    static func run<T: Sendable>(
        _ body: @escaping @MainActor @Sendable () -> T
    ) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                continuation.resume(returning: MainActor.assumeIsolated(body))
            }
        }
    }
}

private func runReparentPreviewDrain(
    debounce: @escaping @Sendable () async throws -> Void,
    takeTick: @escaping @Sendable () async -> ReparentPreviewDrainTick,
    preview: @escaping @Sendable (RefsReparentPreviewRequest) async throws ->
        RefsReparentResponse,
    apply: @escaping @Sendable (RefsReparentResponse, RefsReparentPreviewRequest) async ->
        Bool,
    fail: @escaping @Sendable (RefsReparentFailure, RefsReparentPreviewRequest) async -> Bool
) async {
    do {
        try await debounce()
        try Task.checkCancellation()
    } catch {
        return
    }
    while true {
        switch await takeTick() {
        case .stop, .done:
            return
        case .request(let next):
            do {
                try Task.checkCancellation()
                let response = try await preview(next)
                if !(await apply(response, next)) { return }
            } catch is CancellationError {
                return
            } catch {
                let problem = RefsReparentProblemMapping.transportProblem(for: error)
                if !(await fail(problem, next)) { return }
            }
        }
    }
}

/// The Refs panel model: the query, the scope, the frozen listing, the
/// id-based selection, commands, open dispatch, and banners. Library
/// publications refresh row content in place and never re-rank: re-ranking
/// happens on `queryDidChange`, `setScope`, `switchView`, `refresh`, and
/// presentation restoration. Daily is the exception: it re-joins whenever
/// today's links or the library change, keeping the selected reference.
@MainActor
public final class RefsPanelModel: ObservableObject {
    @Published public var query: String = ""
    @Published public private(set) var scope: RefScope = .all
    /// The ⌘P project/area scope filter: a second scope axis beside the
    /// kind scope, in memory only and never persisted.
    @Published public private(set) var scopeFilter: RefsScopeFilter = .all
    @Published public private(set) var listing: RefsListing
    /// Library, Newest, or Daily. Tabs is exclusive with all but the first;
    /// `switchView` is the only way between them.
    @Published public private(set) var listOrder: RefsListOrder = .ranked
    /// Whether the listing is filtered to the open Highlights tabs.
    @Published public private(set) var tabsFilter = false
    /// The view the token slot names.
    public var viewMode: RefsViewMode {
        if tabsFilter {
            return .tabs
        }
        switch listOrder {
        case .ranked:
            return .library
        case .newest:
            return .newest
        case .daily:
            return .daily
        }
    }
    /// Whether an empty Daily list is loading, unreadable, or truly empty.
    @Published public private(set) var dailyState: RefsDailyLoadState = .ready
    /// The current Tabs read state.
    @Published public private(set) var tabsState: RefsTabsState = .off
    /// The latest ranked tab rows, keyed by listing row id.
    @Published public private(set) var tabsListing: RefsTabsListing?
    /// Whether the selected row is an open tab that can be closed.
    public var canCloseSelectedTab: Bool {
        guard let selectedID else { return false }
        return canCloseTab(id: selectedID)
    }

    /// Whether id is an open tab row in the Tabs listing. False while
    /// a Rename, Link to Today, or Change Parent vault write is running,
    /// so the row button, VoiceOver action, and actions menu hide their
    /// close affordances during any write.
    public func canCloseTab(id: String) -> Bool {
        guard !isMutationBusy else { return false }
        return tabsFilter && tabsListing?.tabs[id] != nil
    }
    @Published public private(set) var selectedID: String? {
        didSet {
            if panelIsVisible(), let selectedID {
                arrivals.markSeen([selectedID])
            }
            if oldValue != selectedID {
                revealedPageID = nil
                revealedPage = nil
                inspectorPlace = nil
                inspectorFocus = nil
                if copyCard?.frozenItemID != selectedID {
                    closeCopyCard()
                }
                if todayLinkCard?.frozenItemID != selectedID, !isLinkingToday {
                    closeTodayLinkCard()
                }
                // A failed Change Parent card survives selection changes
                // so the next presentation can re-show its inline error,
                // mirroring the failed rename card below.
                if reparentCard?.frozenItemID != selectedID, !isReparenting,
                    !isMoveBackRunning, reparentCard?.isFailed != true
                {
                    closeChangeParentCard()
                }
                // A failed rename card survives selection changes so the
                // next presentation can re-show its inline error.
                if renameCard?.frozenItemID != selectedID, !isRenaming,
                    renameCard?.isFailed != true
                {
                    closeRenameCard()
                }
                // The inspector subtree is rebuilt when tabsState changes
                // case (and when the Tabs skeleton gives way to the list),
                // so a view-level onChange misses selections that land with
                // a Tabs read. The model therefore requests hydration on
                // every selection change; the loader's 120 ms settle plus
                // cancel-previous behavior still debounces rapid movement.
                inspectorRequested()
                updateHighlightsKeyFocusArming()
                tryFireHighlightsKeyFocus()
            }
        }
    }
    /// Notes shown on the inspector's first page, and revealed per page
    /// after. Clamped to `RefsNotesPage.sizeRange`; changing it clears
    /// the stored reveal so the next selection starts on the first page.
    @Published public var notesPageSize: Int = RefsNotesPage.defaultSize {
        didSet {
            let clamped = RefsNotesPage.clampedSize(notesPageSize)
            if notesPageSize != clamped {
                notesPageSize = clamped
            }
            revealedPageID = nil
            revealedPage = nil
        }
    }
    /// The revealed page plus the id it belongs to: one entry, cleared
    /// on selection or page-size changes. Read through
    /// `inspectorNotesPage(for:)`, which returns a fresh page for any
    /// other id.
    @Published private(set) var revealedPageID: String?
    @Published private(set) var revealedPage: RefsNotesPage?
    @Published public private(set) var unavailableIDs: Set<String> = []
    @Published public private(set) var banner: RefsBanner?
    /// Counts presentations: `prepareForPresentation` bumps it, so the
    /// panel view replays its scale-in on every show, not once per process.
    @Published public private(set) var presentationCount = 0
    /// Changes only on a full view reset, remounting the inspector at its top.
    @Published public private(set) var inspectorGeneration = 0
    /// Requests a list-to-top reset even when the first row is already selected.
    @Published public private(set) var listResetGeneration = 0
    /// The selected row's frame in the panel root's SwiftUI coordinate
    /// space, kept live by the list. The ⌘K menu pops below it, or at
    /// the list's center when it is unknown.
    public var selectedRowRect: CGRect? = nil
    /// The visible row count from the list geometry; pages move by one less.
    @Published public var visibleRowBudget: Int = 10
    /// The active fixed-letter copy card, if one is open.
    @Published public private(set) var copyCard: RefsCopyCard?
    /// Command-Y session that is waiting for the focused PDF, or showing
    /// why that session could not open the Copy card.
    @Published public private(set) var pendingHighlightsCopy: RefsHighlightsCopyPending?
    @Published public private(set) var copyAlternatesActive = false
    @Published public private(set) var copyLinkOpenActive = false
    /// The editable filename card; Bob remains the authority for the
    /// rename rules and the returned destination path.
    @Published public private(set) var renameCard: RefsRenameCard?
    @Published public private(set) var renameCardGeneration: UInt64 = 0
    /// Last completed rename status, shown in the footer until the next
    /// panel operation replaces it.
    @Published public private(set) var renameStatus: String?
    /// The reference currently being linked to an open Pomodoro today.
    @Published public private(set) var todayLinkCard: RefsTodayLinkCard?
    @Published public private(set) var todayLinkCardGeneration: UInt64 = 0
    @Published private var todayLinkOverlay: [String: TodayLinkOverlay] = [:]
    /// Bob Refs' Change Parent card, or nil when closed. Bob remains the
    /// authority for parents, consequences, and the vault write.
    @Published public private(set) var reparentCard: RefsReparentCard?
    @Published public private(set) var reparentCardGeneration: UInt64 = 0
    /// Whether this Bob supports `bob ref reparent`, learned only from
    /// the exact `ref-reparent` catalog entry. Unknown until the first
    /// probe after configuration.
    @Published public private(set) var reparentCapability: RefsReparentCapability = .unknown
    /// The last published target-cache snapshot for the card's picker.
    @Published public private(set) var reparentTargetSnapshot: CaptureTargetsSnapshot?
    /// The last completed parent change, shown in the footer until the
    /// next panel operation replaces it.
    @Published public private(set) var reparentStatus: String?
    /// The live ⌘Z move-back offer after a successful move, or nil when
    /// no offer is active.
    @Published public private(set) var moveBackOffer: RefsReparentMoveBackOffer?
    /// The ⌘P scope picker, or nil when closed. Rows and counts freeze
    /// when it opens; only its query and selection change.
    @Published public private(set) var scopeFilterCard: RefsScopeFilterPicker?
    /// A brief note under the picker, such as a committed route that
    /// vanished from the latest snapshot.
    @Published public private(set) var scopeFilterCardNote: String?
    @Published public private(set) var scopeFilterCardGeneration: UInt64 = 0

    public var isRenaming: Bool {
        renameCard?.phase == .running
    }

    public var isLinkingToday: Bool {
        todayLinkCard?.phase == .running
    }

    /// Whether a Change Parent apply is in flight on the mutation lane.
    public var isReparenting: Bool {
        reparentCard?.phase == .applying
    }

    /// Whether a ⌘Z move-back write is in flight on the mutation lane.
    public var isMoveBackRunning: Bool {
        moveBackOffer?.isRunning == true
    }

    /// Rename, Link to Today, Change Parent apply, and move-back share
    /// one non-cancelling mutation lane. Input during a write is
    /// consumed; hide/switch retain the operation.
    public var isMutationBusy: Bool {
        isRenaming || isLinkingToday || isReparenting || isMoveBackRunning
    }

    /// The footer text for Change Parent: the live move-back offer when
    /// one is active, otherwise the last completion status. A completed
    /// offer keeps its generic "Moved back" label, so the footer shows the
    /// detailed completion status once move-back finishes.
    public var reparentFooterStatus: String? {
        if let offer = moveBackOffer, offer.phase != .completed {
            return RefsReparentPresentation.moveBackStatus(offer)
        }
        return reparentStatus
    }

    /// Whether ⌘Z may run the stored move-back command now: an offer is
    /// active and no card is open to own undo instead. The controller
    /// additionally yields to a focused editor holding native undo.
    public var moveBackOfferAvailable: Bool {
        moveBackOffer?.canTrigger == true && reparentCard == nil && renameCard == nil
            && todayLinkCard == nil && copyCard == nil && scopeFilterCard == nil
    }

    /// Flags only affect an open card (including its picker layer) or a
    /// Command-Y session that is still buffering keys.
    public func updateCopyModifiers(_ modifiers: RefsCopyKeyModifiers) {
        let alternatesActive =
            (copyCard != nil || isPendingHighlightsCopyArmed)
            && modifiers.contains(.option)
        let linkOpenActive =
            (copyCard != nil || isPendingHighlightsCopyArmed)
            && modifiers.contains(.shift)
        guard copyAlternatesActive != alternatesActive
            || copyLinkOpenActive != linkOpenActive
        else {
            return
        }
        copyAlternatesActive = alternatesActive
        copyLinkOpenActive = linkOpenActive
    }

    /// True while Command-Y is buffering keys for the focused PDF.
    public var isPendingHighlightsCopyArmed: Bool {
        if case .finding = pendingHighlightsCopy {
            return true
        }
        return false
    }
    /// The measured note capacity of the copy card. The card keeps this
    /// value when its size changes and drops note rows that no longer fit.
    @Published public var copyCardNoteCapacity = 0 {
        didSet {
            guard oldValue != copyCardNoteCapacity,
                var card = copyCard
            else {
                return
            }
            card.setNoteCapacity(copyCardNoteCapacity)
            copyCard = card
        }
    }
    /// How many highlight- or code-picker rows fit in the card. The
    /// picker window scrolls inside this budget.
    @Published public var copyCardPickerWindowSize = 9 {
        didSet {
            guard oldValue != copyCardPickerWindowSize,
                var card = copyCard
            else {
                return
            }
            card.setPickerWindowSize(copyCardPickerWindowSize)
            copyCard = card
        }
    }
    /// The last scan outcome the footer reads, or nil when no scan has
    /// finished since the last explicit clear or hide-after-seen.
    @Published public private(set) var scanNotice: RefsScanOutcome?
    /// Footer clauses from the latest scan receipt (open-PDF refreshes
    /// and reading holds). Independent of `scanNotice` so a cron scan
    /// can annotate a visible panel that did not run ⌘S.
    @Published public private(set) var pdfUpdateFooterClauses: [String] = []
    /// The inspector's hydrated content, published per selected id.
    public let inspectorLoader: RefsInspectorLoader
    /// Owns tab snapshots, reader generations, and in-memory recency.
    public let tabsSession: HighlightsTabsSession
    /// Live inspector scroll requests. Not published: successive identical
    /// presses must all arrive, and trackpad movement must not redraw the
    /// panel model.
    public var inspectorScrolls: AnyPublisher<RefsInspectorScrollDirection, Never> {
        inspectorScrollSubject.eraseToAnyPublisher()
    }
    /// Live inspector note reveals. Not published, matching
    /// `inspectorScrolls`: the controller follows each reveal's tail.
    public var inspectorNoteReveals: AnyPublisher<RefsInspectorNotesReveal, Never> {
        inspectorNoteRevealsSubject.eraseToAnyPublisher()
    }
    /// Live inspector focus requests for Highlights-key sessions. Not
    /// published, matching `inspectorNoteReveals`.
    public var inspectorFocusRequests: AnyPublisher<RefsInspectorFocus, Never> {
        inspectorFocusRequestsSubject.eraseToAnyPublisher()
    }
    /// The current Highlights-key focus, for the selected row only. The
    /// view draws the focus anchor when this matches the selected id.
    @Published public private(set) var inspectorFocus: RefsInspectorFocus?
    /// The list offset to restore after a Highlights-key session, with its
    /// generation. The list view applies it once the content can reach it.
    @Published public private(set) var listRestoreGeneration = 0
    public private(set) var listRestoreOffset: CGFloat = 0

    public var panelDismisser: () -> Void = {}
    public var panelPresenter: () -> Void = {}
    /// Re-shows the panel after an open error without resetting it. The
    /// panel controller routes this through `BobPanelCoordinator`, so a
    /// visible Capture draft is retained exactly as on a normal open.
    public var panelRepresenter: () -> Void = {}
    public var settingsPresenter: () -> Void = {}
    /// Presents the ⌘K actions menu for the selected row. The panel
    /// controller sets this; it pops the menu over the panel.
    public var actionsPresenter: () -> Void = {}
    /// Called after one checked pasteboard write succeeds. The controller
    /// hides Refs and presents the confirmation HUD from this callback.
    public var copyCompletion: (RefsCopyRow) -> Void = { _ in }
    /// Called after a visible-panel Today link succeeds. The controller
    /// renders the shared glass toast without closing the panel.
    public var todayLinkCompletion: (RefsTodayLinkToast, String) -> Void = { _, _ in }
    /// Dismisses Refs through the coordinator path used by Copy after the
    /// final tab closes.
    public var tabCloseDismisser: () -> Void = {}
    /// Presents a verified tab-close toast. Last-tab toasts are shown even
    /// when Refs is hidden.
    public var tabCloseCompletion: (RefsTabCloseToast) -> Void = { _ in }
    /// Whether the panel is currently visible. The controller sets this;
    /// the scan completion path reads it to decide between a live
    /// re-rank and a hidden notification.
    public var panelIsVisible: () -> Bool = { false }
    /// Called with the outcome when a scan finishes while the panel is
    /// hidden, unless it succeeded with nothing created. AppDelegate
    /// sets this to post the hidden-panel notification.
    public var scanNotifier: (RefsScanOutcome) -> Void = { _ in }
    /// Called when a rename finishes after the panel was hidden.
    public var renameNotifier: (RefsRenameResponse) -> Void = { _ in }
    /// Called with the inline message when a rename fails after the
    /// panel was hidden.
    public var renameFailureNotifier: (String, String?) -> Void = { _, _ in }
    /// Announces a successful rename when the panel is visible.
    public var renameAnnouncer: (String) -> Void = {
        AccessibilityNotification.Announcement($0).post()
    }
    /// Hidden-panel Today-link outcomes use system notifications.
    public var todayLinkNotifier: (RefsTodayLinkResponse, String) -> Void = { _, _ in }
    public var todayLinkFailureNotifier: (String, String?) -> Void = { _, _ in }
    public var todayLinkBeep: () -> Void = { NSSound.beep() }
    /// macOS "can't do that" cue for ineligible ⌥N presses.
    public var beep: () -> Void = { NSSound.beep() }
    public var todayLinkPreviewDebounce: @Sendable () async throws -> Void = {
        try await Task.sleep(for: .milliseconds(90))
    }
    /// Called after a visible parent change or move-back succeeds. The
    /// controller renders the shared glass toast: the status as its
    /// title, Bob's undo hint (when the move has no reverse command) as
    /// its value, and whether ⌘Z can move back for its style.
    public var reparentCompletion: (String, String?, Bool) -> Void = { _, _, _ in }
    /// Announces a successful parent change or move-back when the panel
    /// is visible.
    public var reparentAnnouncer: (String) -> Void = {
        AccessibilityNotification.Announcement($0).post()
    }
    /// The initial delay before each Change Parent dry run (100 ms), and
    /// the only await between selection and preview. Injectable so race
    /// tests run deterministically.
    public var reparentPreviewDebounce: @Sendable () async throws -> Void = {
        try await Task.sleep(for: .milliseconds(100))
    }
    /// Requests one target-cache refresh through AppDelegate's existing
    /// gate. Set by the app delegate; a no-op in tests without one.
    public var requestTargetRefresh: () -> Void = {}
    /// Returns keyboard focus to the search field after the scope picker
    /// closes. The panel controller sets this.
    public var searchFieldFocuser: () -> Void = {}
    /// Announces scope filter changes ("Filtered to sase, 259
    /// references", "Scope filter cleared").
    public var scopeFilterAnnouncer: (String) -> Void = {
        AccessibilityNotification.Announcement($0).post()
    }

    private let library: RefsLibrary
    private let opener: RefsOpening
    private let highlights: RefsHighlightsLocating
    private let pasteboard: RefsPasteboardWriting
    private let isAdHocSigned: () -> Bool
    /// Matched only when a new tab snapshot lands; library publications
    /// update row content without changing which tabs are listed.
    private var matchedTabs: [RefsOpenTab] = []
    private var tabsHighlightsIsFrontmost = false
    private var closingRowIDs: Set<String> = []
    private struct PendingTabClose {
        let tab: RefsOpenTab
        let title: String
        let reopen: RefsClosedTab?
    }
    private var closeQueue: [PendingTabClose] = []
    private var closeWorker: Task<Void, Never>?
    private var pendingClosedTab: RefsClosedTab?
    private var tabsRefreshGeneration: UInt64 = 0
    private var preserveTabsSelectionOnNextSnapshot = false
    private var tabsSelectionConsumed = false
    private var inspectorPlace: (id: String, generation: Int, offset: CGFloat)?
    private var heldTabsOpen = false
    private let inspectorScrollSubject = PassthroughSubject<
        RefsInspectorScrollDirection, Never
    >()
    private let inspectorNoteRevealsSubject = PassthroughSubject<
        RefsInspectorNotesReveal, Never
    >()
    private let inspectorFocusRequestsSubject = PassthroughSubject<
        RefsInspectorFocus, Never
    >()
    private struct RefsRememberedView {
        var query: String
        var scope: RefScope
        var scopeFilter: RefsScopeFilter
        var listOrder: RefsListOrder
        var tabsFilter: Bool
        var selectedID: String?
        var revealedPageID: String?
        var revealedPage: RefsNotesPage?
        var inspectorOffset: CGFloat?
        var listOffset: CGFloat
    }
    private var highlightsKeySession: RefsRememberedView?
    private var highlightsKeyFocusArmed = false
    private var listOffset: CGFloat = 0
    private var subscriptions = Set<AnyCancellable>()
    private var libraryPublishPending = false
    private var libraryPublishTask: Task<Void, Never>?
    private struct PendingOpen {
        let id: String
        let target: RefsOpenTarget
        let recordsOpen: Bool
        let switchedFileName: String?
    }

    private var pendingOpen: PendingOpen? {
        didSet { retryDeferredDailyJoin() }
    }
    /// The view ⌘D replaced, restored when the reply to it turns out to
    /// come from a Bob without Daily. Any other view switch drops it.
    private struct DailyEntry {
        let view: RefsViewMode
        let selectedID: String?
        let replyGeneration: UInt64
    }
    private var dailyEntry: DailyEntry?
    /// The selected reference left Daily. The selection stays empty until
    /// the user moves it, so Return cannot open a neighbour.
    private var dailySelectionLeft = false
    /// A Daily change arrived under a card, write, or pending open.
    private var dailyJoinDeferred = false
    /// What the listing was last built from.
    private var dailyInputs: (daily: RefsDaily?, items: [RefItem])?
    /// Set by ⌘R (and Retry) so the next completed refresh builds a fresh
    /// listing instead of a content-only update.
    private var pendingRefreshRerank = false
    /// The library item ids the visible listing was last ranked from.
    /// `libraryDidPublish` diffs the current ids against this set to find
    /// arrivals that landed while the panel was open. Every fresh ranking
    /// lists whatever the scope filter admits, so it also forgets the
    /// rows a refresh dropped from the scope.
    private var rankedItemIDs: Set<String> = [] {
        didSet { scopeDepartedIDs = [] }
    }
    /// Rows a refresh dropped because they left the active scope filter.
    /// One that the filter admits again (⌘Z move back, an edit undone in
    /// Obsidian) returns at the next publication that may re-rank.
    private var scopeDepartedIDs: Set<String> = []
    /// The banner that explained the last scope exit, so a move back can
    /// retire it once it is no longer true.
    private var scopeExitBanner: RefsBanner?
    /// First-seen library ids waiting to reset an ordinary show.
    private var arrivals: RefsArrivalTracker
    /// Deadline after which a visible arrival only joins. Armed by a
    /// `.library` show; cleared by any command, query edit, or hide.
    private var visibleArrivalDeadline: Date?
    private let now: () -> Date
    /// Every item ever published, by id, so a freshly vanished row still
    /// draws its last known title. Current publications win on conflict;
    /// every fresh listing prunes rows the library no longer has.
    private var knownItems: [String: RefItem] = [:]
    private var lastDiagnostic = ""
    private var copyCardSequence: UInt64 = 0
    private var copyNotesTask: Task<Void, Never>?
    private var copyCodeTask: Task<Void, Never>?
    private var copyLinksTask: Task<Void, Never>?
    private var pendingCopyTimeoutTask: Task<Void, Never>?
    private var pendingCopyTimeoutKey: RefsCopyKey?
    private var pendingCopyTimeoutToken: UInt64?
    private var copyMessageTask: Task<Void, Never>?
    private var pendingHighlightsCopySequence: UInt64 = 0
    private var pendingHighlightsCopyBuffer: [RefsHighlightsCopyBufferedKey] = []
    private var pendingHighlightsCopyDeadlineTask: Task<Void, Never>?
    /// Test seam for the Command-Y 2 s deadline.
    var highlightsCopyDeadlineNanoseconds: UInt64 = 2_000_000_000
    /// Test seam for the headless Control-Return 2 s deadline.
    var highlightsTaskDeadlineNanoseconds: UInt64 = 2_000_000_000
    /// Guards the headless task resolve: a repeated press while one
    /// resolve is in flight never opens the task twice.
    private var highlightsTaskInFlight = false
    private static let highlightsCopyBufferCap = 16
    private var renameTask: Task<Void, Never>?
    private var reparentSequence: UInt64 = 0
    private let reparentPreviewSlot = ReparentPreviewSlot()
    private var reparentPreviewWorkerID: UInt64 = 0
    private var reparentPendingPreview: RefsReparentPreviewRequest?
    private var reparentTask: Task<Void, Never>?
    private var reparentApplyRequest: RefsReparentApplyRequest?
    private var moveBackTask: Task<Void, Never>?
    private var reparentCapabilityTask: Task<Void, Never>?
    /// Vault and executable frozen when the in-flight apply or move-back
    /// launched. Completions must not publish into a replacement scope.
    private var reparentOperationScope: RefsReparentMoveBackScope?
    /// Recheck or configuration change arrived while a write is running.
    /// Applied after the writer settles, never during it.
    private var reparentConfigurationResetPending = false
    /// Toast or move-back failure to replay on the next show after a
    /// write finished while the panel was hidden.
    private var reparentHiddenCompletion: ReparentHiddenCompletion?
    /// Test seam: true while the latest-wins preview worker is alive.
    var reparentPreviewTaskIsActive: Bool { reparentPreviewSlot.isOccupied }
    /// Whether this card opening already asked the target gate for a
    /// refresh. Reset on every open so one opening costs at most one.
    private var reparentRefreshRequested = false
    private let reparentLastUsedStore = RefsReparentLastUsedStore()
    private var todayLinkSequence: UInt64 = 0
    private var todayLinkListingSequence: UInt64 = 0
    private var todayLinkListingTask: Task<Void, Never>?
    private var todayLinkPreviewTask: Task<Void, Never>?
    private var todayLinkTask: Task<Void, Never>?
    private var todayLinkOverlaySequence: UInt64 = 0
    private var selectionAtScanStart: String?
    private var pendingScanBanner: RefsBanner?
    private var scanNoticeSeen = false

    private struct TodayLinkOverlay {
        let writeGeneration: UInt64
        let name: String
        var refreshGeneration: UInt64
        var snapshotGeneration: UInt64
        var refreshPending: Bool
    }

    private enum ReparentHiddenCompletion {
        case completion(status: String, hint: String?, canMoveBack: Bool)
        case moveBackFailure(RefsReparentFailure)
    }

    public init(
        library: RefsLibrary,
        opener: RefsOpening,
        highlights: RefsHighlightsLocating,
        pasteboard: RefsPasteboardWriting = SystemRefsPasteboard(),
        tabs: HighlightsTabsSession? = nil,
        isAdHocSigned: @escaping () -> Bool = { false },
        imageProvider: RefsAnnotationImageProviding? = nil,
        now: @escaping () -> Date = { Date() }
    ) {
        self.library = library
        self.opener = opener
        self.highlights = highlights
        self.pasteboard = pasteboard
        self.now = now
        self.arrivals = RefsArrivalTracker(knownIDs: library.items.map(\.id))
        tabsSession =
            tabs
            ?? HighlightsTabsSession(
                reader: UnavailableHighlightsTabsReader()
            )
        self.isAdHocSigned = isAdHocSigned
        let initialListing = RefsRanker.listing(
            library.items,
            query: "",
            scope: .all,
            order: .ranked,
            signals: library.signals
        )
        listing = initialListing
        rankedItemIDs = Set(library.items.map(\.id))
        selectedID = RefsSelectionPolicy.initial(in: initialListing)
        inspectorLoader = RefsInspectorLoader(
            library: library,
            images: imageProvider
        )
        inspectorLoader.shouldHydrate = { [weak self] in self?.panelIsVisible() ?? false }
        inspectorLoader.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &subscriptions)
        let itemsSubscription = library.$items.sink { [weak self] _ in
            self?.scheduleLibraryDidPublish()
        }
        let signalsSubscription = library.$signals.sink { [weak self] _ in
            self?.scheduleLibraryDidPublish()
        }
        itemsSubscription.store(in: &subscriptions)
        signalsSubscription.store(in: &subscriptions)
        library.$todayRefreshGeneration.sink { [weak self] _ in
            self?.scheduleLibraryDidPublish()
        }.store(in: &subscriptions)
        library.$dailySupport.dropFirst().sink { [weak self] _ in
            self?.scheduleLibraryDidPublish()
        }.store(in: &subscriptions)
        Publishers.MergeMany([
            $copyCard.map { _ in () }.eraseToAnyPublisher(),
            $renameCard.map { _ in () }.eraseToAnyPublisher(),
            $todayLinkCard.map { _ in () }.eraseToAnyPublisher(),
            $reparentCard.map { _ in () }.eraseToAnyPublisher(),
            $scopeFilterCard.map { _ in () }.eraseToAnyPublisher(),
            $moveBackOffer.map { _ in () }.eraseToAnyPublisher(),
        ]).sink { [weak self] in
            self?.retryDeferredDailyJoin()
        }.store(in: &subscriptions)
        library.$snapshotRefreshGeneration.dropFirst().sink { [weak self] _ in
            Task { @MainActor in self?.refreshInspectorAfterLibraryRefresh() }
        }.store(in: &subscriptions)
        inspectorLoader.$content.sink { [weak self] content in
            self?.clampRevealedPage(to: content)
            self?.tryFireHighlightsKeyFocus(contentSnapshot: content)
        }.store(in: &subscriptions)
        library.$refreshState.sink { [weak self] _ in
            Task { await self?.refreshStateDidChange() }
        }.store(in: &subscriptions)
        library.onScanStarted = { [weak self] origin, isFollowUp in
            guard let self else { return }
            self.renameStatus = nil
            if isFollowUp, origin.isHighlightsSave {
                self.prepareForScan()
            }
        }
        library.onScanFinished = { [weak self] outcome, origin in
            self?.scanDidFinish(outcome, origin: origin)
        }
    }

    /// Whether a scan is running on the library lane.
    public var isScanning: Bool {
        if case .scanning = library.scanState {
            return true
        }
        return false
    }

    /// When the running scan started, or nil when idle.
    public var scanStartedAt: Date? {
        if case .scanning(let startedAt) = library.scanState {
            return startedAt
        }
        return nil
    }

    /// Requests a scan from Bob Refs or from a save observed in
    /// Highlights. Panel-key requests keep their current busy behavior;
    /// Highlights-save requests coalesce one follow-up behind busy work.
    public func requestScan(origin: RefsScanOrigin) {
        switch origin {
        case .panelKey:
            guard !isScanning else { return }
            prepareForScan()
            _ = library.requestScan(queueIfBusy: false, origin: origin)
        case .highlightsSave:
            switch library.requestScan(queueIfBusy: true, origin: origin) {
            case .started:
                prepareForScan()
            case .queued:
                break
            case .ignored:
                break
            }
        }
    }

    /// Flushes `editor_active` holds from a targeted Highlights save when
    /// Highlights is no longer frontmost, and remembers an in-flight save
    /// so its later hold can retry without another activation cycle.
    func highlightsBecameInactive() {
        library.highlightsBecameInactive()
    }

    /// Cancels a pending inactive flush so a later hold is not retried
    /// while Highlights is frontmost again.
    func highlightsBecameActive() {
        library.highlightsBecameActive()
    }

    /// Flushes `editor_active` holds from a targeted Highlights save when
    /// Highlights is no longer frontmost.
    func flushHeldEditorActiveScans() {
        library.flushHeldEditorActiveScans()
    }

    private func prepareForScan() {
        if let current = banner, Self.isScanBanner(current) {
            banner = nil
        }
        scanNotice = nil
        scanNoticeSeen = false
        pdfUpdateFooterClauses = []
        selectionAtScanStart = selectedID
    }

    /// Called by the controller from `hide()`, after `orderOut`.
    /// Clears the scan notice once it has been seen.
    public func panelDidHide() {
        library.panelVisibilityDidChange(false)
        visibleArrivalDeadline = nil
        clearPendingHighlightsCopy()
        closeCopyCard()
        if !isLinkingToday {
            closeTodayLinkCard()
        }
        // A failed rename card survives hiding so the next presentation
        // can re-show its inline error.
        if !isRenaming, renameCard?.isFailed != true {
            closeRenameCard()
        }
        // A failed Change Parent card survives hiding like a failed
        // rename, so an apply or move-back that finishes hidden stays
        // reviewable on return.
        if !isReparenting, !isMoveBackRunning, reparentCard?.isFailed != true {
            closeChangeParentCard()
        }
        closeScopeFilterCard()
        if scanNoticeSeen {
            scanNotice = nil
            scanNoticeSeen = false
        }
        highlightsKeyFocusArmed = false
        inspectorFocus = nil
    }

    /// The Today Pomodoro name for an id, or nil when the row is not
    /// in Today. An empty name reads "NOW" in the pill. The join runs
    /// through the row's located task, so two references sharing one
    /// parent note do not both claim the pill.
    public func pomodoroName(for id: String) -> String? {
        if let overlay = todayLinkOverlay[id],
            library.todayRefreshGeneration <= overlay.refreshGeneration
        {
            return overlay.name
        }
        guard let item = library.item(id: id) else {
            return nil
        }
        return library.signals.today.entry(for: item)?.pomodoroName
    }

    /// The selected item, or nil when nothing is selected.
    public var selectedItem: RefItem? {
        guard let selectedID else {
            return nil
        }
        return library.item(id: selectedID)
    }

    /// The tab metadata for each row in the latest Tabs listing.
    public var openTabsByID: [String: RefsOpenTab] {
        tabsListing?.tabs ?? [:]
    }

    private var selectedOpenTab: RefsOpenTab? {
        guard let selectedID else { return nil }
        return openTabsByID[selectedID]
    }

    /// Restores the remembered view on ordinary shows, except when a newly
    /// added reference is pending: then the show resets to fresh-launch
    /// defaults and selects that reference. Scan-result shows start from
    /// fresh-launch defaults. A `.highlightsTabs` or `.highlightsCopy`
    /// show resets to those defaults with Tabs on. A `.panelSwitch` show
    /// always restores the remembered view and never resets for a pending
    /// arrival. Per-show cards, banners, and presentation animation are
    /// still handled here.
    public func prepareForPresentation(source: RefsPresentationSource = .library) {
        presentationCount += 1
        selectedRowRect = nil
        renameStatus = nil
        if isMutationBusy {
            return
        }
        library.dropEndedDay()
        closeCopyCard()
        if !source.isHighlightsCopySession {
            clearPendingHighlightsCopy()
        }
        // A failed rename card is re-presented with its inline error and
        // draft instead of closed; refocus its field.
        let replayingFailedRename = renameCard?.isFailed == true
        if replayingFailedRename {
            renameCardGeneration &+= 1
        } else {
            closeRenameCard()
        }
        // A failed Change Parent card is re-presented with its inline
        // error instead of closed; refocus its field.
        let replayingFailedReparent = reparentCard?.isFailed == true
        if replayingFailedReparent {
            reparentCardGeneration &+= 1
        } else {
            closeChangeParentCard()
        }
        closeScopeFilterCard()
        heldTabsOpen = false
        pendingClosedTab = nil
        preserveTabsSelectionOnNextSnapshot = false
        banner = nil
        pendingOpen = nil

        if source.isHighlightsKeySession {
            stashHighlightsKeySessionIfNeeded()
        } else if !replayingFailedRename {
            restoreHighlightsKeySessionIfNeeded()
        }

        switch source {
        case .library:
            if !replayingFailedRename,
                arrivals.hasQualifying(
                    item: { library.item(id: $0) },
                    signals: library.signals
                )
            {
                resetForArrival()
            } else {
                restoreLastViewForPresentation()
                if !replayingFailedRename {
                    arrivals.clearPending()
                }
            }
            visibleArrivalDeadline = now().addingTimeInterval(
                RefsArrivalTracker.visibleGraceSeconds
            )
        case .highlightsTabs:
            // The Highlights Tabs key always starts fresh, as after Ctrl-C,
            // with Tabs on. Pending arrivals stay deferred to the next
            // ordinary show.
            resetToDefaults(tabs: true, announcement: nil)
        case .highlightsCopy(let entry):
            armPendingHighlightsCopy(entry: entry)
            resetToDefaults(tabs: true, announcement: nil)
        case .highlightsTaskFallback(let message):
            // Same fresh Tabs show as Command-T, plus the reason the
            // headless task open did not happen. Setting the banner after
            // the reset matters: the reset clears it. The Tabs load that
            // follows never clears a banner, so the reason stays visible.
            resetToDefaults(tabs: true, announcement: nil)
            if let message {
                banner = RefsBanner(kind: .warning, message: message, actions: [])
            }
        case .scanResults:
            resetToDefaults(tabs: false)
            arrivals.clearPending()
            visibleArrivalDeadline = nil
        case .panelSwitch:
            // A switch keeps the remembered view even when a qualifying
            // arrival is pending: the fresh listing already contains the new
            // reference at its ranked place, so it joins without moving the
            // selection. Clearing pending keeps a later `.library` show from
            // resetting, and a nil deadline keeps an arrival that lands while
            // the switched-to panel is open on the join path.
            restoreLastViewForPresentation()
            arrivals.clearPending()
            visibleArrivalDeadline = nil
        }

        if let pending = pendingScanBanner {
            banner = pending
            pendingScanBanner = nil
        }
        replayHiddenReparentCompletion()
        if scanNotice != nil, !scanNoticeSeen {
            scanNoticeSeen = true
        }
        inspectorRequested()
    }

    private func restoreLastViewForPresentation() {
        guard tabsFilter else {
            tabsState = .off
            if !leaveUnsupportedDaily() {
                freshListingKeepingSelection(fallsBackToFirst: true)
            }
            return
        }
        restoreTabsForPresentation()
    }

    private func restoreTabsForPresentation() {
        let preservingSelection = !tabsSelectionConsumed
        tabsSelectionConsumed = false
        tabsState = .loading
        rebuildTabsListing(preservingSelection: preservingSelection)
        beginTabsRefresh(preservingSelection: preservingSelection)
    }

    private func stashHighlightsKeySessionIfNeeded() {
        guard highlightsKeySession == nil else { return }
        let inspectorOffset: CGFloat? = {
            guard let place = inspectorPlace,
                place.id == selectedID,
                place.generation == inspectorGeneration,
                place.offset.isFinite
            else { return nil }
            return place.offset
        }()
        highlightsKeySession = RefsRememberedView(
            query: query,
            scope: scope,
            scopeFilter: scopeFilter,
            listOrder: listOrder,
            tabsFilter: tabsFilter,
            selectedID: selectedID,
            revealedPageID: revealedPageID,
            revealedPage: revealedPage,
            inspectorOffset: inspectorOffset,
            listOffset: listOffset
        )
        highlightsKeyFocusArmed = false
        inspectorFocus = nil
    }

    private func restoreHighlightsKeySessionIfNeeded() {
        guard let stash = highlightsKeySession else { return }
        highlightsKeySession = nil
        highlightsKeyFocusArmed = false
        inspectorFocus = nil
        query = stash.query
        scope = stash.scope
        scopeFilter = stash.scopeFilter
        listOrder = stash.listOrder
        if stash.tabsFilter {
            tabsFilter = true
        } else if tabsFilter {
            leaveTabsFilter()
        }
        selectedID = stash.selectedID
        revealedPageID = stash.revealedPageID
        revealedPage = stash.revealedPage
        inspectorGeneration &+= 1
        if let selected = stash.selectedID, let offset = stash.inspectorOffset {
            inspectorPlace = (selected, inspectorGeneration, offset)
        } else {
            inspectorPlace = nil
        }
        listRestoreOffset = stash.listOffset
        listRestoreGeneration &+= 1
        tabsSelectionConsumed = false
        preserveTabsSelectionOnNextSnapshot = stash.tabsFilter
    }

    /// Reports the list's top-relative scroll offset without publishing,
    /// matching `noteInspectorOffset`.
    public func noteListOffset(_ offset: CGFloat) {
        guard offset.isFinite else { return }
        listOffset = offset
    }

    private func updateHighlightsKeyFocusArming() {
        guard highlightsKeySession != nil else {
            highlightsKeyFocusArmed = false
            return
        }
        guard let selectedID, let tab = tabsListing?.tabs[selectedID], tab.isCurrent else {
            highlightsKeyFocusArmed = false
            inspectorFocus = nil
            return
        }
        highlightsKeyFocusArmed = true
    }

    private func tryFireHighlightsKeyFocus(
        contentSnapshot: [String: RefsInspectorContent]? = nil
    ) {
        guard highlightsKeySession != nil, highlightsKeyFocusArmed else { return }
        guard tabsState == .loaded else { return }
        guard let selectedID, let tab = tabsListing?.tabs[selectedID],
            tab.isCurrent, let page = tab.pageNumber
        else { return }
        // @Published delivers the new value from willSet, before reads of
        // inspectorLoader.content see it. When called from that publisher,
        // use its snapshot exactly; other callers use the committed cache.
        let contentByID = contentSnapshot ?? inspectorLoader.content
        guard let content = contentByID[selectedID] else { return }
        guard let range = content.feed.focusRange(page: page) else { return }
        var pageState = inspectorNotesPage(for: selectedID)
        if pageState.reveal(through: range.upperBound, total: content.feed.total) {
            revealedPageID = selectedID
            revealedPage = pageState
        }
        let focus = RefsInspectorFocus(
            id: selectedID, index: range.lowerBound, generation: pageState.generation)
        inspectorFocus = focus
        inspectorFocusRequestsSubject.send(focus)
        highlightsKeyFocusArmed = false
    }

    private func resetToDefaults(
        tabs: Bool,
        announcement: String? = "Bob Refs reset"
    ) {
        query = ""
        scope = .all
        scopeFilter = .all
        listOrder = .ranked
        dailyEntry = nil
        dailySelectionLeft = false
        heldTabsOpen = false
        pendingClosedTab = nil
        preserveTabsSelectionOnNextSnapshot = false
        banner = nil
        pendingOpen = nil
        tabsSelectionConsumed = false
        revealedPageID = nil
        revealedPage = nil
        inspectorPlace = nil
        inspectorFocus = nil
        highlightsKeyFocusArmed = false
        inspectorGeneration &+= 1
        listResetGeneration &+= 1
        if tabs {
            tabsFilter = true
            tabsState = .loading
        } else {
            leaveTabsFilter()
        }
        rerankSelectingFirst()
        if tabs {
            beginTabsRefresh(preservingSelection: false)
        }
        if let announcement {
            AccessibilityNotification.Announcement(announcement).post()
        }
    }

    /// Resets to fresh-launch defaults and selects the qualifying arrival
    /// from the latest pending batch. Keeps a banner that is already up.
    private func resetForArrival() {
        // Resetting selects the first row, which marks it seen while the
        // panel is visible. Choose from the original pending batches so
        // that intermediate selection cannot change the arrival target.
        let pendingArrivals = arrivals
        let keptBanner = banner
        resetToDefaults(tabs: false, announcement: nil)
        banner = keptBanner
        if let target = pendingArrivals.target(
            orderedIDs: listing.orderedIDs,
            item: { library.item(id: $0) },
            signals: library.signals
        ) {
            selectedID = target
        }
        let title =
            selectedID.flatMap { library.item(id: $0)?.title.text } ?? "reference"
        AccessibilityNotification.Announcement("New reference: \(title)").post()
        arrivals.clearPending()
    }

    /// Re-ranks on every query edit, selects the first row, and dismisses
    /// any banner.
    public func queryDidChange() {
        visibleArrivalDeadline = nil
        heldTabsOpen = false
        banner = nil
        rerankSelectingFirst()
    }

    /// Sets the query from the search field and re-ranks, in one place so
    /// the typed text always reaches the model.
    public func setQuery(_ query: String) {
        self.query = query
        queryDidChange()
    }

    /// Runs one command. Returns false only when the command had no row to
    /// act on, so the key router can pass the key through. Inspector scroll
    /// commands always consume, including with no selected row.
    @discardableResult
    public func perform(_ command: RefsCommand) -> Bool {
        visibleArrivalDeadline = nil
        switch command {
        case .open(let target):
            return openSelected(target)
        case .move(let step):
            let pageSize = max(visibleRowBudget - 1, 1)
            selectedID = RefsSelectionPolicy.move(
                step,
                from: selectedID,
                in: listing,
                pageSize: pageSize
            )
            return true
        case .setScope(let next):
            scope = next
            rerankSelectingFirst()
            return true
        case .toggleTabs:
            setView(.tabs, on: viewMode != .tabs)
            return true
        case .setTabsFilter(let enabled):
            setView(.tabs, on: enabled)
            return true
        case .resetView:
            if isMutationBusy {
                return true
            }
            resetToDefaults(tabs: false)
            return true
        case .toggleNewest:
            setView(.newest, on: viewMode != .newest)
            return true
        case .setNewest(let enabled):
            setView(.newest, on: enabled)
            return true
        case .toggleDaily:
            setView(.daily, on: viewMode != .daily)
            return true
        case .setDaily(let enabled):
            setView(.daily, on: enabled)
            return true
        case .requestTabsPermission:
            tabsSession.reader.requestTrust()
            beginTabsRefresh(preservingSelection: false)
            return true
        case .closeSelectedTab:
            if isMutationBusy {
                return true
            }
            // Stale closes never scroll and never close another tab.
            guard canCloseSelectedTab, let selectedID else {
                return true
            }
            return closeTab(id: selectedID)
        case .closeTab(let id):
            if isMutationBusy {
                return true
            }
            return closeTab(id: id)
        case .reopenClosedTab:
            if let pendingClosedTab {
                return reopenClosedTab(pendingClosedTab)
            }
            guard let closed = tabsSession.popClosedTab() else {
                return true
            }
            return reopenClosedTab(closed)
        case .escape:
            if pendingHighlightsCopy != nil {
                cancelPendingHighlightsCopy()
                return true
            }
            if todayLinkCard != nil {
                if !isLinkingToday {
                    closeTodayLinkCard()
                }
                return true
            }
            if renameCard != nil {
                if !isRenaming {
                    closeRenameCard()
                }
                return true
            }
            if reparentCard != nil {
                if !isReparenting {
                    closeChangeParentCard()
                }
                return true
            }
            if scopeFilterCard != nil {
                cancelScopeFilterCard()
                return true
            }
            if copyCard != nil {
                closeCopyCard()
                return true
            }
            if isMoveBackRunning {
                return true
            }
            if moveBackOffer != nil {
                clearMoveBackOffer()
                reparentStatus = nil
                return true
            }
            if banner != nil {
                banner = nil
                return true
            }
            hidePanel()
            return true
        case .deleteBackwardOnEmpty:
            guard query.isEmpty else {
                return false
            }
            if viewMode != .library {
                switchView(to: .library)
                return true
            }
            if scopeFilter != .all {
                setScopeFilter(.all)
                return true
            }
            guard scope != .all else {
                return false
            }
            scope = .all
            rerankSelectingFirst()
            return true
        case .refresh:
            // Start the Tabs read synchronously so a close supersedes it; only the
            // library refresh waits for the single-flight `refs-pull` fast-forward.
            // The re-rank flag is set once the pull is done so an arrival during the
            // pull cannot consume ⌘R's re-rank with pre-pull data. A failed or
            // unsupported pull still refreshes.
            if tabsFilter {
                beginTabsRefresh(preservingSelection: true)
            }
            Task { [weak self] in
                await self?.library.pullAndWait()
                self?.pendingRefreshRerank = true
                self?.library.refresh(reason: .manual)
                self?.refreshDailyState()
            }
            return true
        case .select(let id):
            if isMutationBusy {
                return true
            }
            closeRenameCard()
            closeCopyCard()
            guard listing.contains(id: id) else {
                return false
            }
            selectedID = id
            return true
        case .activate(let id):
            if isMutationBusy {
                return true
            }
            closeRenameCard()
            closeCopyCard()
            guard listing.contains(id: id) else {
                return false
            }
            selectedID = id
            return openSelected(.highlights)
        case .showActions:
            if isMutationBusy {
                return true
            }
            closeRenameCard()
            closeCopyCard()
            if let tab = selectedOpenTab, isSynthetic(tab) {
                showNoteActionWarning(for: tab)
                return true
            }
            guard selectedID != nil, selectedItem != nil else {
                return false
            }
            actionsPresenter()
            return true
        case .showCopyCard:
            if isMutationBusy { return true }
            if let tab = selectedOpenTab, isSynthetic(tab) {
                showNoteActionWarning(for: tab)
                return true
            }
            openCopyCard()
            return true
        case .showCopyEntry(let entry):
            if isMutationBusy { return true }
            if let tab = selectedOpenTab, isSynthetic(tab) {
                showNoteActionWarning(for: tab)
                return true
            }
            openCopyCard()
            if let command = entry.seedCommand {
                handleCopyCardCommand(command)
            }
            return true
        case .showRenameCard:
            if isMutationBusy { return true }
            if let tab = selectedOpenTab, isSynthetic(tab) {
                showNoteActionWarning(for: tab)
                return true
            }
            openRenameCard()
            return true
        case .showTodayLinkCard:
            if isMutationBusy { return true }
            if let tab = selectedOpenTab, isSynthetic(tab) {
                showNoteActionWarning(for: tab)
                return true
            }
            openTodayLinkCard()
            return true
        case .showChangeParentCard:
            if isMutationBusy { return true }
            if let tab = selectedOpenTab, isSynthetic(tab) {
                showNoteActionWarning(for: tab)
                return true
            }
            openChangeParentCard()
            return true
        case .showScopeFilterCard:
            if isMutationBusy { return true }
            openScopeFilterCard()
            return true
        case .setScopeFilter(let next):
            setScopeFilter(next)
            return true
        case .toggleNew:
            toggleSelectedNew()
            return true
        case .scan:
            requestScan(origin: .panelKey)
            return true
        case .scrollInspector(let direction):
            highlightsKeyFocusArmed = false
            inspectorFocus = nil
            inspectorScrollSubject.send(direction)
            return true
        case .consume:
            return true
        }
    }

    private static func isScanBanner(_ banner: RefsBanner) -> Bool {
        if banner.actions.contains(.scanAgain) {
            return true
        }
        return banner.kind == .warning && banner.actions == [.copyDiagnostic]
    }

    /// The snapshot refresh state the footer reads.
    public var refreshState: RefsRefreshState {
        library.refreshState
    }

    /// Whether any snapshot — cached or refreshed — has loaded.
    public var hasSnapshot: Bool {
        library.hasSnapshot
    }

    /// When the last snapshot refresh succeeded.
    public var lastSuccessAt: Date? {
        library.lastSuccessAt
    }

    /// Refreshes when the snapshot is older than `maxAge`. The panel
    /// controller calls this on every show.
    public func refreshIfStale(maxAge: TimeInterval = 60) {
        library.refreshIfStale(maxAge: maxAge)
    }

    /// Background refresh for every panel open: Today uses the shared
    /// five-second show window while the snapshot keeps its 60 s staleness
    /// rule. Also starts a throttled `refs-pull` fast-forward so references
    /// pushed from athena or apollo show up without waiting for the 15 s
    /// LaunchAgent. Never blocks presentation.
    public func refreshForOpen(maxAge: TimeInterval = 60) {
        library.requestTodayForPanelOpen()
        library.requestPullForPanelOpen()
        library.refreshIfStale(maxAge: maxAge, includeToday: false)
    }

    /// Lets the library defer relevant watcher refreshes while its window
    /// is hidden, then refresh once when it returns.
    public func panelDidShow() {
        library.panelVisibilityDidChange(true)
    }

    /// Turns one view on, or back to the library when it is the one on.
    private func setView(_ view: RefsViewMode, on enabled: Bool) {
        if !enabled {
            if viewMode == view {
                switchView(to: .library)
            }
        } else if view == .daily {
            enterDaily()
        } else {
            switchView(to: view)
        }
    }

    /// The only switch between library, Newest, Tabs, and Daily, so two can
    /// never be on together. Query and scopes stay, and the first row is
    /// selected.
    private func switchView(to next: RefsViewMode) {
        let previous = viewMode
        guard next != previous else { return }
        heldTabsOpen = false
        banner = nil
        dailyEntry = nil
        dailySelectionLeft = false
        if previous == .tabs {
            leaveTabsFilter()
        }
        switch next {
        case .library:
            listOrder = .ranked
        case .newest:
            listOrder = .newest
        case .daily:
            listOrder = .daily
        case .tabs:
            listOrder = .ranked
            tabsFilter = true
            tabsState = .loading
            preserveTabsSelectionOnNextSnapshot = false
            rebuildTabsListing(preservingSelection: false)
            beginTabsRefresh(preservingSelection: false)
            return
        }
        rerankSelectingFirst()
        switch next {
        case .newest:
            AccessibilityNotification.Announcement("Newest first").post()
        case .daily:
            AccessibilityNotification.Announcement(
                RefsDailyPresentation.onAnnouncement
            ).post()
        case .library where previous != .tabs:
            AccessibilityNotification.Announcement("Library sections").post()
        case .library, .tabs:
            break
        }
    }

    /// Shows today's saved rows at once, or loading rows while Bob answers.
    /// A Bob already known to lack Daily keeps the current view; the same
    /// press asks again, so an updated Bob works on the next one.
    private func enterDaily() {
        guard viewMode != .daily else { return }
        let isSettled = !library.isRefreshingToday
        let entry = DailyEntry(
            view: viewMode,
            selectedID: selectedID,
            replyGeneration: library.todayRefreshGeneration
        )
        library.requestTodayForPanelOpen()
        if library.dailySupport == .unsupported, isSettled {
            banner = Self.olderBobDailyBanner
            return
        }
        switchView(to: .daily)
        dailyEntry = entry
    }

    /// Returns to the view ⌘D replaced once a reply shows this Bob has no
    /// Daily. A reply from before the press never counts.
    private func leaveUnsupportedDaily() -> Bool {
        guard viewMode == .daily, library.dailySupport == .unsupported,
            dailyEntry?.replyGeneration != library.todayRefreshGeneration
        else {
            return false
        }
        let entry = dailyEntry
        switchView(to: entry?.view ?? .library)
        if let previous = entry?.selectedID, listing.contains(id: previous) {
            selectedID = previous
            preserveTabsSelectionOnNextSnapshot = tabsFilter
        }
        banner = Self.olderBobDailyBanner
        return true
    }

    private static let olderBobDailyBanner = RefsBanner(
        kind: .warning, message: RefsDailyPresentation.olderBobBanner, actions: []
    )

    /// What the empty Daily list says.
    public var dailyEmptyState: RefsDailyPresentation.EmptyState {
        let links = library.signals.today.daily?.rowsByRef ?? [:]
        let route: String? =
            if case .route(let route) = scopeFilter { route } else { nil }
        return RefsDailyPresentation.emptyState(
            state: dailyState,
            query: query,
            kindLabel: scope == .all ? nil : scope.label,
            route: route,
            totalCount: listing.totalCount,
            hiddenByScope: library.items.contains { links[$0.id] != nil }
        )
    }

    /// Drops the Tabs filter without re-ranking, so the caller's re-rank is
    /// the only one.
    private func leaveTabsFilter() {
        tabsFilter = false
        tabsRefreshGeneration &+= 1
        tabsState = .off
        preserveTabsSelectionOnNextSnapshot = false
    }

    /// Starts a trusted, one-shot tab read. The reader itself never prompts.
    private func beginTabsRefresh(preservingSelection: Bool) {
        guard tabsFilter else { return }
        tabsRefreshGeneration &+= 1
        let requestGeneration = tabsRefreshGeneration
        preserveTabsSelectionOnNextSnapshot = preservingSelection
        guard tabsSession.reader.isTrusted() else {
            heldTabsOpen = false
            matchedTabs = []
            tabsHighlightsIsFrontmost = false
            tabsState = .needsPermission(adHoc: isAdHocSigned())
            rebuildTabsListing(preservingSelection: false)
            resolvePendingHighlightsCopy()
            return
        }
        tabsState = .loading
        let session = tabsSession
        Task { [weak self] in
            let result = await session.refresh()
            guard let self,
                self.tabsFilter,
                self.tabsRefreshGeneration == requestGeneration,
                let result
            else {
                return
            }
            self.applyTabsReadResult(result)
        }
    }

    private func applyTabsReadResult(_ result: HighlightsTabsReadResult) {
        switch result {
        case .notRunning:
            matchedTabs = []
            tabsHighlightsIsFrontmost = false
            tabsState = .notRunning
            heldTabsOpen = false
            rebuildTabsListing(preservingSelection: false)
        case .notTrusted:
            matchedTabs = []
            tabsHighlightsIsFrontmost = false
            tabsState = .needsPermission(adHoc: isAdHocSigned())
            heldTabsOpen = false
            rebuildTabsListing(preservingSelection: false)
        case .failed(let message):
            let hasStaleRows = !listing.orderedIDs.isEmpty
            tabsState = .failed(message: message, hasStaleRows: hasStaleRows)
            heldTabsOpen = false
            if !hasStaleRows {
                rebuildTabsListing(preservingSelection: false)
            }
        case .snapshot(let snapshot):
            tabsHighlightsIsFrontmost = snapshot.highlightsIsFrontmost
            matchedTabs = HighlightsTabMatcher.match(
                snapshot,
                items: library.items,
                vaultRoot: library.vaultRootURL
            )
            tabsState = matchedTabs.isEmpty ? .noDocuments : .loaded
            let preserve = preserveTabsSelectionOnNextSnapshot
            preserveTabsSelectionOnNextSnapshot = false
            // A changed selection arms and tries the focus in selectedID's
            // didSet; re-arming here after that one-shot fire would deliver
            // the same focus twice when the content was already cached.
            rebuildTabsListing(preservingSelection: preserve)
            tryFireHighlightsKeyFocus()
            if heldTabsOpen {
                heldTabsOpen = false
                if selectedID != nil {
                    _ = perform(.open(.highlights))
                }
            }
        }
        resolvePendingHighlightsCopy()
    }

    private func rebuildTabsListing(preservingSelection: Bool) {
        let keep = preservingSelection ? selectedID : nil
        rankedItemIDs = Set(library.items.map(\.id))
        let ranked = RefsTabsRanker.listing(
            tabs: matchedTabs.filter { !closingRowIDs.contains($0.rowID) },
            items: library.items,
            query: query,
            scope: scope,
            scopeFilter: scopeFilter,
            signals: library.signals,
            recency: tabsSession.recency,
            highlightsIsFrontmost: tabsHighlightsIsFrontmost
        )
        tabsListing = ranked
        listing = ranked.listing
        unavailableIDs = []
        if let keep, listing.contains(id: keep) {
            selectedID = keep
        } else {
            selectedID = ranked.preselectedID
        }
    }

    private func closeTab(id: String) -> Bool {
        guard canCloseTab(id: id),
            listing.contains(id: id),
            let tab = tabsListing?.tabs[id]
        else {
            return false
        }

        // Clean up non-running cards like the surrounding row actions;
        // the dispatch guards above keep an in-flight vault write alive.
        closeRenameCard()
        closeTodayLinkCard()
        closeCopyCard()

        let nextSelection = RefsSelectionPolicy.afterRemoving(id, in: listing)
        let title = rowContent(for: id)?.title ?? tab.fileName
        let reopen: RefsClosedTab?
        if let itemID = tab.itemID,
            let item = library.item(id: itemID),
            let url = library.pdfURL(for: item)
        {
            reopen = RefsClosedTab(
                title: item.title.text,
                fileName: tab.fileName,
                url: url,
                itemID: item.id
            )
        } else if let path = tab.documentPath {
            reopen = RefsClosedTab(
                title: tab.fileName,
                fileName: tab.fileName,
                url: URL(fileURLWithPath: path),
                itemID: nil
            )
        } else {
            reopen = nil
        }

        closingRowIDs.insert(id)
        let updateListing = {
            self.rebuildTabsListing(preservingSelection: false)
            if let nextSelection,
                self.listing.contains(id: nextSelection)
            {
                self.selectedID = nextSelection
            }
        }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            updateListing()
        } else {
            withAnimation(.snappy(duration: 0.2)) {
                updateListing()
            }
        }
        AccessibilityNotification.Announcement(
            RefsTabClosePresentation.announcement(
                title: title,
                countText: tabsCountText
            )
        ).post()

        closeQueue.append(PendingTabClose(tab: tab, title: title, reopen: reopen))
        startCloseWorkerIfNeeded()
        return true
    }

    /// Narrow test seam: how many close workers have started, and
    /// whether the queue is fully idle. Tests use these to prove a
    /// drained queue stops instead of chaining empty workers.
    var closeWorkerLaunchCountForTests = 0
    var rowContentEvaluationsForTests = 0
    var rowRenderProbeForTests: RefsRowRenderProbe?
    var isCloseIdleForTests: Bool {
        closeQueue.isEmpty && closeWorker == nil
    }

    private func startCloseWorkerIfNeeded() {
        guard closeWorker == nil, !closeQueue.isEmpty else { return }
        let requestGeneration = tabsRefreshGeneration
        closeWorkerLaunchCountForTests += 1
        closeWorker = Task { [weak self] in
            guard let self else { return }
            while let next = self.takeNextClose() {
                let outcome = await self.tabsSession.close(
                    next.tab,
                    reopen: next.reopen
                )
                self.finishClose(next, outcome: outcome)
            }
            // Settle a refresh superseded by a close, but never a fresh
            // read that started after this worker batch.
            if self.tabsFilter, self.tabsState == .loading,
                self.tabsRefreshGeneration == requestGeneration
            {
                self.tabsState = self.matchedTabs.isEmpty ? .noDocuments : .loaded
            }
            self.closeWorker = nil
            if !self.closeQueue.isEmpty {
                self.startCloseWorkerIfNeeded()
            }
        }
    }

    private func takeNextClose() -> PendingTabClose? {
        guard !closeQueue.isEmpty else { return nil }
        return closeQueue.removeFirst()
    }

    private func finishClose(
        _ pending: PendingTabClose,
        outcome: HighlightsTabCloseOutcome
    ) {
        closingRowIDs.remove(pending.tab.rowID)
        switch outcome {
        case .closed(let snapshot):
            applyCloseSnapshot(snapshot)
            let toast = RefsTabClosePresentation.toast(
                title: pending.title,
                canReopen: pending.reopen != nil
            )
            if panelIsVisible() {
                tabCloseCompletion(toast)
            }
        case .closedLast(let highlightsQuit):
            matchedTabs = []
            tabsHighlightsIsFrontmost = false
            closingRowIDs.removeAll()
            tabsState = .noDocuments
            if tabsFilter {
                rebuildTabsListing(preservingSelection: false)
            }
            AccessibilityNotification.Announcement(
                RefsTabClosePresentation.lastAnnouncement(
                    title: pending.title,
                    highlightsQuit: highlightsQuit
                )
            ).post()
            if panelIsVisible() {
                tabCloseDismisser()
            }
            tabCloseCompletion(
                RefsTabClosePresentation.lastToast(
                    title: pending.title,
                    highlightsQuit: highlightsQuit
                )
            )
        case .alreadyClosed:
            matchedTabs.removeAll { $0.rowID == pending.tab.rowID }
            if tabsFilter {
                beginTabsRefresh(preservingSelection: true)
            }
        case .notRunning:
            matchedTabs = []
            tabsHighlightsIsFrontmost = false
            heldTabsOpen = false
            tabsState = .notRunning
            if tabsFilter {
                rebuildTabsListing(preservingSelection: false)
            }
        case .notTrusted:
            matchedTabs = []
            tabsHighlightsIsFrontmost = false
            heldTabsOpen = false
            tabsState = .needsPermission(adHoc: isAdHocSigned())
            if tabsFilter {
                rebuildTabsListing(preservingSelection: false)
            }
        case .needsAttention:
            if panelIsVisible() {
                hidePanel()
            }
            if tabsFilter {
                beginTabsRefresh(preservingSelection: true)
            }
        case .failed:
            if tabsFilter {
                rebuildTabsListing(preservingSelection: false)
                if listing.contains(id: pending.tab.rowID) {
                    selectedID = pending.tab.rowID
                }
                if panelIsVisible() {
                    banner = RefsBanner(
                        kind: .error,
                        message: RefsTabClosePresentation.failureMessage(
                            title: pending.title
                        ),
                        actions: []
                    )
                }
                beginTabsRefresh(preservingSelection: true)
            }
        }
    }

    private func applyCloseSnapshot(_ snapshot: HighlightsTabsSnapshot) {
        tabsHighlightsIsFrontmost = snapshot.highlightsIsFrontmost
        matchedTabs = HighlightsTabMatcher.match(
            snapshot,
            items: library.items,
            vaultRoot: library.vaultRootURL
        )
        tabsState = matchedTabs.isEmpty ? .noDocuments : .loaded
        heldTabsOpen = false
        if tabsFilter {
            rebuildTabsListing(preservingSelection: true)
        }
    }

    private var tabsCountText: String {
        let isSearch: Bool
        if case .search = listing.mode {
            isSearch = true
        } else {
            isSearch = false
        }
        return RefsTabsCount.text(
            shown: listing.orderedIDs.count,
            total: listing.totalCount,
            isSearch: isSearch
        )
    }

    private func isSynthetic(_ tab: RefsOpenTab) -> Bool {
        tab.match == .collision || tab.match == .none
    }

    private func showNoteActionWarning(for tab: RefsOpenTab) {
        let message: String
        if tab.match == .collision {
            message =
                "“\(tab.fileName)” matches \(tab.candidateIDs.count) notes — press ⌘T and search to act on one."
        } else {
            message = "“\(tab.fileName)” isn't in your library."
        }
        banner = RefsBanner(kind: .warning, message: message, actions: [])
    }

    private func selectOpenTab(_ tab: RefsOpenTab) -> Bool {
        hidePanel()
        let session = tabsSession
        Task { [weak self] in
            let result = await session.select(tab)
            guard let self else { return }
            switch result {
            case .selected:
                self.tabsSelectionConsumed = true
            case .notFound:
                self.panelRepresenter()
                self.banner = RefsBanner(
                    kind: .warning,
                    message: "That tab was closed in Highlights.",
                    actions: []
                )
            case .notRunning:
                self.tabsState = .notRunning
                self.panelRepresenter()
                self.banner = RefsBanner(
                    kind: .warning,
                    message: "Highlights isn't running.",
                    actions: []
                )
            case .notTrusted:
                self.tabsState = .needsPermission(adHoc: self.isAdHocSigned())
                self.panelRepresenter()
            case .failed:
                self.panelRepresenter()
                self.banner = RefsBanner(
                    kind: .error,
                    message: "Couldn't switch to that tab in Highlights.",
                    actions: []
                )
            }
        }
        return true
    }

    /// The current library signals (Today, open stats, Spotlight
    /// facts, missing PDFs). The inspector reads these at render time.
    public var signals: RefsSignals {
        library.signals
    }

    /// The library, for design previews that reshape the snapshot
    /// after installing canned state (an unavailable-row render drops
    /// an id through this, so the frozen listing keeps it dimmed).
    var previewLibrary: RefsLibrary {
        library
    }

    /// The list and inspector content for one frozen row, or nil when the
    /// id is not in the listing.
    public func rowContent(for id: String) -> RefsRowContent? {
        rowContentEvaluationsForTests += 1
        guard listing.contains(id: id) else {
            return nil
        }
        let signals = library.signals
        let match = listing.matches[id]
        let section = listing.sectionKind(for: id)
        let openTab = tabsFilter ? tabsListing?.tabs[id] : nil
        if let openTab, isSynthetic(openTab) {
            let candidates = openTab.candidateIDs.compactMap { candidateID in
                library.item(id: candidateID)
            }
            let caption =
                openTab.match == .none
                ? "Not in your library"
                : "Matches \(openTab.candidateIDs.count) notes"
            return RefsRowContent(
                item: nil,
                openTab: openTab,
                candidateItems: candidates,
                title: openTab.fileName,
                caption: caption,
                whyHere: openTab.isCurrent ? "Current tab in Highlights" : "Open in Highlights",
                match: match,
                section: section,
                isNew: false,
                isMissingPDF: false,
                isUnavailable: false
            )
        }
        guard let item = library.item(id: id) else {
            return RefsRowContent(
                item: nil,
                openTab: openTab,
                title: listing.unavailableItems[id]?.title.text ?? id,
                caption: "No longer in your library",
                whyHere: "No longer in your library",
                match: nil,
                section: section,
                isNew: false,
                isMissingPDF: false,
                isUnavailable: true
            )
        }
        let dailyRow = listing.dailyRows[id]
        let captioned = RefsCaption.captionWithMatch(
            for: item, in: section, signals: signals, match: match, daily: dailyRow
        )
        return RefsRowContent(
            item: item,
            openTab: openTab,
            title: item.title.text,
            caption: captioned.text,
            captionMatch: captioned.matchRange,
            whyHere: RefsExplanation.whyHere(item, listing: listing, signals: signals),
            match: match,
            section: section,
            dailyRow: dailyRow,
            isNew: RefsRanker.isNew(item, signals: signals),
            isMissingPDF: signals.missingPDFs.contains(id),
            isUnavailable: unavailableIDs.contains(id)
        )
    }

    /// Trailing hint on the NEW header while the selection is a row of
    /// that frozen section. Visual only.
    public var newSectionHint: String? {
        guard let selectedID, listing.sectionKind(for: selectedID) == .new else {
            return nil
        }
        guard let item = library.item(id: selectedID),
            !listing.unavailableIDs.contains(selectedID)
        else {
            return nil
        }
        return RefsRanker.isNew(item, signals: library.signals)
            ? "⌥N Mark Seen"
            : "⌥N Mark New"
    }

    /// Flips NEW on the selected Ready/Next row in place. Ineligible
    /// rows beep and write nothing. Always consumes ⌥N.
    private func toggleSelectedNew() {
        if isMutationBusy {
            return
        }
        guard let selectedID,
            !listing.unavailableIDs.contains(selectedID),
            library.item(id: selectedID) != nil
        else {
            ineligibleNewFeedback()
            return
        }
        switch library.toggleNew(id: selectedID) {
        case .ineligible:
            ineligibleNewFeedback()
        case .apply(_, let becomesNew):
            AccessibilityNotification.Announcement(
                becomesNew ? "Marked new" : "Marked seen"
            ).post()
        }
    }

    private func ineligibleNewFeedback() {
        beep()
        AccessibilityNotification.Announcement(
            "Only Ready and Next references can be New"
        ).post()
    }

    /// Runs one banner action.
    public func performBannerAction(_ action: RefsBanner.Action) {
        switch action {
        case .tryAgain:
            if let pendingClosedTab {
                _ = openClosedTab(pendingClosedTab)
                return
            }
            guard let pending = pendingOpen else {
                return
            }
            openStored(pending)
        case .openInDefaultApp:
            if let pendingClosedTab {
                openClosedTabInDefaultApp(pendingClosedTab)
                return
            }
            guard let pending = pendingOpen,
                let item = library.item(id: pending.id)
            else {
                return
            }
            openWithDefaultApp(item)
        case .chooseHighlights:
            settingsPresenter()
        case .copyDiagnostic:
            // The load-failed card has no open error behind it, so it
            // copies the refresh failure's bounded message; an open-error
            // banner copies its own diagnostic first.
            if !lastDiagnostic.isEmpty {
                pasteboard.copy(lastDiagnostic)
            } else if case .failed(let message, _) = library.refreshState {
                pasteboard.copy(message)
            }
        case .scanAgain:
            _ = perform(.scan)
        }
    }

    /// Selects `path` when that reference is in the current listing.
    /// Used by open-PDF update notifications. A missing catalog row is a
    /// no-op.
    public func selectCatalogNoteIfPresent(_ path: String) {
        _ = perform(.select(id: path))
    }

    /// Installs footer clauses and the Highlights-needs-you banner from a
    /// scan receipt. Off-setting notifications never reach here; the
    /// banner and clauses stay.
    public func applyPDFUpdateSurface(_ surface: RefsPDFUpdateSurface) {
        pdfUpdateFooterClauses = surface.footerClauses
        if let info = surface.banner {
            let next = Self.pdfBusyBanner(from: info)
            if panelIsVisible() {
                banner = next
            } else {
                pendingScanBanner = next
            }
        } else {
            if let current = banner, Self.isPDFBusyBanner(current) {
                banner = nil
            }
            if let pending = pendingScanBanner, Self.isPDFBusyBanner(pending) {
                pendingScanBanner = nil
            }
        }
    }

    static func pdfBusyBanner(from info: RefsPDFUpdateBanner) -> RefsBanner {
        RefsBanner(
            kind: .warning,
            message: "\(info.title)\n\(info.message)",
            actions: [.scanAgain]
        )
    }

    static func isPDFBusyBanner(_ banner: RefsBanner) -> Bool {
        banner.kind == .warning
            && banner.actions == [.scanAgain]
            && banner.message.hasPrefix("Highlights needs you")
    }

    /// Installs canned state for design tests and previews, skipping
    /// every process.
    public func installForPreviews(
        items: [RefItem],
        signals: RefsSignals,
        query: String,
        scope: RefScope,
        selectedID: String?,
        banner: RefsBanner?,
        refreshState: RefsRefreshState,
        listOrder: RefsListOrder = .ranked,
        dailySupport: RefsDailySupport = .supported,
        scanState: RefsScanState = .idle,
        scanNotice: RefsScanOutcome? = nil,
        inspector: [String: RefsInspectorContent]? = nil,
        thumbnails: [String: NSImage]? = nil,
        images: [String: NSImage] = [:],
        scopeFilter: RefsScopeFilter = .all
    ) {
        library.installSnapshotForPreviews(
            items: items,
            signals: signals,
            refreshState: refreshState,
            dailySupport: dailySupport
        )
        library.installScanStateForPreviews(scanState)
        self.query = query
        self.scope = scope
        self.scopeFilter = scopeFilter
        self.listOrder = listOrder
        if listOrder != .ranked, tabsFilter {
            leaveTabsFilter()
        }
        dailyInputs = (signals.today.daily, items)
        refreshDailyState()
        self.banner = banner
        self.scanNotice = scanNotice
        scanNoticeSeen = scanNotice != nil
        knownItems = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        rankedItemIDs = Set(items.map(\.id))
        if tabsFilter {
            rebuildTabsListing(preservingSelection: false)
        } else {
            listing = RefsRanker.listing(
                items,
                query: query,
                scope: scope,
                scopeFilter: scopeFilter,
                order: listOrder,
                signals: signals
            )
        }
        unavailableIDs = []
        revealedPageID = nil
        revealedPage = nil
        self.selectedID = selectedID
        arrivals = RefsArrivalTracker(knownIDs: items.map(\.id))
        if let inspector {
            inspectorLoader.installContentForPreviews(
                inspector,
                thumbnails: thumbnails ?? [:],
                images: images
            )
        } else {
            inspectorLoader.reset()
        }
    }

    /// Installs a canned tab snapshot and state for previews without invoking a reader.
    /// `closingIDs` hides those rows the same way an in-flight ⌃X does, so
    /// close-views can render a list mid-close.
    public func installTabsForPreviews(
        snapshot: HighlightsTabsSnapshot?,
        state: RefsTabsState,
        frontmost: Bool,
        closingIDs: Set<String> = []
    ) {
        tabsFilter = true
        listOrder = .ranked
        tabsState = state
        tabsHighlightsIsFrontmost = frontmost
        heldTabsOpen = false
        preserveTabsSelectionOnNextSnapshot = false
        closingRowIDs = closingIDs
        if let snapshot {
            matchedTabs = HighlightsTabMatcher.match(
                snapshot,
                items: library.items,
                vaultRoot: library.vaultRootURL
            )
        } else {
            matchedTabs = []
        }
        rebuildTabsListing(preservingSelection: false)
        unavailableIDs = []
    }

    /// Requests inspector hydration for the selected row. The loader
    /// debounces rapid movement and cancels the previous load.
    public func inspectorRequested() {
        guard let item = selectedItem else {
            inspectorLoader.cancel()
            return
        }
        inspectorLoader.request(item)
    }

    private func refreshInspectorAfterLibraryRefresh() {
        guard panelIsVisible(), !isRenaming,
            let selectedID,
            let item = library.item(id: selectedID),
            !inspectorLoader.isPreviewPinned(id: selectedID)
        else {
            return
        }
        inspectorLoader.refresh(item)
    }

    private func clampRevealedPage(
        to contentByID: [String: RefsInspectorContent]
    ) {
        guard let id = revealedPageID,
            var page = revealedPage,
            let content = contentByID[id],
            page.clamp(total: content.feed.total)
        else {
            return
        }
        revealedPage = page
    }

    /// Records the current preview place without publishing a model change.
    public func noteInspectorOffset(id: String, generation: Int, offset: CGFloat) {
        guard selectedID == id,
            generation == inspectorGeneration,
            offset.isFinite
        else {
            return
        }
        inspectorPlace = (id, generation, offset)
    }

    /// The remembered place for the selected reference, when it is still
    /// valid for this inspector generation and is meaningfully below top.
    public func inspectorRestoreOffset(for id: String) -> CGFloat? {
        guard let place = inspectorPlace,
            place.id == id,
            place.generation == inspectorGeneration,
            place.offset > 0.5
        else {
            return nil
        }
        return place.offset
    }

    /// The hydrated inspector content for an id, or nil while it loads.
    public func inspectorContent(for id: String) -> RefsInspectorContent? {
        inspectorLoader.content(for: id)
    }

    /// The inspector thumbnail for an id, or nil while it loads.
    public func inspectorThumbnail(for id: String) -> NSImage? {
        inspectorLoader.thumbnail(for: id)
    }

    /// The revealed-notes page for an id: the stored page when the id
    /// matches, otherwise a fresh page at the current page size.
    public func inspectorNotesPage(for id: String) -> RefsNotesPage {
        if let revealedPage, revealedPageID == id {
            return revealedPage
        }
        return RefsNotesPage(size: notesPageSize)
    }

    /// Reveals the next page of the selected row's highlights.
    /// Returns false unless the selected id has hydrated content that
    /// still hides entries. On success it stores the page, announces
    /// the new count, and emits on `inspectorNoteReveals` for the
    /// controller's follow-tail scroll.
    @discardableResult
    public func revealMoreInspectorNotes() -> Bool {
        guard let id = selectedID,
            let content = inspectorLoader.content(for: id)
        else {
            return false
        }
        var page = inspectorNotesPage(for: id)
        guard let range = page.reveal(total: content.feed.total) else {
            return false
        }
        revealedPageID = id
        revealedPage = page
        let visible = page.visibleCount(total: content.feed.total)
        AccessibilityNotification.Announcement(
            content.feed.revealAnnouncement(visible: visible)
        ).post()
        inspectorNoteRevealsSubject.send(
            RefsInspectorNotesReveal(
                id: id,
                generation: page.generation,
                range: range
            ))
        return true
    }

    /// The ⌘K menu sections for the selected row, or empty when nothing
    /// is selected.
    public func actionsSections() -> [[RefsAction]] {
        guard let item = selectedItem else {
            return []
        }
        let newState: RefsNewMenuState
        if item.state == .ready || item.state == .next {
            newState =
                RefsRanker.isNew(item, signals: library.signals)
                ? .isNew
                : .isNotNew
        } else {
            newState = .none
        }
        return RefsActionsMenu.sections(
            for: item,
            audioURL: library.audioURL(for: item),
            canCloseTab: canCloseTab(id: item.id),
            newState: newState,
            showsChangeParent: reparentCapability.showsAction
        )
    }

    /// Runs one ⌘K menu action for the selected row.
    public func performAction(_ action: RefsAction) {
        switch action {
        case .openHighlights:
            _ = openSelected(.highlights)
        case .openNote:
            _ = openSelected(.note)
        case .openTask:
            _ = openSelected(.task)
        case .reveal:
            _ = openSelected(.reveal)
        case .copy:
            openCopyCard()
        case .rename:
            openRenameCard()
        case .changeParent:
            openChangeParentCard()
        case .linkToday:
            openTodayLinkCard()
        case .markSeen, .markNew:
            _ = perform(.toggleNew)
        case .closeTab:
            guard let selectedID else { return }
            _ = perform(.closeTab(id: selectedID))
        case .openSourceURL(let url):
            _ = NSWorkspace.shared.open(url)
        case .openAgentPage(let url):
            _ = NSWorkspace.shared.open(url)
        case .openNarration(let url):
            _ = NSWorkspace.shared.open(url)
        case .openDefaultApp:
            _ = openSelected(.defaultApp)
        case .filterByScope:
            _ = perform(.showScopeFilterCard)
        case .refreshLibrary:
            perform(.refresh)
        case .scanLibrary:
            _ = perform(.scan)
        }
    }

    /// Buffers one key while Command-Y is waiting for the focused PDF.
    public func bufferPendingHighlightsCopyKey(
        characters: String?,
        keyCode: UInt16,
        modifiers: RefsCopyKeyModifiers
    ) {
        guard isPendingHighlightsCopyArmed else { return }
        updateCopyModifiers(modifiers)
        guard pendingHighlightsCopyBuffer.count < Self.highlightsCopyBufferCap else {
            return
        }
        pendingHighlightsCopyBuffer.append(
            RefsHighlightsCopyBufferedKey(
                characters: characters,
                keyCode: keyCode,
                modifiers: modifiers
            )
        )
    }

    /// Cancels a Command-Y session and leaves the Tabs view.
    public func cancelPendingHighlightsCopy() {
        clearPendingHighlightsCopy()
    }

    /// Test seam: fires the 2 s Command-Y deadline.
    public func pendingHighlightsCopyTimedOut() {
        guard case .finding(_, let entry) = pendingHighlightsCopy else { return }
        failPendingHighlightsCopy(
            "Highlights didn't answer — try \(entry.retryGlyph) again",
            entry: entry
        )
    }

    private func armPendingHighlightsCopy(entry: RefsCopyEntry) {
        pendingHighlightsCopySequence &+= 1
        let token = pendingHighlightsCopySequence
        pendingHighlightsCopyBuffer = []
        pendingHighlightsCopy = .finding(token: token, entry: entry)
        pendingHighlightsCopyDeadlineTask?.cancel()
        let nanoseconds = highlightsCopyDeadlineNanoseconds
        pendingHighlightsCopyDeadlineTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled else { return }
            self?.pendingHighlightsCopyTimedOut()
        }
    }

    private func clearPendingHighlightsCopy() {
        pendingHighlightsCopyDeadlineTask?.cancel()
        pendingHighlightsCopyDeadlineTask = nil
        pendingHighlightsCopyBuffer = []
        pendingHighlightsCopy = nil
    }

    private func failPendingHighlightsCopy(
        _ message: String,
        entry: RefsCopyEntry? = nil
    ) {
        pendingHighlightsCopyDeadlineTask?.cancel()
        pendingHighlightsCopyDeadlineTask = nil
        pendingHighlightsCopyBuffer = []
        pendingHighlightsCopy = .failed(
            message: message,
            entry: entry ?? pendingHighlightsCopy?.entry ?? .card
        )
    }

    private func resolvePendingHighlightsCopy() {
        guard case .finding(_, let entry) = pendingHighlightsCopy else { return }
        switch tabsState {
        case .needsPermission, .notRunning:
            clearPendingHighlightsCopy()
            return
        case .loading, .off:
            return
        case .noDocuments:
            failPendingHighlightsCopy("Highlights has no open document")
            return
        case .failed:
            failPendingHighlightsCopy("Couldn't read Highlights — ⌘R retries")
            return
        case .loaded:
            break
        }

        guard let selectedID, let tab = tabsListing?.tabs[selectedID], tab.isCurrent
        else {
            failPendingHighlightsCopy("Highlights has no open document")
            return
        }
        if tab.match == .collision {
            failPendingHighlightsCopy(
                "Two references match “\(tab.fileName)” — pick one, then \(entry.retryGlyph)",
                entry: entry
            )
            return
        }
        if tab.match == .none || tab.itemID == nil {
            failPendingHighlightsCopy(
                "“\(tab.fileName)” isn't in your Bob library"
            )
            return
        }

        let buffer = pendingHighlightsCopyBuffer
        let optionHeld = copyAlternatesActive
        clearPendingHighlightsCopy()
        openCopyCard(optionHeld: optionHeld)
        guard copyCard != nil else {
            failPendingHighlightsCopy("Couldn't read Highlights — ⌘R retries", entry: entry)
            return
        }
        if let command = entry.seedCommand {
            handleCopyCardCommand(command)
        }
        for event in buffer {
            handleCopyCardKey(
                characters: event.characters,
                keyCode: event.keyCode,
                modifiers: event.modifiers
            )
        }
    }

    /// Resolves the focused Highlights PDF without showing Bob Refs and
    /// opens its reading task directly. Bob Refs appears only when the
    /// task cannot open (the coordinator shows `.highlightsTaskFallback`).
    public func openFocusedHighlightsTask() async -> RefsHighlightsTaskOutcome {
        // A repeated press never opens the task twice.
        guard !highlightsTaskInFlight else { return .dropped }
        highlightsTaskInFlight = true
        defer { highlightsTaskInFlight = false }
        // The Tabs permission card is the explanation; never prompt.
        guard tabsSession.reader.isTrusted() else { return .fallback(message: nil) }
        // Tabs shows its loading state; do not claim the PDF is unmapped.
        guard library.lastSuccessAt != nil else { return .fallback(message: nil) }
        let presentedBefore = presentationCount
        guard let result = await readTaskTabs() else {
            // The deadline tripped; the late read lands discarded.
            return .fallback(message: "Highlights didn't answer — try ⌃↩ again")
        }
        // Bob Refs was shown in the meantime (for example by Command-T
        // or Command-O); the stale read is dropped.
        guard presentationCount == presentedBefore else { return .dropped }
        let snapshot: HighlightsTabsSnapshot
        switch result {
        case .notRunning:
            // Highlights quit; stay silent.
            return .dropped
        case .notTrusted:
            return .fallback(message: nil)
        case .failed:
            return .fallback(message: "Couldn't read Highlights — ⌘R retries")
        case .snapshot(let snap):
            snapshot = snap
        }
        // Rank exactly as a fresh Command-T show would, then take its
        // currentID: the focused PDF. No ids.first fallback.
        let matched = HighlightsTabMatcher.match(
            snapshot,
            items: library.items,
            vaultRoot: library.vaultRootURL
        )
        let ranked = RefsTabsRanker.listing(
            tabs: matched,
            items: library.items,
            query: "",
            scope: .all,
            signals: library.signals,
            recency: tabsSession.recency,
            highlightsIsFrontmost: snapshot.highlightsIsFrontmost
        )
        guard let currentID = ranked.currentID else {
            return .fallback(message: "Highlights has no open document")
        }
        let tabsByRowID = Dictionary(uniqueKeysWithValues: matched.map { ($0.rowID, $0) })
        guard let tab = tabsByRowID[currentID] else {
            return .fallback(message: "Highlights has no open document")
        }
        if tab.match == .collision {
            return .fallback(
                message: "Two references match “\(tab.fileName)” — pick one, then ⌃↩"
            )
        }
        guard tab.match != .none, let itemID = tab.itemID,
            let item = library.item(id: itemID)
        else {
            return .fallback(message: "“\(tab.fileName)” isn't in your Bob library")
        }
        guard library.taskURL(for: item) != nil else {
            return .fallback(message: "“\(item.title.text)” has no reading task")
        }
        // Opens through the same helper as openSelected(.task), so the
        // deep link is identical. Task opens never touch the open log.
        _ = openReadingTask(for: item)
        return .opened
    }

    /// Reads one tab snapshot for the headless task key, racing the
    /// task deadline. Nil means the deadline tripped first; the late
    /// read lands discarded. The session read never touches the shared
    /// refresh generation, so a concurrent Command-S scan read neither
    /// cancels this read nor is cancelled by it.
    private func readTaskTabs() async -> HighlightsTabsReadResult? {
        enum Race: Sendable {
            case read(HighlightsTabsReadResult)
            case timeout
        }
        let session = tabsSession
        let nanoseconds = highlightsTaskDeadlineNanoseconds
        let winner = await withTaskGroup(of: Race.self) { group in
            group.addTask { .read(await session.readSnapshotForTask()) }
            group.addTask {
                try? await Task.sleep(nanoseconds: nanoseconds)
                return .timeout
            }
            let first = await group.next()!
            group.cancelAll()
            return first
        }
        switch winner {
        case .timeout:
            return nil
        case .read(let result):
            return result
        }
    }

    /// Opens the in-panel copy card for the selected available reference.
    /// The target and filesystem facts are frozen until the card closes.
    public func openCopyCard(
        optionHeld: Bool = NSEvent.modifierFlags.contains(.option)
    ) {
        guard !isMutationBusy else { return }
        closeTodayLinkCard()
        closeRenameCard()
        closeChangeParentCard()
        closeScopeFilterCard()
        closeCopyCard()
        guard let item = selectedItem,
            listing.contains(id: item.id),
            !unavailableIDs.contains(item.id)
        else {
            return
        }
        copyCardSequence &+= 1
        let token = copyCardSequence
        let pdfURL = library.pdfURL(for: item)
        let audioURL = library.audioURL(for: item).flatMap {
            FileManager.default.fileExists(atPath: $0.path) ? $0 : nil
        }
        let notes =
            inspectorLoader.cachedShowRow(for: item)
            .map(RefsCopyNotesState.loaded) ?? .loading
        let wantsCode = item.sourceMarkdown != nil
        copyCard = RefsCopyCard(
            token: token,
            item: item,
            absolutePDFPath: pdfURL?.path,
            pdfExists: pdfURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false,
            notes: notes,
            noteCapacity: copyCardNoteCapacity,
            pickerWindowSize: copyCardPickerWindowSize,
            pickerGroupHeaderHeight: Double(
                RefsVisualTokens.copyCardPickerGroupHeaderHeight
            ),
            pickerRowHeight: Double(RefsVisualTokens.copyCardPickerRowHeight),
            absoluteNotePath: library.noteURL(for: item).path,
            homeDirectoryPath: FileManager.default.homeDirectoryForCurrentUser.path,
            narrationFileURL: audioURL,
            code: wantsCode ? .loading : .notRequested,
            links: wantsCode ? .loading : .notRequested,
            highlightedPage: frozenCopyCardPage()
        )
        copyAlternatesActive = optionHeld
        AccessibilityNotification.Announcement(
            "Copy menu. Press a letter or number."
        ).post()
        if case .loading = notes {
            let loader = inspectorLoader
            copyNotesTask = Task { [weak self, loader] in
                let row = await loader.showRow(for: item)
                guard let self else { return }
                if let row {
                    self.copyCardNotesLoaded(token: token, path: item.id, row: row)
                } else {
                    self.copyCardNotesFailed(token: token, path: item.id)
                }
            }
        }
        guard wantsCode else { return }
        let library = self.library
        let path = item.id
        copyCodeTask = Task { [weak self] in
            do {
                let response = try await library.code(path: path)
                self?.copyCardCodeLoaded(token: token, path: path, response: response)
            } catch is CancellationError {
                return
            } catch RefsFetchingError.unsupported {
                self?.copyCardCodeFailed(token: token, path: path, unsupported: true)
            } catch let error as BobClientError {
                if case .unsupportedCommand = error {
                    self?.copyCardCodeFailed(token: token, path: path, unsupported: true)
                } else {
                    self?.copyCardCodeFailed(token: token, path: path, unsupported: false)
                }
            } catch {
                self?.copyCardCodeFailed(token: token, path: path, unsupported: false)
            }
        }
        copyLinksTask = Task { [weak self] in
            do {
                let response = try await library.links(path: path)
                self?.copyCardLinksLoaded(token: token, path: path, response: response)
            } catch is CancellationError {
                return
            } catch RefsFetchingError.unsupported {
                self?.copyCardLinksFailed(token: token, path: path, unsupported: true)
            } catch let error as BobClientError {
                if case .unsupportedCommand = error {
                    self?.copyCardLinksFailed(token: token, path: path, unsupported: true)
                } else {
                    self?.copyCardLinksFailed(token: token, path: path, unsupported: false)
                }
            } catch {
                self?.copyCardLinksFailed(token: token, path: path, unsupported: false)
            }
        }
    }

    /// Page known means the selected row is the focused Highlights tab
    /// in the current Tabs listing and that tab has a page. Frozen when
    /// the card opens.
    private func frozenCopyCardPage() -> Int? {
        guard let selectedID, let tab = tabsListing?.tabs[selectedID], tab.isCurrent
        else {
            return nil
        }
        return tab.pageNumber
    }

    /// Opens a rename card for the selected, available row. Its title
    /// and note path stay frozen until the operation is cancelled or
    /// Bob returns a result.
    public func openRenameCard() {
        guard !isMutationBusy,
            let item = selectedItem,
            listing.contains(id: item.id),
            !unavailableIDs.contains(item.id)
        else {
            return
        }
        closeTodayLinkCard()
        closeChangeParentCard()
        closeScopeFilterCard()
        closeCopyCard()
        closeRenameCard()
        renameStatus = nil
        renameCardGeneration &+= 1
        renameCard = RefsRenameCard(item: item)
    }

    /// The event monitor asks the pure key map first so keys it does not
    /// own can continue into AppKit's editable text field.
    public func renameCardKeyCommand(
        keyCode: UInt16,
        modifiers: RefsCopyKeyModifiers,
        hasMarkedText: Bool
    ) -> RefsRenameKeyCommand? {
        guard let card = renameCard else { return nil }
        return RefsRenameKeyMap.command(
            keyCode: keyCode,
            modifiers: modifiers,
            isRunning: card.phase == .running,
            hasMarkedText: hasMarkedText
        )
    }

    /// Applies one rename-card key. Draft keys not claimed by the key
    /// map never reach this method and remain native text editing.
    public func handleRenameCardKey(_ command: RefsRenameKeyCommand) {
        guard var card = renameCard else { return }
        let path = card.notePath
        let effect = card.handle(command)
        renameCard = card
        switch effect {
        case .none:
            break
        case .cancel:
            closeRenameCard()
        case .submit(let name):
            renameTask?.cancel()
            renameTask = Task { [weak self] in
                await self?.runRename(notePath: path, name: name)
            }
        }
    }

    /// Updates the editable stem. Bob will validate it and returns any
    /// refusal inline without discarding the user's draft.
    public func editRenameDraft(_ stem: String) {
        guard var card = renameCard else { return }
        card.editDraftStem(stem)
        renameCard = card
    }

    private func closeRenameCard() {
        guard !isRenaming else { return }
        renameCard = nil
        renameTask = nil
    }

    private func runRename(notePath: String, name: String) async {
        do {
            let response = try await library.rename(notePath: notePath, name: name)
            guard let current = renameCard, current.notePath == notePath else {
                renameTask = nil
                return
            }
            guard response.error == nil, response.ok != false,
                let destination = response.to?.path
            else {
                let failure =
                    response.error
                    ?? RefsRenameFailure(
                        code: "invalid_response",
                        message: "Bob returned an incomplete rename response."
                    )
                failRename(message: failure.message, hint: failure.hint)
                libraryDidPublish()
                return
            }
            let stem =
                response.to?.stem
                ?? URL(fileURLWithPath: destination).deletingPathExtension().lastPathComponent
            let wasVisible = panelIsVisible()
            knownItems.removeValue(forKey: notePath)
            unavailableIDs.remove(notePath)
            unavailableIDs.remove(destination)
            // The selection change below clears the revealed page through
            // `selectedID`'s `didSet` (reveal_memory = reset), so there is
            // no remap to preserve here.
            if selectedID == notePath {
                selectedID = destination
            }
            arrivals.markSeen([destination])
            await inspectorLoader.discard(id: notePath)
            renameCard = nil
            renameTask = nil
            retireMoveBackOffer(forNotePath: notePath)
            renameStatus = RefsRenamePresentation.status(
                stem: stem,
                rewrittenLinks: response.links?.rewritten ?? 0,
                outcome: response.outcome
            )
            freshListing(selecting: destination)
            if wasVisible {
                renameAnnouncer(RefsRenamePresentation.announcement(stem: stem))
            } else {
                renameNotifier(response)
            }
        } catch {
            if let libraryError = error as? RefsLibraryError,
                libraryError == .busy
            {
                failRename(message: libraryError.message, hint: nil)
            } else {
                let problem = RefsRenameProblemMapping.transportProblem(for: error)
                failRename(message: problem.message, hint: problem.hint)
            }
            libraryDidPublish()
        }
    }

    private func failRename(message: String, hint: String?) {
        guard var card = renameCard, card.phase == .running else { return }
        card.fail(message: message, hint: hint)
        renameCard = card
        renameTask = nil
        // Refocus the rename field on the running-to-failed transition.
        renameCardGeneration &+= 1
        if !panelIsVisible() {
            renameFailureNotifier(message, hint)
        }
    }

    /// Opens Bob's Change Parent card for the selected, available row.
    /// The entry shows only when the configured Bob passed capability;
    /// the frozen reference, cached targets, and last-used route feed the
    /// pure card, and at most one gate refresh fills a missing snapshot.
    public func openChangeParentCard() {
        guard !isMutationBusy,
            reparentCapability == .supported,
            let item = selectedItem,
            listing.contains(id: item.id),
            !unavailableIDs.contains(item.id)
        else {
            return
        }
        closeCopyCard()
        closeRenameCard()
        closeTodayLinkCard()
        closeScopeFilterCard()
        closeChangeParentCard()
        reparentCardGeneration &+= 1
        reparentRefreshRequested = false
        reparentCard = RefsReparentCard(item: item, generation: reparentCardGeneration)
        feedReparentTargetsToCard()
        AccessibilityNotification.Announcement(
            "Change parent. Choose a destination."
        ).post()
    }

    /// The event monitor asks the pure key map first so keys it does not
    /// own continue into AppKit's editable text field.
    public func reparentCardKeyCommand(
        keyCode: UInt16,
        modifiers: RefsCopyKeyModifiers,
        hasMarkedText: Bool,
        filterIsFocused: Bool = false
    ) -> RefsReparentKeyCommand? {
        guard let card = reparentCard else { return nil }
        return RefsReparentKeyMap.command(
            keyCode: keyCode,
            modifiers: modifiers,
            isApplying: card.phase == .applying,
            hasMarkedText: hasMarkedText,
            filterIsFocused: filterIsFocused
        )
    }

    /// Applies one Change Parent key. Draft keys not claimed by the key
    /// map never reach this method and remain native text editing.
    public func handleReparentCardKey(_ command: RefsReparentKeyCommand) {
        guard var card = reparentCard else { return }
        let effect = card.handle(command)
        reparentCard = card
        applyReparentEffect(effect, token: reparentSequence)
    }

    /// Updates the destination filter. A query edit never runs
    /// capture-targets; ranking stays local over the cached set.
    public func editReparentQuery(_ value: String) {
        guard var card = reparentCard else { return }
        let effect = card.editQuery(value)
        reparentCard = card
        applyReparentEffect(effect, token: reparentSequence)
    }

    /// Selects the visible row by index and previews its consequences.
    public func selectReparentRow(_ index: Int) {
        guard var card = reparentCard,
            card.visibleTargets.indices.contains(index)
        else { return }
        let effect = card.select(route: card.visibleTargets[index].route)
        reparentCard = card
        applyReparentEffect(effect, token: reparentSequence)
    }

    /// A click selects the row; Return applies it. Unlike the Today
    /// link card, a click never commits a vault write on its own.
    public func reparentRowTapped(_ index: Int) {
        selectReparentRow(index)
    }

    private func closeChangeParentCard() {
        guard !isReparenting else { return }
        invalidateReparentPreview()
        reparentCard = nil
        reparentRefreshRequested = false
        reparentCardGeneration &+= 1
    }

    /// Feeds the latest cached targets (and at most one gate refresh for
    /// a missing or stale snapshot) into the open card.
    private func feedReparentTargetsToCard() {
        guard var card = reparentCard else { return }
        let targets = reparentTargetSnapshot?.targets?.targets ?? []
        let effect = card.applyTargets(
            targets,
            lastUsedRoute: reparentLastUsedStore.route(
                forVault: library.vaultIdentifier)
        )
        reparentCard = card
        applyReparentEffect(effect, token: reparentSequence)
        if reparentTargetSnapshot?.targets == nil || reparentTargetSnapshot?.stale == true {
            requestReparentTargetRefreshOnce()
        }
    }

    private func requestReparentTargetRefreshOnce() {
        guard !reparentRefreshRequested else { return }
        reparentRefreshRequested = true
        requestTargetRefresh()
    }

    /// Publishes the shared target cache to Refs: the initial snapshot,
    /// every successful refresh, stale errors, and Recheck updates. Card
    /// open reads whatever is cached without waiting.
    public func updateReparentTargets(_ snapshot: CaptureTargetsSnapshot) {
        reparentTargetSnapshot = snapshot
        guard reparentCard != nil, !isReparenting, !reparentConfigurationResetPending else {
            return
        }
        feedReparentTargetsToCard()
    }

    /// Re-points vault-scoped Change Parent state after configuration or
    /// Recheck changes: drops the card (unless a write is in flight),
    /// targets, offer, and status, then re-probes support for the current
    /// executable. Last-used routes stay keyed by vault, so cross-vault
    /// state can never leak into the ranking. A write already running
    /// keeps its frozen launch scope; the reset waits until it settles.
    public func updateRefsConfiguration() {
        if isReparenting || isMoveBackRunning {
            reparentConfigurationResetPending = true
            reparentCapabilityTask?.cancel()
            return
        }
        applyRefsConfigurationReset()
    }

    private func applyRefsConfigurationReset(requestTargets: Bool = false) {
        reparentConfigurationResetPending = false
        reparentSequence &+= 1
        invalidateReparentPreview()
        reparentTask?.cancel()
        reparentTask = nil
        reparentApplyRequest = nil
        moveBackTask?.cancel()
        moveBackTask = nil
        reparentCard = nil
        reparentCardGeneration &+= 1
        reparentTargetSnapshot = nil
        reparentRefreshRequested = false
        moveBackOffer = nil
        reparentStatus = nil
        reparentHiddenCompletion = nil
        reparentOperationScope = nil
        reparentCapability = .unknown
        probeReparentCapability()
        if requestTargets {
            requestTargetRefresh()
        }
    }

    private func currentMoveBackScope() -> RefsReparentMoveBackScope {
        RefsReparentMoveBackScope(
            vaultIdentity: library.vaultIdentifier,
            executableIdentity: library.executableIdentity ?? ""
        )
    }

    /// True when the settled write still belongs to this vault and Bob.
    private var reparentMayPublishIntoCurrentScope: Bool {
        !reparentConfigurationResetPending
            && (reparentOperationScope == nil
                || reparentOperationScope == currentMoveBackScope())
    }

    private func probeReparentCapability() {
        reparentCapabilityTask?.cancel()
        let token = reparentSequence
        reparentCapabilityTask = Task { [weak self, library] in
            let verdict = await library.reparentCapability()
            guard let self, token == self.reparentSequence,
                !self.reparentConfigurationResetPending
            else { return }
            self.reparentCapabilityTask = nil
            self.reparentCapability = verdict
        }
    }

    private func applyReparentEffect(_ effect: RefsReparentCardEffect, token: UInt64) {
        switch effect {
        case .none:
            break
        case .cancel:
            closeChangeParentCard()
        case .preview(let request):
            guard token == reparentSequence, reparentCard != nil else { return }
            reparentPendingPreview = request
            ensureReparentPreviewWorker(token: token)
        case .apply(let request):
            guard token == reparentSequence, let card = reparentCard else { return }
            invalidateReparentPreview()
            // The card authorizes Return only after a matching dry run,
            // so a second Return finds no new effect; this guard is belt
            // and braces against a re-entrant submit.
            guard reparentTask == nil else { return }
            let path = card.notePath
            reparentApplyRequest = request
            reparentOperationScope = currentMoveBackScope()
            do {
                try library.admitReparentWrite()
            } catch {
                failReparentWrite(
                    RefsReparentProblemMapping.transportProblem(for: error),
                    token: token
                )
                return
            }
            reparentTask = Task { [weak self, library] in
                do {
                    let response = try await library.reparentApply(
                        notePath: path, route: request.route)
                    self?.finishReparent(response, token: token)
                } catch {
                    self?.failReparentWrite(
                        RefsReparentProblemMapping.transportProblem(for: error),
                        token: token
                    )
                }
            }
        }
    }

    /// One preview worker per card opening: after the 100 ms initial
    /// delay it drains the latest pending selection, then keeps draining
    /// while new selections arrive. Selections never kill and respawn the
    /// worker; a newer pending selection simply supersedes the drained
    /// one, and the card drops reports for superseded requests.
    private func ensureReparentPreviewWorker(token: UInt64) {
        guard !reparentPreviewSlot.isOccupied else { return }
        reparentPreviewWorkerID &+= 1
        let workerID = reparentPreviewWorkerID
        let debounce = reparentPreviewDebounce
        let worker = ReparentPreviewWorker()
        let slot = reparentPreviewSlot
        // File-level drain plus a GCD main-queue hop for card writes.
        // Swift 5 language mode elides MainActor hops, so handle
        // install/release go through the lock-protected slot, never the
        // model's isolated pointer.
        let takeTick: @Sendable () async -> ReparentPreviewDrainTick = { [weak self] in
            if !slot.isCurrent(worker) { return ReparentPreviewDrainTick.stop }
            return await ReparentPreviewMainHop.run { () -> ReparentPreviewDrainTick in
                guard let self else { return .stop }
                return self.takeReparentPreviewDrainTick(
                    token: token, workerID: workerID, worker: worker)
            }
        }
        let preview:
            @Sendable (RefsReparentPreviewRequest) async throws ->
                RefsReparentResponse =
                { [library] request in
                    try await library.reparentPreview(
                        notePath: request.notePath, route: request.route)
                }
        let apply:
            @Sendable (RefsReparentResponse, RefsReparentPreviewRequest) async ->
                Bool =
                { [weak self] response, request in
                    await ReparentPreviewMainHop.run {
                        guard let self, slot.isCurrent(worker),
                            self.ownsReparentPreviewWorker(
                                workerID: workerID, worker: worker)
                        else { return false }
                        self.applyReparentPreview(
                            response, request: request, token: token, workerID: workerID)
                        return true
                    }
                }
        let fail:
            @Sendable (RefsReparentFailure, RefsReparentPreviewRequest) async ->
                Bool =
                { [weak self] problem, request in
                    await ReparentPreviewMainHop.run {
                        guard let self, slot.isCurrent(worker),
                            self.ownsReparentPreviewWorker(
                                workerID: workerID, worker: worker)
                        else { return false }
                        self.failReparentPreview(
                            problem, request: request, token: token, workerID: workerID)
                        return true
                    }
                }
        slot.occupy(worker)
        let task = Task.detached {
            await runReparentPreviewDrain(
                debounce: debounce,
                takeTick: takeTick,
                preview: preview,
                apply: apply,
                fail: fail)
        }
        slot.attach(task, to: worker)
    }

    private func ownsReparentPreviewWorker(
        workerID: UInt64, worker: ReparentPreviewWorker
    ) -> Bool {
        workerID == reparentPreviewWorkerID && reparentPreviewSlot.isCurrent(worker)
    }

    private func takeReparentPreviewDrainTick(
        token: UInt64, workerID: UInt64, worker: ReparentPreviewWorker
    ) -> ReparentPreviewDrainTick {
        guard token == reparentSequence,
            ownsReparentPreviewWorker(workerID: workerID, worker: worker)
        else { return .stop }
        if let next = takeReparentPendingPreview(token: token, workerID: workerID) {
            return .request(next)
        }
        guard reparentPreviewSlot.release(worker) else { return .stop }
        return .done
    }

    private func takeReparentPendingPreview(
        token: UInt64, workerID: UInt64
    ) -> RefsReparentPreviewRequest? {
        guard token == reparentSequence, workerID == reparentPreviewWorkerID else {
            return nil
        }
        let next = reparentPendingPreview
        reparentPendingPreview = nil
        return next
    }

    private func applyReparentPreview(
        _ response: RefsReparentResponse,
        request: RefsReparentPreviewRequest,
        token: UInt64,
        workerID: UInt64
    ) {
        guard token == reparentSequence, workerID == reparentPreviewWorkerID,
            var card = reparentCard
        else { return }
        guard card.applyPreview(response, for: request) else { return }
        reparentCard = card
    }

    private func failReparentPreview(
        _ problem: RefsReparentFailure,
        request: RefsReparentPreviewRequest,
        token: UInt64,
        workerID: UInt64
    ) {
        guard token == reparentSequence, workerID == reparentPreviewWorkerID,
            var card = reparentCard
        else { return }
        guard card.failPreview(problem, for: request) else { return }
        reparentCard = card
    }

    private func invalidateReparentPreview() {
        reparentPreviewWorkerID &+= 1
        reparentPreviewSlot.invalidate()
        reparentPendingPreview = nil
    }

    private func finishReparent(_ response: RefsReparentResponse, token: UInt64) {
        guard token == reparentSequence, var card = reparentCard,
            let request = reparentApplyRequest
        else { return }
        reparentTask = nil
        reparentApplyRequest = nil
        let itemID = card.frozenItemID
        let publish = reparentMayPublishIntoCurrentScope
        switch card.completeApply(response, for: request) {
        case .ignored:
            reparentCard = card
            settleReparentOperation()
            return
        case .failed(_, _):
            if response.wroteFiles {
                retireMoveBackOffer(forNotePath: itemID)
            }
            if publish {
                reparentCard = card
                // The library already refreshed when Bob wrote files, and a
                // partial apply never retries automatically. The failed card
                // stays open with Bob's truthful result, replaying on return
                // when the panel was hidden.
                reparentCardGeneration &+= 1
                if response.wroteFiles {
                    discardInspector(id: itemID)
                }
            } else {
                reparentCard = nil
            }
            settleReparentOperation()
        case .completed(let completion):
            reparentCard = nil
            reparentCardGeneration &+= 1
            if publish {
                reparentLastUsedStore.remember(
                    route: completion.route, forVault: library.vaultIdentifier)
                moveBackOffer = RefsReparentMoveBackOffer(
                    completion: completion, scope: currentMoveBackScope())
                let status = RefsReparentPresentation.completionStatus(completion)
                reparentStatus = status
                let hint = RefsReparentPresentation.moveBackUnavailableHint(completion)
                discardInspector(id: itemID)
                presentReparentCompletion(
                    status: status, hint: hint, canMoveBack: moveBackOffer != nil)
                // The library refreshed before Bob's apply returned. A move
                // outside the active scope keeps the scope and says why.
                if scopeFilter != .all, let moved = library.item(id: itemID),
                    !scopeFilter.admits(moved)
                {
                    reconcileScopeEligibility()
                    presentScopeExit(moved, destination: completion.route)
                }
            }
            settleReparentOperation()
        }
    }

    private func failReparentWrite(_ problem: RefsReparentFailure, token: UInt64) {
        guard token == reparentSequence, var card = reparentCard,
            let request = reparentApplyRequest
        else { return }
        reparentTask = nil
        reparentApplyRequest = nil
        let itemID = card.frozenItemID
        let publish = reparentMayPublishIntoCurrentScope
        let timedOut = problem.code == "timed_out"
        switch card.failApply(problem, for: request) {
        case .ignored:
            reparentCard = card
            settleReparentOperation()
        case .failed(_, _):
            if publish {
                reparentCard = card
                // Refocus the filter on the running-to-failed transition.
                reparentCardGeneration &+= 1
                if timedOut {
                    discardInspector(id: itemID)
                }
            } else {
                reparentCard = nil
            }
            settleReparentOperation()
        case .completed(_):
            reparentCard = card
            settleReparentOperation()
        }
    }

    /// Runs the stored ⌘Z command once on the mutation lane. The
    /// controller calls this only when no card or editor owns undo, and
    /// `moveBackOfferAvailable` double-checks that from the model side.
    public func triggerMoveBack() {
        guard moveBackOfferAvailable,
            var offer = moveBackOffer, offer.canTrigger,
            offer.isValid(in: currentMoveBackScope()),
            !isMutationBusy,
            let command = offer.trigger()
        else { return }
        moveBackOffer = offer
        let token = reparentSequence
        reparentOperationScope = currentMoveBackScope()
        invalidateReparentPreview()
        do {
            try library.admitReparentWrite()
        } catch {
            failMoveBack(
                RefsReparentProblemMapping.transportProblem(for: error), token: token)
            return
        }
        moveBackTask = Task { [weak self, library] in
            do {
                let response = try await library.moveBack(command)
                self?.finishMoveBack(response, token: token)
            } catch {
                self?.failMoveBack(
                    RefsReparentProblemMapping.transportProblem(for: error), token: token)
            }
        }
    }

    private func finishMoveBack(_ response: RefsReparentResponse, token: UInt64) {
        guard token == reparentSequence, var offer = moveBackOffer else { return }
        moveBackTask = nil
        let publish = reparentMayPublishIntoCurrentScope
        switch offer.complete(response) {
        case .ignored:
            settleReparentOperation()
            return
        case .failed(let problem, let failedResponse):
            if publish {
                moveBackOffer = offer
                publishMoveBackFailure(problem)
                if failedResponse?.wroteFiles == true {
                    discardInspector(id: offer.notePath)
                }
            } else {
                moveBackOffer = nil
            }
            settleReparentOperation()
        case .completed(_):
            if publish {
                moveBackOffer = offer
                if let route = response.reference?.to?.route {
                    reparentLastUsedStore.remember(
                        route: route, forVault: library.vaultIdentifier)
                }
                let status = RefsReparentPresentation.movedBackStatus(response)
                reparentStatus = status
                discardInspector(id: offer.notePath)
                presentReparentCompletion(status: status, hint: nil, canMoveBack: false)
                restoreScopeAfterMoveBack(id: offer.notePath)
            } else {
                moveBackOffer = nil
            }
            settleReparentOperation()
        }
    }

    private func failMoveBack(_ problem: RefsReparentFailure, token: UInt64) {
        guard token == reparentSequence, var offer = moveBackOffer else { return }
        moveBackTask = nil
        let publish = reparentMayPublishIntoCurrentScope
        let timedOut = problem.code == "timed_out"
        switch offer.fail(problem) {
        case .ignored:
            settleReparentOperation()
            return
        case .failed(_, _):
            if publish {
                moveBackOffer = offer
                publishMoveBackFailure(problem)
                if timedOut {
                    discardInspector(id: offer.notePath)
                }
            } else {
                moveBackOffer = nil
            }
            settleReparentOperation()
        case .completed(_):
            if publish {
                moveBackOffer = offer
            } else {
                moveBackOffer = nil
            }
            settleReparentOperation()
        }
    }

    /// Move-back failure stays visible: the footer keeps the failed
    /// offer, and a warning banner carries Bob's error and hint while the
    /// panel is visible. Only an explicit ⌘Z retry runs it again.
    private func publishMoveBackFailure(_ problem: RefsReparentFailure) {
        if !panelIsVisible() {
            reparentHiddenCompletion = .moveBackFailure(problem)
            return
        }
        let message: String
        if let hint = problem.hint, !hint.isEmpty {
            message = "\(problem.message) — \(hint)"
        } else {
            message = problem.message
        }
        banner = RefsBanner(kind: .warning, message: message, actions: [])
    }

    private func presentReparentCompletion(status: String, hint: String?, canMoveBack: Bool) {
        if panelIsVisible() {
            reparentCompletion(status, hint, canMoveBack)
            reparentAnnouncer(status)
        } else {
            reparentHiddenCompletion = .completion(
                status: status, hint: hint, canMoveBack: canMoveBack)
        }
    }

    private func replayHiddenReparentCompletion() {
        guard let hidden = reparentHiddenCompletion else { return }
        reparentHiddenCompletion = nil
        switch hidden {
        case .completion(let status, let hint, let canMoveBack):
            reparentCompletion(status, hint, canMoveBack)
            reparentAnnouncer(status)
        case .moveBackFailure(let problem):
            publishMoveBackFailure(problem)
        }
    }

    private func settleReparentOperation() {
        reparentOperationScope = nil
        if reparentConfigurationResetPending {
            applyRefsConfigurationReset(requestTargets: true)
        }
    }

    private func discardInspector(id: String) {
        let inspectorLoader = inspectorLoader
        Task { [weak self] in
            await inspectorLoader.discard(id: id)
            self?.requestTargetRefresh()
        }
    }

    private func retireMoveBackOffer(forNotePath notePath: String) {
        guard let offer = moveBackOffer, !offer.isRunning, offer.notePath == notePath else {
            return
        }
        clearMoveBackOffer()
    }

    private func retireObsoleteMoveBackOffer() {
        guard let offer = moveBackOffer, !offer.isRunning else { return }
        guard library.hasSnapshot, library.item(id: offer.notePath) == nil else { return }
        clearMoveBackOffer()
    }

    private func clearMoveBackOffer() {
        guard moveBackOffer?.isRunning != true else { return }
        moveBackOffer = nil
    }

    // MARK: - Scope filter card

    /// Opens the ⌘P project/area scope picker over the latest snapshot.
    /// An older bob that sends no `parent_chain` gets a one-line banner
    /// instead. A repeated ⌘P never stacks a second card, and opening it
    /// closes any other idle card. It needs no selected row.
    public func openScopeFilterCard() {
        guard !isMutationBusy, scopeFilterCard == nil else { return }
        guard library.hasSnapshot else {
            beep()
            return
        }
        let items = library.items
        if !items.isEmpty, !items.contains(where: { $0.parentChain != nil }) {
            banner = RefsBanner(
                kind: .warning,
                message: RefsScopeFilterPresentation.olderBobBanner,
                actions: []
            )
            return
        }
        closeCopyCard()
        closeRenameCard()
        closeTodayLinkCard()
        closeChangeParentCard()
        // The open picker is user interaction: an arrival never resets
        // the view underneath it.
        visibleArrivalDeadline = nil
        scopeFilterCardNote = nil
        scopeFilterCardGeneration &+= 1
        scopeFilterCard = RefsScopeFilterPicker(
            items: items,
            kindScope: scope,
            activeFilter: scopeFilter,
            enrichment: scopeFilterEnrichment()
        )
        scopeFilterAnnouncer(RefsScopeFilterPresentation.openAnnouncement)
    }

    /// The event monitor asks the pure key map first so keys it does not
    /// own continue into AppKit's editable filter field.
    public func scopeFilterCardKeyCommand(
        keyCode: UInt16,
        modifiers: RefsCopyKeyModifiers,
        hasMarkedText: Bool,
        filterIsFocused: Bool = true
    ) -> RefsScopeFilterKeyCommand? {
        guard scopeFilterCard != nil else { return nil }
        return RefsScopeFilterKeyMap.command(
            keyCode: keyCode,
            modifiers: modifiers,
            hasMarkedText: hasMarkedText,
            filterIsFocused: filterIsFocused
        )
    }

    /// Applies one scope picker key.
    public func handleScopeFilterCardKey(_ command: RefsScopeFilterKeyCommand) {
        guard var card = scopeFilterCard else { return }
        switch command {
        case .ignore:
            return
        case .cancel:
            cancelScopeFilterCard()
        case .move(let delta):
            card.moveSelection(by: delta)
            scopeFilterCard = card
        case .submit:
            commitScopeFilterCard()
        }
    }

    /// Updates the picker filter. Matching stays local over the frozen
    /// rows; "All" stays pinned first.
    public func editScopeFilterQuery(_ value: String) {
        guard var card = scopeFilterCard, card.query != value else { return }
        card.editQuery(value)
        scopeFilterCard = card
        scopeFilterCardNote = nil
    }

    /// A click selects the visible row and commits it, like Return.
    public func scopeFilterRowTapped(_ index: Int) {
        guard var card = scopeFilterCard, card.visibleRows.indices.contains(index) else {
            return
        }
        card.select(route: card.visibleRows[index].route)
        scopeFilterCard = card
        commitScopeFilterCard()
    }

    /// Resolves Return through the core state (A4). A committed route is
    /// revalidated against the latest snapshot first; a vanished route
    /// keeps the card open with a brief note.
    private func commitScopeFilterCard() {
        guard let card = scopeFilterCard else { return }
        switch card.commit() {
        case .none:
            return
        case .close:
            cancelScopeFilterCard()
        case .clear:
            closeScopeFilterCard()
            setScopeFilter(.all)
            searchFieldFocuser()
        case .apply(let route):
            if card.revalidate(route: route, items: library.items) == .vanished {
                scopeFilterCardNote = RefsScopeFilterPresentation.vanishedNote(route: route)
                return
            }
            closeScopeFilterCard()
            setScopeFilter(.route(route))
            searchFieldFocuser()
        }
    }

    /// Cancel changes nothing and returns focus to the search field.
    private func cancelScopeFilterCard() {
        guard scopeFilterCard != nil else { return }
        closeScopeFilterCard()
        searchFieldFocuser()
    }

    private func closeScopeFilterCard() {
        guard scopeFilterCard != nil else { return }
        scopeFilterCard = nil
        scopeFilterCardNote = nil
        scopeFilterCardGeneration &+= 1
    }

    /// Applies or clears the ⌘P scope filter. A change re-ranks; the
    /// selected reference stays selected while the new scope still lists
    /// it, otherwise the first row is selected.
    private func setScopeFilter(_ next: RefsScopeFilter) {
        guard next != scopeFilter else { return }
        heldTabsOpen = false
        banner = nil
        scopeFilter = next
        freshListingKeepingSelection(fallsBackToFirst: true)
        switch next {
        case .all:
            scopeFilterAnnouncer(RefsScopeFilterPresentation.clearedAnnouncement)
        case .route(let route):
            scopeFilterAnnouncer(
                RefsScopeFilterPresentation.appliedAnnouncement(
                    route: route, count: listing.totalCount))
        }
    }

    /// Search aliases from the shared capture-targets cache. Enrichment
    /// only labels and searches rows bob's chains already produced.
    private func scopeFilterEnrichment() -> [String: RefsScopeFilterEnrichment] {
        guard let targets = reparentTargetSnapshot?.targets?.targets else { return [:] }
        var enrichment: [String: RefsScopeFilterEnrichment] = [:]
        for target in targets where !target.projectNameAliases.isEmpty {
            if enrichment[target.route] == nil {
                enrichment[target.route] = RefsScopeFilterEnrichment(
                    aliases: target.projectNameAliases)
            }
        }
        return enrichment
    }

    /// Opens Bob's Link to Today card for the selected real reference.
    /// The first dry run is the source of the default, rows, and preview.
    public func openTodayLinkCard() {
        guard !isMutationBusy,
            let item = selectedItem,
            listing.contains(id: item.id),
            !unavailableIDs.contains(item.id)
        else {
            return
        }
        closeCopyCard()
        closeRenameCard()
        closeChangeParentCard()
        closeScopeFilterCard()
        closeTodayLinkCard()
        todayLinkSequence &+= 1
        let token = todayLinkSequence
        todayLinkCard = RefsTodayLinkCard(item: item)
        todayLinkCardGeneration &+= 1
        AccessibilityNotification.Announcement(
            "Link to Today. Choose a Pomodoro."
        ).post()
        loadTodayLinkListing(token: token)
    }

    /// Maps the focused card's key without intercepting ordinary text
    /// editing or IME composition.
    public func todayLinkCardKeyCommand(
        keyCode: UInt16,
        modifiers: RefsCopyKeyModifiers,
        hasMarkedText: Bool
    ) -> RefsTodayLinkKeyCommand? {
        guard let card = todayLinkCard else { return nil }
        return RefsTodayLinkKeyMap.command(
            keyCode: keyCode,
            modifiers: modifiers,
            isRunning: card.phase == .running,
            hasMarkedText: hasMarkedText
        )
    }

    public func editTodayLinkQuery(_ value: String) {
        guard var card = todayLinkCard else { return }
        let effect = card.editQuery(value)
        todayLinkCard = card
        applyTodayLinkEffect(effect, token: todayLinkSequence)
    }

    public func selectTodayLinkRow(_ index: Int) {
        guard var card = todayLinkCard else { return }
        // Index -1 is the synthetic suggested-create row shown first when
        // `theme_suggestion.create` is true.
        let effect =
            index == -1 ? card.selectSuggestedCreate() : card.select(index: index)
        todayLinkCard = card
        applyTodayLinkEffect(effect, token: todayLinkSequence)
    }

    /// A click commits the row immediately, matching the Copy card's
    /// click-to-act behavior and skipping an unnecessary preview roundtrip.
    public func todayLinkRowTapped(_ index: Int) {
        guard var card = todayLinkCard,
            card.phase.canSelectDestination
        else { return }
        if index == -1 {
            _ = card.selectSuggestedCreate()
        } else {
            _ = card.select(index: index)
        }
        let effect = card.handle(.submit)
        todayLinkCard = card
        applyTodayLinkEffect(effect, token: todayLinkSequence)
    }

    public func handleTodayLinkCardKey(_ command: RefsTodayLinkKeyCommand) {
        guard var card = todayLinkCard else { return }
        let effect = card.handle(command)
        if effect == .none,
            command == .submit,
            card.phase == .ready,
            card.selector == nil
        {
            todayLinkBeep()
        }
        todayLinkCard = card
        applyTodayLinkEffect(effect, token: todayLinkSequence)
    }

    private func closeTodayLinkCard() {
        guard !isLinkingToday else { return }
        todayLinkSequence &+= 1
        invalidateTodayLinkListing()
        invalidateTodayLinkPreview()
        todayLinkCard = nil
        todayLinkCardGeneration &+= 1
    }

    private func loadTodayLinkListing(token: UInt64) {
        guard let card = todayLinkCard,
            card.phase == .loading || card.phase == .reloading
        else { return }
        invalidateTodayLinkListing()
        let requestID = todayLinkListingSequence
        let path = card.notePath
        todayLinkListingTask = Task { [weak self, library] in
            do {
                let response = try await library.linkToToday(
                    notePath: path, selector: .automatic, dryRun: true
                )
                guard !Task.isCancelled else { return }
                self?.applyTodayLinkListing(response, token: token, requestID: requestID)
            } catch {
                guard !Task.isCancelled else { return }
                self?.failTodayLinkListing(
                    RefsTodayLinkProblemMapping.transportProblem(for: error),
                    token: token,
                    requestID: requestID
                )
            }
        }
    }

    private func applyTodayLinkListing(
        _ response: RefsTodayLinkResponse, token: UInt64, requestID: UInt64
    ) {
        guard token == todayLinkSequence,
            requestID == todayLinkListingSequence,
            var card = todayLinkCard,
            card.phase != .running
        else { return }
        todayLinkListingTask = nil
        let effect = card.applyListing(response)
        todayLinkCard = card
        if case .refused(let message, let hint) = card.phase, !panelIsVisible() {
            todayLinkFailureNotifier(message, hint)
        }
        applyTodayLinkEffect(effect, token: token)
    }

    private func failTodayLinkListing(
        _ problem: RefsTodayLinkFailure, token: UInt64, requestID: UInt64
    ) {
        guard token == todayLinkSequence,
            requestID == todayLinkListingSequence,
            var card = todayLinkCard,
            card.phase != .running
        else { return }
        todayLinkListingTask = nil
        let effect = card.fail(problem)
        todayLinkCard = card
        if !panelIsVisible() {
            todayLinkFailureNotifier(problem.message, problem.hint)
        }
        applyTodayLinkEffect(effect, token: token)
    }

    private func applyTodayLinkEffect(_ effect: RefsTodayLinkCardEffect, token: UInt64) {
        switch effect {
        case .none:
            break
        case .cancel:
            closeTodayLinkCard()
        case .reload:
            invalidateTodayLinkPreview()
            loadTodayLinkListing(token: token)
        case .preview(let selector):
            guard let card = todayLinkCard,
                let request = card.previewRequest,
                request.selector == selector
            else {
                return
            }
            invalidateTodayLinkPreview()
            let path = card.notePath
            let debounce = todayLinkPreviewDebounce
            todayLinkPreviewTask = Task { [weak self, library] in
                do {
                    try await debounce()
                    try Task.checkCancellation()
                    let response = try await library.linkToToday(
                        notePath: path, selector: selector, dryRun: true
                    )
                    guard !Task.isCancelled else { return }
                    self?.applyTodayLinkPreview(response, request: request, token: token)
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.failTodayLinkPreview(
                        RefsTodayLinkProblemMapping.transportProblem(for: error),
                        request: request,
                        token: token
                    )
                }
            }
        case .submit(let selector):
            guard let card = todayLinkCard else { return }
            let path = card.notePath
            invalidateTodayLinkListing()
            invalidateTodayLinkPreview()
            guard todayLinkTask == nil else { return }
            todayLinkTask = Task { [weak self, library] in
                do {
                    let response = try await library.linkToToday(
                        notePath: path, selector: selector, dryRun: false
                    )
                    self?.finishTodayLink(response, token: token)
                } catch {
                    self?.failTodayLinkWrite(
                        RefsTodayLinkProblemMapping.transportProblem(for: error), token: token
                    )
                }
            }
        }
    }

    private func applyTodayLinkPreview(
        _ response: RefsTodayLinkResponse,
        request: RefsTodayLinkPreviewRequest,
        token: UInt64
    ) {
        guard token == todayLinkSequence, var card = todayLinkCard else { return }
        guard card.applyPreview(response, for: request) else { return }
        todayLinkCard = card
    }

    private func failTodayLinkPreview(
        _ problem: RefsTodayLinkFailure,
        request: RefsTodayLinkPreviewRequest,
        token: UInt64
    ) {
        guard token == todayLinkSequence, var card = todayLinkCard,
            card.previewRequest == request
        else {
            return
        }
        let effect = card.fail(problem)
        todayLinkCard = card
        if !panelIsVisible() {
            todayLinkFailureNotifier(problem.message, problem.hint)
        }
        applyTodayLinkEffect(effect, token: token)
    }

    private func invalidateTodayLinkListing() {
        todayLinkListingSequence &+= 1
        todayLinkListingTask?.cancel()
        todayLinkListingTask = nil
    }

    private func invalidateTodayLinkPreview() {
        todayLinkPreviewTask?.cancel()
        todayLinkPreviewTask = nil
    }

    private func finishTodayLink(_ response: RefsTodayLinkResponse, token: UInt64) {
        guard token == todayLinkSequence, let card = todayLinkCard else { return }
        todayLinkTask = nil
        guard response.ok == true,
            let toast = RefsTodayLinkPresentation.toast(response: response, title: card.title)
        else {
            let problem =
                RefsTodayLinkProblemMapping.responseProblem(response)
                ?? RefsTodayLinkFailure(
                    code: "invalid_response",
                    message: RefsTodayLinkPresentation.invalidResponse
                )
            failTodayLinkWrite(problem, token: token)
            return
        }

        let itemID = card.frozenItemID
        let title = card.title
        let overlayGeneration = library.todayRefreshGeneration
        let snapshotGeneration = library.snapshotRefreshGeneration
        var overlayWriteGeneration: UInt64?
        if toast.style != .guarded, let linked = response.pomodoros.first(where: \.linked) {
            todayLinkOverlaySequence &+= 1
            let writeGeneration = todayLinkOverlaySequence
            overlayWriteGeneration = writeGeneration
            todayLinkOverlay[itemID] = TodayLinkOverlay(
                writeGeneration: writeGeneration,
                name: linked.name ?? "",
                refreshGeneration: overlayGeneration,
                snapshotGeneration: snapshotGeneration,
                refreshPending: true
            )
        }
        if toast.style != .guarded {
            library.markSeenIfNew(id: itemID)
        }
        todayLinkSequence &+= 1
        todayLinkCard = nil
        todayLinkCardGeneration &+= 1
        if panelIsVisible() {
            todayLinkCompletion(toast, title)
            if let announcement = RefsTodayLinkPresentation.announcement(
                response: response, title: title
            ) {
                AccessibilityNotification.Announcement(announcement).post()
            }
        } else {
            todayLinkNotifier(response, title)
        }
        let inspectorLoader = inspectorLoader
        Task { [weak self, library, inspectorLoader] in
            await inspectorLoader.discard(id: itemID)
            let refreshed = await library.refreshAndWait(reason: .todayLink)
            guard let overlayWriteGeneration,
                let self,
                let overlay = self.todayLinkOverlay[itemID],
                overlay.writeGeneration == overlayWriteGeneration
            else {
                return
            }
            let todayIsFresh =
                refreshed.today
                && library.todayRefreshGeneration > overlay.refreshGeneration
            let snapshotIsFresh =
                refreshed.snapshot
                && library.snapshotRefreshGeneration > overlay.snapshotGeneration
            if todayIsFresh {
                self.todayLinkOverlay.removeValue(forKey: itemID)
            } else {
                self.todayLinkOverlay[itemID] = TodayLinkOverlay(
                    writeGeneration: overlay.writeGeneration,
                    name: overlay.name,
                    refreshGeneration: library.todayRefreshGeneration,
                    snapshotGeneration: snapshotIsFresh
                        ? library.snapshotRefreshGeneration
                        : overlay.snapshotGeneration,
                    refreshPending: false
                )
            }
        }
    }

    private func failTodayLinkWrite(_ problem: RefsTodayLinkFailure, token: UInt64) {
        guard token == todayLinkSequence, var card = todayLinkCard else { return }
        todayLinkTask = nil
        let effect = card.fail(problem)
        todayLinkCard = card
        todayLinkCardGeneration &+= 1
        if !panelIsVisible() {
            todayLinkFailureNotifier(problem.message, problem.hint)
        }
        applyTodayLinkEffect(effect, token: token)
    }

    /// Feeds one key captured by the controller to the card state machine.
    public func handleCopyCardKey(
        characters: String?,
        keyCode: UInt16,
        modifiers: RefsCopyKeyModifiers
    ) {
        if copyCard?.isVideoMomentEntry == true {
            handleVideoMomentKey(characters: characters, keyCode: keyCode, modifiers: modifiers)
            return
        }
        let command = RefsCopyKeyMap.command(
            characters: characters,
            keyCode: keyCode,
            modifiers: modifiers
        )
        handleCopyCardCommand(command, modifiers: modifiers)
    }

    /// Raw keystrokes for the V moment entry: the key map never sees
    /// them, so digits reach the draft instead of the note rows. Esc
    /// and Ctrl-[ cancel through Esc's own dispatch; bare Q mirrors
    /// Esc (the inline draft is not a text control); ⌘V pastes a
    /// timestamp or YouTube URL; Return confirms and Delete steps back
    /// one character.
    private func handleVideoMomentKey(
        characters: String?,
        keyCode: UInt16,
        modifiers: RefsCopyKeyModifiers
    ) {
        guard var card = copyCard, card.isVideoMomentEntry else { return }
        let flags = modifiers.subtracting([.capsLock, .numericPad, .function, .help])
        let effect: RefsCopyEffect
        if keyCode == 53, flags.isEmpty {
            effect = card.cancelVideoMoment()
        } else if keyCode == 33, flags == .control {
            effect = card.cancelVideoMoment()
        } else if (keyCode == 36 || keyCode == 76), flags.isEmpty || flags == .shift {
            effect = card.confirmVideoMoment()
        } else if keyCode == 51, flags.isEmpty {
            effect = card.videoMomentBackspace()
        } else if flags == .command,
            characters?.lowercased() == "v" || (characters == nil && keyCode == 9)
        {
            if let pasted = pasteboard.readString()?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
                .replacingOccurrences(of: "\n", with: " "),
                !pasted.isEmpty
            {
                effect = card.videoMomentInput(pasted)
            } else {
                effect = .none
            }
        } else if flags.isEmpty || flags == .shift,
            let text = characters, !text.isEmpty, text.count <= 8,
            text.unicodeScalars.allSatisfy({ $0.isASCII && $0.value >= 0x20 && $0.value != 0x7F }),
            text.lowercased() != "q"
        {
            effect = card.videoMomentInput(text)
        } else if flags.isEmpty || flags == .shift,
            let text = characters, text.lowercased() == "q"
        {
            effect = card.cancelVideoMoment()
        } else {
            effect = .none
        }
        let token = card.token
        copyCard = card
        updateCopyCardTimers(token: token)
        applyCopyCardEffect(effect, token: token)
    }

    private func handleCopyCardCommand(
        _ command: RefsCopyCommand,
        modifiers: RefsCopyKeyModifiers? = nil
    ) {
        guard var card = copyCard else { return }
        if let modifiers {
            updateCopyModifiers(modifiers)
        }
        let token = card.token
        let hadCodePicker = card.codePicker != nil
        let hadLinkPicker = card.linkPicker != nil
        let effect = card.handle(command, alternatesActive: copyAlternatesActive)
        copyCard = card
        updateCopyCardTimers(token: token)
        applyCopyCardEffect(effect, token: token)
        announceCodePickerIfNeeded(hadPicker: hadCodePicker)
        announceLinkPickerIfNeeded(hadPicker: hadLinkPicker)
    }

    /// A row tap copies that row immediately, matching its printed key.
    /// Tapping the Video moment row while its entry is open confirms the
    /// draft, matching Return.
    public func copyCardRowTapped(_ row: RefsCopyRow) {
        guard let card = copyCard,
            card.highlightPicker == nil,
            card.codePicker == nil,
            card.linkPicker == nil,
            card.rows.contains(where: { $0.key == row.key && $0 == row })
        else {
            return
        }
        if card.isVideoMomentEntry, row.key == .videoMoment {
            guard var entryCard = copyCard else { return }
            let token = entryCard.token
            let effect = entryCard.confirmVideoMoment()
            copyCard = entryCard
            updateCopyCardTimers(token: token)
            applyCopyCardEffect(effect, token: token)
            return
        }
        handleCopyCardKey(
            characters: row.key.glyph,
            keyCode: 0,
            modifiers: copyAlternatesActive ? .option : []
        )
    }

    /// A picker-row tap copies that window position, matching its digit.
    public func copyCardPickerRowTapped(_ windowPosition: Int) {
        guard copyCard?.highlightPicker != nil || copyCard?.codePicker != nil
            || copyCard?.linkPicker != nil
        else {
            return
        }
        if copyCard?.linkPicker != nil, copyLinkOpenActive {
            handleCopyCardCommand(.openWindowRow(windowPosition))
            return
        }
        handleCopyCardKey(
            characters: String(windowPosition),
            keyCode: 0,
            modifiers: copyAlternatesActive ? .option : []
        )
    }

    public func copyCardPickerRowOpenRequested(_ windowPosition: Int) {
        guard copyCard?.linkPicker != nil else { return }
        handleCopyCardCommand(.openWindowRow(windowPosition))
    }

    private func copyCardNotesLoaded(token: UInt64, path: String, row: RefsShowRow) {
        guard var card = copyCard, card.token == token else { return }
        let effect = card.notesLoaded(path: path, row: row)
        copyCard = card
        updateCopyCardTimers(token: token)
        applyCopyCardEffect(effect, token: token)
    }

    private func copyCardNotesFailed(token: UInt64, path: String) {
        guard var card = copyCard, card.token == token else { return }
        card.notesFailed(path: path)
        copyCard = card
        updateCopyCardTimers(token: token)
    }

    private func copyCardCodeLoaded(
        token: UInt64, path: String, response: RefsCodeResponse
    ) {
        guard var card = copyCard, card.token == token else { return }
        let hadCodePicker = card.codePicker != nil
        let effect = card.codeLoaded(path: path, response: response)
        copyCard = card
        updateCopyCardTimers(token: token)
        applyCopyCardEffect(effect, token: token)
        announceCodePickerIfNeeded(hadPicker: hadCodePicker)
    }

    private func copyCardCodeFailed(token: UInt64, path: String, unsupported: Bool) {
        guard var card = copyCard, card.token == token else { return }
        card.codeFailed(path: path, unsupported: unsupported)
        copyCard = card
        updateCopyCardTimers(token: token)
    }

    private func announceCodePickerIfNeeded(hadPicker: Bool) {
        guard !hadPicker, let picker = copyCard?.codePicker else { return }
        AccessibilityNotification.Announcement(
            RefsCodePicker.openingAnnouncement(count: picker.entries.count)
        ).post()
    }

    private func copyCardLinksLoaded(
        token: UInt64, path: String, response: RefsLinksResponse
    ) {
        guard var card = copyCard, card.token == token else { return }
        let hadLinkPicker = card.linkPicker != nil
        let effect = card.linksLoaded(path: path, response: response)
        copyCard = card
        updateCopyCardTimers(token: token)
        applyCopyCardEffect(effect, token: token)
        announceLinkPickerIfNeeded(hadPicker: hadLinkPicker)
    }

    private func copyCardLinksFailed(token: UInt64, path: String, unsupported: Bool) {
        guard var card = copyCard, card.token == token else { return }
        card.linksFailed(path: path, unsupported: unsupported)
        copyCard = card
        updateCopyCardTimers(token: token)
    }

    private func announceLinkPickerIfNeeded(hadPicker: Bool) {
        guard !hadPicker, let picker = copyCard?.linkPicker else { return }
        AccessibilityNotification.Announcement(
            RefsLinkPicker.openingAnnouncement(count: picker.entries.count)
        ).post()
    }

    private func updateCopyCardTimers(token: UInt64) {
        if let pending = copyCard?.pending {
            if pendingCopyTimeoutKey != pending || pendingCopyTimeoutToken != token {
                pendingCopyTimeoutTask?.cancel()
                pendingCopyTimeoutKey = pending
                pendingCopyTimeoutToken = token
                pendingCopyTimeoutTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    guard !Task.isCancelled else { return }
                    self?.copyCardPendingTimedOut(token: token)
                }
            }
        } else if pendingCopyTimeoutTask != nil || pendingCopyTimeoutKey != nil {
            pendingCopyTimeoutTask?.cancel()
            pendingCopyTimeoutTask = nil
            pendingCopyTimeoutKey = nil
            pendingCopyTimeoutToken = nil
        }

        copyMessageTask?.cancel()
        copyMessageTask = nil
        if copyCard?.message?.isTransient == true {
            copyMessageTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled else { return }
                self?.clearTransientCopyMessage(token: token)
            }
        }
    }

    private func copyCardPendingTimedOut(token: UInt64) {
        guard var card = copyCard, card.token == token else { return }
        card.pendingTimedOut()
        copyCard = card
        pendingCopyTimeoutTask = nil
        pendingCopyTimeoutKey = nil
        pendingCopyTimeoutToken = nil
    }

    private func clearTransientCopyMessage(token: UInt64) {
        guard var card = copyCard, card.token == token else { return }
        card.clearTransientMessage()
        copyCard = card
        copyMessageTask = nil
    }

    private func applyCopyCardEffect(_ effect: RefsCopyEffect, token: UInt64) {
        switch effect {
        case .none:
            break
        case .write(let row):
            guard var card = copyCard, card.token == token else { return }
            guard copyPayloadIsAvailable(row.payload) else {
                card.writeUnavailable(key: row.key)
                copyCard = card
                updateCopyCardTimers(token: token)
                return
            }
            if pasteboard.write(row.payload) {
                closeCopyCard()
                copyCompletion(row)
            } else {
                card.writeFailed(key: row.key, attemptedRow: row)
                copyCard = card
                updateCopyCardTimers(token: token)
            }
        case .openLink(let request):
            closeCopyCard()
            hidePanel()
            opener.openWithDefaultApp(request.url) { [weak self] error in
                Task {
                    await self?.finishLinkOpen(request, error: error)
                }
            }
        case .close:
            closeCopyCard()
        case .closeThenActions:
            closeCopyCard()
            actionsPresenter()
        }
    }

    private func copyPayloadIsAvailable(_ payload: RefsClipboardPayload) -> Bool {
        switch payload {
        case .text(let value):
            return !value.isEmpty
        case .fileURL(let url):
            return FileManager.default.fileExists(atPath: url.path)
        }
    }

    private func closeCopyCard() {
        if var card = copyCard {
            _ = card.handle(.close)
        }
        copyNotesTask?.cancel()
        copyNotesTask = nil
        copyCodeTask?.cancel()
        copyCodeTask = nil
        copyLinksTask?.cancel()
        copyLinksTask = nil
        pendingCopyTimeoutTask?.cancel()
        pendingCopyTimeoutTask = nil
        pendingCopyTimeoutKey = nil
        pendingCopyTimeoutToken = nil
        copyMessageTask?.cancel()
        copyMessageTask = nil
        copyCard = nil
        copyAlternatesActive = false
        copyLinkOpenActive = false
    }

    private func rerankSelectingFirst() {
        pendingRefreshRerank = false
        pruneKnownItems()
        if tabsFilter {
            rebuildTabsListing(preservingSelection: false)
            return
        }
        listing = libraryListing()
        unavailableIDs = []
        dailySelectionLeft = false
        selectedID = RefsSelectionPolicy.initial(in: listing)
    }

    /// A fresh listing from the latest data that keeps the selected id
    /// when it still exists, for a completed ⌘R or Retry. Otherwise the
    /// first row is selected, except that Daily clears the selection when
    /// a refresh, and not the user, took the row away.
    private func freshListingKeepingSelection(fallsBackToFirst: Bool = false) {
        pendingRefreshRerank = false
        pruneKnownItems()
        let keep = selectedID
        if tabsFilter {
            rebuildTabsListing(preservingSelection: true)
            return
        }
        listing = libraryListing()
        unavailableIDs = []
        if let keep, listing.contains(id: keep) {
            selectedID = keep
        } else if viewMode == .daily, !fallsBackToFirst, keep != nil || dailySelectionLeft {
            dailySelectionLeft = true
            selectedID = nil
        } else {
            dailySelectionLeft = false
            selectedID = RefsSelectionPolicy.initial(in: listing)
        }
    }

    /// Rebuilds from Bob's post-rename list and follows the destination
    /// that Bob reported, never a path inferred by the client.
    private func freshListing(selecting id: String) {
        pendingRefreshRerank = false
        pruneKnownItems()
        if tabsFilter {
            rebuildTabsListing(preservingSelection: false)
            if !listing.contains(id: id) {
                query = ""
                rebuildTabsListing(preservingSelection: false)
            }
            selectedID =
                listing.contains(id: id)
                ? id
                : RefsSelectionPolicy.initial(in: listing)
            return
        }
        var fresh = libraryListing()
        if !fresh.contains(id: id) {
            query = ""
            fresh = libraryListing()
        }
        listing = fresh
        unavailableIDs = []
        if listing.contains(id: id) {
            selectedID = id
        } else if viewMode == .daily {
            dailySelectionLeft = true
            selectedID = nil
        } else {
            selectedID = RefsSelectionPolicy.initial(in: listing)
        }
    }

    private func libraryListing(query: String? = nil) -> RefsListing {
        rankedItemIDs = Set(library.items.map(\.id))
        dailyInputs = (library.signals.today.daily, library.items)
        refreshDailyState()
        return RefsRanker.listing(
            library.items,
            query: query ?? self.query,
            scope: scope,
            scopeFilter: scopeFilter,
            order: listOrder,
            signals: library.signals
        )
    }

    /// Drops last-known items the library no longer has: a fresh listing
    /// drops vanished rows, so their titles go with them.
    private func pruneKnownItems() {
        knownItems = Dictionary(uniqueKeysWithValues: library.items.map { ($0.id, $0) })
    }

    private func libraryDidPublish() {
        let token = CaptureSignpost.begin("refs-library-publish")
        defer { CaptureSignpost.end(token) }
        if todayLinkOverlay.values.contains(where: {
            !$0.refreshPending && $0.refreshGeneration < library.todayRefreshGeneration
        }) {
            todayLinkOverlay = todayLinkOverlay.filter {
                $0.value.refreshPending
                    || $0.value.refreshGeneration >= library.todayRefreshGeneration
            }
        }
        // Keep the card's frozen listing intact while bob moves the bundle
        // and the library performs its single post-rename refresh. On
        // success, runRename installs a fresh listing at bob's `to.path`.
        if isRenaming {
            return
        }
        retireObsoleteMoveBackOffer()
        arrivals.observe(library.items.map(\.id))
        for item in library.items {
            knownItems[item.id] = item
        }
        var available = Set(library.items.map(\.id))
        if tabsFilter, let tabsListing {
            for tab in tabsListing.tabs.values where isSynthetic(tab) {
                available.insert(tab.rowID)
            }
        }
        let (next, unavailable) = listing.refreshingContent(
            availableIDs: available,
            lastKnownItems: knownItems
        )
        listing = next
        if tabsFilter, let tabsListing {
            let currentID = tabsListing.currentID.flatMap { id in
                next.contains(id: id) ? id : nil
            }
            self.tabsListing = RefsTabsListing(
                listing: next,
                tabs: tabsListing.tabs,
                preselectedID: tabsListing.preselectedID,
                currentID: currentID
            )
        }
        // Vanished rows leave the frozen listing, so intersecting with it
        // would drop the flag on the very next publish (every pass publishes
        // items and signals separately). Keep flags for every id that is
        // still missing from the library instead.
        unavailableIDs = unavailable.union(unavailableIDs.subtracting(available))
        let departed = reconcileScopeEligibility()
        if viewMode == .daily {
            // Arrivals and scans never move Daily: only today's links and
            // the library rows behind them do.
            if departed != nil {
                dailySelectionLeft = true
            }
            refreshDailyState()
            joinDailyChanges()
            if let departed {
                presentScopeExit(departed, destination: nil)
            }
            return
        }
        // Under a scope filter, only arrivals the filter admits join the
        // open listing and are announced.
        let joinedIDs = Set(library.items.map(\.id)).subtracting(rankedItemIDs).filter { id in
            library.item(id: id).map { scopeFilter.admits($0) } ?? false
        }
        let returnedIDs = scopeReturnedIDs()
        let rowsCanJoin =
            !tabsFilter && rowsAreFree
            && (selectedID == nil || available.contains(selectedID!))
        let arrivalsCanJoin = !joinedIDs.isEmpty && rowsCanJoin
        let returnsCanJoin = !returnedIDs.isEmpty && rowsCanJoin
        if shouldResetForVisibleArrival() {
            resetForArrival()
        } else if pendingRefreshRerank, library.refreshState != .refreshing {
            freshListingKeepingSelection()
            if arrivalsCanJoin {
                AccessibilityNotification.Announcement(
                    joinedIDs.count == 1
                        ? "1 new reference" : "\(joinedIDs.count) new references"
                ).post()
            }
        } else if arrivalsCanJoin || returnsCanJoin {
            freshListingKeepingSelection()
            if arrivalsCanJoin {
                AccessibilityNotification.Announcement(
                    joinedIDs.count == 1
                        ? "1 new reference" : "\(joinedIDs.count) new references"
                ).post()
            }
        } else if listing.orderedIDs.isEmpty {
            selectedID = nil
        }
        if let departed {
            presentScopeExit(departed, destination: nil)
        }
    }

    /// No card, vault write, or pending open depends on the listed rows.
    private var rowsAreFree: Bool {
        copyCard == nil && renameCard == nil && todayLinkCard == nil
            && reparentCard == nil && scopeFilterCard == nil
            && !isMutationBusy && pendingOpen == nil
    }

    /// Rebuilds Daily when today's links or the library changed, even if
    /// only the order or a time did. Under a card, write, or pending open
    /// the change waits for `retryDeferredDailyJoin`.
    private func joinDailyChanges() {
        guard viewMode == .daily else {
            dailyJoinDeferred = false
            return
        }
        guard rowsAreFree else {
            dailyJoinDeferred = true
            return
        }
        dailyJoinDeferred = false
        if leaveUnsupportedDaily() {
            return
        }
        let isRefreshed = pendingRefreshRerank && library.refreshState != .refreshing
        if isRefreshed || dailyInputs?.daily != library.signals.today.daily
            || dailyInputs?.items != library.items
        {
            freshListingKeepingSelection()
        }
    }

    /// A card closing, a write settling, or an open finishing may let a
    /// deferred change in. `@Published` reports before the value lands, so
    /// the check runs on a later turn.
    private func retryDeferredDailyJoin() {
        guard dailyJoinDeferred else { return }
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, self.dailyJoinDeferred else { return }
            self.joinDailyChanges()
        }
    }

    private func refreshDailyState() {
        let next: RefsDailyLoadState =
            viewMode != .daily
            ? .ready
            : .resolve(
                hasRowsForToday: library.signals.today.daily != nil,
                isRefreshing: library.isRefreshingToday,
                support: library.dailySupport
            )
        if dailyState != next {
            dailyState = next
        }
    }

    /// Drops listed rows the active scope filter no longer admits after a
    /// refresh, keeping every other row in its place. A selected row that
    /// left the scope clears the actionable selection, so Return never
    /// opens whichever row inherited its index. Vanished rows stay
    /// unavailable as before. Returns the selected item that left.
    @discardableResult
    private func reconcileScopeEligibility() -> RefItem? {
        guard scopeFilter != .all else { return nil }
        let ineligible = Set(
            listing.orderedIDs.filter { id in
                guard let item = library.item(id: id) else { return false }
                return !scopeFilter.admits(item)
            })
        guard !ineligible.isEmpty else { return nil }
        let departed = selectedID.flatMap { id in
            ineligible.contains(id) ? library.item(id: id) : nil
        }
        // Counts stay frozen with the rows, as in `refreshingContent`:
        // only the dropped rows come off them.
        let openStates: Set<RefState> = [.reading, .next, .ready]
        let droppedOpen = ineligible.compactMap { library.item(id: $0) }
            .filter { openStates.contains($0.state) }.count
        let trimmed = listing.removing(
            ids: ineligible,
            totalCount: max(listing.totalCount - ineligible.count, 0),
            openCount: max(listing.openCount - droppedOpen, 0)
        )
        listing = trimmed
        scopeDepartedIDs.formUnion(ineligible)
        if tabsFilter, let tabsListing {
            self.tabsListing = RefsTabsListing(
                listing: trimmed,
                tabs: tabsListing.tabs.filter { !ineligible.contains($0.key) },
                preselectedID: tabsListing.preselectedID.flatMap {
                    ineligible.contains($0) ? nil : $0
                },
                currentID: tabsListing.currentID.flatMap {
                    ineligible.contains($0) ? nil : $0
                }
            )
        }
        if departed != nil {
            selectedID = nil
        }
        return departed
    }

    /// Explains why the selected reference left an active scope. The
    /// scope itself always stays; only the user changes it.
    private func presentScopeExit(_ item: RefItem, destination: String?) {
        guard panelIsVisible(), case .route(let route) = scopeFilter else { return }
        let exit = RefsBanner(
            kind: .warning,
            message: RefsScopeFilterPresentation.movedOutBanner(
                title: item.title.text, scope: route, destination: destination),
            actions: []
        )
        banner = exit
        scopeExitBanner = exit
    }

    /// Dropped rows the active scope filter admits again and the listing
    /// does not hold yet.
    private func scopeReturnedIDs() -> Set<String> {
        guard scopeFilter != .all else { return [] }
        return scopeDepartedIDs.filter { id in
            !listing.contains(id: id)
                && (library.item(id: id).map { scopeFilter.admits($0) } ?? false)
        }
    }

    /// A completed ⌘Z move back that returns the reference to the active
    /// scope puts its row back, selected, and retires the exit banner.
    private func restoreScopeAfterMoveBack(id: String) {
        guard scopeFilter != .all, !listing.contains(id: id),
            let item = library.item(id: id), scopeFilter.admits(item)
        else { return }
        if let scopeExitBanner, banner == scopeExitBanner {
            banner = nil
        }
        scopeExitBanner = nil
        selectedID = id
        freshListingKeepingSelection()
    }

    /// Merges the library's related publisher events into one pass. The
    /// pass reads current library state, so one main-actor turn covers a
    /// burst of item, signal, and Today-generation publications.
    private func scheduleLibraryDidPublish() {
        guard !libraryPublishPending else { return }
        libraryPublishPending = true
        libraryPublishTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard let self else { return }
            self.libraryPublishPending = false
            self.libraryPublishTask = nil
            self.libraryDidPublish()
        }
    }

    /// True when an untouched ordinary show is still inside its grace
    /// window and a qualifying arrival can reset the open panel.
    private func shouldResetForVisibleArrival() -> Bool {
        guard panelIsVisible(),
            let deadline = visibleArrivalDeadline,
            now() <= deadline,
            !tabsFilter,
            rowsAreFree
        else {
            return false
        }
        return arrivals.hasQualifying(
            item: { library.item(id: $0) },
            signals: library.signals
        )
    }

    /// A refresh that just started clears a stale rename status so it
    /// never masks the refresh-failure state.
    private func refreshStateDidChange() {
        if case .refreshing = library.refreshState {
            renameStatus = nil
        }
        refreshDailyState()
    }

    /// A finished scan installs its notice or banner; a scan that just
    /// started clears a stale rename status so it never masks the
    /// scanning state.
    private func scanDidFinish(_ outcome: RefsScanOutcome, origin: RefsScanOrigin) {
        // Keep the origin attached to this pass through its presentation
        // path; the approved silent branch adds no save-only notification.
        _ = origin
        scanNotice = outcome
        if panelIsVisible() {
            if outcome.kind != .failed {
                buildFreshListingForScan(outcome)
            }
            switch outcome.kind {
            case .succeeded:
                break
            case .partial:
                if banner.map(Self.isPDFBusyBanner) != true {
                    banner = RefsBanner(
                        kind: .warning,
                        message: RefsScanPresentation.bannerMessage(outcome) ?? "",
                        actions: [.copyDiagnostic]
                    )
                }
                lastDiagnostic = outcome.diagnostic
            case .failed:
                if banner.map(Self.isPDFBusyBanner) != true {
                    banner = RefsBanner(
                        kind: .error,
                        message: RefsScanPresentation.bannerMessage(outcome) ?? "",
                        actions: [.scanAgain, .copyDiagnostic]
                    )
                }
                lastDiagnostic = outcome.diagnostic
            }
            AccessibilityNotification.Announcement(
                RefsScanPresentation.announcement(outcome)
            ).post()
            scanNoticeSeen = true
        } else {
            switch outcome.kind {
            case .succeeded:
                if pendingScanBanner.map(Self.isPDFBusyBanner) != true {
                    pendingScanBanner = nil
                }
            case .partial:
                if pendingScanBanner.map(Self.isPDFBusyBanner) != true {
                    pendingScanBanner = RefsBanner(
                        kind: .warning,
                        message: RefsScanPresentation.bannerMessage(outcome) ?? "",
                        actions: [.copyDiagnostic]
                    )
                }
                lastDiagnostic = outcome.diagnostic
            case .failed:
                if pendingScanBanner.map(Self.isPDFBusyBanner) != true {
                    pendingScanBanner = RefsBanner(
                        kind: .error,
                        message: RefsScanPresentation.bannerMessage(outcome) ?? "",
                        actions: [.scanAgain, .copyDiagnostic]
                    )
                }
                lastDiagnostic = outcome.diagnostic
            }
            if outcome.kind != .succeeded || !outcome.created.isEmpty {
                scanNotifier(outcome)
            }
            scanNoticeSeen = false
        }
    }

    private func buildFreshListingForScan(_ outcome: RefsScanOutcome) {
        pendingRefreshRerank = false
        arrivals.markSeen(outcome.created.map(\.path))
        if tabsFilter {
            freshListingKeepingSelection()
            return
        }
        if viewMode == .daily {
            joinDailyChanges()
            return
        }
        if case .search = listing.mode {
            freshListingKeepingSelection()
            return
        }
        pruneKnownItems()
        let fresh = libraryListing()
        listing = fresh
        unavailableIDs = []
        if selectedID == selectionAtScanStart, !outcome.created.isEmpty {
            let createdIDs = outcome.created.map(\.path)
            if let first = createdIDs.first(where: { fresh.contains(id: $0) }) {
                selectedID = first
                return
            }
        }
        if let keep = selectedID, fresh.contains(id: keep) {
            selectedID = keep
        } else {
            selectedID = RefsSelectionPolicy.initial(in: fresh)
        }
    }

    private func hidePanel() {
        panelDismisser()
    }

    private func openSelected(_ target: RefsOpenTarget) -> Bool {
        CaptureSignpost.event("refs-open-dispatch")
        guard let id = selectedID else {
            if target == .highlights,
                tabsFilter,
                tabsState == .loading,
                listing.orderedIDs.isEmpty
            {
                heldTabsOpen = true
                return true
            }
            return false
        }
        // A vanished selected id is no longer in the listing, so this check
        // must come before the listing membership guard.
        if unavailableIDs.contains(id) {
            banner = RefsBanner(
                kind: .warning,
                message: "“\(id)” is no longer in your library.",
                actions: []
            )
            return true
        }
        guard listing.contains(id: id) else {
            return false
        }
        if tabsFilter, let tab = tabsListing?.tabs[id], isSynthetic(tab) {
            if target == .highlights {
                return selectOpenTab(tab)
            }
            showNoteActionWarning(for: tab)
            return true
        }
        guard let item = library.item(id: id) else {
            return false
        }
        // A refresh can move the selected reference outside the scope
        // before the listing reconciles: check eligibility as well as
        // identity, and never open a reference the scope no longer lists.
        if case .route(let route) = scopeFilter, !scopeFilter.admits(item) {
            banner = RefsBanner(
                kind: .warning,
                message: RefsScopeFilterPresentation.ineligibleOpenBanner(
                    title: item.title.text, scope: route),
                actions: []
            )
            return true
        }
        switch target {
        case .highlights:
            if tabsFilter, let tab = tabsListing?.tabs[id] {
                return openInHighlights(
                    item,
                    recordsOpen: false,
                    switchedFileName: tab.fileName
                )
            }
            return openInHighlights(item)
        case .note:
            opener.openNote(library.noteURL(for: item))
            return true
        case .task:
            return openReadingTask(for: item)
        case .reveal:
            let pdfMissing = library.signals.missingPDFs.contains(item.id)
            if pdfMissing || library.pdfURL(for: item) == nil {
                opener.openNote(library.noteURL(for: item))
            } else if let pdf = library.pdfURL(for: item) {
                opener.reveal(pdf)
            }
            return true
        case .defaultApp:
            return openWithDefaultApp(item)
        case .sourceURL:
            return openSourceURL(for: item)
        }
    }

    /// Opens the selected reference's source URL in the default browser
    /// (Watch on YouTube for videos), mirroring the ⌘K "Open Source URL"
    /// action. Rows without a source URL keep the panel up with a reason
    /// instead of beeping.
    private func openSourceURL(for item: RefItem) -> Bool {
        guard let raw = item.urls.first(where: { !$0.isEmpty }),
            let url = URL(string: raw),
            url.scheme == "http" || url.scheme == "https"
        else {
            banner = RefsBanner(
                kind: .warning,
                message: "No source URL for this reference.",
                actions: []
            )
            return true
        }
        _ = NSWorkspace.shared.open(url)
        return true
    }

    private func openStored(_ pending: PendingOpen) {
        guard let item = library.item(id: pending.id) else {
            banner = RefsBanner(
                kind: .warning,
                message: "“\(pending.id)” is no longer in your library.",
                actions: []
            )
            return
        }
        switch pending.target {
        case .highlights:
            openInHighlights(
                item,
                recordsOpen: pending.recordsOpen,
                switchedFileName: pending.switchedFileName
            )
        case .defaultApp:
            openWithDefaultApp(item)
        case .note, .reveal, .task, .sourceURL:
            openSelected(pending.target)
        }
    }

    private func noReadingTaskFeedback() {
        beep()
        AccessibilityNotification.Announcement("No reading task for this reference").post()
    }

    /// Opens one reference's reading task through the identical deep
    /// link the panel's Control-Return uses. Shared by `openSelected`
    /// and the headless Highlights task key.
    private func openReadingTask(for item: RefItem) -> Bool {
        guard let url = library.taskURL(for: item) else {
            noReadingTaskFeedback()
            return true
        }
        opener.openTask(url, blockID: item.task?.blockID)
        return true
    }

    private func reopenClosedTab(_ closed: RefsClosedTab) -> Bool {
        if let itemID = closed.itemID,
            let item = library.item(id: itemID)
        {
            pendingClosedTab = nil
            return openInHighlights(
                item,
                recordsOpen: false,
                switchedFileName: closed.fileName
            )
        }
        return openClosedTab(closed)
    }

    private func openClosedTab(_ closed: RefsClosedTab) -> Bool {
        guard let app = highlights.highlightsAppURL() else {
            pendingClosedTab = closed
            banner = RefsBanner(
                kind: .error,
                message: "Highlights isn’t installed where Bob Refs can find it.",
                actions: [.openInDefaultApp, .chooseHighlights]
            )
            return true
        }
        pendingClosedTab = nil
        hidePanel()
        opener.openInHighlights(closed.url, app: app) { [weak self] error in
            Task {
                await self?.finishClosedTabOpen(closed, error: error)
            }
        }
        return true
    }

    private func finishClosedTabOpen(_ closed: RefsClosedTab, error: Error?) {
        if let error {
            lastDiagnostic = RefsLibrary.boundedMessage(for: error)
            pendingClosedTab = closed
            panelRepresenter()
            banner = RefsBanner(
                kind: .error,
                message: "Highlights couldn’t open “\(closed.title)”.\n\(lastDiagnostic)",
                actions: [.tryAgain, .openInDefaultApp]
            )
        } else {
            pendingClosedTab = nil
            banner = nil
        }
    }

    private func openClosedTabInDefaultApp(_ closed: RefsClosedTab) {
        pendingClosedTab = nil
        hidePanel()
        opener.openWithDefaultApp(closed.url) { [weak self] error in
            Task {
                await self?.finishClosedTabDefaultAppOpen(closed, error: error)
            }
        }
    }

    private func finishClosedTabDefaultAppOpen(_ closed: RefsClosedTab, error: Error?) {
        if let error {
            lastDiagnostic = RefsLibrary.boundedMessage(for: error)
            pendingClosedTab = closed
            panelRepresenter()
            banner = RefsBanner(
                kind: .error,
                message: "Couldn’t open “\(closed.title)”.\n\(lastDiagnostic)",
                actions: [.tryAgain, .copyDiagnostic]
            )
        } else {
            pendingClosedTab = nil
            banner = nil
        }
    }

    private func finishLinkOpen(_ request: RefsLinkOpenRequest, error: Error?) {
        guard let error else { return }
        lastDiagnostic = RefsLibrary.boundedMessage(for: error)
        panelRepresenter()
        banner = RefsBanner(
            kind: .error,
            message: "Couldn’t open the \(request.site) link.\n\(lastDiagnostic)",
            actions: [.copyDiagnostic]
        )
    }

    @discardableResult
    private func openInHighlights(
        _ item: RefItem,
        recordsOpen: Bool = true,
        switchedFileName: String? = nil
    ) -> Bool {
        if library.signals.missingPDFs.contains(item.id) {
            opener.openNote(library.noteURL(for: item))
            return true
        }
        guard let pdf = library.pdfURL(for: item) else {
            opener.openNote(library.noteURL(for: item))
            return true
        }
        guard let app = highlights.highlightsAppURL() else {
            pendingOpen = PendingOpen(
                id: item.id,
                target: .highlights,
                recordsOpen: recordsOpen,
                switchedFileName: switchedFileName
            )
            banner = RefsBanner(
                kind: .error,
                message: "Highlights isn’t installed where Bob Refs can find it.",
                actions: [.openInDefaultApp, .chooseHighlights]
            )
            return true
        }
        pendingOpen = PendingOpen(
            id: item.id,
            target: .highlights,
            recordsOpen: recordsOpen,
            switchedFileName: switchedFileName
        )
        hidePanel()
        opener.openInHighlights(pdf, app: app) { [weak self] error in
            Task {
                await self?.finishHighlightsOpen(
                    itemID: item.id,
                    title: item.title.text,
                    error: error,
                    recordsOpen: recordsOpen,
                    switchedFileName: switchedFileName
                )
            }
        }
        return true
    }

    @discardableResult
    private func openWithDefaultApp(_ item: RefItem) -> Bool {
        if library.signals.missingPDFs.contains(item.id) {
            opener.openNote(library.noteURL(for: item))
            return true
        }
        guard let pdf = library.pdfURL(for: item) else {
            opener.openNote(library.noteURL(for: item))
            return true
        }
        pendingOpen = PendingOpen(
            id: item.id,
            target: .defaultApp,
            recordsOpen: true,
            switchedFileName: nil
        )
        hidePanel()
        opener.openWithDefaultApp(pdf) { [weak self] error in
            Task {
                await self?.finishDefaultAppOpen(
                    itemID: item.id,
                    title: item.title.text,
                    error: error
                )
            }
        }
        return true
    }

    private func finishHighlightsOpen(
        itemID: String,
        title: String,
        error: Error?,
        recordsOpen: Bool,
        switchedFileName: String?
    ) {
        if let error {
            lastDiagnostic = RefsLibrary.boundedMessage(for: error)
            pendingOpen = PendingOpen(
                id: itemID,
                target: .highlights,
                recordsOpen: recordsOpen,
                switchedFileName: switchedFileName
            )
            // Re-show without resetting: the query, scope, frozen
            // listing, selection, and pendingOpen all survive, and the
            // coordinator retains a visible Capture draft.
            panelRepresenter()
            banner = RefsBanner(
                kind: .error,
                message: "Highlights couldn’t open “\(title)”.\n\(lastDiagnostic)",
                actions: [.tryAgain, .openInDefaultApp]
            )
        } else {
            pendingOpen = nil
            banner = nil
            if recordsOpen {
                library.recordOpen(id: itemID)
            } else if let switchedFileName {
                tabsSession.recordSwitch(fileName: switchedFileName)
                tabsSelectionConsumed = true
            }
        }
    }

    private func finishDefaultAppOpen(itemID: String, title: String, error: Error?) {
        if let error {
            lastDiagnostic = RefsLibrary.boundedMessage(for: error)
            pendingOpen = PendingOpen(
                id: itemID,
                target: .defaultApp,
                recordsOpen: true,
                switchedFileName: nil
            )
            // Re-show without resetting, as above.
            panelRepresenter()
            banner = RefsBanner(
                kind: .error,
                message: "Couldn’t open “\(title)”.\n\(lastDiagnostic)",
                actions: [.tryAgain, .copyDiagnostic]
            )
        } else {
            pendingOpen = nil
            banner = nil
            library.recordOpen(id: itemID)
        }
    }
}
