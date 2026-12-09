import XCTest

final class LoginUITests: XCTestCase {
    private func app() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["NSPECTOR_UI_TESTING"] = "1"
        app.launch()
        return app
    }
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testLoginHasBrandingAndNoServerSelector() {
        let app = app()
        let login = app.buttons["login.submit"]
        XCTAssertTrue(login.waitForExistence(timeout: 10))
        XCTAssertFalse(login.isEnabled)
        XCTAssertTrue(app.staticTexts["Välkommen till Nspector."].exists)
        XCTAssertFalse(app.buttons["Serverinställningar"].exists)
        capture("01-login", app: app)
    }

    func testDesignedScreensLoadAndNavigate() {
        let app = app()
        let email = app.textFields["namn@foretag.se"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        email.tap(); email.typeText("ios@example.com")
        let password = app.secureTextFields["Ditt lösenord"]
        password.tap(); password.typeText("test-password\n")
        XCTAssertTrue(app.buttons["tab.overview"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Skriv klart"].waitForExistence(timeout: 10))
        capture("02-overview", app: app)
        app.buttons["tab.inspections"].tap()
        XCTAssertTrue(app.staticTexts["Lovisagatan 2"].waitForExistence(timeout: 10))
        capture("03-inspections", app: app)
        app.staticTexts["Lovisagatan 2"].firstMatch.tap()
        XCTAssertTrue(app.buttons["inspection.findings"].waitForExistence(timeout: 10))
        capture("04-inspection", app: app)
        app.buttons["inspection.findings"].tap()
        XCTAssertTrue(app.staticTexts["Spricka i kakel vid golvbrunnen."].waitForExistence(timeout: 10))
        capture("05-findings", app: app)
        app.buttons["tab.projects"].tap()
        XCTAssertTrue(app.staticTexts["Biblioteksgatan 29"].waitForExistence(timeout: 10))
        capture("06-projects", app: app)
        app.buttons["tab.messages"].tap()
        XCTAssertTrue(app.staticTexts["Maria Östman"].waitForExistence(timeout: 10))
        capture("07-messages", app: app)
        app.buttons["account.open"].tap()
        XCTAssertTrue(app.buttons["Logga ut"].waitForExistence(timeout: 10))
    }
}
