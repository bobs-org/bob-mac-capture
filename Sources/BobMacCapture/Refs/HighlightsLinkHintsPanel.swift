import AppKit
import RefsCore
import SwiftUI

/// Semantic keycap palettes for the three link-hint families.
enum HighlightsLinkHintsKeycapPalette: Equatable, Sendable {
    case external
    case goTo
    case backgroundTab

    static func palette(
        for target: HighlightsLinkTarget,
        mode: HighlightsLinkHintMode
    ) -> HighlightsLinkHintsKeycapPalette {
        if mode == .backgroundTab {
            return .backgroundTab
        }
        if case .internalGoTo = target {
            return .goTo
        }
        return .external
    }

    var fill: Color {
        switch self {
        case .external: Color(red: 0x1C / 255, green: 0x19 / 255, blue: 0x17 / 255)
        case .goTo: Color(red: 0x0C / 255, green: 0x2E / 255, blue: 0x2A / 255)
        case .backgroundTab: Color(red: 0x0F / 255, green: 0x26 / 255, blue: 0x50 / 255)
        }
    }

    var rim: Color {
        switch self {
        case .external: Color(red: 0xE5 / 255, green: 0xA9 / 255, blue: 0x3C / 255)
        case .goTo: Color(red: 0x38 / 255, green: 0xB2 / 255, blue: 0xAC / 255)
        case .backgroundTab: Color(red: 0x60 / 255, green: 0xA5 / 255, blue: 0xFA / 255)
        }
    }

    var spentPrefix: Color {
        switch self {
        case .external: Color(red: 0xE5 / 255, green: 0xA9 / 255, blue: 0x3C / 255)
        case .goTo: Color(red: 0x5E / 255, green: 0xEA / 255, blue: 0xD4 / 255)
        case .backgroundTab: Color(red: 0x93 / 255, green: 0xC5 / 255, blue: 0xFD / 255)
        }
    }

    var text: Color {
        switch self {
        case .external: Color(red: 0xFF / 255, green: 0xFD / 255, blue: 0xF8 / 255)
        case .goTo: Color(red: 0xF0 / 255, green: 0xFD / 255, blue: 0xFA / 255)
        case .backgroundTab: Color(red: 0xF0 / 255, green: 0xF7 / 255, blue: 0xFF / 255)
        }
    }

    var wash: Color {
        switch self {
        case .external: Color(red: 229 / 255, green: 169 / 255, blue: 60 / 255).opacity(0.14)
        case .goTo: Color(red: 45 / 255, green: 212 / 255, blue: 191 / 255).opacity(0.12)
        case .backgroundTab: Color(red: 59 / 255, green: 130 / 255, blue: 246 / 255).opacity(0.14)
        }
    }
}

/// Pure overlay key routing so tests never need a live `NSEvent`.
enum HighlightsLinkHintsEventRouter {
    enum KeyCode {
        static let `return`: UInt16 = 36
        static let keypadEnter: UInt16 = 76
        static let escape: UInt16 = 53
        static let tab: UInt16 = 48
        static let delete: UInt16 = 51
        static let leftBracket: UInt16 = 33
        static let q: UInt16 = 12
    }

    enum Outcome: Equatable {
        case action(HighlightsLinkHintsSessionAction)
        case dismissAndConsume
        case ignore
    }

    static func outcome(
        keyCode: UInt16,
        charactersIgnoringModifiers: String?,
        command: Bool,
        option: Bool,
        control: Bool
    ) -> Outcome {
        if control, !command, !option, keyCode == KeyCode.leftBracket {
            return .action(.controlBracket)
        }
        if command || control || option {
            return .dismissAndConsume
        }
        switch keyCode {
        case KeyCode.escape:
            return .action(.escape)
        case KeyCode.return, KeyCode.keypadEnter:
            return .action(.returnKey)
        case KeyCode.tab:
            return .action(.tab)
        case KeyCode.delete:
            return .action(.backspace)
        default:
            break
        }
        let text = charactersIgnoringModifiers ?? ""
        if keyCode == KeyCode.q || text.lowercased() == "q" {
            return .action(.q)
        }
        if let letter = text.first, letter.isLetter {
            return .action(.hintCharacter(letter))
        }
        return .ignore
    }

