import AppKit
import CaptureCore

/// Maps panel key events onto the portable Took state machine. The live
/// router does not dispatch these yet; later integration consumes this mapper.
enum CaptureTookKeyMapper {
    private enum KeyCode {
        static let `return`: UInt16 = 36
        static let keypadEnter: UInt16 = 76
        static let escape: UInt16 = 53
        static let tab: UInt16 = 48
        static let arrowLeft: UInt16 = 123
        static let arrowRight: UInt16 = 124
        static let arrowDown: UInt16 = 125
        static let arrowUp: UInt16 = 126
        static let leftBracket: UInt16 = 33
        static let h: UInt16 = 4
        static let l: UInt16 = 37
        static let q: UInt16 = 12
    }

    static func key(for event: NSEvent, isEditingRaw: Bool) -> CaptureTookKey? {
        // Real arrow events carry numericPad and often function as well.
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let commandLike = modifiers.intersection([.command, .control, .option])

        if event.keyCode == KeyCode.leftBracket, modifiers == .control {
            return .back
        }
        if event.keyCode == KeyCode.escape, commandLike.isEmpty {
            return .back
        }

        if isEditingRaw {
            if isReturn(event), commandLike.isEmpty {
                return .acceptHighlighted
            }
            // The native field owns editing, including deletion at the caret.
            return nil
        }

        if isReturn(event), commandLike.isEmpty {
            return .acceptHighlighted
        }

        if commandLike.isEmpty, let text = event.characters, !text.isEmpty {
            if text == "q" || text == "Q" { return .back }
            if text == "=" { return .beginRawEdit }
            if text == "~" { return .cycleSlot(forward: true) }
            if text == "0" { return .skip }
            if text.count == 1, let n = Int(text), (1...9).contains(n) {
                return .digit(n)
            }
        }

        switch event.keyCode {
        case KeyCode.tab:
            if modifiers == .shift { return .cycleSlot(forward: false) }
            if modifiers.isEmpty { return .cycleSlot(forward: true) }
        case KeyCode.arrowDown:
            if modifiers.isEmpty { return .cycleSlot(forward: true) }
        case KeyCode.arrowUp:
            if modifiers.isEmpty { return .cycleSlot(forward: false) }
        case KeyCode.arrowLeft, KeyCode.h:
            if modifiers.isEmpty { return .moveDuration(-1) }
        case KeyCode.arrowRight, KeyCode.l:
            if modifiers.isEmpty { return .moveDuration(1) }
        case KeyCode.q:
            if modifiers.isEmpty { return .back }
        default:
            break
        }
        return nil
    }

    private static func isReturn(_ event: NSEvent) -> Bool {
        event.keyCode == KeyCode.return || event.keyCode == KeyCode.keypadEnter
    }
}
