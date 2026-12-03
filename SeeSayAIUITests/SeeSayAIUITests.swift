import XCTest

final class SeeSayAIUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    func testEmptyQuestionCannotBeSent() throws {
        let app = XCUIApplication()
        app.launchArguments.append("--offline-demo-testing")
        app.launch()
        XCTAssertTrue(app.buttons["sendQuestion"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["sendQuestion"].isEnabled)
    }

    @MainActor
    func testSampleQuestionAnswerFollowUpAndReset() throws {
        let app = XCUIApplication()
        app.launchArguments.append("--offline-demo-testing")
        app.launch()
        app.menuBars.menuBarItems["演示"].click()
        app.menuItems["研究阅读"].click()
        XCTAssertTrue(app.buttons["sendQuestion"].isEnabled)
        app.buttons["sendQuestion"].click()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "离线演示 · 预置回答")).firstMatch.waitForExistence(timeout: 5))
        let followUp = app.buttons["解释核心概念"]
        XCTAssertTrue(followUp.waitForExistence(timeout: 5))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: followUp)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        followUp.click() // Suggestions now submit directly, without a second send click.
        let completed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: app.buttons["sendQuestion"])
        XCTAssertEqual(XCTWaiter.wait(for: [completed], timeout: 5), .completed)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "「上下文切换」")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["收起回答"].exists)
        app.buttons["收起回答"].click()
        XCTAssertFalse(app.buttons["收起回答"].exists)
        app.typeKey("n", modifierFlags: .command)
        XCTAssertFalse(app.buttons["sendQuestion"].isEnabled)
    }

    @MainActor
    func testSamplePreviewAndDeletion() throws {
        let app = XCUIApplication()
        app.launchArguments.append("--offline-demo-testing")
        app.launch()
        app.menuBars.menuBarItems["演示"].click()
        app.menuItems["双语翻译"].click()
        let preview = app.buttons["预览附件：演示资料_双语翻译.png"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        preview.click()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 5))
        app.buttons["完成"].click()
        app.buttons["删除附件：演示资料_双语翻译.png"].click()
        XCTAssertFalse(preview.exists)
    }

    @MainActor
    func testInputRowAlignmentClickToTypeAndLongPressMove() throws {
        let app = XCUIApplication()
        app.launchArguments.append("--offline-demo-testing")
        app.launch()
        let field = app.textFields["questionInput"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let orb = app.buttons["demoScenes"]
        XCTAssertEqual(field.frame.midY, orb.frame.midY, accuracy: 1.5)
        XCTAssertEqual(app.buttons["sendQuestion"].frame.midY, orb.frame.midY, accuracy: 1.5)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        field.typeText("input alignment check")
        XCTAssertEqual(field.value as? String, "input alignment check")
        let window = app.windows.firstMatch
        let original = window.frame.origin
        let badge = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "SEESAY / AURORA")).firstMatch
        let start = badge.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.4, thenDragTo: start.withOffset(CGVector(dx: 60, dy: 20)))
        XCTAssertGreaterThan(abs(window.frame.origin.x - original.x), 30)
        XCTAssertGreaterThan(abs(window.frame.origin.y - original.y), 8)
        app.buttons["添加附件"].click()
        let opened = app.dialogs.firstMatch.waitForExistence(timeout: 3) || app.sheets.firstMatch.waitForExistence(timeout: 2)
        XCTAssertTrue(opened)
        app.typeKey(.escape, modifierFlags: [])
    }

}