    static func outcome(for event: NSEvent) -> Outcome {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting(.capsLock)
        return outcome(
            keyCode: event.keyCode,
            charactersIgnoringModifiers: event.charactersIgnoringModifiers,
            command: flags.contains(.command),
            option: flags.contains(.option),
            control: flags.contains(.control)
        )
    }
}

enum HighlightsLinkHintsOverlayGeometry {
    static let capsuleBottomInset: CGFloat = 14
    static let capsuleHeightEstimate: CGFloat = 36
    static let matchFlashDuration: TimeInterval = 0.110
    static let noMatchFlashDuration: TimeInterval = 0.9
    static let highlighterInk = Color(red: 1, green: 0xF5 / 255, blue: 0x5A / 255)

    /// Converts a Quartz (top-left) rect into SwiftUI overlay-local coordinates.
    static func localRect(_ quartz: CGRect, viewport: CGRect) -> CGRect {
        let rect = quartz.standardized
        let view = viewport.standardized
        return CGRect(
            x: rect.minX - view.minX,
            y: rect.minY - view.minY,
            width: rect.width,
            height: rect.height
        )
    }

    static func localPoint(_ quartz: CGPoint, viewport: CGRect) -> CGPoint {
        let view = viewport.standardized
        return CGPoint(x: quartz.x - view.minX, y: quartz.y - view.minY)
    }

    static func capsuleSitsAtTop(hints: [HighlightsLinkHint], viewport: CGRect) -> Bool {
        guard hints.count == 1, let hint = hints.first else { return false }
        let reserve = capsuleBottomInset + capsuleHeightEstimate
        return hint.highlightRects.contains { rect in
            rect.maxY > viewport.maxY - reserve
        }
    }
}

/// Accessibility-exposed first responder that steals AX focus from Highlights
/// so Hammerspoon's `g`/`G` map yields while hints are visible.
final class HighlightsHintKeyView: NSView {
    override var acceptsFirstResponder: Bool { true }

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .group }

    override func accessibilityLabel() -> String? { "Highlights link hints" }

    override func keyDown(with event: NSEvent) {
        // Swallow beeps; the panel's local monitor owns key routing.
    }
}

final class HighlightsLinkHintsPanel: NSPanel {
    var onResignKey: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    static func makePanel() -> HighlightsLinkHintsPanel {
        let panel = HighlightsLinkHintsPanel(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [
            .fullScreenAuxiliary,
            .transient,
            .ignoresCycle,
        ]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.ignoresMouseEvents = true
        return panel
    }
}

/// Overlay content: target washes, leader ticks, dark keycaps, and the
/// mode capsule. `previewMode` is for `RenderFixtureWriter` and skips
/// live `NSGlassEffectView`.
struct HighlightsLinkHintsOverlayView: View {
    let session: HighlightsLinkHintsSession
    var matchedHintID: String? = nil
    var showingNoMatch = false
    var previewMode = false
    var reduceTransparency = false
    var highlighterBackdrop = false

    var body: some View {
        GeometryReader { _ in
            ZStack(alignment: .topLeading) {
                if highlighterBackdrop {
                    HighlightsLinkHintsOverlayGeometry.highlighterInk
                }
                ForEach(session.matchingHints, id: \.id) { hint in
                    hintLayer(hint)
                }
                capsule
            }
        }
        .frame(
            width: session.viewport.width,
            height: session.viewport.height
        )
    }

