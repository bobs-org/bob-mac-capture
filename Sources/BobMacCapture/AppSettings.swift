import CaptureCore
import Combine
import Foundation
import RefsCore

@MainActor
final class AppSettings: ObservableObject {
    /// Defaults key for the Highlights override path, shared with the
    /// Sendable locator read in AppDelegate.
    static let refsHighlightsAppPathKey = "refsHighlightsAppPath"
    nonisolated static let snipstopExecutableOverrideKey = "snipstopExecutableOverride"

    @Published var bobExecutableOverride: String {
        didSet { defaults.set(bobExecutableOverride, forKey: Keys.bobExecutableOverride) }
    }

    @Published var snipstopExecutableOverride: String {
        didSet { defaults.set(snipstopExecutableOverride, forKey: Keys.snipstopExecutableOverride) }
    }

    @Published var saseRecipeAssist: Bool {
        didSet { defaults.set(saseRecipeAssist, forKey: Keys.saseRecipeAssist) }
    }

    @Published var saseExecutableOverride: String {
        didSet { defaults.set(saseExecutableOverride, forKey: Keys.saseExecutableOverride) }
    }

    @Published var bobDirectory: String {
        didSet { defaults.set(bobDirectory, forKey: Keys.bobDirectory) }
    }

    @Published var useProductionHotkey: Bool {
        didSet { defaults.set(useProductionHotkey, forKey: Keys.useProductionHotkey) }
    }

    @Published var captureAliasHotkeyEnabled: Bool {
        didSet {
            defaults.set(captureAliasHotkeyEnabled, forKey: Keys.captureAliasHotkeyEnabled)
        }
    }

    @Published var refsHotkeyEnabled: Bool {
        didSet { defaults.set(refsHotkeyEnabled, forKey: Keys.refsHotkeyEnabled) }
    }

    @Published var refsAliasHotkeyEnabled: Bool {
        didSet {
            defaults.set(refsAliasHotkeyEnabled, forKey: Keys.refsAliasHotkeyEnabled)
        }
    }

    @Published var refsHighlightsOpenKey: RefsHighlightsOpenKey {
        didSet { defaults.set(refsHighlightsOpenKey.rawValue, forKey: Keys.refsHighlightsOpenKey) }
    }

    @Published var refsHighlightsTabsKey: RefsHighlightsTabsKey {
        didSet { defaults.set(refsHighlightsTabsKey.rawValue, forKey: Keys.refsHighlightsTabsKey) }
    }

    @Published var refsHighlightsCopyKey: RefsHighlightsCopyKey {
        didSet { defaults.set(refsHighlightsCopyKey.rawValue, forKey: Keys.refsHighlightsCopyKey) }
    }

    @Published var refsHighlightsCodeKey: RefsHighlightsCodeKey {
        didSet { defaults.set(refsHighlightsCodeKey.rawValue, forKey: Keys.refsHighlightsCodeKey) }
    }

    @Published var refsHighlightsLinkKey: RefsHighlightsLinkKey {
        didSet { defaults.set(refsHighlightsLinkKey.rawValue, forKey: Keys.refsHighlightsLinkKey) }
    }

    @Published var refsHighlightsTaskKey: RefsHighlightsTaskKey {
        didSet { defaults.set(refsHighlightsTaskKey.rawValue, forKey: Keys.refsHighlightsTaskKey) }
    }

    @Published var refsHighlightsAppPath: String {
        didSet { defaults.set(refsHighlightsAppPath, forKey: Keys.refsHighlightsAppPath) }
    }

    @Published var agendaEnabled: Bool {
        didSet { defaults.set(agendaEnabled, forKey: Keys.agendaEnabled) }
    }

    @Published var similarTasksEnabled: Bool {
        didSet { defaults.set(similarTasksEnabled, forKey: Keys.similarTasksEnabled) }
    }

    @Published var spellingEnabled: Bool {
        didSet { defaults.set(spellingEnabled, forKey: Keys.spellingEnabled) }
    }

