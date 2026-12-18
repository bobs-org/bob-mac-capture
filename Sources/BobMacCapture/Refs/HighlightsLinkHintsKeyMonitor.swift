import AppKit
import ApplicationServices
import Foundation
import RefsCore

/// Key event payload evaluated by `HighlightsLinkHintsKeyMonitor`.
/// Caps Lock is intentionally omitted so Shift+F / bare f ignore Caps Lock state.
struct HighlightsLinkHintsKeyEvent: Equatable, Sendable {
    let charactersIgnoringModifiers: String?
    let command: Bool
    let shift: Bool
    let option: Bool
    let control: Bool
    let function: Bool
    let isARepeat: Bool
}

/// Pure key-matching logic for bare `f` and `Shift+F`.
enum HighlightsLinkHintsKeyMatcher {
    /// Returns `.foreground` for bare `f`, `.backgroundTab` for `Shift+F`, or
    /// `nil` for repeats, modified chords, and all other keys.
    static func mode(for event: HighlightsLinkHintsKeyEvent) -> HighlightsLinkHintMode? {
        guard !event.isARepeat,
            !event.command,
            !event.option,
            !event.control,
            !event.function,
            let characters = event.charactersIgnoringModifiers,
            characters.lowercased() == "f"
        else {
            return nil
        }
        return event.shift ? .backgroundTab : .foreground
    }
}

@MainActor
protocol HighlightsLinkHintsTapToken: AnyObject {}

@MainActor
protocol HighlightsLinkHintsTapInstalling: AnyObject {
    func install(
        handler: @escaping @MainActor (HighlightsLinkHintsKeyEvent) -> Bool
    ) -> HighlightsLinkHintsTapToken?
    func remove(_ token: HighlightsLinkHintsTapToken)
}

private final class CGEventTapContext: @unchecked Sendable {
    var machPort: CFMachPort?
    var runLoopSource: CFRunLoopSource?
    var isActive = true
    let handler: @MainActor (HighlightsLinkHintsKeyEvent) -> Bool

    init(handler: @escaping @MainActor (HighlightsLinkHintsKeyEvent) -> Bool) {
        self.handler = handler
    }
}

@MainActor
private final class CGEventTapLinkHintsToken: HighlightsLinkHintsTapToken {
    let context: CGEventTapContext

    init(context: CGEventTapContext) {
        self.context = context
    }
}

/// Installs an active `.tailAppendEventTap` on the session event stream for
/// `.keyDown` events while Highlights is frontmost. Hammerspoon's head-inserted
/// taps run first, and non-`f` / modified / repeating keys return in `< 1 µs`
/// with zero AX work.
@MainActor
final class CGEventTapLinkHintsInstaller: HighlightsLinkHintsTapInstalling {
    nonisolated init() {}

    func install(
        handler: @escaping @MainActor (HighlightsLinkHintsKeyEvent) -> Bool
    ) -> HighlightsLinkHintsTapToken? {
        let context = CGEventTapContext(handler: handler)
        let userInfo = Unmanaged.passUnretained(context).toOpaque()
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard
            let port = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .tailAppendEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: Self.eventTapCallback,
                userInfo: userInfo
            )
        else {
            return nil
        }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            CFMachPortInvalidate(port)
            return nil
        }
        context.machPort = port
        context.runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return CGEventTapLinkHintsToken(context: context)
    }

    func remove(_ token: HighlightsLinkHintsTapToken) {
        guard let token = token as? CGEventTapLinkHintsToken else {
            return
        }
        let context = token.context
        context.isActive = false
        if let port = context.machPort {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
            context.machPort = nil
        }
        if let source = context.runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            context.runLoopSource = nil
        }
    }

    private static let eventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }
        let context = Unmanaged<CGEventTapContext>.fromOpaque(userInfo).takeUnretainedValue()
        guard context.isActive else {
            return Unmanaged.passUnretained(event)
        }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = context.machPort {
                CGEvent.tapEnable(tap: port, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }

        // Fast pass-through (< 1 µs) before character lookup or any AX calls.
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            return Unmanaged.passUnretained(event)
        }
        let flags = event.flags
        if flags.contains(.maskCommand)
            || flags.contains(.maskControl)
            || flags.contains(.maskAlternate)
            || flags.contains(.maskSecondaryFn)
        {
            return Unmanaged.passUnretained(event)
        }

        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(
            maxStringLength: 4,
            actualStringLength: &length,
            unicodeString: &chars
        )
        guard length == 1, chars[0] == 0x0066 || chars[0] == 0x0046 else {
            return Unmanaged.passUnretained(event)
        }
        guard Thread.isMainThread else {
            return Unmanaged.passUnretained(event)
        }

        let keyEvent = HighlightsLinkHintsKeyEvent(
            charactersIgnoringModifiers: chars[0] == 0x0046 ? "F" : "f",
            command: false,
            shift: flags.contains(.maskShift),
            option: false,
            control: false,
            function: false,
            isARepeat: false
        )
        let shouldConsume = MainActor.assumeIsolated {
            context.handler(keyEvent)
        }
        return shouldConsume ? nil : Unmanaged.passUnretained(event)
    }
}

