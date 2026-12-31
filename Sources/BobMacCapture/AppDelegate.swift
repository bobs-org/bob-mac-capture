import AppKit
import CaptureCore
import Combine
import RefsCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = AppSettings()
    lazy var canceledDraftStash = CanceledDraftStash(
        capacity: settings.canceledDraftStashCapacity,
        store: Self.makeCanceledDraftStashStore(settings: settings)
    )
    // Lazy because NotificationService's default center is `UNUserNotificationCenter.current()`,
    // which raises NSInternalInconsistencyException in a process that has no app bundle. Eagerly
    // building it here made `AppDelegate()` unconstructible under `swift test`, aborting the whole
    // xctest process. Every real touch still happens at or after `applicationWillFinishLaunching`,
    // so the delegate is assigned before any authorization request exactly as before.
    lazy var notificationService = NotificationService(
        showCapture: { [weak self] in
            self?.showCapturePanel()
        },
        showRefs: { [weak self] notePath in
            self?.panelCoordinator?.showRefs(source: .scanResults)
            if let notePath {
                self?.refsPanelModel?.selectCatalogNoteIfPresent(notePath)
            }
        }
    )

    var settingsPresentation = SettingsPresentation()
    var relauncher = AppRelauncher()
    /// Asked before Quit or Restart when the stash is off and captures still wait.
    var confirmLosingWaitingCaptures: () -> Bool = {
        let alert = NSAlert()
        alert.messageText = "Quit and lose the waiting captures?"
        alert.informativeText =
            "The stash is off, so the captures you have not sent will be lost."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit").hasDestructiveAction = true
        NSApp.activate()
        return alert.runModal() == .alertSecondButtonReturn
    }
    /// Restart already asked and waited, so the quit it causes does neither again.
    private var restartIsUnderWay = false

    private var statusItem: NSStatusItem?
    var hotKeyRegistry: HotKeyRegistry?
    var panelController: CapturePanelController?
    var panelModel: CapturePanelModel?
    var eventNotePanelModel: GcalNotePanelModel?
    var meetingNotesPanelModel: MeetingNotesPanelModel?
    private var savedTemplateShelf: SavedTemplateShelf?
    private var agendaStore: CaptureAgendaStore?
    private var snoozeWakeScheduler: SnoozeWakeScheduler?
    private var snoozeNoticeCoordinator: SnoozeNoticeCoordinator?
    private var snoozeWakeHUD: SnoozeWakeHUDController?
    private let probeDisplayOverrides = ProbeDisplayOverrides()
    private var acceptanceProbe: SnoozeWakeAcceptanceProbe?
    private var walkAttentionStore: WalkAttentionStore?
    private var keepStatusStore: KeepStatusStore?
    private var conflictStatusStore: ConflictStatusStore?
    private var machineCapacityStore: MachineCapacityStore?
    private var machineCapacityMenu: MachineCapacityMenu?
    private var bobVersionStore: BobVersionStore?
    private var snipstopCatalogStore: SnipstopCatalogStore?
    private lazy var saseLspStore = SaseLspStore(
        enabled: settings.saseRecipeAssist,
        executableOverride: settings.saseExecutableOverride
    )
    private var agendaCancellables: Set<AnyCancellable> = []
    private var vaultWatcher: VaultTargetWatcher?
    private let targetsCache = CaptureTargetsCache()
    var targetsRefreshGate = CaptureTargetsRefreshGate()
    private var processClient: BobProcessClient?
    private var settingsWindowController: SettingsWindowController<SettingsView>?
    private var settingsCancellables: Set<AnyCancellable> = []
    private var hotKeyCancellables: Set<AnyCancellable> = []
    private var statusItemController: StatusItemController?
    private var statusItemCancellables: Set<AnyCancellable> = []
    var refsLibrary: RefsLibrary?
    private var refsPanelModel: RefsPanelModel?
    private var refsPanelController: RefsPanelController?
    private var panelCoordinator: BobPanelCoordinator?
    var highlightsTakeover: HighlightsTakeover?
    private var highlightsSaveKeyMonitor: HighlightsSaveKeyMonitor?
    private var highlightsLinkHintsController: HighlightsLinkHintsController?
    private var highlightsLinkHintsKeyMonitor: HighlightsLinkHintsKeyMonitor?
    private var refsCancellables: Set<AnyCancellable> = []
    private var scanReceiptObserver: RefsScanReceiptObserver?
    private var postSubmitRefreshTask: Task<Void, Never>?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // No nib supplies a main menu under the explicit `BobMacCaptureMain` entry point,
        // so without this the app loses Cmd-X/C/V/A/Z and Cmd-Q even though it is not a
        // regular windowed app.
        NSApp.mainMenu = Self.makeMainMenu()

        let settings = settings
        let notificationService = notificationService
        let canceledDraftStash = canceledDraftStash
        let snipstopCatalogStore = SnipstopCatalogStore(
            executableOverride: settings.snipstopExecutableOverride
        )
        self.snipstopCatalogStore = snipstopCatalogStore
        let savedTemplateShelf = SavedTemplateShelf()
        self.savedTemplateShelf = savedTemplateShelf
        observeCanceledDraftStashCapacity()
        let bobVersionStore = BobVersionStore(processClient: nil)
        self.bobVersionStore = bobVersionStore
        // Settings lives in an app-owned non-activating panel, not the
        // SwiftUI Settings scene: activation requests from the status menu
        // are declined on macOS 26, and the panel takes focus on its own.
        let saseLspStore = saseLspStore
        let settingsWindowController = SettingsWindowController { [weak self] in
            SettingsView(
                settings: settings,
                bobVersionStore: bobVersionStore,
                saseLspStore: saseLspStore,
                notificationService: notificationService,
                canceledDraftStash: canceledDraftStash,
                savedTemplateShelf: savedTemplateShelf,
                onResetOpenHistory: { [weak self] in self?.refsLibrary?.resetOpenHistory() },
                onResetTypingTips: { [weak self] in
                    if let model = self?.panelModel {
                        model.resetTypingTips()
                    } else {
                        AliasTipLedgerStore().reset()
                    }
                },
                onClearNoteGotoHistory: { [weak self] in self?.panelModel?.clearNoteGotoHistory() },
                onRecheckSnippets: { [weak self] in
                    self?.snipstopCatalogStore?.refresh(reason: "Settings Recheck Snippets")
                },
                // Settings is built when it is first shown, after the panel model exists.
                snippetPublisher: self?.panelModel?.snippetPublisher
            )
        }
        self.settingsWindowController = settingsWindowController
        settingsWindowController.onVisibilityChange = { [weak self] in
            self?.bobPanelVisibilityChangedForLinkHints()
        }
        settingsPresentation = SettingsPresentation {
            settingsWindowController.show()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureStatusItem()
        configureProcessClient()

        let savedTemplateShelf = self.savedTemplateShelf ?? SavedTemplateShelf()
        savedTemplateShelf.processClient = processClient
        let model = CapturePanelModel(
            processClient: processClient,
            canceledDraftStash: canceledDraftStash,
            savedTemplateShelf: savedTemplateShelf,
            noteGotoOpenLogStore: Self.makeNoteGotoOpenLogStore(settings: settings),
            snipstopCatalogStore: snipstopCatalogStore,
            saseLspStore: saseLspStore,
            spellingStore: CaptureSpellingStore(checker: MacSpellingChecker())
        )
        model.notificationService = notificationService
        panelModel = model
        snipstopCatalogStore?.start()
        model.spellingStore?.start()
        observeSnipstopSettings()
        settings.$saseRecipeAssist
            .dropFirst()
            .sink { [weak self] enabled in
                guard let self else { return }
                self.saseLspStore.configure(
                    enabled: enabled, executableOverride: self.settings.saseExecutableOverride)
            }
            .store(in: &agendaCancellables)
        settings.$saseExecutableOverride
            .dropFirst()
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .sink { [weak self] path in
                guard let self else { return }
                self.saseLspStore.configure(
                    enabled: self.settings.saseRecipeAssist, executableOverride: path)
            }
            .store(in: &agendaCancellables)
        model.captureCompletionSnapshotsRefreshIfNeeded(force: true)
        savedTemplateShelf.refresh(reason: .launch)
        let agendaStore = CaptureAgendaStore(
            processClient: processClient,
            vaultRootPath: Self.vaultRootURL(bobDirectory: settings.bobDirectory).path
        )
        self.agendaStore = agendaStore
        snoozeWakeScheduler = SnoozeWakeScheduler(
            agendaStore: agendaStore,
            processClient: processClient
        )
        model.agendaStore = agendaStore
        let walkAttentionStore = WalkAttentionStore(
            processClient: processClient,
            vaultRootPath: Self.vaultRootURL(bobDirectory: settings.bobDirectory).path
        )
        self.walkAttentionStore = walkAttentionStore
        model.walkAttentionStore = walkAttentionStore
        let keepStatusStore = KeepStatusStore(processClient: processClient)
        self.keepStatusStore = keepStatusStore
        model.keepStatusStore = keepStatusStore
        let conflictStatusStore = ConflictStatusStore(
            processClient: processClient,
            vaultRootPath: Self.vaultRootURL(bobDirectory: settings.bobDirectory).path
        )
        self.conflictStatusStore = conflictStatusStore
        model.conflictStatusStore = conflictStatusStore
        conflictStatusStore.$alarm
            .removeDuplicates()
            .sink { [weak self] alarm in
                self?.statusItemController?.setConflict(alarm)
            }
            .store(in: &statusItemCancellables)
        conflictStatusStore.$diagnostic
            .sink { [weak self] line in
                self?.settings.conflictsDiagnostic = line
            }
            .store(in: &agendaCancellables)
        let machineCapacityStore = MachineCapacityStore(
            processClient: processClient, showsInMenuBar: settings.machineCapacityInMenuBar)
        self.machineCapacityStore = machineCapacityStore
        model.machineCapacityStore = machineCapacityStore
        machineCapacityMenu?.onOpen = { [weak machineCapacityStore] in
            machineCapacityStore?.refresh(reason: .menuOpen)
        }
        machineCapacityStore.$rows
            .sink { [weak self] rows in
                self?.machineCapacityMenu?.rows = rows
            }
            .store(in: &statusItemCancellables)
        machineCapacityStore.$rows
            .combineLatest(settings.$machineCapacityInMenuBar)
            .map { rows, isShown in isShown ? rows : [] }
            .sink { [weak self] rows in
                self?.statusItemController?.setCapacity(rows)
            }
            .store(in: &statusItemCancellables)
        machineCapacityStore.$diagnostic
            .sink { [weak self] line in
                self?.settings.capacityDiagnostic = line
            }
            .store(in: &agendaCancellables)
        settings.$machineCapacityInMenuBar
            .dropFirst()
            .removeDuplicates()
            .sink { [weak machineCapacityStore] enabled in
                machineCapacityStore?.showsInMenuBar = enabled
            }
            .store(in: &agendaCancellables)
        let bobVersionStore: BobVersionStore
        if let existing = self.bobVersionStore {
            bobVersionStore = existing
            bobVersionStore.processClient = processClient
        } else {
            bobVersionStore = BobVersionStore(processClient: processClient)
            self.bobVersionStore = bobVersionStore
        }
        model.bobVersionStore = bobVersionStore
        let eventNotePanelModel = GcalNotePanelModel(processClient: processClient) { [weak self] in
            self?.agendaStore?.refresh(reason: .show)
        }
        self.eventNotePanelModel = eventNotePanelModel
        let meetingNotesPanelModel = MeetingNotesPanelModel(processClient: processClient)
        meetingNotesPanelModel.onReceipt = { [weak self] receipt in
            switch receipt.outcome {
            case .filed, .queued:
                self?.handleCaptureSuccess()
            default:
                break
            }
        }
        self.meetingNotesPanelModel = meetingNotesPanelModel
        // The Agenda toggle applies live: the store keeps refreshing
        // for the close-list bounds while the model stops measuring,
        // planning, and showing.
        model.agendaEnabled = settings.agendaEnabled
        settings.$agendaEnabled
            .dropFirst()
            .removeDuplicates()
            .sink { [weak model] enabled in
                model?.agendaEnabled = enabled
            }
            .store(in: &agendaCancellables)
        model.similarTasksEnabled = settings.similarTasksEnabled
        settings.$similarTasksEnabled
            .dropFirst()
            .removeDuplicates()
            .sink { [weak model] enabled in
                model?.similarTasksEnabled = enabled
            }
            .store(in: &agendaCancellables)
        model.spellingEnabled = settings.spellingEnabled
        settings.$spellingEnabled
            .dropFirst()
            .removeDuplicates()
            .sink { [weak model] enabled in
                model?.spellingEnabled = enabled
            }
            .store(in: &agendaCancellables)
        model.typingTipsEnabled = settings.typingTipsEnabled
        settings.$typingTipsEnabled
            .dropFirst()
            .removeDuplicates()
            .sink { [weak model] enabled in
                model?.typingTipsEnabled = enabled
            }
            .store(in: &agendaCancellables)
        // The Agenda diagnostic follows the store live, so Settings
        // shows the last refresh time, the refresh failure, or the
        // old-bob upgrade hint without polling. The pure function
        // reads the emitted pair, never `willSet`-stale properties.
        settings.agendaDiagnostic = agendaStore.diagnosticLine()
        agendaStore.$status
            .combineLatest(agendaStore.$lastRefreshedAt)
            .dropFirst()
            .sink { [weak self] status, lastRefreshedAt in
                self?.settings.agendaDiagnostic =
                    CaptureAgendaStore.diagnosticLine(
                        status: status,
                        lastRefreshedAt: lastRefreshedAt
                    )
            }
            .store(in: &agendaCancellables)
        settings.walksDiagnostic = walkAttentionStore.diagnosticLine()
        walkAttentionStore.$status
            .combineLatest(walkAttentionStore.$lastRefreshedAt)
            .dropFirst()
            .sink { [weak self] status, lastRefreshedAt in
                self?.settings.walksDiagnostic =
                    WalkAttentionStore.diagnosticLine(
                        status: status,
                        lastRefreshedAt: lastRefreshedAt
                    )
            }
            .store(in: &agendaCancellables)
        settings.keepDiagnostic = keepStatusStore.diagnosticLine()
        keepStatusStore.$status
            .combineLatest(keepStatusStore.$snapshot, keepStatusStore.$lastRefreshedAt)
            .dropFirst()
            .sink { [weak self] status, snapshot, lastRefreshedAt in
                self?.settings.keepDiagnostic = KeepStatusStore.diagnosticLine(
                    status: status,
                    snapshot: snapshot,
                    lastRefreshedAt: lastRefreshedAt
                )
            }
            .store(in: &agendaCancellables)
        settings.bobVersionLabel = bobVersionStore.settingsLabel
        bobVersionStore.$settingsLabel
            .dropFirst()
            .sink { [weak self] label in
                self?.settings.bobVersionLabel = label
            }
            .store(in: &agendaCancellables)
        let capturePanelController = CapturePanelController(
            model: model,
            eventNotes: eventNotePanelModel,
            meetingNotes: meetingNotesPanelModel,
            reduceMotion: { [weak self] in
                self?.probeDisplayOverrides.motion()
                    ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
        )
        panelController = capturePanelController
        capturePanelController.setPeekEnabled(settings.capturePeekEnabled)
        settings.$capturePeekEnabled
            .dropFirst()
            .removeDuplicates()
            .sink { [weak capturePanelController] enabled in
                capturePanelController?.setPeekEnabled(enabled)
            }
            .store(in: &agendaCancellables)
        capturePanelController.prewarm()
        // Prefetch after prewarm so the first hotkey after login already
        // has agenda data without slowing the show path.
        agendaStore.refresh(reason: .launch)
        // Walks scans the whole vault; keep it on its own process lane and
        // start it only after the agenda's first request has been launched.
        walkAttentionStore.refresh(reason: .launch)
        // Keep status paints its cache first. Network refresh waits for a
        // visible panel show and Bob's own presence gates.
        keepStatusStore.refresh(reason: .launch)
        conflictStatusStore.start()
        machineCapacityStore.start()
        bobVersionStore.refresh(reason: .launch)
        // A capture-landed pulse per successful submit, plus a Today
        // refresh with the snapshot marked stale so the next Refs open
        // re-reads it. A dedicated set: the stash-capacity observer guards
        // on `settingsCancellables` being empty.
        model.$successAnnouncementTick
            .dropFirst()
            .sink { [weak self] _ in
                self?.statusItemController?.playCaptureLandedPulse()
                self?.handleCaptureSuccess()
            }
            .store(in: &statusItemCancellables)

        hotKeyRegistry = HotKeyRegistry { [weak self] action in
            switch action {
            case .capture:
                CaptureSignpost.event("hotkey-received")
                Task { @MainActor in
                    self?.showCapturePanel()
                }
            case .captureAlias:
                CaptureSignpost.event("hotkey-received")
                Task { @MainActor in
                    self?.handleCaptureAliasPress()
                }
            case .refs, .refsAlias, .refsHighlightsOpen:
                CaptureSignpost.event("refs-hotkey-received")
                Task { @MainActor in
                    self?.panelCoordinator?.toggleRefs()
                }
            case .refsHighlightsTabs:
                CaptureSignpost.event("refs-tabs-hotkey-received")
                Task { @MainActor in
                    self?.panelCoordinator?.toggleRefsTabs()
                }
            case .refsHighlightsCopy:
                CaptureSignpost.event("refs-copy-hotkey-received")
                Task { @MainActor in
                    self?.panelCoordinator?.openRefsCopyFromHighlights(entry: .card)
                }
            case .refsHighlightsCode:
                CaptureSignpost.event("refs-code-hotkey-received")
                Task { @MainActor in
                    self?.panelCoordinator?.openRefsCopyFromHighlights(entry: .code)
                }
            case .refsHighlightsLinks:
                CaptureSignpost.event("refs-links-hotkey-received")
                Task { @MainActor in
                    self?.panelCoordinator?.openRefsCopyFromHighlights(entry: .links)
                }
            case .refsHighlightsTask:
                CaptureSignpost.event("refs-task-hotkey-received")
                Task { @MainActor in self?.panelCoordinator?.openRefsTaskFromHighlights() }
            }
        }
        registerHotKey()
        settings.$captureAliasHotkeyEnabled
            .dropFirst()
            .sink { [weak self] enabled in
                self?.registerCaptureAliasHotKey(enabled: enabled)
            }
            .store(in: &hotKeyCancellables)
        let signingState = BundleSigningInspector.currentBundleState()
        settings.signingDiagnostic = signingState.diagnosticText
        configureRefsStack(signingState: signingState)
        configureVaultWatcher()
        observeBobSettings()
        configureSnoozeWakeNotice()
        refreshTargetsWhenPossible(reason: .launch)
        CaptureSignpost.event("launch-complete")
        saseLspStore.warmUp()
        if BobMacCaptureLaunchContext.requestsInstallRestartNotification(
            ProcessInfo.processInfo.arguments
        ) {
            CaptureSignpost.event("install-restart-notification-requested")
            notificationService.notifyInstallComplete()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let writeInFlight = panelModel?.oneItemWriteInFlight == true
        if !restartIsUnderWay, !writeInFlight, !mayLoseWaitingCaptures() {
            return .terminateCancel
        }
        guard writeInFlight || saseLspStore.session != nil else { return .terminateNow }
        Task { [saseLspStore, panelModel] in
            // A capture Bob is still writing must not go on the stash as unsent.
            await panelModel?.waitForOneItemWrite()
            if writeInFlight, !restartIsUnderWay, !mayLoseWaitingCaptures() {
                sender.reply(toApplicationShouldTerminate: false)
                return
            }
            await saseLspStore.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// True when quitting now loses nothing, or the user accepted the loss.
    private func mayLoseWaitingCaptures() -> Bool {
        guard panelModel?.quittingLosesWaitingCaptures == true else { return true }
        return confirmLosingWaitingCaptures()
    }

    func applicationWillTerminate(_ notification: Notification) {
        // The canceled-draft stash is write-through on every mutation, so the only
        // terminate-time work is pushing the live editor draft. Force quit, a crash,
        // and SIGKILL still lose an unsent draft. A terminate-only stash flush would
        // drop drafts on those paths.
        panelModel?.stashDraftForTermination()
        hotKeyRegistry?.invalidate()
        highlightsTakeover?.stop()
        highlightsSaveKeyMonitor?.stop()
        highlightsLinkHintsKeyMonitor?.stop()
        highlightsLinkHintsController?.stop()
        scanReceiptObserver?.stop()
        postSubmitRefreshTask?.cancel()
        refsLibrary?.stop()
        vaultWatcher?.invalidate()
        snipstopCatalogStore?.stop()
        snoozeWakeScheduler?.stop()
        conflictStatusStore?.stop()
        machineCapacityStore?.stop()
        snoozeNoticeCoordinator?.stop()
        snoozeWakeHUD?.dismiss()
        acceptanceProbe?.stop()
        processClient?.cancelActiveProcess()
    }

    private static func makeCanceledDraftStashStore(settings: AppSettings)
        -> CanceledDraftStashStoring?
    {
        do {
            let fileURL = try FileCanceledDraftStashStore.defaultFileURL()
            return FileCanceledDraftStashStore(
                fileURL: fileURL,
                onError: { message in
                    Task { @MainActor in
                        settings.diagnosticStatus = message
                    }
                }
            )
        } catch {
            settings.diagnosticStatus = FileCanceledDraftStashStore.saveFailureMessage(for: error)
            return nil
        }
    }

    private static func makeNoteGotoOpenLogStore(settings: AppSettings)
        -> NoteGotoOpenLogStore?
    {
        do {
            let fileURL = try NoteGotoOpenLogStore.defaultFileURL()
            return NoteGotoOpenLogStore(
                fileURL: fileURL,
                onError: { message in
                    Task { @MainActor in
                        settings.diagnosticStatus = message
                    }
                }
            )
        } catch {
            settings.diagnosticStatus = NoteGotoOpenLogStore.saveFailureMessage(for: error)
            return nil
        }
    }

    static func makeMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        appMenuItem.submenu = makeAppMenu()
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        editMenuItem.submenu = makeEditMenu()
        mainMenu.addItem(editMenuItem)

        return mainMenu
    }

    private static func makeAppMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(
            NSMenuItem(
                title: "Hide Bob Mac Capture",
                action: #selector(NSApplication.hide(_:)),
                keyEquivalent: "h"
            )
        )
        let hideOthers = NSMenuItem(
            title: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(hideOthers)
        menu.addItem(
            NSMenuItem(
                title: "Show All",
                action: #selector(NSApplication.unhideAllApplications(_:)),
                keyEquivalent: ""
            )
        )
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(
                title: "Quit Bob Mac Capture",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )
        return menu
    }

    // Most Edit menu actions have no Swift-visible declaring class of their own; they
    // are standard first-responder messages (`NSText`, `NSTextView`, `UndoManager`) that
    // AppKit forwards along the responder chain. Paste deliberately targets an
    // AppDelegate selector so Cmd-V reads only the pasteboard's plain-text flavor before
    // falling back to native paste for pasteboards without text.
    private static func makeEditMenu() -> NSMenu {
        let menu = NSMenu(title: "Edit")
        menu.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(redo)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Cut", action: Selector(("cut:")), keyEquivalent: "x"))
        menu.addItem(NSMenuItem(title: "Copy", action: Selector(("copy:")), keyEquivalent: "c"))
        menu.addItem(
            NSMenuItem(
                title: "Paste",
                action: #selector(AppDelegate.pastePlainText(_:)),
                keyEquivalent: "v"
            )
        )
        menu.addItem(
            NSMenuItem(title: "Select All", action: Selector(("selectAll:")), keyEquivalent: "a"))
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(
                title: "Capture This Item",
                action: #selector(AppDelegate.captureThisItem(_:)),
                keyEquivalent: ""
            )
        )
        menu.addItem(
            NSMenuItem(
                title: "Duplicate Task…",
                action: #selector(AppDelegate.duplicateTask(_:)),
                keyEquivalent: "d"
            )
        )
        menu.addItem(
            NSMenuItem(
                title: "Insert Snippet…",
                action: #selector(AppDelegate.insertSnippet(_:)),
                keyEquivalent: ""
            )
        )
        menu.addItem(
            NSMenuItem(
                title: "New Snippet…",
                action: #selector(AppDelegate.newSnippet(_:)),
                keyEquivalent: ""
            )
        )
        return menu
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.imagePosition = .imageOnly
        item.button?.title = ""
        let beaconView = StatusItemBeaconAccessoryView(
            frame: item.button?.bounds ?? .zero)
        item.button?.addSubview(beaconView)
        let menu = Self.makeStatusMenu()
        item.menu = menu
        statusItem = item
        let controller = StatusItemController(
            render: { [weak item, weak beaconView] frame in
                guard let button = item?.button else { return }
                let length = StatusItemLayout.itemLength(frame.cells)
                if item?.length != length {
                    item?.length = length
                }
                button.image = StatusItemGlyph.image(
                    for: frame.glyphState,
                    bulletRadius: frame.bulletRadius,
                    cells: frame.cells
                )
                beaconView?.frame = button.bounds
                beaconView?.count = frame.snoozeCount
                beaconView?.conflict = frame.conflictBadge
                beaconView?.cells = frame.cells
                button.toolTip = frame.toolTip
                button.setAccessibilityLabel(frame.accessibilityLabel)
            },
            menu: menu
        )
        statusItemController = controller
        machineCapacityMenu = MachineCapacityMenu(menu: menu)
        // Render Ready immediately; configureProcessClient() runs right after
        // and corrects the state when bob is unresolved.
        controller.update(isBobResolved: true)
    }

    private func observeCanceledDraftStashCapacity() {
        guard settingsCancellables.isEmpty else {
            return
        }
        settings.$canceledDraftStashCapacity
            .sink { [weak self] capacity in
                self?.canceledDraftStash.updateCapacity(capacity)
            }
            .store(in: &settingsCancellables)
    }

    static func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(
            NSMenuItem(
                title: "Capture",
                action: #selector(openCapturePanel),
                keyEquivalent: ""
            )
        )
        menu.addItem(
            NSMenuItem(
                title: "Event Note…",
                action: #selector(openEventNotePanel),
                keyEquivalent: ""
            )
        )
        menu.addItem(
            NSMenuItem(
                title: "File Meeting Notes…",
                action: #selector(openMeetingNotesPanel),
                keyEquivalent: ""
            )
        )
        let refsItem = NSMenuItem(
            title: "Bob Refs…",
            action: #selector(openRefsPanel),
            keyEquivalent: "o"
        )
        // Display only: the global Control-Shift-Command-O hotkey toggles
        // the panel when the menu is closed; this equivalent labels the row.
        refsItem.keyEquivalentModifierMask = [.command, .control, .shift]
        menu.addItem(refsItem)
        menu.addItem(
            NSMenuItem(
                title: "Settings",
                action: #selector(openSettings),
                keyEquivalent: ","
            )
        )
        menu.addItem(
            NSMenuItem(
                title: "Recheck Bob",
                action: #selector(recheckBob),
                keyEquivalent: ""
            )
        )
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(
                title: "Restart Bob Mac Capture",
                action: #selector(restartApp),
                keyEquivalent: ""
            )
        )
        menu.addItem(
            NSMenuItem(
                title: "Quit Bob Mac Capture",
                action: #selector(quit),
                keyEquivalent: "q"
            )
        )
        return menu
    }

    private func configureProcessClient() {
        do {
            let override =
                settings.bobExecutableOverride.isEmpty ? nil : settings.bobExecutableOverride
            let resolved = try BobExecutableResolver().resolve(configuredOverride: override)
            let bobDirectory = settings.bobDirectory.isEmpty ? nil : settings.bobDirectory
            let environment = BobEnvironmentBuilder(bobDirectory: bobDirectory).build()
            saseLspStore.setBobEnvironment(environment)
            processClient = BobProcessClient(executablePath: resolved, environment: environment)
            settings.resolvedBobPath = resolved
            settings.diagnosticStatus = "Ready"
            panelModel?.setProcessClient(processClient)
            if let processClient {
                refsLibrary?.setFetcher(BobRefsFetcher(client: processClient))
            }
        } catch {
            processClient = nil
            settings.resolvedBobPath = "Not resolved"
            settings.diagnosticStatus = String(describing: error)
            panelModel?.setProcessClient(nil)
            refsLibrary?.setFetcher(nil)
        }
        eventNotePanelModel?.setProcessClient(processClient)
        meetingNotesPanelModel?.setProcessClient(processClient)
        updateStatusItemAppearance()
    }

    private func configureSnoozeWakeNotice() {
        let vaultRoot = Self.vaultRootURL(bobDirectory: settings.bobDirectory).path
        let hud = SnoozeWakeHUDController(
            processClient: { [weak self] in self?.processClient },
            vaultRoot: { [weak self] in
                guard let self else { return "" }
                return Self.vaultRootURL(bobDirectory: self.settings.bobDirectory).path
            },
            refreshAgenda: { [weak self] in
                self?.agendaStore?.refresh(reason: .snoozeWake)
            },
            chimeEnabled: { [weak self] in self?.settings.snoozeWakeChime ?? true },
            reduceMotion: { [weak self] in
                self?.probeDisplayOverrides.motion()
                    ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            },
            reduceTransparency: { [weak self] in
                self?.probeDisplayOverrides.transparency()
                    ?? NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            }
        )
        let coordinator = SnoozeNoticeCoordinator(
            claim: SnoozeWakeNotifierClaim(
                claimURL: SnoozeWakeNotifierClaim.defaultClaimURL()
            ),
            processClient: processClient,
            configuredVaultRoot: vaultRoot,
            settings: { [weak self] in
                self?.settings.snoozeWakeNoticeSettings ?? SnoozeWakeNoticeSettings()
            },
            agendaEvents: { [weak self] in
                // Legacy path: usable same-day events only. The coordinator
                // prefers agendaSnapshot below; this stays for safety.
                guard let self,
                    let status = self.agendaStore?.status
                else {
                    return nil
                }
                switch status {
                case .ready, .stale:
                    break
                default:
                    return nil
                }
                return self.agendaStore?.snapshot?.events
            },
            agendaSnapshot: { [weak self] in
                guard let self,
                    let status = self.agendaStore?.status
                else {
                    return nil
                }
                return SnoozeAgendaSnapshot(
                    date: self.agendaStore?.snapshot?.date,
                    status: status,
                    events: self.agendaStore?.snapshot?.events
                )
            },
            requestAgendaRefresh: { [weak self] in
                self?.agendaStore?.refresh(reason: .snoozeWake)
            }
        )
        hud.onAcknowledge = { [weak coordinator] wakeID in
            CaptureSignpost.snooze(
                CaptureSignpost.snoozeAction,
                wakeID: wakeID,
                reason: "open"
            )
            coordinator?.acknowledgeDelivered(wakeID: wakeID)
        }
        hud.onTasksRemoved = { [weak coordinator] wakeID, keys in
            CaptureSignpost.snooze(
                CaptureSignpost.snoozeAction,
                wakeID: wakeID,
                reason: "snooze15",
                count: keys.count
            )
            coordinator?.removeDeliveredTasks(wakeID: wakeID, keys: keys)
        }
        hud.onTransientEnded = { [weak coordinator] wakeID in
            coordinator?.noteTransientEnded(wakeID: wakeID)
        }
        coordinator.onPresent = { [weak self, weak hud] batch, presentation in
            hud?.show(batch: batch, presentation: presentation)
            self?.notificationService.postSnoozeWakeRecord(batch: batch, presentation: presentation)
            self?.updateSnoozeBeacon()
            self?.refreshSnoozeDiagnostics()
        }
        coordinator.onRestore = { [weak self, weak hud] batch, presentation in
            hud?.restore(batch: batch, presentation: presentation)
            self?.updateSnoozeBeacon()
            self?.refreshSnoozeDiagnostics()
        }
        coordinator.onDismiss = { [weak self] wakeID in
            self?.notificationService.withdrawSnoozeWakeRecord(wakeID: wakeID)
            self?.updateSnoozeBeacon()
            self?.refreshSnoozeDiagnostics()
        }
        coordinator.onTransientDismiss = { [weak hud] wakeID in
            hud?.dismissTransient(wakeID: wakeID)
        }
        coordinator.onQueueChanged = { [weak self] _, _ in
            self?.updateSnoozeBeacon()
            self?.refreshSnoozeDiagnostics()
        }
        coordinator.onDiagnostic = { [weak self] _ in
            // Metadata only: the coordinator never logs task text.
            self?.refreshSnoozeDiagnostics()
        }
        coordinator.isPanelOpen = { [weak self] in
            self?.panelController?.isVisible == true
        }
        // Prewarm the hidden HUD panel off the wake path; the first show
        // then reuses warm state.
        hud.prewarm()
        self.snoozeWakeHUD = hud
        self.snoozeNoticeCoordinator = coordinator
        notificationService.onSnoozeWakeOpened = { [weak coordinator] wakeID in
            CaptureSignpost.snooze(
                CaptureSignpost.snoozeAction,
                wakeID: wakeID,
                reason: "record-open"
            )
            coordinator?.acknowledgeDelivered(wakeID: wakeID)
        }
        coordinator.start()
        coordinator.attachPresenter()
        // Restore the beacon and reconcile Notification Center records so a
        // restart neither re-announces nor leaves stale IDs behind.
        updateSnoozeBeacon()
        notificationService.reconcileSnoozeRecords(activeWakeIDs: coordinator.activeWakeIDs())
        refreshSnoozeDiagnostics()
        startAcceptanceProbe()

        Publishers.CombineLatest4(
            settings.$snoozeWakeAnnounce,
            settings.$snoozeWakeChime,
            settings.$snoozeWakeHoldWhileAway,
            settings.$snoozeWakeHoldDuringMeetings
        )
        .dropFirst()
        .sink { [weak self] _, _, _, _ in
            DispatchQueue.main.async {
                self?.snoozeNoticeCoordinator?.notifySettingsChanged()
            }
        }
        .store(in: &agendaCancellables)

        if let agendaStore {
            agendaStore.$snapshot
                .combineLatest(agendaStore.$status)
                .dropFirst()
                .sink { [weak coordinator] _, _ in
                    coordinator?.notifyAgendaChanged()
                }
                .store(in: &agendaCancellables)
        }
    }

    // The menu-bar glyph is the only always-visible surface for an `LSUIElement` app,
    // so it must reflect a broken bob resolution at a glance without opening Settings.
    // The wake beacon rides the same frame and survives resolution changes.
    private func updateStatusItemAppearance() {
        statusItemController?.update(isBobResolved: processClient != nil)
        updateSnoozeBeacon()
    }

    /// Reflects the shared acknowledgement lifecycle's unacknowledged task
    /// count in the menu-bar beacon. No stale pulse restores a cleared count:
    /// the controller's pulse frames read the live presentation.
    private func updateSnoozeBeacon() {
        let count = snoozeNoticeCoordinator?.unacknowledgedTaskCount() ?? 0
        statusItemController?.setSnoozeCount(count)
    }

    /// Publishes metadata-only wake diagnostics for Settings. Task text never
    /// reaches this string: IDs, counts, reasons, and capability flags only.
    private func refreshSnoozeDiagnostics() {
        guard let coordinator = snoozeNoticeCoordinator else {
            settings.snoozeWakeDiagnostic = "Wake notices: not started"
            return
        }
        let snapshot = coordinator.diagnosticSnapshot()
        let restored = coordinator.restoredBeaconEntries().count
        var parts: [String] = []
        parts.append("Claimed: \(snapshot.isClaimed ? "yes" : "no")")
        parts.append("Capable: \(snapshot.isCapable.map { $0 ? "yes" : "no" } ?? "unknown")")
        parts.append("Last receipt: \(snapshot.lastReceiptID ?? "none")")
        parts.append("Channel: \(snapshot.lastChannel ?? "none")")
        parts.append("Held: \(snapshot.heldReason ?? "no")")
        parts.append("Verified: \(snapshot.lastVerification ?? "unverified")")
        parts.append(
            "Queue: \(snapshot.pendingCount) pending, \(snapshot.deliveredCount) delivered")
        if restored > 0 {
            parts.append("Restored: \(restored)")
        }
        if let failure = snapshot.lastFailure, !failure.isEmpty {
            parts.append("Notice: \(failure)")
        }
        parts.append(
            NotificationService.recordsDiagnostic(
                status: notificationService.authorization.status)
        )
        settings.snoozeWakeDiagnostic = "Wake notices: " + parts.joined(separator: " · ")
    }

    private func startAcceptanceProbe() {
        let probe = SnoozeWakeAcceptanceProbe(host: self)
        acceptanceProbe = probe
        guard probe.isEnabled else { return }
        snoozeWakeHUD?.openSinkEnabled = true
        probe.start()
    }

    private func registerHotKey() {
        do {
            try hotKeyRegistry?.register(
                .capture,
                configuration: settings.hotKeyConfiguration
            )
            applyRegisteredHotkeyStatus()
        } catch {
            settings.diagnosticStatus = "Hotkey conflict: \(error)"
        }
        registerCaptureAliasHotKey()
        registerRefsHotKey()
        registerRefsAliasHotKey()
    }

    /// Registers the global Capture alias (Command-\) when its setting is
    /// on. While Capture is key, Command-\ opens today's Pomodoro. Success
    /// names every registered capture chord on the Diagnostics line; a failure
    /// is reported as a Capture alias conflict. The primary
    /// chord re-registers only at launch and on Recheck Bob; the alias also
    /// re-registers live. The settings sink passes the value it receives,
    /// because `@Published` emits before the property itself changes.
    private func registerCaptureAliasHotKey(enabled: Bool? = nil) {
        guard let hotKeyRegistry else {
            return
        }
        let wanted = enabled ?? settings.captureAliasHotkeyEnabled
        let registered = CaptureAliasHotkeyRegistration.sync(
            registry: hotKeyRegistry,
            enabled: wanted
        ) { [weak self] message in
            self?.settings.diagnosticStatus = message
        }
        if registered || (enabled != nil && !wanted) {
            applyRegisteredHotkeyStatus()
        }
    }

    private func handleCaptureAliasPress() {
        if panelController?.routeCaptureAliasPress() == true {
            CaptureSignpost.event("capture-alias-in-panel")
            return
        }
        showCapturePanel()
    }

    /// Registers the global Refs hotkey when its setting is on. Success
    /// extends the launch status line so Diagnostics shows both bindings;
    /// a failure is reported as a Refs conflict. Capture's primary hotkey
    /// stays re-registered only at launch and on Recheck Bob, as before;
    /// the alias also re-registers live. The settings sink passes the
    /// value it receives, because `@Published` emits before the property
    /// itself changes.
    private func registerRefsHotKey(enabled: Bool? = nil) {
        guard let hotKeyRegistry else {
            return
        }
        let registered = RefsHotkeyRegistration.sync(
            registry: hotKeyRegistry,
            enabled: enabled ?? settings.refsHotkeyEnabled
        ) { [weak self] message in
            self?.settings.diagnosticStatus = message
        }
        guard registered else {
            return
        }
        applyRegisteredHotkeyStatus()
    }

    /// Registers the global Refs alias (Command-/) when its setting is
    /// on. Success names every registered Refs chord on the Diagnostics
    /// line; a failure is reported as a Refs alias conflict. The primary
    /// chord re-registers only at launch and on Recheck Bob; the alias
    /// also re-registers live. The settings sink passes the value it
    /// receives, because `@Published` emits before the property itself
    /// changes.
    private func registerRefsAliasHotKey(enabled: Bool? = nil) {
        guard let hotKeyRegistry else {
            return
        }
        let wanted = enabled ?? settings.refsAliasHotkeyEnabled
        let registered = RefsAliasHotkeyRegistration.sync(
            registry: hotKeyRegistry,
            enabled: wanted
        ) { [weak self] message in
            self?.settings.diagnosticStatus = message
        }
        if registered || (enabled != nil && !wanted) {
            applyRegisteredHotkeyStatus()
        }
    }

    /// Names every capture chord that is currently registered.
    private func captureHotkeyRegisteredStatus() -> String? {
        guard let hotKeyRegistry else {
            return nil
        }
        var names: [String] = []
        if hotKeyRegistry.isRegistered(.capture) {
            names.append(settings.hotKeyConfiguration.displayName)
        }
        if hotKeyRegistry.isRegistered(.captureAlias) {
            names.append(HotKeyConfiguration.captureCommandBackslash.displayName)
        }
        guard !names.isEmpty else {
            return nil
        }
        return "Hotkey registered: " + names.joined(separator: " and ")
    }

    /// Names every Refs chord that is currently registered.
    private func refsHotkeyRegisteredStatus() -> String? {
        guard let hotKeyRegistry else {
            return nil
        }
        var names: [String] = []
        if hotKeyRegistry.isRegistered(.refs) {
            names.append(HotKeyConfiguration.refs.displayName)
        }
        if hotKeyRegistry.isRegistered(.refsAlias) {
            names.append(HotKeyConfiguration.refsCommandSlash.displayName)
        }
        guard !names.isEmpty else {
            return nil
        }
        return "Refs hotkey registered: " + names.joined(separator: " and ")
    }

    /// Combined Diagnostics success line: capture chords, then Refs
    /// chords when either is registered.
    private func applyRegisteredHotkeyStatus() {
        var parts: [String] = []
        if let capture = captureHotkeyRegisteredStatus() {
            parts.append(capture)
        }
        if let refs = refsHotkeyRegisteredStatus() {
            parts.append(refs)
        }
        guard !parts.isEmpty else {
            return
        }
        settings.diagnosticStatus = parts.joined(separator: "; ")
    }

    func refreshTargetsWhenPossible(reason: CaptureTargetsRefreshReason) {
        guard let processClient else {
            return
        }
        guard targetsRefreshGate.shouldRefresh(reason: reason) else {
            return
        }

        Task {
            let snapshot = await CaptureSignpost.measure("targets") {
                await targetsCache.refresh(using: processClient)
            }
            await MainActor.run {
                self.panelModel?.updateTargetCacheSnapshot(snapshot)
                self.refsPanelModel?.updateReparentTargets(snapshot)
                if let error = snapshot.errorDescription {
                    self.settings.diagnosticStatus = "Target cache stale: \(error)"
                }
            }
        }
    }

    /// The vault root: the Settings override, or `~/bob` when it is
    /// empty. Capture and Refs share this helper so both watchers and
    /// both fetchers point at the same vault.
    static func vaultRootURL(bobDirectory: String) -> URL {
        if bobDirectory.isEmpty {
            return FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("bob")
        }
        return URL(fileURLWithPath: bobDirectory)
    }

    /// The live Settings override path for Highlights, read straight from
    /// defaults: AppSettings persists every change, so this is always
    /// current. A plain defaults read keeps the Sendable locator closure
    /// off MainActor state.
    nonisolated static func storedHighlightsAppPath() -> String {
        UserDefaults.standard.string(forKey: AppSettings.refsHighlightsAppPathKey) ?? ""
    }

    /// The bundle id of the Settings override Highlights app, or nil when
    /// no override is set or it is not an app bundle. The takeover matches
    /// the override app's id so a moved copy still takes over.
    nonisolated static func highlightsOverrideBundleID(path: String) -> String? {
        guard !path.isEmpty else {
            return nil
        }
        return Bundle(url: URL(fileURLWithPath: path))?.bundleIdentifier
    }

    /// Builds the Refs stack after Capture's panel: the stores, the fetcher
    /// sharing the existing process client, the library, the panel model
    /// and controller, the one-panel coordinator, and the Highlights
    /// takeover. Launch never blocks — the library refreshes in the
    /// background — and stays healthy when `bob` is absent: a nil fetcher
    /// paints the cached snapshot with a "Bob is not available" footer.
    private func configureRefsStack(signingState: BundleSigningState) {
        let snapshotStore: RefsSnapshotStore
        let openLogStore: RefsOpenLogStore
        let newMarkStore: RefsNewMarkStore
        do {
            snapshotStore = RefsSnapshotStore(
                fileURL: try RefsSnapshotStore.defaultFileURL(),
                onError: { [weak self] message in
                    Task { @MainActor in
                        self?.settings.diagnosticStatus = message
                    }
                }
            )
            openLogStore = RefsOpenLogStore(
                fileURL: try RefsOpenLogStore.defaultFileURL(),
                onError: { [weak self] message in
                    Task { @MainActor in
                        self?.settings.diagnosticStatus = message
                    }
                }
            )
            newMarkStore = RefsNewMarkStore(
                fileURL: try RefsNewMarkStore.defaultFileURL(),
                onError: { [weak self] message in
                    Task { @MainActor in
                        self?.settings.diagnosticStatus = message
                    }
                }
            )
        } catch {
            settings.diagnosticStatus = "Bob Refs unavailable: \(error)"
            return
        }
        guard let hotKeyRegistry else {
            settings.diagnosticStatus = "Bob Refs unavailable: no hotkey registry"
            return
        }

        let settings = settings
        let fetcher: RefsFetching? = processClient.map {
            BobRefsFetcher(client: $0)
        }
        let library = RefsLibrary(
            fetcher: fetcher,
            snapshotStore: snapshotStore,
            openLogStore: openLogStore,
            newMarkStore: newMarkStore,
            vaultRoot: { Self.vaultRootURL(bobDirectory: settings.bobDirectory) },
            fileExists: { FileManager.default.fileExists(atPath: $0.path) },
            spotlight: SpotlightRefsSignals(),
            now: { Date() }
        )
        let tabsReader = AXHighlightsTabsReader(bundleIdentifier: {
            let path = AppDelegate.storedHighlightsAppPath()
            return AppDelegate.highlightsOverrideBundleID(path: path)
                ?? HighlightsLocator.bundleIdentifier
        })
        let tabsSession = HighlightsTabsSession(reader: tabsReader)
        let model = RefsPanelModel(
            library: library,
            opener: WorkspaceRefsOpener(),
            highlights: HighlightsLocator(overridePath: Self.storedHighlightsAppPath),
            tabs: tabsSession,
            isAdHocSigned: { signingState == .adHoc }
        )
        model.notesPageSize = settings.refsInspectorNotesPageSize
        model.settingsPresenter = { [weak self] in self?.openSettings() }
        // Hidden-panel scan outcomes notify through the coordinator's
        // showRefs, so a visible Capture draft is retained on click.
        model.scanNotifier = { [weak self] outcome in
            self?.notificationService.notifyRefsScan(outcome)
        }
        model.renameNotifier = { [weak self] response in
            self?.notificationService.notifyRefsRename(response)
        }
        model.renameFailureNotifier = { [weak self] message, _ in
            self?.notificationService.notifyRefsRenameFailure(message: message)
        }
        model.todayLinkNotifier = { [weak self] response, title in
            self?.notificationService.notifyRefsTodayLink(response, title: title)
        }
        model.todayLinkFailureNotifier = { [weak self] message, hint in
            self?.notificationService.notifyRefsTodayLinkFailure(message: message, hint: hint)
        }
        let controller = RefsPanelController(model: model)
        refsLibrary = library
        refsPanelModel = model
        refsPanelController = controller
        // Change Parent reads the shared capture-targets cache: card
        // opens request at most one gated refresh, and every published
        // snapshot flows to the Refs model below.
        model.requestTargetRefresh = { [weak self] in
            self?.refreshTargetsWhenPossible(reason: .show)
        }
        model.updateRefsConfiguration()
        controller.onVisibilityChange = { [weak self] in
            self?.highlightsTakeover?.sync()
            self?.bobPanelVisibilityChangedForLinkHints()
        }
        controller.prewarm()

        panelCoordinator = BobPanelCoordinator(
            isCaptureVisible: { [weak self] in self?.panelController?.isVisible == true },
            isRefsVisible: { [weak self] in self?.refsPanelController?.isVisible == true },
            closeCaptureRetainingDraft: { [weak self] in self?.panelModel?.closeRetainingDraft() },
            presentCapture: { [weak self] in self?.panelController?.show() },
            presentRefs: { [weak self] in self?.refsPanelController?.show() },
            presentRefsPreservingState: { [weak self] in
                self?.refsPanelController?.represent()
            },
            presentRefsWithSource: { [weak self] source in
                self?.refsPanelController?.show(source: source)
            },
            isRefsInTabs: { model.tabsFilter },
            setRefsTabsFilter: { enabled in
                model.perform(.setTabsFilter(enabled))
            },
            hideRefs: { [weak self] in self?.refsPanelController?.hide() },
            resolveHighlightsTask: { [weak model] in
                await model?.openFocusedHighlightsTask() ?? .dropped
            }
        )
        controller.copyDismisser = { [weak self] in
            self?.panelCoordinator?.dismissRefsAfterCopy()
        }
        panelController?.panelSwitcher = { [weak self] in
            self?.switchPanels(from: .capture)
        }
        controller.panelSwitcher = { [weak self] in
            self?.switchPanels(from: .refs)
        }
        // Open-error re-shows keep the panel state and go through the
        // coordinator, so a visible Capture draft is retained.
        model.panelRepresenter = { [weak self] in self?.panelCoordinator?.representRefs() }

        let takeover = HighlightsTakeover(
            notificationCenter: NSWorkspace.shared.notificationCenter,
            registry: hotKeyRegistry,
            frontmostBundleID: { NSWorkspace.shared.frontmostApplication?.bundleIdentifier },
            openKey: { settings.refsHighlightsOpenKey },
            tabsKey: { settings.refsHighlightsTabsKey },
            copyKey: { settings.refsHighlightsCopyKey },
            codeKey: { settings.refsHighlightsCodeKey },
            linkKey: { settings.refsHighlightsLinkKey },
            taskKey: { settings.refsHighlightsTaskKey },
            isRefsVisible: { [weak self] in self?.refsPanelController?.isVisible == true },
            isCaptureVisible: { [weak self] in self?.panelController?.isVisible == true },
            overrideBundleID: {
                Self.highlightsOverrideBundleID(path: settings.refsHighlightsAppPath)
            },
            onHighlightsDeactivated: {
                Task { await tabsSession.sampleCurrentTab() }
            },
            onConflict: { [weak self] conflict in
                self?.refsPanelController?.showHotKeyConflict(conflict)
            },
            onError: { [weak self] message in self?.settings.diagnosticStatus = message }
        )
        highlightsTakeover = takeover
        takeover.start()
        panelController?.onVisibilityChange = { [weak self] in
            guard let self else { return }
            self.highlightsTakeover?.sync()
            self.bobPanelVisibilityChangedForLinkHints()
            if self.panelController?.isVisible == true {
                self.snoozeWakeHUD?.dismiss()
                self.snoozeNoticeCoordinator?.acknowledgePanelOpen()
            }
        }

        let saveMonitor = HighlightsSaveKeyMonitor(
            notificationCenter: NSWorkspace.shared.notificationCenter,
            installer: AppKitGlobalKeyMonitorInstaller(),
            frontmostBundleID: { NSWorkspace.shared.frontmostApplication?.bundleIdentifier },
            expectedBundleID: {
                Self.highlightsOverrideBundleID(path: settings.refsHighlightsAppPath)
                    ?? HighlightsLocator.bundleIdentifier
            },
            isTrusted: { tabsSession.reader.isTrusted() },
            isEnabled: { settings.refsScanOnHighlightsSave },
            vaultRoot: { Self.vaultRootURL(bobDirectory: settings.bobDirectory).path },
            readCurrentDocumentPath: {
                guard let result = await tabsSession.refresh(),
                    case .snapshot(let snapshot) = result
                else {
                    return nil
                }
                return snapshot.currentTab?.documentPath
            },
            onScan: { [weak model] origin in model?.requestScan(origin: origin) },
            onHighlightsInactive: { [weak model] in
                model?.highlightsBecameInactive()
            },
            onHighlightsActive: { [weak model] in
                model?.highlightsBecameActive()
            }
        )
        highlightsSaveKeyMonitor = saveMonitor
        library.onWatcherBatch = { [weak saveMonitor] batch in
            saveMonitor?.libraryChanged(batch)
        }
        saveMonitor.start()
        library.start()

        HighlightsLinkHintsReader.prewarmPDFKit()
        let highlightsBundleID: @Sendable () -> String = {
            Self.highlightsOverrideBundleID(path: Self.storedHighlightsAppPath())
                ?? HighlightsLocator.bundleIdentifier
        }
        let linkHintsReader = HighlightsLinkHintsReader(bundleIdentifier: highlightsBundleID)
        let linkHintsController = HighlightsLinkHintsController.production(
            reader: linkHintsReader)
        let linkHintsMonitor = HighlightsLinkHintsKeyMonitor(
            notificationCenter: NSWorkspace.shared.notificationCenter,
            frontmostBundleID: { NSWorkspace.shared.frontmostApplication?.bundleIdentifier },
            expectedBundleID: {
                Self.highlightsOverrideBundleID(path: settings.refsHighlightsAppPath)
                    ?? HighlightsLocator.bundleIdentifier
            },
            isTrusted: { AccessibilityTrust.isTrusted() },
            isEnabled: { settings.refsHighlightsLinkHintsEnabled },
            isAnyBobPanelVisible: { [weak self] in
                self?.panelController?.isVisible == true
                    || self?.refsPanelController?.isVisible == true
                    || self?.settingsWindowController?.isVisible == true
            },
            isOverlayVisible: { [weak linkHintsController] in
                linkHintsController?.isOverlayVisible == true
            },
            isPDFReadingFocused: {
                linkHintsReader.isPDFReadingFocused(expectedBundleID: highlightsBundleID())
            },
            onTrigger: { [weak linkHintsController] mode in
                linkHintsController?.beginSession(mode: mode)
            }
        )
        linkHintsController.onOverlayVisibilityChange = { [weak linkHintsMonitor] in
            linkHintsMonitor?.sync()
        }
        highlightsLinkHintsController = linkHintsController
        highlightsLinkHintsKeyMonitor = linkHintsMonitor
        linkHintsMonitor.start()

        observeRefsSettings()
        registerRefsHotKey()
        startScanReceiptObserver(tabsSession: tabsSession)
    }

    /// Observes bob's Darwin scan-finished ping. Receipt reads stay off
    /// the main thread; the observer never prompts for Accessibility.
    private func startScanReceiptObserver(tabsSession: HighlightsTabsSession) {
        let observer = RefsScanReceiptObserver()
        observer.isPanelVisible = { [weak self] in
            self?.refsPanelController?.isVisible == true
        }
        observer.notificationsEnabled = { [weak self] in
            self?.settings.refsNotifyOpenPDFUpdates == true
        }
        observer.isAccessibilityTrusted = {
            tabsSession.reader.isTrusted()
        }
        observer.openTabFileNames = {
            guard let result = await tabsSession.refresh() else {
                return nil
            }
            guard case .snapshot(let snapshot) = result else {
                return nil
            }
            return RefsPDFUpdates.tabFileNames(from: snapshot)
        }
        observer.onSurface = { [weak self] _, surface in
            self?.refsPanelModel?.applyPDFUpdateSurface(surface)
            if !surface.notifications.isEmpty {
                self?.notificationService.notifyRefsPDFUpdates(surface.notifications)
            }
        }
        scanReceiptObserver = observer
        observer.start()
    }

    /// Dismisses an active hint overlay and re-evaluates the f / F tap
    /// whenever Capture, Refs, or Settings appears or hides.
    private func bobPanelVisibilityChangedForLinkHints() {
        highlightsLinkHintsController?.dismissOverlay()
        highlightsLinkHintsKeyMonitor?.sync()
    }

    /// Re-registers the Refs hotkeys live when the References settings
    /// change, including the Refs alias. Capture's primary hotkey is
    /// untouched here: it re-registers only at launch and on Recheck Bob,
    /// as before. The alias also re-registers live from its own sink.
    /// Each sink applies the value it receives: `@Published` emits before
    /// the property changes, so re-reading settings here would always see
    /// the old value.
    func observeRefsSettings() {
        settings.$refsHotkeyEnabled
            .sink { [weak self] enabled in self?.registerRefsHotKey(enabled: enabled) }
            .store(in: &refsCancellables)
        settings.$refsAliasHotkeyEnabled
            .dropFirst()
            .sink { [weak self] enabled in
                self?.registerRefsAliasHotKey(enabled: enabled)
            }
            .store(in: &refsCancellables)
        settings.$refsHighlightsOpenKey
            .combineLatest(
                settings.$refsHighlightsTabsKey,
                settings.$refsHighlightsCopyKey,
                settings.$refsHighlightsAppPath
            )
            .combineLatest(
                settings.$refsHighlightsCodeKey.combineLatest(
                    settings.$refsHighlightsLinkKey,
                    settings.$refsHighlightsTaskKey
                )
            )
            .sink { [weak self] base, extraKeys in
                let (openKey, tabsKey, copyKey, path) = base
                let (codeKey, linkKey, taskKey) = extraKeys
                self?.highlightsTakeover?.sync(
                    openKey: openKey,
                    tabsKey: tabsKey,
                    copyKey: copyKey,
                    codeKey: codeKey,
                    linkKey: linkKey,
                    taskKey: taskKey,
                    appPath: path
                )
                self?.highlightsSaveKeyMonitor?.sync()
                self?.highlightsLinkHintsKeyMonitor?.sync(appPath: path)
            }
            .store(in: &refsCancellables)
        settings.$refsScanOnHighlightsSave
            .sink { [weak self] enabled in
                self?.highlightsSaveKeyMonitor?.sync(enabled: enabled)
            }
            .store(in: &refsCancellables)
        settings.$refsHighlightsLinkHintsEnabled
            .sink { [weak self] enabled in
                if !enabled {
                    self?.highlightsLinkHintsController?.dismissOverlay()
                }
                self?.highlightsLinkHintsKeyMonitor?.sync(enabled: enabled)
            }
            .store(in: &refsCancellables)
        settings.$refsInspectorNotesPageSize
            .sink { [weak self] size in self?.refsPanelModel?.notesPageSize = size }
            .store(in: &refsCancellables)
    }

    /// A capture success refreshes Today now and marks the snapshot
    /// stale, so the next Refs open re-reads it. The agenda refreshes
    /// too, before the next show, so the new ledger state is cached.
    func handleCaptureSuccess() {
        refsLibrary?.markStale()
        agendaStore?.refresh(reason: .submit)
        postSubmitRefreshTask?.cancel()
        postSubmitRefreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, let self else { return }
            self.refsLibrary?.refreshToday(reason: .captureSuccess)
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            self.walkAttentionStore?.refresh(reason: .submit)
            self.postSubmitRefreshTask = nil
        }
    }

    /// Recheck Bob's Refs half: re-pointing the fetcher happens in
    /// `configureProcessClient`, and this restarts the watcher and
    /// refreshes the snapshot alongside the capture ones.
    func refreshRefsForRecheck() {
        refsLibrary?.restartWatcher()
        refsLibrary?.refresh(reason: .recheck)
    }

    private func configureVaultWatcher() {
        vaultWatcher?.invalidate()
        let vaultPath = Self.vaultRootURL(bobDirectory: settings.bobDirectory).path
        agendaStore?.vaultRootPath = vaultPath
        walkAttentionStore?.vaultRootPath = vaultPath
        conflictStatusStore?.vaultRootPath = vaultPath

        vaultWatcher = VaultTargetWatcher(
            path: vaultPath,
            onChange: {},
            onBatch: { [weak self] batch in
                Task { @MainActor in
                    guard let self else {
                        return
                    }
                    if RefsWatcherRelevance.isRelevant(batch, vaultRoot: vaultPath) {
                        self.refreshTargetsWhenPossible(reason: .watcher)
                    }
                    self.agendaStore?.vaultDidChange(batch)
                    self.walkAttentionStore?.vaultDidChange(batch)
                    self.conflictStatusStore?.vaultDidChange(batch)
                    self.panelModel?.noteCatalogDidChange(batch, vaultRoot: vaultPath)
                    self.panelModel?.captureCompletionSnapshotsDidChange(
                        batch,
                        vaultRoot: vaultPath
                    )
                }
            },
            onFailure: { [weak self] message in
                Task { @MainActor in
                    guard let self else {
                        return
                    }
                    let snapshot = await self.targetsCache.markStale(errorDescription: message)
                    self.panelModel?.updateTargetCacheSnapshot(snapshot)
                    self.refsPanelModel?.updateReparentTargets(snapshot)
                    self.settings.diagnosticStatus = "Target watcher stale: \(message)"
                }
            }
        )

        vaultWatcher?.start()
    }

    private func showCapturePanel() {
        // Through the coordinator so showing Capture hides a visible Refs
        // panel: only one Bob panel is ever on screen.
        if let panelCoordinator {
            panelCoordinator.showCapture()
        } else {
            panelController?.show()
        }
        snoozeWakeHUD?.dismiss()
        snoozeNoticeCoordinator?.acknowledgePanelOpen()
        snipstopCatalogStore?.panelVisibilityDidChange(true)
        // One refresh updates both the shared cache and the panel snapshot. Starting
        // the model refresh as well would launch two `capture-targets` processes in
        // the same cancellation lane every time the panel opens.
        refreshTargetsWhenPossible(reason: .show)
        // Stale-while-revalidate for the warm Notes snapshot: an existing
        // snapshot refetches while it keeps serving rows. A missing one
        // waits for the first `/` session, so showing the panel alone never
        // spawns bob.
        panelModel?.noteGotoSnapshotRefreshIfNeeded()
    }

    /// Ctrl+Tab hop from either panel, deferred to the next main-queue
    /// turn by the controllers so the other panel's local monitor never
    /// sees the same key event. From Capture retains the draft and shows
    /// Refs with `.panelSwitch` (a copy still restores Capture); from
    /// Refs hides Refs and shows Capture through the hotkey path,
    /// including its targets refresh.
    private func switchPanels(from origin: BobPanel) {
        let token = CaptureSignpost.begin("panel-switch")
        defer { CaptureSignpost.end(token) }
        CaptureSignpost.event("panel-switch-key")
        guard let result = panelCoordinator?.switchPanels(from: origin) else {
            return
        }
        if result == .capture {
            snipstopCatalogStore?.panelVisibilityDidChange(true)
            refreshTargetsWhenPossible(reason: .show)
        } else {
            snipstopCatalogStore?.panelVisibilityDidChange(false)
        }
    }

    @objc func pastePlainText(_ sender: Any?) {
        let inserted = PlainTextPaste.insert(
            into: NSApp.keyWindow?.firstResponder,
            from: .general,
            willInsert: { [weak self] in self?.panelModel?.dismissCompletion() }
        )
        guard !inserted else {
            return
        }
        NSApp.sendAction(Selector(("paste:")), to: nil, from: sender)
    }

    @objc func newSnippet(_ sender: Any?) {
        guard canOpenSnippetSurfaceFromMenu else {
            return
        }
        if let panelController {
            panelController.openSnippetCard()
        } else {
            panelModel?.openSnippetCard()
        }
    }

    @objc func insertSnippet(_ sender: Any?) {
        guard canOpenSnippetSurfaceFromMenu else {
            return
        }
        if let panelController {
            panelController.openSnippetPicker()
        } else {
            panelModel?.openSnippetPicker()
        }
    }

    /// The panel's key monitor sees Command-D first, so this is the click.
    @objc func duplicateTask(_ sender: Any?) {
        guard canDuplicateTaskFromMenu else {
            return
        }
        if let panelController {
            panelController.openTaskDuplicate()
        } else {
            panelModel?.openOrSwitchGoto(duplicates: true)
        }
    }

    private var canDuplicateTaskFromMenu: Bool {
        capturePanelTakesMenuCommands && panelController?.takesDuplicateFromMenu != false
            && panelModel?.canOpenTaskDuplicate == true
    }

    @objc func captureThisItem(_ sender: Any?) {
        panelController?.captureItemAtCaret()
    }

    private var canOpenSnippetSurfaceFromMenu: Bool {
        capturePanelTakesMenuCommands && panelModel?.canOpenSnippetPicker == true
    }

    private var capturePanelTakesMenuCommands: Bool {
        guard let panelModel else {
            return false
        }
        if let panelController {
            guard panelController.isVisible,
                !panelController.eventNotes.isPresented,
                !panelController.meetingNotes.isPresented
            else {
                return false
            }
        } else {
            guard panelModel.panelVisible else {
                return false
            }
            if eventNotePanelModel?.isPresented == true
                || meetingNotesPanelModel?.isPresented == true
            {
                return false
            }
        }
        return true
    }

    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(AppDelegate.openEventNotePanel) {
            let hidden = eventNotePanelModel?.menuItemShouldBeHidden == true
            menuItem.isHidden = hidden
            return !hidden
        }
        if menuItem.action == #selector(AppDelegate.openMeetingNotesPanel) {
            let hidden = meetingNotesPanelModel?.menuItemShouldBeHidden == true
            menuItem.isHidden = hidden
            return !hidden
        }
        if menuItem.action == #selector(AppDelegate.insertSnippet(_:))
            || menuItem.action == #selector(AppDelegate.newSnippet(_:))
        {
            return canOpenSnippetSurfaceFromMenu
        }
        if menuItem.action == #selector(AppDelegate.duplicateTask(_:)) {
            return canDuplicateTaskFromMenu
        }
        if menuItem.action == #selector(AppDelegate.captureThisItem(_:)) {
            return panelController?.canCaptureItemAtCaret == true
        }
        guard menuItem.action == #selector(AppDelegate.pastePlainText(_:)) else {
            return true
        }
        guard CapturePanelController.editableTextView(NSApp.keyWindow?.firstResponder) != nil else {
            return false
        }
        return PlainTextPaste.plainText(from: .general) != nil
    }

    @objc private func openCapturePanel() {
        showCapturePanel()
    }

    @objc private func openEventNotePanel() {
        if panelCoordinator != nil {
            panelCoordinator?.showCapture()
        } else {
            showCapturePanel()
        }
        panelController?.showEventNotes()
    }

    @objc private func openMeetingNotesPanel() {
        if panelCoordinator != nil {
            panelCoordinator?.showCapture()
        } else {
            showCapturePanel()
        }
        panelController?.showMeetingNotes()
    }

    @objc private func openRefsPanel() {
        panelCoordinator?.toggleRefs()
    }

    /// The status menu's Review Conflicts… row.
    @objc func reviewConflicts() {
        guard let url = ObsidianOpenURL.conflicts else {
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(url, configuration: configuration) { [weak self] _, error in
            guard error != nil else {
                return
            }
            Task { @MainActor in
                self?.notificationService.notifyConflictReviewFailure()
            }
        }
    }

    @objc func openSyncRunbook() {
        if let url = conflictStatusStore?.alarm?.runbook {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func openSettings() {
        settingsPresentation.present()
    }

    /// Reconfigures the bob client when the bob executable or vault
    /// root setting changes, so a new executable retries `--tasks`
    /// and a new vault never shows the old vault's agenda. Either
    /// setting alone fires; no other path reconfigures the client on
    /// these settings.
    func observeBobSettings() {
        settings.$bobDirectory
            .dropFirst()
            .removeDuplicates()
            .map { _ in () }
            .merge(
                with: settings.$bobExecutableOverride
                    .dropFirst()
                    .removeDuplicates()
                    .map { _ in () }
            )
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.reconfigureBobClient()
            }
            .store(in: &agendaCancellables)
    }

    private func observeSnipstopSettings() {
        settings.$snipstopExecutableOverride
            .dropFirst()
            .removeDuplicates()
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .sink { [weak self] override in
                self?.snipstopCatalogStore?.updateExecutableOverride(override)
            }
            .store(in: &agendaCancellables)

        guard let snipstopCatalogStore else { return }
        snipstopCatalogStore.$resolvedExecutablePath
            .removeDuplicates()
            .sink { [weak self] path in
                self?.settings.resolvedSnipstopPath = path
            }
            .store(in: &agendaCancellables)

        snipstopCatalogStore.$status
            .map(\.diagnosticLine)
            .removeDuplicates()
            .sink { [weak self] diagnostic in
                self?.settings.snipstopDiagnostic = diagnostic
            }
            .store(in: &agendaCancellables)
    }

    /// The shared client reconfiguration behind Recheck Bob and bob
    /// settings changes: a fresh process client reaches the panel
    /// model and the agenda store, the vault watcher restarts for the
    /// current root, and the store resets before refreshing.
    private func reconfigureBobClient() {
        configureProcessClient()
        panelModel?.processClient = processClient
        snoozeWakeScheduler?.reconfigure(processClient: processClient)
        agendaStore?.processClient = processClient
        agendaStore?.reset()
        snoozeNoticeCoordinator?.reconfigure(
            processClient: processClient,
            vaultRoot: Self.vaultRootURL(bobDirectory: settings.bobDirectory).path
        )
        walkAttentionStore?.processClient = processClient
        walkAttentionStore?.reset()
        keepStatusStore?.processClient = processClient
        keepStatusStore?.reset()
        bobVersionStore?.processClient = processClient
        bobVersionStore?.reset()
        conflictStatusStore?.processClient = processClient
        machineCapacityStore?.processClient = processClient
        configureVaultWatcher()
        // After the watcher moved to the current vault root.
        conflictStatusStore?.refresh(reason: .recheck)
        machineCapacityStore?.refresh(reason: .recheck)
        refreshTargetsWhenPossible(reason: .recheck)
        // A new Bob executable or vault drops Change Parent's cross-vault
        // state and re-probes `ref reparent` support.
        refsPanelModel?.updateRefsConfiguration()
    }

    @objc private func recheckBob() {
        reconfigureBobClient()
        snipstopCatalogStore?.refresh(reason: "Recheck Bob")
        registerHotKey()
        // Recheck re-points the Refs fetcher (via configureProcessClient)
        // and restarts its watcher for the current vault root, plus a
        // snapshot refresh.
        refreshRefsForRecheck()
    }

    @objc private func restartApp() {
        CaptureSignpost.event("restart-requested")
        guard panelModel?.oneItemWriteInFlight == true else {
            restartAfterWrites()
            return
        }
        Task {
            await panelModel?.waitForOneItemWrite()
            restartAfterWrites()
        }
    }

    /// The restart helper waits only ten seconds for this process to end, so nothing may
    /// hold up the quit once it runs.
    private func restartAfterWrites() {
        guard mayLoseWaitingCaptures() else { return }
        restartIsUnderWay = true
        do {
            try relauncher.restart()
        } catch {
            restartIsUnderWay = false
            let message = (error as? AppRelaunchError)?.message ?? String(describing: error)
            settings.diagnosticStatus = "Restart failed: \(message)"
            notificationService.notifyRestartFailure(message: message)
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

extension AppDelegate: SnoozeWakeAcceptanceProbeHost {
    func probeHandle(command: String, args: [String]) async throws -> [String: Any] {
        switch command {
        case "snapshot":
            return await probeSnapshot(png: args.contains("png"))
        case "press":
            guard let target = args.first else {
                throw ProbeCommandError("press requires open|snooze15|dismiss|body|row:N")
            }
            guard let hud = snoozeWakeHUD else {
                throw ProbeCommandError("HUD is not configured")
            }
            return try hud.probePress(target)
        case "hover":
            guard let action = args.first else {
                throw ProbeCommandError("hover requires enter|exit")
            }
            let hovering: Bool
            switch action {
            case "enter": hovering = true
            case "exit": hovering = false
            default: throw ProbeCommandError("hover requires enter|exit")
            }
            snoozeWakeHUD?.probeHover(hovering)
            return ["hovered": hovering]
        case "set":
            return try probeSet(args: args)
        case "override":
            return try probeOverride(args: args)
        case "open-sink":
            guard let value = args.first else {
                throw ProbeCommandError("open-sink requires on|off")
            }
            let enabled = try Self.parseProbeBool(value)
            snoozeWakeHUD?.openSinkEnabled = enabled
            return ["open_sink": enabled]
        case "panel":
            guard let action = args.first else {
                throw ProbeCommandError("panel requires show|hide")
            }
            switch action {
            case "show":
                showCapturePanel()
            case "hide":
                panelModel?.closeRetainingDraft()
            default:
                throw ProbeCommandError("panel requires show|hide")
            }
            return [
                "panel": action,
                "visible": panelController?.isVisible ?? false,
            ]
        default:
            throw ProbeCommandError("unknown command \(command)")
        }
    }

    private func probeSet(args: [String]) throws -> [String: Any] {
        guard args.count >= 2 else {
            throw ProbeCommandError("set requires <key> <value>")
        }
        let key = args[0]
        let value = args[1]
        switch key {
        case "snoozeWakeAnnounce":
            settings.snoozeWakeAnnounce = try Self.parseProbeBool(value)
        case "snoozeWakeChime":
            settings.snoozeWakeChime = try Self.parseProbeBool(value)
        case "snoozeWakeHoldWhileAway":
            settings.snoozeWakeHoldWhileAway = try Self.parseProbeBool(value)
        case "snoozeWakeHoldDuringMeetings":
            settings.snoozeWakeHoldDuringMeetings = try Self.parseProbeBool(value)
        case "bobDirectory":
            settings.bobDirectory = value
        case "bobExecutableOverride":
            settings.bobExecutableOverride = value
        default:
            throw ProbeCommandError("unknown setting \(key)")
        }
        return ["key": key, "value": value]
    }

    private func probeOverride(args: [String]) throws -> [String: Any] {
        guard args.count >= 2 else {
            throw ProbeCommandError(
                "override requires <reduce-motion|reduce-transparency> <on|off|system>")
        }
        let parsed: Bool?
        switch args[1] {
        case "on", "true", "1": parsed = true
        case "off", "false", "0": parsed = false
        case "system": parsed = nil
        default:
            throw ProbeCommandError("override value must be on|off|system")
        }
        switch args[0] {
        case "reduce-motion":
            probeDisplayOverrides.reduceMotion = parsed
        case "reduce-transparency":
            probeDisplayOverrides.reduceTransparency = parsed
        default:
            throw ProbeCommandError("unknown override \(args[0])")
        }
        if let hud = snoozeWakeHUD, hud.isVisible, let state = hud.currentState {
            hud.show(
                batch: state.batch, presentation: state.presentation, silent: true)
        }
        return ["key": args[0], "value": args[1]]
    }

    private func probeSnapshot(png: Bool) async -> [String: Any] {
        let hud = snoozeWakeHUD
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let lastEvents: [String: Any] = [
            "announcement_text": probeJSONBox(hud?.lastAnnouncementText),
            "announcement_at": probeJSONBox(
                hud?.lastAnnouncementAt.map { formatter.string(from: $0) }),
            "chime_sound": probeJSONBox(hud?.lastChimeSound),
            "chime_played": probeJSONBox(hud?.lastChimePlayed),
        ]
        let laterToday: [[String: Any]] =
            (agendaStore?.snapshot?.snoozed?.rows ?? []).map { row in
                [
                    "title": row.title,
                    "route": row.route,
                    "block_id": row.blockID,
                    "target": row.target,
                    "state": Self.probeSnoozedState(row.state),
                ]
            }
        var snapshot: [String: Any] = [
            "hud": hud?.probeSnapshot() ?? ["visible": false],
            "beacon": statusItemController?.probeSnapshot() ?? ["count": 0],
            "coordinator": snoozeNoticeCoordinator?.probeSnapshot() ?? ["state": "stopped"],
            "last_events": lastEvents,
            "focus": [
                "nsapp_active": NSApp.isActive,
                "frontmost": probeJSONBox(
                    NSWorkspace.shared.frontmostApplication?.localizedName),
                "frontmost_bundle": probeJSONBox(
                    NSWorkspace.shared.frontmostApplication?.bundleIdentifier),
            ],
            "agenda": ["later_today": laterToday],
            "records": [
                "authorization": notificationService.authorization.displayName,
                "authorization_status": String(
                    describing: notificationService.authorization.status),
                "request_authorization_count": notificationService.requestAuthorizationCount,
                "delivered": [],
            ],
        ]
        let delivered = await notificationService.probeDeliveredRecords()
        if var records = snapshot["records"] as? [String: Any] {
            records["delivered"] = delivered
            snapshot["records"] = records
        }
        if png, let data = hud?.renderPNGData() {
            let directory = SnoozeWakeAcceptanceProbe.probeDirectory()
            try? FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("hud.png")
            try? data.write(to: url, options: .atomic)
            snapshot["png_path"] = url.path
            snapshot["png_bytes"] = data.count
        }
        return snapshot
    }

    private static func probeSnoozedState(_ state: CaptureAgendaSnoozedState) -> String {
        switch state {
        case .asleep: return "asleep"
        case .due: return "due"
        case .blocked: return "blocked"
        case .other(let value): return value
        }
    }

    private static func parseProbeBool(_ value: String) throws -> Bool {
        switch value.lowercased() {
        case "on", "true", "1", "yes": return true
        case "off", "false", "0", "no": return false
        default: throw ProbeCommandError("expected on|off, got \(value)")
        }
    }
}

@MainActor
struct SettingsPresentation {
    var showSettings: () -> Void

    init(showSettings: @escaping () -> Void = {}) {
        self.showSettings = showSettings
    }

    func present() {
        showSettings()
    }
}