    /// Off removes the digits beside the menu bar icon and their timer. The rows
    /// in the status menu stay.
    @Published var machineCapacityInMenuBar: Bool {
        didSet { defaults.set(machineCapacityInMenuBar, forKey: Keys.machineCapacityInMenuBar) }
    }

    @Published var typingTipsEnabled: Bool {
        didSet { defaults.set(typingTipsEnabled, forKey: Keys.typingTipsEnabled) }
    }

    @Published var capturePeekEnabled: Bool {
        didSet { defaults.set(capturePeekEnabled, forKey: Keys.capturePeekEnabled) }
    }

    @Published var refsNotifyOpenPDFUpdates: Bool {
        didSet { defaults.set(refsNotifyOpenPDFUpdates, forKey: Keys.refsNotifyOpenPDFUpdates) }
    }

    @Published var refsScanOnHighlightsSave: Bool {
        didSet { defaults.set(refsScanOnHighlightsSave, forKey: Keys.refsScanOnHighlightsSave) }
    }

    @Published var refsHighlightsLinkHintsEnabled: Bool {
        didSet {
            defaults.set(
                refsHighlightsLinkHintsEnabled, forKey: Keys.refsHighlightsLinkHintsEnabled)
        }
    }

    /// Announce snoozed-task wakes. Turning this off discards pending
    /// notices and clears UI/records, but keeps a healthy claim while
    /// compatible handling stays attached, so auto never falls back to
    /// a desktop banner. The wake scheduler runs independently.
    @Published var snoozeWakeAnnounce: Bool {
        didSet { defaults.set(snoozeWakeAnnounce, forKey: Keys.snoozeWakeAnnounce) }
    }

    /// Play one soft chime exactly once on actual presentation when
    /// enabled. Applies live.
    @Published var snoozeWakeChime: Bool {
        didSet { defaults.set(snoozeWakeChime, forKey: Keys.snoozeWakeChime) }
    }

    /// Hold notices while away (locked, displays asleep, session
    /// inactive, or idle at least 180 seconds). Applies live.
    @Published var snoozeWakeHoldWhileAway: Bool {
        didSet { defaults.set(snoozeWakeHoldWhileAway, forKey: Keys.snoozeWakeHoldWhileAway) }
    }

    /// Hold notices during running meetings. Applies live.
    @Published var snoozeWakeHoldDuringMeetings: Bool {
        didSet {
            defaults.set(
                snoozeWakeHoldDuringMeetings, forKey: Keys.snoozeWakeHoldDuringMeetings)
        }
    }

    /// The portable policy settings. Chime is presentation-only and
    /// stays out of the policy struct.
    var snoozeWakeNoticeSettings: SnoozeWakeNoticeSettings {
        SnoozeWakeNoticeSettings(
            announceWakes: snoozeWakeAnnounce,
            holdWhileAway: snoozeWakeHoldWhileAway,
            holdDuringMeetings: snoozeWakeHoldDuringMeetings
        )
    }

    /// Live agenda diagnostic from the store ("Last refreshed 14:32",
    /// "Couldn't refresh: …", or the old-bob hint). Transient: never
    /// persisted. AppDelegate keeps it in sync with the store.
    @Published var agendaDiagnostic = ""

    /// Live status for the independent walks-attention scan, including its
    /// last refresh time or an error/upgrade hint. Transient, never persisted.
    @Published var walksDiagnostic = ""

    /// Live status for the independent Keep mark lane. Transient, never
    /// persisted; AppDelegate keeps it in sync with KeepStatusStore.
    @Published var keepDiagnostic = ""

    /// What the last sync-conflict check found. Transient, never persisted;
    /// AppDelegate keeps it in sync with ConflictStatusStore.
    @Published var conflictsDiagnostic = ""

    /// What the last machine capacity check found. Transient, never persisted;
    /// AppDelegate keeps it in sync with MachineCapacityStore.
    @Published var capacityDiagnostic = ""

    /// Live bob CLI Settings row from the same store as the title.
    /// Transient, never persisted; AppDelegate keeps it in sync with
    /// BobVersionStore. The value has no `bob ` prefix: the row label
    /// names the program.
    @Published var bobVersionLabel = "Not resolved"