/// Manages the Highlights-frontmost `.tailAppendEventTap` lifecycle and routes
/// bare `f` / `Shift+F` only when `isPDFReadingFocused()` succeeds.
/// Never calls `AccessibilityTrust.requestPrompt()`.
@MainActor
final class HighlightsLinkHintsKeyMonitor {
    private let notificationCenter: NotificationCenter
    private let installer: HighlightsLinkHintsTapInstalling
    private let frontmostBundleID: () -> String?
    private let expectedBundleID: () -> String
    private let isTrusted: () -> Bool
    private let isEnabled: () -> Bool
    private let isAnyBobPanelVisible: () -> Bool
    private let isOverlayVisible: () -> Bool
    private let isPDFReadingFocused: () -> Bool
    private let onTrigger: (HighlightsLinkHintMode) -> Void

    private var enabled: Bool
    private var currentExpectedBundleID: String
    private var observerTokens: [NSObjectProtocol] = []
    private var tapToken: HighlightsLinkHintsTapToken?

    /// True while a CGEventTap is currently installed.
    var isTapInstalled: Bool {
        tapToken != nil
    }

    init(
        notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        installer: HighlightsLinkHintsTapInstalling? = nil,
        frontmostBundleID: @escaping () -> String? = {
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        },
        expectedBundleID: @escaping () -> String = { HighlightsLocator.bundleIdentifier },
        isTrusted: @escaping () -> Bool = { AccessibilityTrust.isTrusted() },
        isEnabled: @escaping () -> Bool,
        isAnyBobPanelVisible: @escaping () -> Bool,
        isOverlayVisible: @escaping () -> Bool,
        isPDFReadingFocused: @escaping () -> Bool,
        onTrigger: @escaping (HighlightsLinkHintMode) -> Void
    ) {
        self.notificationCenter = notificationCenter
        self.installer = installer ?? CGEventTapLinkHintsInstaller()
        self.frontmostBundleID = frontmostBundleID
        self.expectedBundleID = expectedBundleID
        self.isTrusted = isTrusted
        self.isEnabled = isEnabled
        self.isAnyBobPanelVisible = isAnyBobPanelVisible
        self.isOverlayVisible = isOverlayVisible
        self.isPDFReadingFocused = isPDFReadingFocused
        self.onTrigger = onTrigger
        enabled = isEnabled()
        currentExpectedBundleID = expectedBundleID()
    }

    /// Starts observing workspace activation changes and syncs tap installation.
    func start() {
        stopObserving()
        let names = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ]
        for name in names {
            observerTokens.append(
                notificationCenter.addObserver(
                    forName: name,
                    object: nil,
                    queue: nil
                ) { [weak self] _ in
                    Task { @MainActor in self?.sync() }
                }
            )
        }
        sync()
    }

    /// Stops workspace observers and removes any installed tap.
    func stop() {
        stopObserving()
        removeTap()
    }

    /// Re-evaluates all installation conditions from injected closures.
    func sync() {
        enabled = isEnabled()
        currentExpectedBundleID = expectedBundleID()
        applySync()
    }

    /// Applies an explicit setting value received from a `@Published` sink
    /// before the property's backing store updates.
    func sync(enabled: Bool) {
        self.enabled = enabled
        applySync()
    }

    /// Applies a Highlights override app path from a `@Published` sink before
    /// the property's backing store updates.
    func sync(appPath: String) {
        currentExpectedBundleID =
            AppDelegate.highlightsOverrideBundleID(path: appPath)
            ?? HighlightsLocator.bundleIdentifier
        applySync()
    }

    /// Applies an explicit expected Highlights bundle identifier.
    func sync(expectedBundleID: String) {
        currentExpectedBundleID = expectedBundleID
        applySync()
    }

    private func applySync() {
        if shouldBeInstalled {
            guard tapToken == nil else {
                return
            }
            tapToken = installer.install { [weak self] event in
                self?.handle(event) ?? false
            }
        } else {
            removeTap()
        }
    }

    private var shouldBeInstalled: Bool {
        enabled
            && frontmostBundleID() == currentExpectedBundleID
            && isTrusted()
            && !isAnyBobPanelVisible()
            && !isOverlayVisible()
    }

    private func handle(_ event: HighlightsLinkHintsKeyEvent) -> Bool {
        guard let mode = HighlightsLinkHintsKeyMatcher.mode(for: event),
            shouldBeInstalled,
            isPDFReadingFocused()
        else {
            return false
        }
        Task { @MainActor [weak self] in
            self?.onTrigger(mode)
        }
        return true
    }

    private func removeTap() {
        guard let tapToken else {
            return
        }
        installer.remove(tapToken)
        self.tapToken = nil
    }

    private func stopObserving() {
        for token in observerTokens {
            notificationCenter.removeObserver(token)
        }
        observerTokens.removeAll()
    }
}
