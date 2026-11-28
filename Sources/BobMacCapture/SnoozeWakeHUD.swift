import AppKit
import CaptureCore
import Combine
import SwiftUI

final class SnoozeWakeHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class SnoozeWakeHUDState: ObservableObject {
    @Published var batch: SnoozeWakeNoticeBatch
    @Published var presentation: SnoozeWakeNoticePresentation
    @Published var isSnoozing = false
    @Published var feedback: String?
    @Published var headlineOverride: String?
    @Published var secondsRemaining = SnoozeWakeNoticePresentation.hudDisplaySeconds

    init(batch: SnoozeWakeNoticeBatch, presentation: SnoozeWakeNoticePresentation) {
        self.batch = batch
        self.presentation = presentation
    }

    var headline: String {
        headlineOverride ?? presentation.headline
    }
}

/// Interactive, non-activating HUD for one delivered snooze batch.
@MainActor
final class SnoozeWakeHUDController {
    static let maximumWidth: CGFloat = 520
    static let edgeInset: CGFloat = 18

    var onAcknowledge: (String) -> Void = { _ in }
    var onTasksRemoved: (String, [String]) -> Void = { _, _ in }
    var onTransientEnded: (String) -> Void = { _ in }

    private let processClient: () -> BobProcessClient?
    private let vaultRoot: () -> String
    private let today: () -> String
    private let refreshAgenda: () -> Void
    private let chimeEnabled: () -> Bool
    private let reduceMotion: () -> Bool
    private let reduceTransparency: () -> Bool
    private let openURL: (URL) -> Bool
    private let playChime: () -> Bool
    private var panel: SnoozeWakeHUDPanel?
    private var hostingView: FirstMouseHostingView<SnoozeWakeHUDView>?
    private var state: SnoozeWakeHUDState?
    private var dismissalTask: Task<Void, Never>?
    private var visibleUntil: Date?
    private var hovered = false
    private var generation: UInt64 = 0
    private var currentWakeID: String?
    private var soundedWakeIDs: Set<String> = []
    private var pendingBatch: (SnoozeWakeNoticeBatch, SnoozeWakeNoticePresentation)?
    private(set) var opaqueFallbackActive = false
    /// When true, Open records the URL instead of launching Obsidian.
    var openSinkEnabled = false
    private(set) var lastOpenedURLs: [String] = []
    private(set) var lastAnnouncementText: String?
    private(set) var lastAnnouncementAt: Date?
    private(set) var lastChimeSound: String?
    private(set) var lastChimePlayed: Bool?
    var announcementSink: ((String) -> Void)?

    enum ProbeIdentifier {
        static let open = "snooze-wake-open"
        static let snooze15 = "snooze-wake-snooze15"
        static let dismiss = "snooze-wake-dismiss"
        static let body = "snooze-wake-body"
        static func row(_ index: Int) -> String { "snooze-wake-row-\(index)" }
    }

    var isVisible: Bool { panel?.isVisible == true }
    var isHovered: Bool { hovered }
    var secondsRemaining: TimeInterval { state?.secondsRemaining ?? 0 }
    var currentState: SnoozeWakeHUDState? { state }
    var currentWakeIdentifier: String? { currentWakeID }