    /// Metadata-only wake-notice diagnostics (claim, capability, last receipt,
    /// hold reason, verification, queue counts, channel, failure). Transient,
    /// never persisted. AppDelegate refreshes it from the coordinator.
    @Published var snoozeWakeDiagnostic = "Wake notices: not started"

    @Published var canceledDraftStashCapacity: Int {
        didSet {
            let clamped = Self.clampedCanceledDraftStashCapacity(canceledDraftStashCapacity)
            if canceledDraftStashCapacity != clamped {
                canceledDraftStashCapacity = clamped
            }
            defaults.set(canceledDraftStashCapacity, forKey: Keys.canceledDraftStashCapacity)
        }
    }

    @Published var refsInspectorNotesPageSize: Int {
        didSet {
            let clamped = Self.clampedRefsInspectorNotesPageSize(
                refsInspectorNotesPageSize
            )
            if refsInspectorNotesPageSize != clamped {
                refsInspectorNotesPageSize = clamped
            }
            defaults.set(
                refsInspectorNotesPageSize,
                forKey: Keys.refsInspectorNotesPageSize
            )
        }
    }

    // `didSet` (not a setter method) so every existing call site that assigns
    // `diagnosticStatus` directly gets recorded without further wiring.
    @Published var diagnosticStatus: String = "Starting" {
        didSet {
            guard diagnosticStatus != oldValue else {
                return
            }
            recordDiagnostic(diagnosticStatus)
        }
    }
    @Published var resolvedBobPath: String = "Not resolved"
    @Published var resolvedSnipstopPath: String = "Not resolved"
    @Published var snipstopDiagnostic = "Loading Snipstop catalog…"
    @Published var signingDiagnostic: String = "Not checked"
    // Metadata-only (status strings never contain captured text), bounded so Settings
    // can show recent activity without an unbounded in-memory log.
    @Published private(set) var diagnosticHistory: [String] = []

