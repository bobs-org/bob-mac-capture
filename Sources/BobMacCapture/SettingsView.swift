import AppKit
import CaptureCore
import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var bobVersionStore: BobVersionStore
    @ObservedObject var saseLspStore: SaseLspStore
    @ObservedObject var notificationService: NotificationService
    @ObservedObject var canceledDraftStash: CanceledDraftStash
    @ObservedObject var savedTemplateShelf: SavedTemplateShelf
    var onResetOpenHistory: (() -> Void)? = nil
    var onResetTypingTips: (() -> Void)? = nil
    var onClearNoteGotoHistory: (() -> Void)? = nil
    var onRecheckSnippets: (() -> Void)? = nil
    var snippetPublisher: SnippetPublisher? = nil
    @State private var launchStatus = LaunchAtLoginController().state()
    @State private var testNotificationStatus = ""
    @State private var isConfirmingStashClear = false
    @State private var isConfirmingTemplateClear = false
    @State private var isClearingTemplates = false
    @State private var templateClearStatus = ""
    @State private var isConfirmingRefsReset = false
    @State private var isConfirmingNoteGotoClear = false
    @State private var highlightsTabsAllowed = false
    @State private var isAdHocBuild = false

    var body: some View {
        SettingsScrollContainer {
            Form {
                SettingsBobSection(
                    settings: settings,
                    bobVersionStore: bobVersionStore
                )

                Section("Snippets") {
                    TextField(
                        "Snipstop executable override",
                        text: $settings.snipstopExecutableOverride
                    )
                    LabeledContent("Resolved path", value: settings.resolvedSnipstopPath)
                    LabeledContent("Catalog status", value: settings.snipstopDiagnostic)
                    Button("Recheck Snippets") { onRecheckSnippets?() }
                        .disabled(onRecheckSnippets == nil)
                    if let snippetPublisher {
                        SettingsSnippetPublishRow(publisher: snippetPublisher)
                    }
                    Text(
                        "Loads snippet metadata in the background. Leave the override blank to use the first available snipstop executable."
                    )
                    .settingsCaption()
                }

                Section("SASE") {
                    Toggle("SASE recipe assist", isOn: $settings.saseRecipeAssist)
                    TextField("sase executable override", text: $settings.saseExecutableOverride)
                    LabeledContent("Language server", value: saseLspStore.status)
                    Button("Restart server") { saseLspStore.restart() }
                        .disabled(!settings.saseRecipeAssist)
                    Text(
                        "Starts shortly after launch, or with the first recipe. Leave the path blank for automatic lookup."
                    )
                    .settingsCaption()
                }

                Section("Agents") {
                    Toggle(
                        "Machine capacity in the menu bar",
                        isOn: $settings.machineCapacityInMenuBar
                    )
                    Text(
                        "How many more agents each machine can start now. The menu lists the machines either way."
                    )
                    .settingsCaption()
                    if !settings.capacityDiagnostic.isEmpty {
                        Text(settings.capacityDiagnostic)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Hotkey") {
                    Toggle(
                        "Use production Control-Shift-Command-I",
                        isOn: $settings.useProductionHotkey)
                    LabeledContent(
                        "Active binding", value: settings.hotKeyConfiguration.displayName)
                    Toggle(
                        "Also open Capture with Command-\\",
                        isOn: $settings.captureAliasHotkeyEnabled
                    )
                    Text(
                        "Command-\\ is global: while this is on, other apps never receive Command-\\. "
                            + "Press it again while Capture is open to jump to today's Pomodoro."
                    )
                    .settingsCaption()
                }

                Section("Appearance") {
                    Toggle("Hold Option to peek", isOn: $settings.capturePeekEnabled)
                }

                Section("References") {
                    Toggle(
                        "Open Bob Refs with Control-Shift-Command-O",
                        isOn: $settings.refsHotkeyEnabled
                    )
                    Toggle(
                        "Also open Bob Refs with Command-/",
                        isOn: $settings.refsAliasHotkeyEnabled
                    )
                    Text(
                        "Command-/ is global: while this is on, other apps never receive Command-/."
                    )
                    .settingsCaption()
                    Stepper(
                        value: Binding(
                            get: { settings.refsInspectorNotesPageSize },
                            set: { settings.refsInspectorNotesPageSize = $0 }
                        ),
                        in: 1...20
                    ) {
                        LabeledContent(
                            "Preview highlights per page",
                            value: "\(settings.refsInspectorNotesPageSize)"
                        )
                    }
                    Text(
                        "The preview shows this many highlights at first; "
                            + "Control-D at the bottom of the preview shows this many more."
                    )
                    .settingsCaption()
                    Picker(
                        "In Highlights, open Bob Refs with",
                        selection: $settings.refsHighlightsOpenKey
                    ) {
                        Text(RefsHighlightsOpenKey.off.displayName)
                            .tag(RefsHighlightsOpenKey.off)
                        Text(RefsHighlightsOpenKey.cmdO.displayName)
                            .tag(RefsHighlightsOpenKey.cmdO)
                        Text(RefsHighlightsOpenKey.ctrlO.displayName)
                            .tag(RefsHighlightsOpenKey.ctrlO)
                    }
                    Picker(
                        "In Highlights, show open tabs with",
                        selection: $settings.refsHighlightsTabsKey
                    ) {
                        Text(RefsHighlightsTabsKey.cmdT.displayName)
                            .tag(RefsHighlightsTabsKey.cmdT)
                        Text(RefsHighlightsTabsKey.shiftCmdO.displayName)
                            .tag(RefsHighlightsTabsKey.shiftCmdO)
                        Text(RefsHighlightsTabsKey.cmdE.displayName)
                            .tag(RefsHighlightsTabsKey.cmdE)
                        Text(RefsHighlightsTabsKey.off.displayName)
                            .tag(RefsHighlightsTabsKey.off)
                    }
                    Picker(
                        "Copy key in Highlights",
                        selection: $settings.refsHighlightsCopyKey
                    ) {
                        Text(RefsHighlightsCopyKey.cmdY.displayName)
                            .tag(RefsHighlightsCopyKey.cmdY)
                        Text(RefsHighlightsCopyKey.off.displayName)
                            .tag(RefsHighlightsCopyKey.off)
                    }
                    Picker(
                        "Copy code key in Highlights",
                        selection: $settings.refsHighlightsCodeKey
                    ) {
                        Text(RefsHighlightsCodeKey.cmdB.displayName)
                            .tag(RefsHighlightsCodeKey.cmdB)
                        Text(RefsHighlightsCodeKey.off.displayName)
                            .tag(RefsHighlightsCodeKey.off)
                    }
                    Picker(
                        "Copy link key in Highlights",
                        selection: $settings.refsHighlightsLinkKey
                    ) {
                        Text(RefsHighlightsLinkKey.cmdL.displayName)
                            .tag(RefsHighlightsLinkKey.cmdL)
                        Text(RefsHighlightsLinkKey.off.displayName)
                            .tag(RefsHighlightsLinkKey.off)
                    }
                    Picker(
                        "Reading task key in Highlights",
                        selection: $settings.refsHighlightsTaskKey
                    ) {
                        Text(RefsHighlightsTaskKey.ctrlReturn.displayName)
                            .tag(RefsHighlightsTaskKey.ctrlReturn)
                        Text(RefsHighlightsTaskKey.off.displayName)
                            .tag(RefsHighlightsTaskKey.off)
                    }
                    LabeledContent("Highlights app", value: highlightsAppDescription)
                    HStack {
                        Button("Choose…") {
                            chooseHighlightsApp()
                        }
                        Button("Use Default") {
                            settings.refsHighlightsAppPath = ""
                        }
                    }
                    Toggle(
                        "Tell me when Bob updates an open PDF",
                        isOn: $settings.refsNotifyOpenPDFUpdates
                    )
                    HStack {
                        Toggle(
                            "Scan after ⌘S in Highlights",
                            isOn: $settings.refsScanOnHighlightsSave
                        )
                        .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 8)
                        if settings.refsScanOnHighlightsSave && !highlightsTabsAllowed {
                            Text("Needs Accessibility")
                                .settingsCaption()
                        }
                    }
                    Text(
                        "Runs `bob ref scan -n -w -p` on the saved PDF once"
                            + " Highlights finishes saving. Falls back to a"
                            + " full scan without `-a` for queued intake or"
                            + " an older bob. Uses the Accessibility grant"
                            + " shown under Highlights tabs."
                    )
                    .settingsCaption()
                    HStack {
                        Toggle(
                            "Link hints in Highlights (f / F)",
                            isOn: $settings.refsHighlightsLinkHintsEnabled
                        )
                        .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 8)
                        if settings.refsHighlightsLinkHintsEnabled && !highlightsTabsAllowed {
                            Text("Needs Accessibility")
                                .settingsCaption()
                        }
                    }
                    Text(
                        "While a PDF is focused in Highlights, f hints visible links and"
                            + " opens them; F opens an HTTP(S) link as a background Chrome"
                            + " tab. Uses the Accessibility grant shown under Highlights"
                            + " tabs. Chrome Automation is requested the first time you"
                            + " use Shift+F."
                    )
                    .settingsCaption()
                    Text(
                        "Bob asks Highlights to save your unsaved highlights first; Highlights then reloads the PDF in place."
                    )
                    .settingsCaption()
                    LabeledContent(
                        "Highlights tabs",
                        value: AccessibilityTrust.statusText(isTrusted: highlightsTabsAllowed)
                    )
                    if let caption = AccessibilityTrust.adHocCaption(isAdHocBuild: isAdHocBuild) {
                        Text(caption)
                            .settingsCaption()
                    }
                    Button("Reset Open History…", role: .destructive) {
                        isConfirmingRefsReset = true
                    }
                    .disabled(onResetOpenHistory == nil)
                    .accessibilityHint("Clears recently-opened rows and frecency.")
                }

                Section("Agenda") {
                    Toggle(
                        "Show today's Pomodoros when the draft is empty",
                        isOn: $settings.agendaEnabled
                    )
                    if !settings.agendaDiagnostic.isEmpty {
                        Text(settings.agendaDiagnostic)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(
                                "Agenda status, \(settings.agendaDiagnostic)"
                            )
                    }
                    if !settings.walksDiagnostic.isEmpty {
                        Text(settings.walksDiagnostic)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(
                                "Walk attention status, \(settings.walksDiagnostic)"
                            )
                    }
                    if !settings.keepDiagnostic.isEmpty {
                        Text(settings.keepDiagnostic)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(
                                "Keep mark status, \(settings.keepDiagnostic)"
                            )
                    }
                    if !settings.conflictsDiagnostic.isEmpty {
                        Text(settings.conflictsDiagnostic)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Snoozed Tasks") {
                    Toggle(
                        "Announce wakes",
                        isOn: $settings.snoozeWakeAnnounce
                    )
                    Text(
                        "Off discards pending notices and clears the beacon and records, but keeps a healthy claim so auto never falls back to a desktop banner. The wake scheduler runs independently."
                    )
                    .settingsCaption()
                    Toggle(
                        "Chime",
                        isOn: $settings.snoozeWakeChime
                    )
                    Text(
                        "One soft system chime exactly once on actual presentation. Applies live."
                    )
                    .settingsCaption()
                    Toggle(
                        "Hold while away",
                        isOn: $settings.snoozeWakeHoldWhileAway
                    )
                    Text(
                        "Hold notices while the screen is locked, displays are asleep, the session is inactive, or idle for at least 180 seconds. Ordinary app deactivation is not away. Applies live."
                    )
                    .settingsCaption()
                    Toggle(
                        "Hold during meetings",
                        isOn: $settings.snoozeWakeHoldDuringMeetings
                    )
                    Text(
                        "Hold notices during running meetings, including overlapping meetings, until no qualifying meeting is running. Applies live."
                    )
                    .settingsCaption()
                    if !settings.snoozeWakeDiagnostic.isEmpty {
                        Text(settings.snoozeWakeDiagnostic)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .accessibilityLabel(
                                "Wake notice status, \(settings.snoozeWakeDiagnostic)"
                            )
                    }
                }

                Section("Similar Tasks") {
                    Toggle(
                        "Show similar tasks while capturing",
                        isOn: $settings.similarTasksEnabled
                    )
                }

                Section("Spelling") {
                    Toggle(
                        "Check spelling while typing",
                        isOn: $settings.spellingEnabled
                    )
                    Text(
                        "Red dots under likely typos in the draft. Nothing is corrected for you."
                    )
                    .settingsCaption()
                }

                Section("Typing Tips") {
                    Toggle("Show typing tips", isOn: $settings.typingTipsEnabled)
                    Text(
                        "A one-line tip when a key without Shift would have typed the same sigil."
                    )
                    .settingsCaption()
                    Button("Reset typing tips") {
                        onResetTypingTips?()
                    }
                    .disabled(onResetTypingTips == nil)
                }

                Section("Go To Notes") {
                    Button("Clear Go To Notes History…", role: .destructive) {
                        isConfirmingNoteGotoClear = true
                    }
                    .disabled(onClearNoteGotoHistory == nil)
                    .accessibilityHint("Clears the Recent rows in Go To · Notes.")
                }

                Section("Canceled Draft Stash") {
                    Stepper(
                        value: Binding(
                            get: { settings.canceledDraftStashCapacity },
                            set: { settings.canceledDraftStashCapacity = $0 }
                        ),
                        in: 0...CanceledDraftStash.maximumCapacity
                    ) {
                        LabeledContent("Capacity", value: stashCapacityLabel)
                    }
                    .accessibilityHint("Set to zero to turn off canceled draft stashing.")

                    LabeledContent("Retained", value: retainedDraftCountLabel)

                    Text(
                        "Canceled drafts are stored on disk and survive quitting or restarting. "
                            + "Quitting or restarting with an unsent draft stashes it. "
                            + "Setting capacity to 0 or using Clear Stash... deletes the file."
                    )
                    .settingsCaption()

                    Button("Clear Stash...", role: .destructive) {
                        isConfirmingStashClear = true
                    }
                    .disabled(canceledDraftStash.isEmpty)
                    .accessibilityHint("Permanently removes retained canceled drafts.")
                }

                Section("Saved Templates") {
                    switch savedTemplateShelf.availability {
                    case .unknown:
                        Text("Loading saved templates…")
                            .settingsCaption()
                    case .failed(let message):
                        Text(message)
                            .settingsCaption()
                    case .unsupported:
                        Text("Update bob to use saved templates")
                            .settingsCaption()
                    case .available:
                        LabeledContent(
                            "Saved",
                            value:
                                "\(savedTemplateShelf.count) \(savedTemplateShelf.count == 1 ? "template" : "templates") · up to \(savedTemplateShelf.capacity)"
                        )
                        if !savedTemplateShelf.saving {
                            Text("Saving is off (capture.max_saved_templates: 0)")
                                .settingsCaption()
                        }
                        if !savedTemplateShelf.file.isEmpty {
                            HStack(alignment: .firstTextBaseline) {
                                Text("File")
                                    .foregroundStyle(.secondary)
                                Text(savedTemplateShelf.file)
                                    .font(.system(.caption, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .textSelection(.enabled)
                                Spacer(minLength: 8)
                                Button("Reveal in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([
                                        URL(fileURLWithPath: savedTemplateShelf.file)
                                    ])
                                }
                            }
                        }
                    }

                    Text(
                        "bob saves the template block after each successful %t capture. "
                            + "Rows are never saved. Add %t to the first item to start a new template."
                    )
                    .settingsCaption()

                    Button("Clear Templates…", role: .destructive) {
                        isConfirmingTemplateClear = true
                    }
                    .disabled(
                        savedTemplateShelf.count == 0
                            || savedTemplateShelf.isUnsupported
                            || isClearingTemplates
                    )
                    .accessibilityHint(
                        "Permanently removes saved templates and their quarantine copy.")
                    if !templateClearStatus.isEmpty {
                        Text(templateClearStatus)
                            .settingsCaption()
                    }
                }

                Section("Launch") {
                    Toggle(
                        "Launch at login",
                        isOn: Binding(
                            get: { launchStatus.enabled },
                            set: { enabled in
                                do {
                                    try LaunchAtLoginController().setEnabled(enabled)
                                } catch {
                                    settings.diagnosticStatus = String(describing: error)
                                }
                                launchStatus = LaunchAtLoginController().state()
                            }
                        )
                    )
                    LabeledContent("Status", value: launchStatus.displayName)
                }

                Section("Notifications") {
                    LabeledContent(
                        "Authorization", value: notificationService.authorization.displayName)
                    if notificationService.authorization.canRequestAuthorization {
                        Button("Enable Notifications") {
                            notificationService.requestAuthorization()
                        }
                    }
                    if let failure = notificationService.authorizationRequestFailure {
                        Text(failure)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Open System Notification Settings") {
                        if let url = URL(
                            string: "x-apple.systempreferences:com.apple.preference.notifications")
                        {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    Button("Send Test Notification") {
                        Task {
                            do {
                                try await notificationService.sendTestNotification()
                                testNotificationStatus = "Test notification sent"
                            } catch {
                                testNotificationStatus = "Test notification failed: \(error)"
                            }
                        }
                    }
                    if !testNotificationStatus.isEmpty {
                        Text(testNotificationStatus)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Section("Diagnostics") {
                    Text(settings.diagnosticStatus)
                        .textSelection(.enabled)
                    LabeledContent("Signing", value: settings.signingDiagnostic)
                    if !settings.diagnosticHistory.isEmpty {
                        DisclosureGroup("Recent activity") {
                            ForEach(Array(settings.diagnosticHistory.enumerated()), id: \.offset) {
                                _, entry in
                                Text(entry)
                                    .settingsCaption()
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            .formStyle(.columns)
        }
        .confirmationDialog(
            "Clear canceled draft stash?",
            isPresented: $isConfirmingStashClear
        ) {
            Button("Clear Stash", role: .destructive) {
                canceledDraftStash.clear()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes retained canceled drafts.")
        }
        .confirmationDialog(
            "Clear saved templates?",
            isPresented: $isConfirmingTemplateClear
        ) {
            Button("Clear Templates", role: .destructive) {
                clearSavedTemplates()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes every saved template and its quarantine copy.")
        }
        .confirmationDialog(
            "Reset Bob Refs open history?",
            isPresented: $isConfirmingRefsReset
        ) {
            Button("Reset History", role: .destructive) {
                onResetOpenHistory?()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears recently-opened rows and frecency.")
        }
        .confirmationDialog(
            "Clear Go To Notes history?",
            isPresented: $isConfirmingNoteGotoClear
        ) {
            Button("Clear History", role: .destructive) {
                onClearNoteGotoHistory?()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears the Recent rows in Go To · Notes.")
        }
        .task {
            refreshHighlightsTabsStatus()
            await notificationService.refreshAuthorizationStatus()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSApplication.didBecomeActiveNotification
            )
        ) { _ in
            refreshHighlightsTabsStatus()
        }
    }

    /// Re-reads the Accessibility grant and the ad-hoc build state for the
    /// "Highlights tabs" row. Never prompts.
    private func refreshHighlightsTabsStatus() {
        highlightsTabsAllowed = AccessibilityTrust.isTrusted()
        isAdHocBuild = BundleSigningInspector.currentBundleState() == .adHoc
    }

    private func clearSavedTemplates() {
        guard !isClearingTemplates else {
            return
        }
        isClearingTemplates = true
        templateClearStatus = ""
        Task { @MainActor in
            defer { isClearingTemplates = false }
            do {
                guard let response = try await savedTemplateShelf.clearSavedTemplates() else {
                    templateClearStatus = "Bob is not resolved"
                    return
                }
                templateClearStatus =
                    response.ok
                    ? "Templates cleared"
                    : (response.error ?? "Templates could not be cleared")
            } catch let error as BobClientError {
                if case .unsupportedCommand = error {
                    savedTemplateShelf.refresh(reason: .recheck)
                    templateClearStatus = "Update bob to use saved templates"
                } else {
                    templateClearStatus = error.description
                }
            } catch {
                templateClearStatus = String(describing: error)
            }
        }
    }

    /// The resolved Highlights app's name, version, and path, or
    /// "Not found" when neither the override path nor the bundle id
    /// resolves.
    private var highlightsAppDescription: String {
        let path = settings.refsHighlightsAppPath
        let locator = HighlightsLocator(overridePath: { path })
        guard let url = locator.highlightsAppURL() else {
            return "Not found"
        }
        let bundle = Bundle(url: url)
        let name =
            (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let versionKey = "CFBundleShortVersionString"
        let version =
            (bundle?.object(forInfoDictionaryKey: versionKey) as? String)
            .map { " \($0)" } ?? ""
        return "\(name)\(version)\n\(url.path)"
    }

    private func chooseHighlightsApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        // The Settings panel never activates the app, so a modal run would
        // hang behind it. Attach as a sheet on the key Settings panel, and
        // only fall back to a modal run when no key window exists.
        guard let window = NSApp.keyWindow else {
            guard panel.runModal() == .OK, let url = panel.url else {
                return
            }
            settings.refsHighlightsAppPath = url.path
            return
        }
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else {
                return
            }
            settings.refsHighlightsAppPath = url.path
        }
    }

    private var stashCapacityLabel: String {
        settings.canceledDraftStashCapacity == 0 ? "Off" : "\(settings.canceledDraftStashCapacity)"
    }

    private var retainedDraftCountLabel: String {
        let count = canceledDraftStash.count
        return "\(count) \(count == 1 ? "draft" : "drafts")"
    }
}

/// Shared caption style for Settings rows: a secondary caption that
/// wraps instead of truncating, so long warnings read in full.
extension View {
    fileprivate func settingsCaption() -> some View {
        font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Settings › Bob: paths plus both display versions from the title store,
/// and Copy Versions. Isolated so design tests can render this section
/// without the rest of Settings.
struct SettingsBobSection: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var bobVersionStore: BobVersionStore
    var homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    var copyToPasteboard: (String) -> Void = { text in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    var copiedOverride: Bool = false
    @State private var copied = false
    @State private var copyResetTask: Task<Void, Never>?

    var body: some View {
        Section("Bob") {
            TextField("Executable override", text: $settings.bobExecutableOverride)
            TextField("Vault path", text: $settings.bobDirectory)
            LabeledContent("Resolved path", value: settings.resolvedBobPath)
            versionRow(
                "Bob CLI",
                text: CaptureSettingsVersions.rowText(for: bobVersionStore.presentation.cli)
            )
            versionRow(
                "Bob Mac Capture",
                text: CaptureSettingsVersions.rowText(for: bobVersionStore.presentation.app)
            )
            Button(showsCopied ? "Copied" : "Copy Versions") {
                copyVersions()
            }
            .accessibilityLabel("Copy Versions")
            .accessibilityValue(showsCopied ? "Copied" : "Ready")
        }
    }

    private var showsCopied: Bool {
        copiedOverride || copied
    }

    private func versionRow(_ label: String, text: String) -> some View {
        LabeledContent(label) {
            Text(text)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
        }
    }

    private func copyVersions() {
        let resolvedPath: String?
        if bobVersionStore.presentation.cli.state == .notFound
            || settings.resolvedBobPath == "Not resolved"
            || settings.resolvedBobPath.isEmpty
        {
            resolvedPath = nil
        } else {
            resolvedPath = settings.resolvedBobPath
        }
        let text = CaptureSettingsVersions.copyText(
            cli: bobVersionStore.presentation.cli,
            app: bobVersionStore.presentation.app,
            resolvedPath: resolvedPath,
            homeDirectory: homeDirectory
        )
        copyToPasteboard(text)
        copied = true
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else {
                return
            }
            copied = false
        }
    }
}

struct LaunchAtLoginController {
    func state() -> LaunchAtLoginState {
        LaunchAtLoginState(status: SMAppService.mainApp.status)
    }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

struct LaunchAtLoginState: Equatable {
    let enabled: Bool
    let displayName: String

    init(status: SMAppService.Status) {
        switch status {
        case .enabled:
            enabled = true
            displayName = "Enabled"
        case .requiresApproval:
            enabled = false
            displayName = "Requires approval in System Settings"
        case .notRegistered:
            enabled = false
            displayName = "Not registered"
        case .notFound:
            enabled = false
            displayName = "App bundle not found"
        @unknown default:
            enabled = false
            displayName = "Unknown"
        }
    }
}
