import XCTest

final class MimerUITests: XCTestCase {
    func testNativeMimerUsesInspectionContextAndKeepsAnswersWhenChangingTabs() {
        let app = launch()
        app.buttons["tab.mimer"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "mimer.welcome").firstMatch.waitForExistence(timeout: 10))
        for tab in ["overview", "inspections", "mimer", "projects", "messages"] { XCTAssertTrue(app.buttons["tab.\(tab)"].isHittable) }
        capture("35-mimer-welcome", app)
        app.buttons["mimer.context"].tap()
        let project = app.buttons["mimer.scope.project.89"]
        XCTAssertTrue(project.waitForExistence(timeout: 10)); project.tap()
        let inspection = app.buttons["mimer.scope.inspection.189"]
        XCTAssertTrue(inspection.waitForExistence(timeout: 10)); inspection.tap()
        XCTAssertTrue(app.buttons["mimer.context"].label.contains("B189"))
        let input = app.descendants(matching: .any).matching(identifier: "mimer.input").firstMatch
        input.tap(); input.typeText("Vilka fel återstår?")
        XCTAssertTrue(app.buttons["mimer.send"].isHittable); app.buttons["mimer.send"].tap()
        let answer = app.staticTexts["Projektet på Lovisagatan 2 har två registrerade fel. Kontrollera golvbrunnen och dörrens tätning."]
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Källor: Projektet · Fellistan"].exists)
        XCTAssertTrue(app.buttons["mimer.copy.2"].exists)
        capture("36-mimer-native-answer", app)
        app.buttons["tab.projects"].tap(); XCTAssertTrue(app.staticTexts["Lovisagatan 2"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["tab.mimer"].tap(); XCTAssertTrue(answer.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["mimer.context"].label.contains("B189"))
    }
    func testFailedMimerQuestionStaysEditableAndCanBeRetried() {
        let app = launch(failOnce: true); app.buttons["tab.mimer"].tap()
        let input = app.descendants(matching: .any).matching(identifier: "mimer.input").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10)); input.tap(); input.typeText("Sammanfatta projektet")
        app.buttons["mimer.send"].tap()
        XCTAssertTrue(app.staticTexts["mimer.error"].waitForExistence(timeout: 10))
        XCTAssertEqual(input.value as? String, "Sammanfatta projektet")
        let retry = app.buttons["mimer.retry"]
        for _ in 0..<4 { if retry.isHittable { break }; app.scrollViews["mimer.conversation"].swipeUp() }
        retry.tap()
        XCTAssertTrue(app.staticTexts["Projektet på Lovisagatan 2 har två registrerade fel. Kontrollera golvbrunnen och dörrens tätning."].waitForExistence(timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
    }
    private func launch(failOnce: Bool = false) -> XCUIApplication {
        let app = XCUIApplication(); app.launchEnvironment["NSPECTOR_UI_TESTING"] = "1"
        if failOnce { app.launchEnvironment["NSPECTOR_TEST_MIMER_FAILURE"] = "1" }
        app.launch()
        XCTAssertTrue(app.buttons["login.email"].waitForExistence(timeout: 10)); app.buttons["login.email"].tap()
        let email = app.textFields["login.email.field"]; XCTAssertTrue(email.waitForExistence(timeout: 10)); email.tap(); email.typeText("ios@example.com")
        let password = app.secureTextFields["login.password.field"]; password.tap(); password.typeText("test-password\n")
        XCTAssertTrue(app.buttons["tab.mimer"].waitForExistence(timeout: 10))
        return app
    }
    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
