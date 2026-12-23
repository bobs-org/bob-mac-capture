import AppKit
import CaptureCore

/// What a key does while the New snippet card is up. The card owns every key, so nothing
/// reaches the draft behind it.
enum CaptureSnippetCardKeyAction: Equatable {
    /// Native typing and editing in the focused field.
    case native
    case consume
    case pressReturn
    case newLine
    case pressTab
    case flipScope
    case edit
    case escape
    /// Typed before the field was ready for it.
    case typeAhead(String)
    case deleteAhead
}

enum CaptureSnippetCardKeyMapper {
    private enum KeyCode {
        static let a: UInt16 = 0
        static let s: UInt16 = 1
        static let d: UInt16 = 2
        static let f: UInt16 = 3
        static let h: UInt16 = 4
        static let z: UInt16 = 6
        static let x: UInt16 = 7
        static let c: UInt16 = 8
        static let v: UInt16 = 9
        static let b: UInt16 = 11
        static let q: UInt16 = 12
        static let w: UInt16 = 13
        static let e: UInt16 = 14
        static let y: UInt16 = 16
        static let leftBracket: UInt16 = 33
        static let p: UInt16 = 35
        static let `return`: UInt16 = 36
        static let k: UInt16 = 40
        static let comma: UInt16 = 43
        static let n: UInt16 = 45
        static let tab: UInt16 = 48
        static let delete: UInt16 = 51
        static let escape: UInt16 = 53
        static let keypadEnter: UInt16 = 76
        /// Home, Page Up, Forward Delete, End, and Page Down.
        static let navigation: Set<UInt16> = [115, 116, 117, 119, 121]
        static let arrows: Set<UInt16> = [123, 124, 125, 126]
    }

    /// Editing keys of every macOS text field that the capture panel gives no other meaning
    /// here. Control-F has another one only over an empty draft and in the Go To card.
    private static let controlEditing: Set<UInt16> = [
        KeyCode.a, KeyCode.b, KeyCode.d, KeyCode.e, KeyCode.f, KeyCode.k, KeyCode.n, KeyCode.p,
        KeyCode.y,
    ]
    private static let commandEditing: Set<UInt16> = [
        KeyCode.a, KeyCode.c, KeyCode.v, KeyCode.x, KeyCode.z,
    ]
    /// Menu keys that leave the card as it is: Hide, Quit, Close, and Settings.
    private static let commandWindow: Set<UInt16> = [
        KeyCode.h, KeyCode.q, KeyCode.w, KeyCode.comma,
    ]

    /// `focus` is the field that has the keyboard. While `isFocusPending`, the card has asked
    /// for one that is not there yet.
    static func action(
        for event: NSEvent,
        focus: CaptureSnippetCardState.Field?,
        isFocusPending: Bool,
        isRepeat: Bool
    ) -> CaptureSnippetCardKeyAction {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let key = event.keyCode

        switch key {
        case KeyCode.return, KeyCode.keypadEnter:
            if modifiers == .shift, focus == .text { return .newLine }
            return modifiers.isEmpty && !isRepeat ? .pressReturn : .consume
        case KeyCode.tab:
            return modifiers.subtracting(.shift).isEmpty && !isRepeat ? .pressTab : .consume
        case KeyCode.escape:
            return modifiers.isEmpty && !isRepeat ? .escape : .consume
        case KeyCode.leftBracket where modifiers == .control:
            return isRepeat ? .consume : .escape
        case KeyCode.s where modifiers == .control:
            return isRepeat ? .consume : .flipScope
        case KeyCode.e where modifiers == .command:
            return isRepeat ? .consume : .edit
        default:
            break
        }

        if modifiers.contains(.command) {
            let isWindowKey =
                commandWindow.contains(key) && modifiers.isDisjoint(with: [.control, .shift])
            return isWindowKey || (focus != nil && isEditing(key, modifiers)) ? .native : .consume
        }
        guard focus == nil else {
            return isEditing(key, modifiers) || (!modifiers.contains(.control) && isText(event))
                ? .native : .consume
        }

        let isPlain = modifiers.isDisjoint(with: [.command, .control])
        if isFocusPending, isPlain {
            if key == KeyCode.delete { return .deleteAhead }
            return isText(event) ? .typeAhead(event.characters ?? "") : .consume
        }
        // `q` mirrors Escape wherever it cannot be typed.
        let isQ = modifiers.subtracting(.shift).isEmpty && event.characters?.lowercased() == "q"
        return isQ && !isRepeat ? .escape : .consume
    }

    private static func isEditing(_ key: UInt16, _ modifiers: NSEvent.ModifierFlags) -> Bool {
        if key == KeyCode.delete || KeyCode.arrows.contains(key)
            || KeyCode.navigation.contains(key)
        {
            return true
        }
        if modifiers == .control { return controlEditing.contains(key) }
        if modifiers == [.command, .shift] { return key == KeyCode.z }
        return modifiers == .command && commandEditing.contains(key)
    }

    /// Whether the key types something. Function keys report private-use characters.
    private static func isText(_ event: NSEvent) -> Bool {
        guard let scalars = event.characters?.unicodeScalars else { return false }
        // A dead key has no characters yet. The field needs it to start the composition.
        return scalars.allSatisfy { scalar in
            !CharacterSet.controlCharacters.contains(scalar)
                && !(0xF700...0xF8FF).contains(scalar.value)
        }
    }
}