    private static let diagnosticHistoryLimit = 20
    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        bobExecutableOverride = defaults.string(forKey: Keys.bobExecutableOverride) ?? ""
        snipstopExecutableOverride =
            defaults.string(forKey: Keys.snipstopExecutableOverride) ?? ""
        saseRecipeAssist = defaults.object(forKey: Keys.saseRecipeAssist) as? Bool ?? true
        saseExecutableOverride = defaults.string(forKey: Keys.saseExecutableOverride) ?? ""
        bobDirectory = defaults.string(forKey: Keys.bobDirectory) ?? ""
        useProductionHotkey =
            defaults.object(forKey: Keys.useProductionHotkey) == nil
            ? true
            : defaults.bool(forKey: Keys.useProductionHotkey)
        captureAliasHotkeyEnabled =
            defaults.object(forKey: Keys.captureAliasHotkeyEnabled) == nil
            ? true
            : defaults.bool(forKey: Keys.captureAliasHotkeyEnabled)
        refsHotkeyEnabled =
            defaults.object(forKey: Keys.refsHotkeyEnabled) == nil
            ? true
            : defaults.bool(forKey: Keys.refsHotkeyEnabled)
        refsAliasHotkeyEnabled =
            defaults.object(forKey: Keys.refsAliasHotkeyEnabled) == nil
            ? true
            : defaults.bool(forKey: Keys.refsAliasHotkeyEnabled)
        if let raw = defaults.string(forKey: Keys.refsHighlightsOpenKey),
            let key = RefsHighlightsOpenKey(rawValue: raw)
        {
            refsHighlightsOpenKey = key
        } else {
            // The `highlights_open_key` epic decision defaults the
            // Highlights-frontmost takeover to Command-O.
            refsHighlightsOpenKey = .cmdO
        }
        if let raw = defaults.string(forKey: Keys.refsHighlightsTabsKey),
            let key = RefsHighlightsTabsKey(rawValue: raw)
        {
            refsHighlightsTabsKey = key
        } else {
            // The Highlights Tabs key defaults to Command-T.
            refsHighlightsTabsKey = .cmdT
        }
        if let raw = defaults.string(forKey: Keys.refsHighlightsCopyKey),
            let key = RefsHighlightsCopyKey(rawValue: raw)
        {
            refsHighlightsCopyKey = key
        } else {
            // The Highlights Copy key defaults to Command-Y.
            refsHighlightsCopyKey = .cmdY
        }
        if let raw = defaults.string(forKey: Keys.refsHighlightsCodeKey),
            let key = RefsHighlightsCodeKey(rawValue: raw)
        {
            refsHighlightsCodeKey = key
        } else {
            refsHighlightsCodeKey = .cmdB
        }
        if let raw = defaults.string(forKey: Keys.refsHighlightsLinkKey),
            let key = RefsHighlightsLinkKey(rawValue: raw)
        {
            refsHighlightsLinkKey = key
        } else {
            refsHighlightsLinkKey = .cmdL
        }
        if let raw = defaults.string(forKey: Keys.refsHighlightsTaskKey),
            let key = RefsHighlightsTaskKey(rawValue: raw)
        {
            refsHighlightsTaskKey = key
        } else {
            refsHighlightsTaskKey = .ctrlReturn
        }
        refsHighlightsAppPath = defaults.string(forKey: Keys.refsHighlightsAppPath) ?? ""
        agendaEnabled =
            defaults.object(forKey: Keys.agendaEnabled) == nil
            ? true
            : defaults.bool(forKey: Keys.agendaEnabled)
        similarTasksEnabled =
            defaults.object(forKey: Keys.similarTasksEnabled) == nil
            ? true
            : defaults.bool(forKey: Keys.similarTasksEnabled)
        spellingEnabled = defaults.object(forKey: Keys.spellingEnabled) as? Bool ?? true
        machineCapacityInMenuBar =
            defaults.object(forKey: Keys.machineCapacityInMenuBar) as? Bool ?? true
        typingTipsEnabled =
            defaults.object(forKey: Keys.typingTipsEnabled) == nil
            ? true
            : defaults.bool(forKey: Keys.typingTipsEnabled)
        capturePeekEnabled =
            defaults.object(forKey: Keys.capturePeekEnabled) == nil
            ? true
            : defaults.bool(forKey: Keys.capturePeekEnabled)
        refsNotifyOpenPDFUpdates =
            defaults.object(forKey: Keys.refsNotifyOpenPDFUpdates) == nil
            ? true
            : defaults.bool(forKey: Keys.refsNotifyOpenPDFUpdates)
        refsScanOnHighlightsSave =
            defaults.object(forKey: Keys.refsScanOnHighlightsSave) == nil
            ? true
            : defaults.bool(forKey: Keys.refsScanOnHighlightsSave)
        refsHighlightsLinkHintsEnabled =
            defaults.object(forKey: Keys.refsHighlightsLinkHintsEnabled) == nil
            ? true
            : defaults.bool(forKey: Keys.refsHighlightsLinkHintsEnabled)
        snoozeWakeAnnounce =
            defaults.object(forKey: Keys.snoozeWakeAnnounce) == nil
            ? true
            : defaults.bool(forKey: Keys.snoozeWakeAnnounce)
        snoozeWakeChime =
            defaults.object(forKey: Keys.snoozeWakeChime) == nil
            ? true
            : defaults.bool(forKey: Keys.snoozeWakeChime)
        snoozeWakeHoldWhileAway =
            defaults.object(forKey: Keys.snoozeWakeHoldWhileAway) == nil
            ? true
            : defaults.bool(forKey: Keys.snoozeWakeHoldWhileAway)
        snoozeWakeHoldDuringMeetings =
            defaults.object(forKey: Keys.snoozeWakeHoldDuringMeetings) == nil
            ? true
            : defaults.bool(forKey: Keys.snoozeWakeHoldDuringMeetings)
        canceledDraftStashCapacity = Self.loadCanceledDraftStashCapacity(from: defaults)
        refsInspectorNotesPageSize = Self.loadRefsInspectorNotesPageSize(from: defaults)
    }

    var hotKeyConfiguration: HotKeyConfiguration {
        useProductionHotkey ? .production : .development
    }

    static func clampedCanceledDraftStashCapacity(_ capacity: Int) -> Int {
        CanceledDraftStash.clampedCapacity(capacity)
    }

    static func clampedRefsInspectorNotesPageSize(_ size: Int) -> Int {
        RefsNotesPage.clampedSize(size)
    }

    private static func loadCanceledDraftStashCapacity(from defaults: UserDefaults) -> Int {
        guard let value = defaults.object(forKey: Keys.canceledDraftStashCapacity) else {
            return CanceledDraftStash.defaultCapacity
        }

        if let capacity = value as? Int {
            return clampedCanceledDraftStashCapacity(capacity)
        }
        if let number = value as? NSNumber {
            return clampedCanceledDraftStashCapacity(number.intValue)
        }
        return CanceledDraftStash.defaultCapacity
    }

    private static func loadRefsInspectorNotesPageSize(from defaults: UserDefaults) -> Int {
        guard let value = defaults.object(forKey: Keys.refsInspectorNotesPageSize) else {
            return RefsNotesPage.defaultSize
        }

        if let size = value as? Int {
            return clampedRefsInspectorNotesPageSize(size)
        }
        if let number = value as? NSNumber {
            return clampedRefsInspectorNotesPageSize(number.intValue)
        }
        return RefsNotesPage.defaultSize
    }

    private func recordDiagnostic(_ message: String) {
        let timestamp = Self.timestampFormatter.string(from: Date())
        diagnosticHistory.append("\(timestamp)  \(message)")
        if diagnosticHistory.count > Self.diagnosticHistoryLimit {
            diagnosticHistory.removeFirst(diagnosticHistory.count - Self.diagnosticHistoryLimit)
        }
    }
}

