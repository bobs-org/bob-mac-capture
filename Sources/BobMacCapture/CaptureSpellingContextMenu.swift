import AppKit

/// Adds any missing spelling fixes and Learn Spelling at the top of a text view's
/// context menu for a marked word, without replacing SwiftUI's delegate or listing
/// any fix twice.
@MainActor
enum CaptureSpellingContextMenu {
    static let learnTitle = "Learn Spelling"
    static let nativeFixAction = Selector(("_changeSpellingFromMenu:"))
    static let nativeLearnAction = Selector(("_learnSpellingFromMenu:"))
    static let nativeIgnoreAction = Selector(("_ignoreSpellingFromMenu:"))

    @MainActor
    private final class Action: NSObject {
        private let body: () -> Void

        init(_ body: @escaping () -> Void) {
            self.body = body
        }

        @objc func invoke(_ sender: Any?) {
            body()
        }
    }

    /// True for a right-click or Control-click (ignoring Caps Lock and keypad flags).
    static func isContextMenuClick(_ event: NSEvent) -> Bool {
        switch event.type {
        case .rightMouseDown:
            return true
        case .leftMouseDown:
            return event.modifierFlags.intersection([.control, .option, .command, .shift])
                == .control
        default:
            return false
        }
    }

    /// The UTF-16 character offset under `point` (in `textView` bounds), or nil
    /// when the point is outside any glyph (such as past a line's end or below it).
    /// Prefers TextKit 2 when present so accessing `.layoutManager` never triggers
    /// TextKit 1 fallback on SwiftUI's editor.
    static func characterOffset(at point: NSPoint, in textView: NSTextView) -> Int? {
        guard textView.visibleRect.contains(point) else { return nil }
        let origin = textView.textContainerOrigin
        let containerPoint = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        if let layoutManager = textView.textLayoutManager {
            let visible = textView.visibleRect.offsetBy(dx: -origin.x, dy: -origin.y)
            layoutManager.ensureLayout(for: visible)
            guard let fragment = layoutManager.textLayoutFragment(for: containerPoint) else {
                return nil
            }
            let localPoint = NSPoint(
                x: containerPoint.x - fragment.layoutFragmentFrame.origin.x,
                y: containerPoint.y - fragment.layoutFragmentFrame.origin.y
            )
            let fragmentStart = layoutManager.offset(
                from: layoutManager.documentRange.location,
                to: fragment.rangeInElement.location
            )
            for line in fragment.textLineFragments {
                guard line.typographicBounds.contains(localPoint) else { continue }
                let index = line.characterIndex(for: localPoint)
                guard index != NSNotFound, NSLocationInRange(index, line.characterRange) else {
                    return nil
                }
                return fragmentStart + index
            }
            return nil
        }
        guard let layoutManager = textView.layoutManager,
            let container = textView.textContainer
        else {
            return nil
        }
        layoutManager.ensureLayout(for: container)
        let glyphIndex = layoutManager.glyphIndex(
            for: containerPoint, in: container, fractionOfDistanceThroughGlyph: nil)
        guard glyphIndex < layoutManager.numberOfGlyphs else { return nil }
        let glyphRect = layoutManager.boundingRect(
            forGlyphRange: NSRange(location: glyphIndex, length: 1), in: container)
        guard glyphRect.contains(containerPoint) else { return nil }
        return layoutManager.characterIndexForGlyph(at: glyphIndex)
    }

