import XCTest

final class Journey: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    func testJourney() {
        let app = XCUIApplication()
        app.launchArguments = ["-intro","-fixture","-silent"]
        app.launch()
        let enter = app.buttons["enter"]
        XCTAssertTrue(enter.waitForExistence(timeout: 25))
        capture("Welcome")
        enter.tap()
        let worlds = app.buttons["worlds"]
        XCTAssertTrue(worlds.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["status"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["status"].label.contains("模拟"))
        for target in ["COSMOS","ABYSS","INFINITY"] {
            worlds.tap()
            let choice = app.buttons[target].firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 8))
            choice.tap()
            XCTAssertTrue(worlds.waitForExistence(timeout: 8))
            XCTAssertTrue(worlds.label.contains(target))
            capture(target)
        }
        app.buttons["transfer"].tap()
        XCTAssertTrue(app.buttons["effects"].waitForExistence(timeout: 10))
        app.buttons["effects"].tap()
        app.buttons["RIFT"].firstMatch.tap()
        XCTAssertTrue(app.buttons["effects"].label.contains("RIFT"))
        app.buttons["transfer"].tap()
        XCTAssertTrue(app.buttons["effects"].waitForNonExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        sleep(1)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        let settings = app.buttons["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 25))
        sleep(2)
        settings.tap()
        let done = app.buttons["done"]
        if !done.waitForExistence(timeout: 10) && settings.isHittable {
            settings.tap()
        }
        if !done.waitForExistence(timeout: 20) {
            capture("Sheet error")
            XCTFail(app.debugDescription)
            return
        }
        capture("Diagnostics")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 12))
        app.terminate()
        for flag in ["-denied","-fallback"] {
            app.launchArguments = [flag,"-silent"]
            app.launch()
            XCTAssertTrue(worlds.waitForExistence(timeout: 20))
            XCTAssertTrue(app.staticTexts["status"].waitForExistence(timeout: 12))
            XCTAssertTrue(app.staticTexts["status"].label.contains(flag == "-denied" ? "未授权" : "模拟器"))
            capture(flag)
            app.terminate()
        }
    }
}
