import XCTest

@MainActor final class TimerUITests: XCTestCase {
    func testCancelTenThenKeepThreeForBothShutters() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "ready", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let timing = app.buttons["shutterTiming"]
        let shutter = app.buttons["shutter"]
        let casual = app.buttons["casual"]
        func select(_ title: String) {
            timing.tap()
            let button = app.buttons[title]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
        }
        func wait(_ element: XCUIElement, _ predicate: NSPredicate) {
            let result = XCTNSPredicateExpectation(predicate: predicate, object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [result], timeout: 10), .completed)
        }
        XCTAssertTrue(timing.waitForExistence(timeout: 90))
        select("10-second timer")
        casual.tap()
        wait(shutter, NSPredicate(format: "label == 'Cancel timer'"))
        shutter.tap()
        wait(shutter, NSPredicate(format: "label == 'Take photo'"))
        let unwanted = [casual, shutter].map { button in
            let stale = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Photo taken'"), object: button)
            stale.isInverted = true
            return stale
        }
        XCTAssertEqual(XCTWaiter.wait(for: unwanted, timeout: 12), .completed)
        for button in [casual, shutter] {
            XCTAssertTrue((button.value as? String ?? "").isEmpty)
        }
        XCTAssertFalse(app.buttons["compare"].isEnabled)
        select("3-second timer")
        for button in [casual, shutter] {
            button.tap()
            wait(shutter, NSPredicate(format: "label == 'Cancel timer'"))
            wait(button, NSPredicate(format: "value == 'Photo taken'"))
        }
        XCTAssertTrue(app.buttons["compare"].isEnabled)
    }
}