    private func hintLayer(_ hint: HighlightsLinkHint) -> some View {
        let palette = HighlightsLinkHintsKeycapPalette.palette(
            for: hint.target,
            mode: session.mode
        )
        let matched = matchedHintID == hint.id
        return ZStack(alignment: .topLeading) {
            ForEach(Array(hint.highlightRects.enumerated()), id: \.offset) { _, rect in
                let local = HighlightsLinkHintsOverlayGeometry.localRect(
                    rect,
                    viewport: session.viewport
                )
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(palette.wash)
                    .frame(width: local.width, height: local.height)
                    .offset(x: local.minX, y: local.minY)
            }
            if hint.needsLeaderTick {
                leaderTick(for: hint, palette: palette)
            }
            keycap(hint, palette: palette, matched: matched)
        }
    }

    private func keycap(
        _ hint: HighlightsLinkHint,
        palette: HighlightsLinkHintsKeycapPalette,
        matched: Bool
    ) -> some View {
        let local = HighlightsLinkHintsOverlayGeometry.localRect(
            hint.badgeFrame,
            viewport: session.viewport
        )
        return HighlightsLinkHintsKeycapView(
            code: hint.code,
            prefixLength: session.prefix.count,
            palette: palette,
            matched: matched
        )
        .frame(width: local.width, height: local.height)
        .offset(x: local.minX, y: local.minY)
    }

    private func leaderTick(
        for hint: HighlightsLinkHint,
        palette: HighlightsLinkHintsKeycapPalette
    ) -> some View {
        let badge = HighlightsLinkHintsOverlayGeometry.localRect(
            hint.badgeFrame,
            viewport: session.viewport
        )
        let anchor = HighlightsLinkHintsOverlayGeometry.localPoint(
            hint.anchorPoint,
            viewport: session.viewport
        )
        return Path { path in
            path.move(to: CGPoint(x: badge.midX, y: badge.midY))
            path.addLine(to: anchor)
        }
        .stroke(palette.rim, lineWidth: 1)
    }

    private var capsule: some View {
        let atTop = HighlightsLinkHintsOverlayGeometry.capsuleSitsAtTop(
            hints: session.matchingHints,
            viewport: session.viewport
        )
        return HighlightsLinkHintsModeCapsuleView(
            text: capsuleText,
            iconName: capsuleIcon,
            preview: session.destinationPreview,
            previewMode: previewMode,
            reduceTransparency: reduceTransparency
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: atTop ? .top : .bottom)
        .padding(.vertical, HighlightsLinkHintsOverlayGeometry.capsuleBottomInset)
    }

    private var capsuleText: String {
        if showingNoMatch {
            return "No match · ⌫ reset"
        }
        return session.modeCapsuleCopy
    }

    private var capsuleIcon: String {
        if session.matchingHints.isEmpty || session.overflowCount > 0 || showingNoMatch {
            return "info.circle"
        }
        return session.mode == .backgroundTab
            ? "rectangle.on.rectangle"
            : "arrow.up.right"
    }
}

struct HighlightsLinkHintsKeycapView: View {
    let code: String
    let prefixLength: Int
    let palette: HighlightsLinkHintsKeycapPalette
    var matched = false

    var body: some View {
        let spent = min(max(prefixLength, 0), code.count)
        let spentText = String(code.prefix(spent))
        let restText = String(code.dropFirst(spent))
        HStack(spacing: 0) {
            if !spentText.isEmpty {
                Text(spentText)
                    .foregroundStyle(palette.spentPrefix)
            }
            if !restText.isEmpty {
                Text(restText)
                    .foregroundStyle(palette.text)
            }
        }
        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
        .textCase(.uppercase)
        .tracking(0.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.fill.opacity(matched ? 0.72 : 1))
        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .strokeBorder(palette.rim, lineWidth: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.34), radius: 2, x: 0, y: 1.5)
        .scaleEffect(matched ? 1.06 : 1)
    }
}

