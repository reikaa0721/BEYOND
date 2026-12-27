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
        XCTAssertTrue(enter.waitForExistence(timeout: 60))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "就绪"), object: enter)
        wait(for: [ready], timeout: 100)
        capture("Welcome")
        enter.tap()
        let worlds = app.buttons["worlds"]
        XCTAssertTrue(worlds.waitForExistence(timeout: 25))
        XCTAssertTrue(app.staticTexts["status"].waitForExistence(timeout: 25))
        XCTAssertTrue(app.staticTexts["status"].label.contains("模拟"))
        let center = app.coordinate(withNormalizedOffset: CGVector(dx:0.5,dy:0.48))
        for target in ["PRISM","BLOOM","COSMOS","ABYSS","INFINITY"] {
            worlds.tap()
            let choice = app.buttons["pick-" + target].firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 25))
            if target == "PRISM" { capture("World-picker") }
            choice.tap()
            XCTAssertTrue(choice.waitForNonExistence(timeout: 25))
            XCTAssertTrue(worlds.waitForExistence(timeout: 25))
            XCTAssertTrue(worlds.label.contains(target))
            sleep(2)
            capture(target)
            if target == "PRISM" {
                center.press(forDuration: 0.85)
                sleep(2)
                capture("Prism-open")
                XCTAssertEqual(worlds.value as? String, "已拆解")
            } else if target == "BLOOM" {
                let left = app.coordinate(withNormalizedOffset: CGVector(dx:0.17,dy:0.55))
                let right = app.coordinate(withNormalizedOffset: CGVector(dx:0.83,dy:0.44))
                left.press(forDuration: 0.08, thenDragTo: right)
                center.press(forDuration: 0.85)
                sleep(2)
                capture("Bloom-garden")
                XCTAssertTrue((worlds.value as? String)?.hasPrefix("已播种 ") == true)
                XCTAssertNotEqual(worlds.value as? String, "已播种 0")
            }
        }
        app.buttons["transfer"].tap()
        XCTAssertTrue(app.buttons["effects"].waitForExistence(timeout: 25))
        app.buttons["effects"].tap()
        app.buttons["RIFT"].firstMatch.tap()
        XCTAssertTrue(app.buttons["effects"].label.contains("RIFT"))
        capture("Outward-preview")
        app.buttons["transfer"].tap()
        XCTAssertTrue(app.buttons["effects"].waitForNonExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        sleep(1)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        let settings = app.buttons["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        sleep(2)
        settings.tap()
        let done = app.buttons["done"]
        if !done.waitForExistence(timeout: 25) && settings.isHittable {
            settings.tap()
        }
        if !done.waitForExistence(timeout: 45) {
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
            XCTAssertTrue(worlds.waitForExistence(timeout: 45))
            XCTAssertTrue(app.staticTexts["status"].waitForExistence(timeout: 12))
            XCTAssertTrue(app.staticTexts["status"].label.contains(flag == "-denied" ? "未授权" : "模拟器"))
            capture(flag)
            app.terminate()
        }
    }
}
