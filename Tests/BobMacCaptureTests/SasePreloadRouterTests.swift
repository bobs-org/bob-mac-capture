import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

@MainActor
final class SasePreloadRouterTests: XCTestCase {
    private func keyEvent(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = []
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "e",
            charactersIgnoringModifiers: "e",
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    func testShiftCommandEPreloads() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 14, modifiers: [.command, .shift]),
                context: CaptureKeyRoutingContext()
            ),
            .preloadSaseBlock
        )
    }

    func testCommandEStillOpensEventNotes() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 14, modifiers: .command),
                context: CaptureKeyRoutingContext()
            ),
            .openGcalNote(nil)
        )
    }

    func testShiftCommandERepeatConsumes() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 14, modifiers: [.command, .shift]),
                context: CaptureKeyRoutingContext(keyIsRepeat: true)
            ),
            .consumeKey
        )
    }
}