struct HighlightsLinkHintsModeCapsuleView: View {
    let text: String
    var iconName: String = "arrow.up.right"
    var preview: String? = nil
    var previewMode = false
    var reduceTransparency = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: iconName)
                .font(.system(size: 12, weight: .semibold))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(text)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                if let preview, !preview.isEmpty {
                    Text(preview)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background {
            capsuleBackground
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            [text, preview].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        )
    }

    @ViewBuilder private var capsuleBackground: some View {
        let shape = Capsule(style: .continuous)
        if previewMode {
            shape.fill(
                reduceTransparency
                    ? Color(nsColor: .windowBackgroundColor)
                    : Color.primary.opacity(0.12)
            )
        } else if reduceTransparency {
            shape.fill(Color(nsColor: .windowBackgroundColor))
        } else {
            HighlightsLinkHintsGlassCapsuleBackground()
        }
    }
}

struct HighlightsLinkHintsGlassCapsuleBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSGlassEffectView {
        let glass = NSGlassEffectView()
        glass.cornerRadius = 16
        return glass
    }

    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {}
}

/// Owns the non-activating overlay panel, first-responder key view, and
/// session monitors. Never calls `NSApp.activate()`.
@MainActor
final class HighlightsLinkHintsPanelController {
    private var panel: HighlightsLinkHintsPanel?
    private var keyView: HighlightsHintKeyView?
    private var hostingView: NSHostingView<HighlightsLinkHintsOverlayView>?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var deactivateObserver: NSObjectProtocol?
    private var noMatchTask: Task<Void, Never>?
    private var matchTask: Task<Void, Never>?
    private var session: HighlightsLinkHintsSession?
    private var snapshot: HighlightsLinkHintsSnapshot?
    private var matchedHintID: String?
    private var showingNoMatch = false
    private let reduceMotion: () -> Bool
    private let reduceTransparency: () -> Bool
    private let primaryScreenHeight: () -> CGFloat

    var onDispatch:
        ((HighlightsLinkHint, HighlightsLinkHintsSnapshot, HighlightsLinkHintMode) -> Void)?
    var onDismiss: (() -> Void)?

    var isVisible: Bool { panel?.isVisible == true }

    var currentSession: HighlightsLinkHintsSession? { session }

    init(
        reduceMotion: @escaping () -> Bool = {
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        },
        reduceTransparency: @escaping () -> Bool = {
            NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        },
        primaryScreenHeight: @escaping () -> CGFloat = {
            NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
                ?? NSScreen.main?.frame.height
                ?? 0
        }
    ) {
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        self.primaryScreenHeight = primaryScreenHeight
    }

    func show(session: HighlightsLinkHintsSession, snapshot: HighlightsLinkHintsSnapshot) {
        cancelTransientTasks()
        self.session = session
        self.snapshot = snapshot
        matchedHintID = nil
        showingNoMatch = false
        let panel = makePanelIfNeeded()
        let frame = HighlightsLinkHintsGeometry.appKitFrame(
            fromQuartz: snapshot.scrollAreaFrame,
            primaryScreenHeight: primaryScreenHeight()
        )
        panel.setFrame(frame, display: true)
        installContent(in: panel)
        panel.makeKeyAndOrderFront(nil)
        if let keyView {
            _ = panel.makeFirstResponder(keyView)
        }
        installMonitorsIfNeeded()
        panel.onResignKey = { [weak self] in
            self?.dismiss()
        }
    }

    func dismiss() {
        cancelTransientTasks()
        removeMonitors()
        session = nil
        snapshot = nil
        matchedHintID = nil
        showingNoMatch = false
        panel?.onResignKey = nil
        panel?.orderOut(nil)
        onDismiss?()
    }

