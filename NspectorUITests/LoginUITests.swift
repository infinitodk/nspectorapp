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
    func testNativeConversationReplyAndSMSConfirmation() {
        let app = app()
        let email = app.textFields["namn@foretag.se"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        email.tap(); email.typeText("ios@example.com")
        let password = app.secureTextFields["Ditt lösenord"]
        password.tap(); password.typeText("test-password\n")
        XCTAssertTrue(app.buttons["tab.messages"].waitForExistence(timeout: 10))
        app.buttons["tab.messages"].tap()
        XCTAssertTrue(app.staticTexts["Maria Östman"].waitForExistence(timeout: 10))
        app.staticTexts["Maria Östman"].tap()
        XCTAssertTrue(app.staticTexts["Hej! När passar besiktningen?"].waitForExistence(timeout: 10))
        capture("08-native-conversation", app: app)
        app.buttons["message.file.7"].tap()
        let previewDone = app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", ["Close", "Stäng", "Done", "Klar"])).firstMatch
        let closeIsAccessible = previewDone.waitForExistence(timeout: 4)
        capture("11-native-attachment-preview", app: app)
        if closeIsAccessible { previewDone.tap() }
        else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.095)).tap() }
        let body = app.textFields["conversation.body"]
        body.tap(); body.typeText("Fredag klockan 10 passar bra.")
        app.buttons["conversation.send"].tap()
        XCTAssertTrue(app.staticTexts["Fredag klockan 10 passar bra."].waitForExistence(timeout: 10))
        capture("09-native-reply", app: app)
        app.buttons["message.menu.11"].tap()
        app.buttons["Redigera"].tap()
        let editor = app.textViews["message.edit.body"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap(); editor.typeText(" Bekräftat.")
        let editedBody = (editor.value as! String).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(editedBody.contains("Bekräftat."))
        XCTAssertTrue(editedBody.contains("Fredag klockan 10 passar bra."))
        app.buttons["Spara"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Bekräftat.", "Fredag klockan 10 passar bra.")).firstMatch.waitForExistence(timeout: 10))
        app.buttons["message.menu.11"].tap()
        app.buttons["Ta bort"].tap()
        app.alerts.buttons["Ta bort"].tap()

        app.segmentedControls["conversation.channel"].buttons["SMS"].tap()
        body.tap(); body.typeText("Påminnelse från Nspector")
        app.buttons["conversation.send"].tap()
        XCTAssertTrue(app.alerts["Skicka SMS?"].waitForExistence(timeout: 10))
        capture("10-sms-confirmation", app: app)
        app.alerts.buttons["Skicka SMS"].tap()
        XCTAssertTrue(app.staticTexts["+46701112233 · Köat"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
    }

}