    init(
        processClient: @escaping () -> BobProcessClient?,
        vaultRoot: @escaping () -> String,
        today: @escaping () -> String = { CaptureAgendaStore.localToday() },
        refreshAgenda: @escaping () -> Void,
        chimeEnabled: @escaping () -> Bool,
        reduceMotion: @escaping () -> Bool = {
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        },
        reduceTransparency: @escaping () -> Bool = {
            NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        },
        openURL: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) },
        playChime: @escaping () -> Bool = { NSSound(named: "Pop")?.play() ?? false }
    ) {
        self.processClient = processClient
        self.vaultRoot = vaultRoot
        self.today = today
        self.refreshAgenda = refreshAgenda
        self.chimeEnabled = chimeEnabled
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        self.openURL = openURL
        self.playChime = playChime
        // Warm the cold first-play CoreAudio path and the hidden panel once,
        // off the wake path: the first show then only reuses warm state.
        _ = NSSound(named: "Pop")
        if panel == nil {
            panel = Self.makePanel()
        }
    }

    /// Prewarms the hidden panel and hosting view once after launch, off the
    /// wake path. Safe to call repeatedly; never shows the panel.
    func prewarm() {
        if panel == nil {
            panel = Self.makePanel()
        }
        _ = NSSound(named: "Pop")
    }

    func show(
        batch: SnoozeWakeNoticeBatch, presentation: SnoozeWakeNoticePresentation,
        silent: Bool = false
    ) {
        let isNewWake = currentWakeID != batch.wakeID
        // A new batch arriving while +15m is in flight must not inherit the
        // in-flight feedback: queue it until the action settles.
        if isNewWake, let current = state, current.isSnoozing {
            pendingBatch = (batch, presentation)
            return
        }
        let needsOrderIn = panel?.isVisible != true
        let isSameVisibleWake = !isNewWake && !needsOrderIn
        currentWakeID = batch.wakeID
        generation &+= 1
        let expectedGeneration = generation
        dismissalTask?.cancel()
        if !isSameVisibleWake {
            hovered = false
        }
        let model = state ?? SnoozeWakeHUDState(batch: batch, presentation: presentation)
        model.batch = batch
        model.presentation = presentation
        if !isSameVisibleWake {
            model.feedback = nil
            model.headlineOverride = nil
            model.isSnoozing = false
            model.secondsRemaining = SnoozeWakeNoticePresentation.hudDisplaySeconds
        }
        state = model

        let buildToken = CaptureSignpost.begin(CaptureSignpost.snoozeHudBuild)
        let screenFrame =
            GlassPanelHost.visibleFrameAtPointer()
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let preferredWidth = min(Self.maximumWidth, max(240, screenFrame.width - 40))
        let created = panel ?? Self.makePanel()
        panel = created
        let view = SnoozeWakeHUDView(
            state: model,
            reduceMotion: reduceMotion(),
            maximumWidth: preferredWidth,
            onOpen: { [weak self] row in self?.open(row: row, wakeID: batch.wakeID) },
            onSnooze: { [weak self] in self?.snoozeRemaining(wakeID: batch.wakeID) },
            onDismiss: { [weak self] in self?.dismiss(wakeID: batch.wakeID) },
            onHover: { [weak self] isHovering in self?.setHovered(isHovering) }
        )
        if let hostingView {
            hostingView.rootView = view
        } else {
            let hosting = FirstMouseHostingView(rootView: view)
            hosting.sizingOptions = [.intrinsicContentSize]
            hostingView = hosting
        }
        CaptureSignpost.end(buildToken)
        guard let hostingView else { return }
        let layoutToken = CaptureSignpost.begin(CaptureSignpost.snoozeHudLayout)
        hostingView.layoutSubtreeIfNeeded()
        var size = hostingView.fittingSize
        if size.width < 1 || size.height < 1 {
            size = NSSize(width: preferredWidth, height: 180)
        }
        size.width = min(preferredWidth, max(min(280, preferredWidth), size.width))
        size.height = min(max(120, size.height), max(120, screenFrame.height - 40))
        opaqueFallbackActive = reduceTransparency()
        GlassPanelHost.install(
            content: hostingView,
            size: size,
            in: created,
            reduceTransparency: opaqueFallbackActive,
            opaqueCornerRadius: 24,
            glassCornerRadius: 24
        )
        CaptureSignpost.end(layoutToken)
        let orderToken = CaptureSignpost.begin(CaptureSignpost.snoozeHudOrder)
        created.setFrame(
            GlassPanelHost.frame(
                size: size,
                placement: .topCenter(in: screenFrame, inset: Self.edgeInset)
            ),
            display: true
        )
        created.alphaValue = 1
        created.orderFrontRegardless()
        CaptureSignpost.end(orderToken)
        // The countdown starts when the panel is on screen; the chime and
        // announcement follow on the next main-queue turn so the HUD paints
        // first. A superseded or dismissed wake never chimes or announces.
        startCountdown(generation: expectedGeneration)
        if !silent {
            let deferredWakeID = batch.wakeID
            let deferredHeadline = model.headline
            let considerChime = isNewWake
            let considerAnnounce = isNewWake || needsOrderIn
            let orderedPanel = created
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == expectedGeneration,
                    self.currentWakeID == deferredWakeID
                else {
                    return
                }
                if considerChime, self.soundedWakeIDs.insert(deferredWakeID).inserted {
                    if self.soundedWakeIDs.count > SnoozeWakeHandledStore.maxEntries,
                        let oldest = self.soundedWakeIDs.first
                    {
                        self.soundedWakeIDs.remove(oldest)
                    }
                    if self.chimeEnabled() {
                        let chimeToken = CaptureSignpost.begin(
                            CaptureSignpost.snoozeHudChime)
                        self.lastChimeSound = "Pop"
                        self.lastChimePlayed = self.playChime()
                        CaptureSignpost.end(chimeToken)
                    }
                }
                if considerAnnounce {
                    let announceToken = CaptureSignpost.begin(
                        CaptureSignpost.snoozeHudAnnounce)
                    self.announce(deferredHeadline, on: orderedPanel)
                    CaptureSignpost.end(announceToken)
                }
            }
        }
    }

    /// Restores a hold-hidden HUD without a chime, announcement, or record
    /// re-post. Only the HUD that the hold hid while on screen is restored;
    /// the coordinator filters ended wakes before calling here.
    func restore(batch: SnoozeWakeNoticeBatch, presentation: SnoozeWakeNoticePresentation) {
        show(batch: batch, presentation: presentation, silent: true)
    }

    /// Hides task copy without acknowledging the delivered wake. The
    /// coordinator can revalidate and show it again after a hold clears.
    func dismissTransient() {
        cancelCountdown()
        panel?.orderOut(nil)
    }

    func dismissTransient(wakeID: String) {
        guard currentWakeID == wakeID else { return }
        dismissTransient()
    }

    func dismiss() {
        generation &+= 1
        cancelCountdown()
        panel?.alphaValue = 0
        panel?.orderOut(nil)
    }

    func dismiss(wakeID: String) {
        guard currentWakeID == wakeID else { return }
        let endedID = currentWakeID
        dismiss()
        if let endedID {
            onTransientEnded(endedID)
        }
        drainPending()
    }

    /// The countdown firing ends the transient nudge, keyed by wake ID, so
    /// the coordinator never re-presents it after a later hold.
    private func endNudgeForTimeout() {
        guard let endedID = currentWakeID else {
            dismiss()
            return
        }
        dismiss()
        onTransientEnded(endedID)
        drainPending()
    }

    private func drainPending() {
        guard let next = pendingBatch else { return }
        pendingBatch = nil
        show(batch: next.0, presentation: next.1)
    }

    static func makePanel() -> SnoozeWakeHUDPanel {
        let panel = SnoozeWakeHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 180),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        GlassPanelHost.configure(panel, interaction: .interactive)
        panel.sharingType = .none
        return panel
    }

    static func validatedTaskURL(
        row: SnoozeWakeListRow, vaultRoot: String
    ) -> URL? {
        guard let route = validatedRoute(row.route, vaultRoot: vaultRoot),
            let line = row.line, line > 0,
            let rawBlockID = row.blockID, !rawBlockID.isEmpty
        else {
            return nil
        }
        let blockID = rawBlockID.hasPrefix("^") ? String(rawBlockID.dropFirst()) : rawBlockID
        return ObsidianOpenURL.taskGotoURL(path: route.path, line: line, ref: nil, blockID: blockID)
    }

    static func validatedRoute(_ route: String?, vaultRoot: String) -> URL? {
        guard let route, !route.isEmpty, !route.hasPrefix("/"),
            !route.contains("\\"), !route.contains(":"),
            !route.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else {
            return nil
        }
        let components = route.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.isEmpty,
            components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
        else {
            return nil
        }
        let root = URL(fileURLWithPath: vaultRoot, isDirectory: true)
            .standardizedFileURL.resolvingSymlinksInPath()
        let file = root.appendingPathComponent(route).standardizedFileURL
            .resolvingSymlinksInPath()
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard file.path.hasPrefix(prefix) else { return nil }
        return file
    }

    private func open(row: SnoozeWakeListRow, wakeID: String) {
        guard currentWakeID == wakeID else { return }
        guard let url = Self.validatedTaskURL(row: row, vaultRoot: vaultRoot()),
            openResolvedURL(url)
        else {
            state?.feedback = "Couldn't open this task in Obsidian."
            return
        }
        pendingBatch = nil
        dismiss()
        onAcknowledge(wakeID)
    }

    private func snoozeRemaining(wakeID: String) {
        guard let state, state.batch.wakeID == wakeID, !state.isSnoozing else { return }
        state.isSnoozing = true
        state.feedback = nil
        state.headlineOverride = nil
        Task { [weak self, weak state] in
            guard let self, let state else { return }
            await self.performSnooze(state: state, wakeID: wakeID)
            await MainActor.run {
                state.isSnoozing = false
                self.drainPending()
            }
        }
    }

    private func performSnooze(state: SnoozeWakeHUDState, wakeID: String) async {
        guard let client = processClient() else {
            state.feedback = "Bob isn't available. These tasks are still ready."
            return
        }
        let batch = state.batch
        let root = vaultRoot()
        let rootURL = URL(fileURLWithPath: root, isDirectory: true)
            .standardizedFileURL.resolvingSymlinksInPath()
        guard today() == batch.date,
            let configuredRoot = batch.vaultRoot,
            URL(fileURLWithPath: configuredRoot, isDirectory: true)
                .standardizedFileURL.resolvingSymlinksInPath().path == rootURL.path
        else {
            state.feedback = "The vault or day changed. These tasks remain ready."
            return
        }

        let oldRows = state.batch.rows.filter { $0.identityKey != nil }
        do {
            let response = try await client.snoozeListForWakeVerification()
            guard response.supportsWakeNotice, response.date == batch.date,
                let responseRoot = response.vaultRoot,
                URL(fileURLWithPath: responseRoot, isDirectory: true)
                    .standardizedFileURL.resolvingSymlinksInPath().path == rootURL.path
            else {
                state.feedback = "Bob couldn't verify these tasks. They are still ready."
                return
            }
            let current = Dictionary(
                response.eligibleRows.compactMap { row in
                    row.identityKey.map { ($0, row) }
                },
                uniquingKeysWith: { first, _ in first }
            )
            let verified = oldRows.filter { old in
                guard let key = old.identityKey, let fresh = current[key] else { return false }
                return fresh.target == old.target && fresh.wokeAt == old.wokeAt
                    && fresh.route == old.route && fresh.blockID == old.blockID
            }
            let verifiedKeys = Set(verified.compactMap(\.identityKey))
            let staleKeys = oldRows.compactMap(\.identityKey).filter { !verifiedKeys.contains($0) }
            if !staleKeys.isEmpty {
                removeRows(staleKeys, from: state, wakeID: wakeID)
            }
            guard !verified.isEmpty else {
                state.feedback = "These tasks changed and are no longer ready."
                refreshAgenda()
                return
            }

            var successfulKeys: [String] = []
            var labels: [String] = []
            var failedCount = 0
            var refusalMessage: String?
            for row in verified {
                guard today() == batch.date,
                    let key = row.identityKey,
                    Self.validatedRoute(row.route, vaultRoot: root) != nil,
                    let route = row.route,
                    let blockID = row.blockID, !blockID.isEmpty
                else {
                    failedCount += 1
                    continue
                }
                do {
                    let result = try await client.snoozeAdd(route: route, blockID: blockID)
                    if result.didWrite {
                        successfulKeys.append(key)
                        if let label = result.snoozedUntilLabel, !label.isEmpty {
                            labels.append(label)
                        }
                    } else {
                        failedCount += 1
                    }
                } catch let error as BobClientError {
                    failedCount += 1
                    if case .snoozeRefused(_, let message) = error {
                        refusalMessage = refusalMessage ?? message
                    }
                } catch {
                    failedCount += 1
                }
            }
            if !successfulKeys.isEmpty {
                removeRows(successfulKeys, from: state, wakeID: wakeID)
                refreshAgenda()
            }
            if failedCount > 0 {
                if let refusalMessage {
                    state.feedback =
                        successfulKeys.isEmpty
                        ? refusalMessage
                        : "Snoozed \(successfulKeys.count); \(refusalMessage)"
                    state.headlineOverride = nil
                } else {
                    state.feedback =
                        successfulKeys.isEmpty
                        ? "Couldn't snooze these tasks. They are still ready."
                        : "Snoozed \(successfulKeys.count); \(failedCount) still ready."
                    state.headlineOverride = nil
                }
            } else if let label = labels.first, Set(labels).count == 1 {
                state.feedback = "Snoozed until \(label)"
                state.headlineOverride = "Snoozed until \(label)"
            } else {
                state.feedback = "Snoozed \(successfulKeys.count) tasks"
                state.headlineOverride = "Snoozed \(successfulKeys.count) tasks"
            }
        } catch {
            state.feedback = "Couldn't verify these tasks. They are still ready."
        }
    }

    private func removeRows(
        _ keys: [String], from state: SnoozeWakeHUDState, wakeID: String
    ) {
        let removed = Set(keys)
        state.batch = SnoozeWakeNoticeBatch(
            wakeID: state.batch.wakeID,
            wokenAt: state.batch.wokenAt,
            date: state.batch.date,
            rows: state.batch.rows.filter { row in
                guard let key = row.identityKey else { return false }
                return !removed.contains(key)
            },
            vaultRoot: state.batch.vaultRoot,
            receiptTasks: state.batch.receiptTasks
        )
        state.presentation = SnoozeWakeNoticePresentation(
            batch: state.batch,
            listBudget: state.presentation.listBudget,
            announcement: state.presentation.announcement
        )
        onTasksRemoved(wakeID, keys)
    }

    func setHovered(_ isHovering: Bool) {
        guard hovered != isHovering else { return }
        hovered = isHovering
        if isHovering {
            if let visibleUntil {
                state?.secondsRemaining = max(0, visibleUntil.timeIntervalSinceNow)
            }
            cancelCountdown()
        } else {
            startCountdown(generation: generation)
        }
    }

    private func startCountdown(generation expected: UInt64) {
        guard !hovered else { return }
        let remaining = max(0.1, state?.secondsRemaining ?? 0)
        visibleUntil = Date().addingTimeInterval(remaining)
        dismissalTask?.cancel()
        dismissalTask = Task { [weak self] in
            let deadline = Date().addingTimeInterval(remaining)
            while !Task.isCancelled {
                let left = deadline.timeIntervalSinceNow
                guard left > 0 else { break }
                await MainActor.run {
                    guard let self, self.generation == expected else { return }
                    self.state?.secondsRemaining = left
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.generation == expected else { return }
                self.endNudgeForTimeout()
            }
        }
    }

    private func cancelCountdown() {
        dismissalTask?.cancel()
        dismissalTask = nil
        visibleUntil = nil
    }

    private func announce(_ message: String, on panel: NSPanel) {
        // VoiceOver tracks views, not the non-key panel itself: announce
        // against the hosted content when it exists so the request is
        // spoken for a non-activating panel.
        lastAnnouncementText = message
        lastAnnouncementAt = Date()
        announcementSink?(message)
        let element: Any = hostingView ?? panel
        NSAccessibility.post(
            element: element,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }

    private func openResolvedURL(_ url: URL) -> Bool {
        if openSinkEnabled {
            lastOpenedURLs.append(url.absoluteString)
            if lastOpenedURLs.count > 16 {
                lastOpenedURLs.removeFirst(lastOpenedURLs.count - 16)
            }
            return true
        }
        return openURL(url)
    }

    func probeHover(_ isHovering: Bool) {
        setHovered(isHovering)
    }

    func probePress(_ target: String) throws -> [String: Any] {
        let identifier = try Self.pressIdentifier(target)
        if pressAXIdentifier(identifier) {
            return ["path": "ax", "identifier": identifier]
        }
        try invokePressHandler(target)
        return ["path": "handler", "identifier": identifier]
    }

    func probeSnapshot() -> [String: Any] {
        let created = panel
        let pointer = NSEvent.mouseLocation
        let pointerScreen = NSScreen.screens.first { $0.frame.contains(pointer) }
        let frame = created?.frame ?? .zero
        let occlusionVisible = created?.occlusionState.contains(.visible) == true
        let style = created?.styleMask ?? []
        let sharing: String = {
            switch created?.sharingType {
            case .none: return "none"
            case .readOnly: return "readOnly"
            case .readWrite: return "readWrite"
            default: return "unknown"
            }
        }()
        let rows = state?.batch.rows ?? []
        let rowTexts: [[String: Any]] = rows.enumerated().map { index, row in
            [
                "index": index,
                "title": row.title ?? "",
                "ax_id": ProbeIdentifier.row(index),
                "open_url": Self.validatedTaskURL(row: row, vaultRoot: vaultRoot())?
                    .absoluteString ?? "",
            ]
        }
        return [
            "visible": isVisible,
            "on_active_space": created?.isOnActiveSpace ?? false,
            "occlusion_visible": occlusionVisible,
            "frame": [
                "x": frame.origin.x,
                "y": frame.origin.y,
                "width": frame.width,
                "height": frame.height,
            ],
            "pointer_screen": [
                "x": pointerScreen?.frame.origin.x ?? 0,
                "y": pointerScreen?.frame.origin.y ?? 0,
                "width": pointerScreen?.frame.width ?? 0,
                "height": pointerScreen?.frame.height ?? 0,
            ],
            "level": created?.level.rawValue ?? 0,
            "nonactivating": style.contains(.nonactivatingPanel),
            "can_become_key": created?.canBecomeKey ?? false,
            "is_key": created?.isKeyWindow ?? false,
            "sharing_type": sharing,
            "headline": state?.headline ?? "",
            "rows": rowTexts,
            "countdown_remaining": secondsRemaining,
            "hovered": hovered,
            "reduce_motion": reduceMotion(),
            "opaque_fallback": opaqueFallbackActive,
            "wake_id": currentWakeID ?? "",
            "feedback": state?.feedback ?? "",
            "is_snoozing": state?.isSnoozing ?? false,
            "open_urls": lastOpenedURLs,
            "ax": axSnapshot(),
        ]
    }

    func renderPNGData() -> Data? {
        guard let state else { return nil }
        let width = max(280, panel?.frame.width ?? Self.maximumWidth)
        let view = SnoozeWakeHUDView(
            state: state,
            reduceMotion: reduceMotion(),
            maximumWidth: width,
            onOpen: { _ in },
            onSnooze: {},
            onDismiss: {},
            onHover: { _ in }
        )
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage,
            let tiff = image.tiffRepresentation,
            let rep = NSBitmapImageRep(data: tiff),
            let png = rep.representation(using: .png, properties: [:])
        else {
            return nil
        }
        return png
    }

    static func pressIdentifier(_ target: String) throws -> String {
        switch target {
        case "open":
            return ProbeIdentifier.open
        case "snooze15":
            return ProbeIdentifier.snooze15
        case "dismiss":
            return ProbeIdentifier.dismiss
        case "body":
            return ProbeIdentifier.body
        case let raw where raw.hasPrefix("row:"):
            guard let index = Int(raw.dropFirst(4)), index >= 0 else {
                throw ProbeCommandError("press target \(target) is not a row index")
            }
            return ProbeIdentifier.row(index)
        default:
            throw ProbeCommandError("unknown press target \(target)")
        }
    }

    private func invokePressHandler(_ target: String) throws {
        guard let wakeID = currentWakeID else {
            throw ProbeCommandError("HUD is not presenting")
        }
        switch target {
        case "open", "body":
            guard let first = state?.batch.rows.first else {
                throw ProbeCommandError("HUD has no rows to open")
            }
            open(row: first, wakeID: wakeID)
        case "snooze15":
            snoozeRemaining(wakeID: wakeID)
        case "dismiss":
            dismiss(wakeID: wakeID)
        case let raw where raw.hasPrefix("row:"):
            guard let index = Int(raw.dropFirst(4)), index >= 0 else {
                throw ProbeCommandError("press target \(target) is not a row index")
            }
            let rows = Array((state?.batch.rows ?? []).prefix(3))
            guard index < rows.count else {
                throw ProbeCommandError("HUD has no row \(index)")
            }
            open(row: rows[index], wakeID: wakeID)
        default:
            throw ProbeCommandError("unknown press target \(target)")
        }
    }

    private func pressAXIdentifier(_ identifier: String) -> Bool {
        guard let root = probeAXRoot() else { return false }
        guard let element = findAX(identifier: identifier, root: root) else {
            return false
        }
        return element.performPress()
    }

    private func findAX(identifier: String, root: Any) -> ProbeAXNode? {
        guard let node = ProbeAXNode(root) else { return nil }
        if node.identifier == identifier {
            return node
        }
        for child in node.children {
            if let found = findAX(identifier: identifier, root: child) {
                return found
            }
        }
        return nil
    }

    private func axSnapshot() -> [[String: Any]] {
        guard let root = probeAXRoot() else { return [] }
        var nodes: [[String: Any]] = []
        collectAX(root: root, depth: 0, into: &nodes)
        return nodes
    }

    private func collectAX(root: Any, depth: Int, into nodes: inout [[String: Any]]) {
        guard depth < 8, let node = ProbeAXNode(root) else { return }
        if !node.identifier.isEmpty || !node.label.isEmpty {
            nodes.append(
                [
                    "id": node.identifier,
                    "label": node.label,
                    "role": node.role,
                    "title": node.title,
                ]
            )
        }
        for child in node.children {
            collectAX(root: child, depth: depth + 1, into: &nodes)
        }
    }

    private func probeAXRoot() -> Any? {
        if let hostingView { return hostingView }
        if let panel { return panel }
        return nil
    }
}

/// AppKit AX getters live on NSView, NSWindow, and NSAccessibilityElement.
private struct ProbeAXNode {
    let identifier: String
    let label: String
    let role: String
    let title: String
    let children: [Any]
    let performPress: () -> Bool

    init?(_ root: Any) {
        if let view = root as? NSView {
            identifier = view.accessibilityIdentifier()
            label = view.accessibilityLabel() ?? ""
            role = view.accessibilityRole().map { "\($0)" } ?? ""
            title = view.accessibilityTitle() ?? ""
            children = view.accessibilityChildren() ?? []
            performPress = { view.accessibilityPerformPress() }
            return
        }
        if let window = root as? NSWindow {
            identifier = window.accessibilityIdentifier()
            label = window.accessibilityLabel() ?? ""
            role = window.accessibilityRole().map { "\($0)" } ?? ""
            title = window.accessibilityTitle() ?? ""
            children = window.accessibilityChildren() ?? []
            performPress = { window.accessibilityPerformPress() }
            return
        }
        if let element = root as? NSAccessibilityElement {
            identifier = element.accessibilityIdentifier() ?? ""
            label = element.accessibilityLabel() ?? ""
            role = element.accessibilityRole().map { "\($0)" } ?? ""
            title = element.accessibilityTitle() ?? ""
            children = element.accessibilityChildren() ?? []
            performPress = { element.accessibilityPerformPress() }
            return
        }
        return nil
    }
}

struct ProbeCommandError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

@MainActor
struct SnoozeWakeHUDView: View {
    @ObservedObject var state: SnoozeWakeHUDState
    let reduceMotion: Bool
    var maximumWidth: CGFloat = SnoozeWakeHUDController.maximumWidth
    let onOpen: (SnoozeWakeListRow) -> Void
    let onSnooze: () -> Void
    let onDismiss: () -> Void
    let onHover: (Bool) -> Void
    @State private var animationTick = false

    private var rows: [SnoozeWakeListRow] { state.batch.rows }
    private var overCap: Bool { state.presentation.isOverCap }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "alarm")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(overCap ? Color.orange : Color.accentColor)
                    .accessibilityHidden(true)
                    .modifier(AlarmMotion(enabled: !reduceMotion, value: animationTick))
                VStack(alignment: .leading, spacing: 4) {
                    Text(state.headline)
                        .font(.system(size: 14, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(2)
                        .accessibilityAddTraits(.isHeader)
                    Button {
                        if let first = rows.first { onOpen(first) }
                    } label: {
                        subtitleText
                            .font(.system(size: 11.5))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.plain)
                    .disabled(rows.isEmpty)
                    .accessibilityLabel(subtitleAccessibilityLabel)
                    .accessibilityIdentifier(SnoozeWakeHUDController.ProbeIdentifier.body)
                    ForEach(Array(rows.prefix(3).enumerated()), id: \.offset) { entry in
                        let row = entry.element
                        Button {
                            onOpen(row)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 9, weight: .semibold))
                                Text(row.title ?? "Snoozed task")
                                    .font(.system(size: 12))
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(2)
                                    .truncationMode(.tail)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open \(row.title ?? "snoozed task")")
                        .accessibilityIdentifier(
                            SnoozeWakeHUDController.ProbeIdentifier.row(entry.offset)
                        )
                    }
                    if state.presentation.remainingCount > 0 {
                        Text("+ \(state.presentation.remainingCount) more")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(overCap ? Color.orange : Color.secondary)
                    }
                }
                Spacer(minLength: 0)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss wake notice")
                .accessibilityIdentifier(SnoozeWakeHUDController.ProbeIdentifier.dismiss)
            }

            HStack(spacing: 10) {
                Button {
                    if let first = rows.first { onOpen(first) }
                } label: {
                    Label("Open", systemImage: "arrow.up.right")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .disabled(rows.isEmpty)
                .accessibilityIdentifier(SnoozeWakeHUDController.ProbeIdentifier.open)
                Button(action: onSnooze) {
                    Label("+15m", systemImage: "clock.arrow.circlepath")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .disabled(state.isSnoozing || rows.isEmpty)
                .accessibilityHint("Snooze every remaining task in this notice")
                .accessibilityIdentifier(SnoozeWakeHUDController.ProbeIdentifier.snooze15)
                if state.isSnoozing {
                    ProgressView().controlSize(.small)
                }
                if let feedback = state.feedback {
                    Text(feedback)
                        .font(.system(size: 11))
                        .foregroundStyle(state.batch.rows.isEmpty ? Color.green : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(2)
                } else {
                    Spacer(minLength: 0)
                    Text("Dismisses in \(Int(ceil(state.secondsRemaining)))s")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .accessibilityLabel(
                            "Dismisses in \(Int(ceil(state.secondsRemaining))) seconds")
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: maximumWidth, alignment: .leading)
        .accessibilityElement(children: .contain)
        .onAppear {
            if !reduceMotion {
                animationTick.toggle()
            }
        }
        .onChange(of: state.batch.wakeID) { _ in
            if !reduceMotion {
                animationTick.toggle()
            }
        }
        .onHover(perform: onHover)
    }

    /// The shared second line: bob's wall-clock time and live-link budget.
    /// The budget portion renders amber when over cap; color supplements
    /// the text rather than carrying the signal alone.
    private var subtitleText: Text {
        let time = state.presentation.wokeTimeText
        let budget = state.presentation.budgetText
        let budgetView = Text(budget)
            .foregroundStyle(overCap ? Color.orange : Color.secondary)
        if rows.count == 1,
            let row = rows.first,
            let receipt = state.batch.receiptTasks.first(where: {
                $0.identityKey == row.identityKey
            }),
            let destination = receipt.destination, !destination.isEmpty
        {
            return Text("woke \(time) · in \(destination) · ")
                .foregroundStyle(.secondary) + budgetView
        }
        return Text("woke \(time) · ").foregroundStyle(.secondary) + budgetView
    }

    private var subtitleAccessibilityLabel: String {
        state.presentation.subtitleText
    }
}

private struct AlarmMotion: ViewModifier {
    let enabled: Bool
    let value: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.symbolEffect(.bounce, options: .nonRepeating, value: value)
        } else {
            content
        }
    }
}