private enum Keys {
    static let bobExecutableOverride = "bobExecutableOverride"
    static let snipstopExecutableOverride = AppSettings.snipstopExecutableOverrideKey
    static let saseRecipeAssist = "saseRecipeAssist"
    static let saseExecutableOverride = "saseExecutableOverride"
    static let bobDirectory = "bobDirectory"
    static let useProductionHotkey = "useProductionHotkey"
    static let captureAliasHotkeyEnabled = "captureAliasHotkeyEnabled"
    static let refsHotkeyEnabled = "refsHotkeyEnabled"
    static let refsAliasHotkeyEnabled = "refsAliasHotkeyEnabled"
    static let refsHighlightsOpenKey = "refsHighlightsOpenKey"
    static let refsHighlightsTabsKey = "refsHighlightsTabsKey"
    static let refsHighlightsCopyKey = "refsHighlightsCopyKey"
    static let refsHighlightsCodeKey = "refsHighlightsCodeKey"
    static let refsHighlightsLinkKey = "refsHighlightsLinkKey"
    static let refsHighlightsTaskKey = "refsHighlightsTaskKey"
    static let refsHighlightsAppPath = AppSettings.refsHighlightsAppPathKey
    static let canceledDraftStashCapacity = "canceledDraftStashCapacity"
    static let refsInspectorNotesPageSize = "refsInspectorNotesPageSize"
    static let agendaEnabled = "agendaEnabled"
    static let similarTasksEnabled = "similarTasksEnabled"
    static let spellingEnabled = "spellingEnabled"
    static let machineCapacityInMenuBar = "machineCapacityInMenuBar"
    static let typingTipsEnabled = "typingTipsEnabled"
    static let capturePeekEnabled = "capturePeekEnabled"
    static let refsNotifyOpenPDFUpdates = "refsNotifyOpenPDFUpdates"
    static let refsScanOnHighlightsSave = "refsScanOnHighlightsSave"
    static let refsHighlightsLinkHintsEnabled = "refsHighlightsLinkHintsEnabled"
    static let snoozeWakeAnnounce = "snoozeWakeAnnounce"
    static let snoozeWakeChime = "snoozeWakeChime"
    static let snoozeWakeHoldWhileAway = "snoozeWakeHoldWhileAway"
    static let snoozeWakeHoldDuringMeetings = "snoozeWakeHoldDuringMeetings"
}
