import XCTest

/// Walks through the app with the demo device, because the simulator has no Bluetooth.
@MainActor
final class DemoDeviceTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launch()
    }

    func testInstallStartAndRemove() {
        let demo = app.descendants(matching: .any)["demo-device"].firstMatch
        XCTAssertTrue(demo.waitForExistence(timeout: 30))
        takeScreenshot("1-devices")
        tap(demo)

        XCTAssertTrue(app.staticTexts["weather_station"].waitForExistence(timeout: 10))
        takeScreenshot("2-apps")

        tap(slot(2).descendants(matching: .any)["Install"].firstMatch)
        tap(app.descendants(matching: .any)["Use Sample App"].firstMatch)
        let confirm = app.buttons["confirm-install"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        #if os(iOS)
        XCTAssertTrue(app.switches["Start after installing"].firstMatch.isHittable, "Hidden until you scroll")
        #endif
        takeScreenshot("3-confirm")
        tap(confirm)

        XCTAssertTrue(app.staticTexts["Installing sample_app"].waitForExistence(timeout: 10))
        takeScreenshot("4-installing")
        XCTAssertTrue(app.staticTexts["sample_app Started"].waitForExistence(timeout: 30))
        takeScreenshot("5-started")

        tap(app.buttons["Connect Again"].firstMatch)
        XCTAssertTrue(app.staticTexts["sample_app"].waitForExistence(timeout: 10))
        tap(slot(2).descendants(matching: .any)["More"].firstMatch)
        tap(app.descendants(matching: .any)["Remove…"].firstMatch)
        #if os(macOS)
        // Outside the dialog, the Touch Bar has a button with the same name, which can't be clicked.
        tap(app.sheets.buttons["Remove"].firstMatch)
        #else
        tap(app.buttons["Remove"].firstMatch)
        #endif
        XCTAssertTrue(app.staticTexts["sample_app"].waitForNonExistence(timeout: 10))
    }

    private func slot(_ number: Int) -> XCUIElement {
        app.descendants(matching: .any)["slot-\(number)"].firstMatch
    }

    private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) is missing")
        #if os(macOS)
        element.click()
        #else
        element.tap()
        #endif
    }

    private func takeScreenshot(_ name: String) {
        #if os(macOS)
        let screenshot = app.windows.firstMatch.screenshot()
        #else
        let screenshot = app.screenshot()
        #endif
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