    /// Production monitor path. Tests that need to drive routing without a
    /// key window call `processKeyEvent`.
    func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard panel?.isKeyWindow == true else { return event }
        return processKeyEvent(event)
    }

    @discardableResult
    func processKeyEvent(_ event: NSEvent) -> NSEvent? {
        switch HighlightsLinkHintsEventRouter.outcome(for: event) {
        case .ignore:
            return event
        case .dismissAndConsume:
            dismiss()
            return nil
        case .action(let action):
            apply(action)
            return nil
        }
    }

    @discardableResult
    func apply(_ action: HighlightsLinkHintsSessionAction) -> HighlightsLinkHintsSessionResult? {
        guard var session else { return nil }
        let result = session.handle(action)
        switch result {
        case .dismiss:
            dismiss()
        case .dispatch(let hint):
            commit(hint, session: session)
        case .noMatch:
            self.session = session
            flashNoMatch()
            refreshOverlay()
        case .prefixMatched, .modeChanged, .unchanged:
            showingNoMatch = false
            noMatchTask?.cancel()
            self.session = session
            refreshOverlay()
        }
        return result
    }

    private func commit(
        _ hint: HighlightsLinkHint,
        session: HighlightsLinkHintsSession
    ) {
        self.session = session
        matchedHintID = hint.id
        refreshOverlay()
        let snapshot = self.snapshot
        let delay = reduceMotion() ? 0 : HighlightsLinkHintsOverlayGeometry.matchFlashDuration
        matchTask?.cancel()
        matchTask = Task { [weak self] in
            if delay > 0 {
                let nanos = UInt64(delay * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
            }
            guard !Task.isCancelled, let self else { return }
            self.dismiss()
            if let snapshot {
                self.onDispatch?(hint, snapshot, session.mode)
            }
        }
    }

    private func flashNoMatch() {
        showingNoMatch = true
        noMatchTask?.cancel()
        noMatchTask = Task { [weak self] in
            let nanos = UInt64(
                HighlightsLinkHintsOverlayGeometry.noMatchFlashDuration * 1_000_000_000
            )
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, let self else { return }
            self.showingNoMatch = false
            if var session = self.session {
                session.clearFeedback()
                self.session = session
            }
            self.refreshOverlay()
        }
    }

    private func refreshOverlay() {
        guard let session, let hostingView else { return }
        hostingView.rootView = overlayView(session: session)
    }

    private func overlayView(session: HighlightsLinkHintsSession)
        -> HighlightsLinkHintsOverlayView
    {
        HighlightsLinkHintsOverlayView(
            session: session,
            matchedHintID: matchedHintID,
            showingNoMatch: showingNoMatch,
            previewMode: false,
            reduceTransparency: reduceTransparency()
        )
    }

    private func makePanelIfNeeded() -> HighlightsLinkHintsPanel {
        if let panel { return panel }
        let created = HighlightsLinkHintsPanel.makePanel()
        let keyView = HighlightsHintKeyView(frame: .zero)
        keyView.autoresizingMask = [.width, .height]
        created.contentView = keyView
        self.keyView = keyView
        panel = created
        return created
    }

    private func installContent(in panel: HighlightsLinkHintsPanel) {
        guard let session, let keyView else { return }
        let overlay = overlayView(session: session)
        if let hostingView {
            hostingView.rootView = overlay
        } else {
            let hosting = NSHostingView(rootView: overlay)
            hosting.autoresizingMask = [.width, .height]
            hostingView = hosting
            keyView.addSubview(hosting)
        }
        hostingView?.frame = keyView.bounds
    }

    private func installMonitorsIfNeeded() {
        if localMonitor == nil {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
                [weak self] event in
                self?.handleKeyDown(event) ?? event
            }
        }
        if globalMonitor == nil {
            globalMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
            ) { [weak self] _ in
                Task { @MainActor in self?.dismiss() }
            }
        }
        if deactivateObserver == nil {
            deactivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didDeactivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.dismiss() }
            }
        }
    }

    private func removeMonitors() {
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
        }
        localMonitor = nil
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
        }
        globalMonitor = nil
        if let deactivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(deactivateObserver)
        }
        deactivateObserver = nil
    }

    private func cancelTransientTasks() {
        noMatchTask?.cancel()
        noMatchTask = nil
        matchTask?.cancel()
        matchTask = nil
    }
}
