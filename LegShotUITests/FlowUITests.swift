import XCTest

@MainActor
final class FlowUITests: XCTestCase {
    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func launch(_ demo: String, _ language: String? = nil) -> XCUIApplication {
        executionTimeAllowance = 900
        let app = XCUIApplication()
        app.launchArguments = ["-demo", demo]
        if let language { app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", language] }
        app.launch()
        return app
    }

    private func takePhoto(_ button: XCUIElement) {
        button.tap()
        let taken = NSPredicate(format: "value != nil AND value != ''")
        let ready = XCTNSPredicateExpectation(predicate: taken, object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
    }

    private func localizedShots(_ language: String) {
        let app = launch("ready", language)
        XCTAssertTrue(app.buttons["shutter"].waitForExistence(timeout: 90))
        takePhoto(app.buttons["casual"])
        keep(app, "\(language)-ready")
        takePhoto(app.buttons["shutter"])
        app.buttons["compare"].tap()
        XCTAssertTrue(app.images["compareImage"].waitForExistence(timeout: 30))
        sleep(1)
        keep(app, "\(language)-compare")
    }

    func testChinese() { localizedShots("zh-Hans") }

    func testJapanese() { localizedShots("ja") }

    func testGuide() {
        let app = launch("guide")
        XCTAssertTrue(app.buttons["shutter"].waitForExistence(timeout: 90))
        sleep(1)
        keep(app, "store-01-guide")
    }

    func testReadyAndCompare() {
        let app = launch("ready")
        XCTAssertTrue(app.buttons["shutter"].waitForExistence(timeout: 90))
        takePhoto(app.buttons["casual"])
        keep(app, "store-02-ready")
        takePhoto(app.buttons["shutter"])
        app.buttons["compare"].tap()
        XCTAssertTrue(app.images["compareImage"].waitForExistence(timeout: 30))
        sleep(1)
        keep(app, "store-03-compare")
    }

    func testPoseTip() {
        let app = launch("ready")
        XCTAssertTrue(app.buttons["pose"].waitForExistence(timeout: 90))
        app.buttons["pose"].tap()
        sleep(3)
        keep(app, "store-04-pose")
    }

    func testPoseSelectionAndClearView() {
        let app = launch("ready", "zh-Hans")
        XCTAssertTrue(app.buttons["pose"].waitForExistence(timeout: 90))
        app.buttons["pose"].tap()
        XCTAssertTrue(app.buttons["featuredPose"].waitForExistence(timeout: 10))
        app.buttons["featuredPose"].tap()
        XCTAssertTrue(app.buttons["followLook"].waitForExistence(timeout: 15))
        app.buttons["flipLook"].tap()
        app.buttons["followLook"].tap()
        XCTAssertTrue(app.buttons["hideLook"].waitForExistence(timeout: 10))
        app.buttons["hideLook"].tap()
        app.buttons["hideLook"].tap()
        app.buttons["toggleGuides"].tap()
        XCTAssertTrue(app.buttons["shutter"].isHittable)
        app.buttons["toggleGuides"].tap()
        XCTAssertTrue(app.buttons["clearLook"].waitForExistence(timeout: 5))
        app.buttons["clearLook"].tap()
        XCTAssertTrue(app.buttons["pose"].exists)
        XCTAssertTrue(app.buttons["library"].isHittable)
    }

    func testDirectCameraAndInboxFromGuide() {
        let app = launch("ready","zh-Hans")
        XCTAssertTrue(app.buttons["pose"].waitForExistence(timeout:90)); app.buttons["pose"].tap()
        XCTAssertTrue(app.buttons["newTag"].waitForExistence(timeout:10))
        app.buttons["inboxChip"].tap(); app.buttons["allChip"].tap()
        XCTAssertTrue(app.buttons["featuredPose"].waitForExistence(timeout:10))
        XCTAssertFalse(app.buttons["look_ref:242"].exists)
        app.buttons["directShoot"].tap()
        XCTAssertTrue(app.buttons["shutter"].waitForExistence(timeout:10))
        XCTAssertFalse(app.buttons["hideLook"].exists)
    }

    func testReviewDemo() {
        let app = launch("compare")
        XCTAssertTrue(app.images["compareImage"].waitForExistence(timeout: 90))
    }
}