    /// Rewires any existing macOS spelling fixes and Learn Spelling in `menu` to run
    /// Capture's own fix and learn paths, then inserts any missing fixes and Learn
    /// Spelling at the top without duplicates.
    static func augment(
        _ menu: NSMenu,
        fixes: [String],
        onFix: @escaping (String) -> Void,
        onLearn: @escaping () -> Void
    ) {
        var seenFixes: Set<String> = []
        var lastExistingFixIndex: Int?
        var existingLearnItem: NSMenuItem?
        var ignoreIndex: Int?

        for (index, item) in menu.items.enumerated() {
            if isSpellingFixItem(item) {
                let title = item.title
                bind(item) { onFix(title) }
                seenFixes.insert(title)
                lastExistingFixIndex = index
            } else if existingLearnItem == nil, isLearnSpellingItem(item) {
                bind(item, body: onLearn)
                existingLearnItem = item
            } else if ignoreIndex == nil, item.action == nativeIgnoreAction {
                ignoreIndex = index
            }
        }

        var missingFixes: [String] = []
        for fix in fixes where !fix.isEmpty && seenFixes.insert(fix).inserted {
            missingFixes.append(fix)
        }
        let needsLearn = existingLearnItem == nil
        let hasNativeControls = existingLearnItem != nil || ignoreIndex != nil

        if let lastFix = lastExistingFixIndex {
            var cursor = lastFix + 1
            for fix in missingFixes {
                menu.insertItem(makeItem(title: fix) { onFix(fix) }, at: cursor)
                cursor += 1
            }
            if needsLearn {
                if let ignore = menu.items.firstIndex(where: { $0.action == nativeIgnoreAction }) {
                    menu.insertItem(makeItem(title: learnTitle, body: onLearn), at: ignore + 1)
                } else {
                    if cursor < menu.items.count, menu.items[cursor].isSeparatorItem {
                        cursor += 1
                    } else {
                        menu.insertItem(.separator(), at: cursor)
                        cursor += 1
                    }
                    menu.insertItem(makeItem(title: learnTitle, body: onLearn), at: cursor)
                    cursor += 1
                    if cursor < menu.items.count, !menu.items[cursor].isSeparatorItem {
                        menu.insertItem(.separator(), at: cursor)
                    }
                }
            }
            return
        }

        if hasNativeControls {
            if !missingFixes.isEmpty {
                if let first = menu.items.first, isNoGuessesPlaceholder(first) {
                    menu.removeItem(at: 0)
                }
                var cursor = 0
                for fix in missingFixes {
                    menu.insertItem(makeItem(title: fix) { onFix(fix) }, at: cursor)
                    cursor += 1
                }
                if cursor < menu.items.count, !menu.items[cursor].isSeparatorItem {
                    menu.insertItem(.separator(), at: cursor)
                }
            }
            if needsLearn {
                if let ignore = menu.items.firstIndex(where: { $0.action == nativeIgnoreAction }) {
                    menu.insertItem(makeItem(title: learnTitle, body: onLearn), at: ignore + 1)
                } else {
                    var cursor = missingFixes.count
                    if cursor > 0 {
                        if cursor < menu.items.count, menu.items[cursor].isSeparatorItem {
                            cursor += 1
                        } else {
                            menu.insertItem(.separator(), at: cursor)
                            cursor += 1
                        }
                    }
                    menu.insertItem(makeItem(title: learnTitle, body: onLearn), at: cursor)
                    cursor += 1
                    if cursor < menu.items.count, !menu.items[cursor].isSeparatorItem {
                        menu.insertItem(.separator(), at: cursor)
                    }
                }
            }
            return
        }

        var prefix: [NSMenuItem] = missingFixes.map { fix in
            makeItem(title: fix) { onFix(fix) }
        }
        if !missingFixes.isEmpty, needsLearn {
            prefix.append(.separator())
        }
        if needsLearn {
            prefix.append(makeItem(title: learnTitle, body: onLearn))
        }
        guard !prefix.isEmpty else { return }
        if let first = menu.items.first, !first.isSeparatorItem {
            prefix.append(.separator())
        }
        for (index, item) in prefix.enumerated() {
            menu.insertItem(item, at: index)
        }
    }

    private static func isSpellingFixItem(_ item: NSMenuItem) -> Bool {
        !item.isSeparatorItem && item.submenu == nil && item.action == nativeFixAction
    }

    private static func isLearnSpellingItem(_ item: NSMenuItem) -> Bool {
        guard !item.isSeparatorItem, item.submenu == nil else { return false }
        return item.action == nativeLearnAction || item.title == learnTitle
    }

    private static func isNoGuessesPlaceholder(_ item: NSMenuItem) -> Bool {
        !item.isSeparatorItem && !item.isEnabled && item.action == nil && item.submenu == nil
    }

    private static func makeItem(title: String, body: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        bind(item, body: body)
        return item
    }

    /// Stores `Action` in both `target` (weak) and `representedObject` (strong) so it
    /// lives as long as the menu item with no retain cycle.
    private static func bind(_ item: NSMenuItem, body: @escaping () -> Void) {
        let action = Action(body)
        item.target = action
        item.action = #selector(Action.invoke(_:))
        item.representedObject = action
        item.isEnabled = true
    }
}
