import XCTest

@testable import BobMacCapture

@MainActor
extension CapturePanelModel {
    func waitForPickerPresentationForTests(
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while picker != nil && !pickerPresentationAuthorizesActions {
            if Date() > deadline {
                XCTFail("Picker presentation did not publish before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }
}
