import XCTest

final class LoginUITests: XCTestCase {
    private func app(isOverlatelse: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["NSPECTOR_UI_TESTING"] = "1"
        if isOverlatelse { app.launchEnvironment["NSPECTOR_TEST_OB"] = "1" }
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
        XCTAssertTrue(app.buttons["login.email"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Ett system."].exists)
        XCTAssertFalse(app.buttons["Serverinställningar"].exists)
        capture("19-animated-welcome", app: app)
        app.buttons["login.email"].tap()
        let login = app.buttons["login.submit"]
        XCTAssertTrue(login.waitForExistence(timeout: 10))
        XCTAssertFalse(login.isEnabled)
        XCTAssertTrue(app.staticTexts["Välkommen till Nspector."].exists)
        capture("20-animated-email-login", app: app)
    }

    func testDesignedScreensLoadAndNavigate() {
        let app = app()
        XCTAssertTrue(app.buttons["login.email"].waitForExistence(timeout: 10))
        app.buttons["login.email"].tap()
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
        app.buttons["navigation.back"].tap()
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
        XCTAssertTrue(app.buttons["login.email"].waitForExistence(timeout: 10))
        app.buttons["login.email"].tap()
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

    func testProjectInspectionPlacesDocumentsAndChecklistStayNative() {
        let app = app()
        XCTAssertTrue(app.buttons["login.email"].waitForExistence(timeout: 10))
        app.buttons["login.email"].tap()
        let email = app.textFields["namn@foretag.se"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        email.tap(); email.typeText("ios@example.com")
        let password = app.secureTextFields["Ditt lösenord"]
        password.tap(); password.typeText("test-password\n")
        XCTAssertTrue(app.buttons["tab.projects"].waitForExistence(timeout: 10))
        app.buttons["tab.projects"].tap()
        app.staticTexts["Lovisagatan 2"].firstMatch.tap()
        XCTAssertTrue(app.buttons["project.inspections"].waitForExistence(timeout: 10))
        capture("12-project-overview", app: app)
        app.buttons["Kontakter & team"].tap()
        XCTAssertTrue(app.staticTexts["Maria Östman"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Anna Andersson"].exists)
        capture("13-project-contacts", app: app)
        app.scrollViews["filter.options"].swipeLeft()
        app.buttons["filter.documents"].tap()
        XCTAssertTrue(app.buttons["document.7"].waitForExistence(timeout: 10))
        capture("14-project-documents", app: app)
        app.scrollViews["filter.options"].swipeRight()
        app.buttons["filter.inspections"].tap()
        XCTAssertTrue(app.buttons["project.inspection.189"].waitForExistence(timeout: 10))
        app.buttons["project.inspection.189"].tap()
        XCTAssertTrue(app.buttons["inspection.checklists"].waitForExistence(timeout: 10))
        capture("15-inspection-overview", app: app)
        app.buttons["Platser"].tap()
        XCTAssertTrue(app.buttons["inspection.place.1"].waitForExistence(timeout: 10))
        capture("16-inspection-places", app: app)
        app.buttons["inspection.place.1"].tap()
        XCTAssertTrue(app.staticTexts["Spricka i kakel vid golvbrunnen."].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Dörrens tätning behöver kontrolleras."].exists)
        app.buttons["navigation.back"].tap()
        app.buttons["filter.overview"].tap()
        app.buttons["inspection.checklists"].tap()
        XCTAssertTrue(app.buttons["checklist.add"].waitForExistence(timeout: 10))
        app.buttons["checklist.add"].tap()
        app.buttons["Badrum (1 punkter)"].tap()
        XCTAssertTrue(app.buttons["checklist.point.1"].waitForExistence(timeout: 10))
        app.buttons["checklist.point.1"].tap()
        XCTAssertTrue(app.textViews["checklist.note"].waitForExistence(timeout: 10))
        app.segmentedControls["checklist.result"].buttons["Fel"].tap()
        app.textViews["checklist.note"].tap(); app.textViews["checklist.note"].typeText("Kontrollerat på plats")
        app.buttons["checklist.save"].tap()
        XCTAssertTrue(app.staticTexts["Fel registrerat"].waitForExistence(timeout: 10))
        capture("17-native-checklist", app: app)
        app.buttons["checklist.point.1"].tap()
        XCTAssertTrue(app.textViews["checklist.note"].waitForExistence(timeout: 10))
        app.segmentedControls["checklist.result"].buttons["OK"].tap()
        app.buttons["checklist.save"].tap()
        XCTAssertTrue(app.alerts["Ta bort kopplat fel?"].waitForExistence(timeout: 10))
        app.alerts.buttons["Spara och ta bort"].tap()
        XCTAssertTrue(app.buttons["checklist.complete.1"].waitForExistence(timeout: 10))
        app.buttons["checklist.complete.1"].tap()
        XCTAssertTrue(app.staticTexts["Slutförd"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testEmailFormCanReturnToWelcomeWithoutLosingAddress() {
        let app = app()
        XCTAssertTrue(app.buttons["login.email"].waitForExistence(timeout: 10))
        app.buttons["login.email"].tap()
        let email = app.textFields["login.email.field"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        email.tap(); email.typeText("anna@example.com")
        app.buttons["login.back"].tap()
        XCTAssertTrue(app.buttons["login.email"].waitForExistence(timeout: 10))
        app.buttons["login.email"].tap()
        XCTAssertEqual(app.textFields["login.email.field"].value as? String, "anna@example.com")
        XCTAssertFalse(app.buttons["login.submit"].isEnabled)
    }

    func testNativeFieldworkCreatesRoomFaultAndCompletesInspection() {
        let app = app()
        XCTAssertTrue(app.buttons["login.email"].waitForExistence(timeout: 10)); app.buttons["login.email"].tap()
        let email = app.textFields["login.email.field"]; XCTAssertTrue(email.waitForExistence(timeout: 10)); email.tap(); email.typeText("ios@example.com")
        let password = app.secureTextFields["login.password.field"]; password.tap(); password.typeText("test-password\n")
        XCTAssertTrue(app.buttons["tab.inspections"].waitForExistence(timeout: 10)); app.buttons["tab.inspections"].tap()
        app.staticTexts["Lovisagatan 2"].firstMatch.tap(); app.buttons["inspection.findings"].tap()
        XCTAssertTrue(app.buttons["work.start"].waitForExistence(timeout: 10)); app.buttons["work.start"].tap()
        app.buttons["work.add-room"].tap()
        let name = app.textFields["room.name"]; XCTAssertTrue(name.waitForExistence(timeout: 10)); name.tap(); name.typeText("Badrum entréplan")
        app.buttons["room.save"].tap()
        XCTAssertTrue(app.buttons["work.scan-room"].waitForExistence(timeout: 10))
        app.buttons["work.scan-room"].tap()
        XCTAssertTrue(app.otherElements["roomscan.unsupported"].waitForExistence(timeout: 10) || app.staticTexts["LiDAR krävs för att skanna"].exists)
        capture("24-lidar-device-fallback", app: app)
        app.buttons["Stäng"].tap()
        XCTAssertTrue(app.buttons["work.add-finding"].waitForExistence(timeout: 10)); app.buttons["work.add-finding"].tap()
        let text = app.textViews["entry.text"]; XCTAssertTrue(text.waitForExistence(timeout: 10)); text.tap(); text.typeText("Spricka vid golvbrunnen på entréplan.")
        app.buttons["entry.save"].tap()
        XCTAssertTrue(app.staticTexts["Spricka vid golvbrunnen på entréplan."].waitForExistence(timeout: 10))
        capture("21-native-fieldwork", app: app)
        app.swipeUp()
        app.buttons["work.review"].tap()
        XCTAssertTrue(app.buttons["work.finish"].waitForExistence(timeout: 10)); app.buttons["work.finish"].tap()
        app.alerts.buttons["Färdigställ"].tap()
        XCTAssertTrue(app.staticTexts["Besiktningen är slutförd"].waitForExistence(timeout: 10))
        capture("22-inspection-complete", app: app)
        app.buttons["work.report-documents"].tap()
        XCTAssertTrue(app.buttons["document.7"].waitForExistence(timeout: 10))
        app.buttons["navigation.back"].tap()
        XCTAssertTrue(app.staticTexts["Besiktningen är slutförd"].waitForExistence(timeout: 10))
    }

    func testOverlatelseRecordsRiskAnalysisNatively() {
        let app = app(isOverlatelse: true)
        XCTAssertTrue(app.buttons["login.email"].waitForExistence(timeout: 10)); app.buttons["login.email"].tap()
        let email = app.textFields["login.email.field"]; XCTAssertTrue(email.waitForExistence(timeout: 10)); email.tap(); email.typeText("ios@example.com")
        let password = app.secureTextFields["login.password.field"]; password.tap(); password.typeText("test-password\n")
        XCTAssertTrue(app.buttons["tab.inspections"].waitForExistence(timeout: 10)); app.buttons["tab.inspections"].tap()
        app.staticTexts["Lovisagatan 2"].firstMatch.tap(); app.buttons["inspection.findings"].tap()
        XCTAssertTrue(app.buttons["work.rooms"].waitForExistence(timeout: 10)); app.buttons["work.rooms"].tap(); app.buttons["Skyddsrumsdel"].tap()
        app.buttons["work.add-note"].tap()
        let text = app.textViews["entry.text"]; XCTAssertTrue(text.waitForExistence(timeout: 10)); text.tap(); text.typeText("Fuktspår vid golvanslutning.")
        app.buttons["entry.keyboard.done"].tap()
        app.swipeUp()
        app.switches["entry.risk"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let risk = app.textViews["entry.risk-text"]; XCTAssertTrue(risk.waitForExistence(timeout: 10)); risk.tap(); risk.typeText("Risk för dold fuktskada.")
        app.buttons["entry.save"].tap()
        XCTAssertTrue(app.staticTexts["Fuktspår vid golvanslutning."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Risk för dold fuktskada."].exists)
        capture("23-overlatelse-risk-analysis", app: app)
    }

    func testLibraryDraftSurvivesRelaunchAndOfflineSaveBlocksReportCompletion() {
        let app = app()
        app.launchEnvironment["NSPECTOR_TEST_FIELD_ROOT"] = UUID().uuidString
        app.launchEnvironment["NSPECTOR_TEST_MUTATIONS_OFFLINE"] = "1"
        app.terminate(); app.launch()
        openFieldwork(app)
        app.buttons["work.add-finding"].tap()
        let text = app.textViews["entry.text"]; XCTAssertTrue(text.waitForExistence(timeout: 10))
        text.tap(); text.typeText("Mitt första utkast")
        app.buttons["Stäng"].tap()
        let draft = app.buttons["field.draft.findings"]
        XCTAssertTrue(draft.waitForExistence(timeout: 10)); draft.tap()
        XCTAssertEqual(app.textViews["entry.text"].value as? String, "Mitt första utkast")
        app.buttons["entry.library"].tap()
        let entry = app.buttons["library.entry.defect-10"]; XCTAssertTrue(entry.waitForExistence(timeout: 10)); entry.tap()
        XCTAssertTrue(app.buttons["Ersätt beskrivningen"].waitForExistence(timeout: 10)); app.buttons["Ersätt beskrivningen"].tap()
        XCTAssertEqual(app.textViews["entry.text"].value as? String, "Fall mot golvbrunn saknas.")
        app.buttons["Stäng"].tap()
        app.terminate(); app.launch(); openFieldwork(app)
        XCTAssertTrue(draft.waitForExistence(timeout: 10)); draft.tap()
        XCTAssertEqual(app.textViews["entry.text"].value as? String, "Fall mot golvbrunn saknas.")
        app.buttons["entry.save"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "field.pending.entry").firstMatch.waitForExistence(timeout: 10))
        capture("32-offline-finding-queued", app: app)
        let review = app.buttons["work.review"]
        for _ in 0..<5 { if review.isHittable { break }; app.swipeUp() }
        review.tap()
        XCTAssertTrue(app.staticTexts["Lokalt arbete återstår"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["work.finish"].isEnabled)
        capture("33-offline-report-protection", app: app)
    }

    func testOverlatelseLibraryCopiesRiskAndInvestigationIntoANativeNote() {
        let app = app(isOverlatelse: true)
        openFieldwork(app)
        app.buttons["work.rooms"].tap(); app.buttons["Skyddsrumsdel"].tap()
        app.buttons["work.add-note"].tap()
        XCTAssertTrue(app.buttons["entry.library"].waitForExistence(timeout: 10)); app.buttons["entry.library"].tap()
        let entry = app.buttons["library.entry.note-12"]; XCTAssertTrue(entry.waitForExistence(timeout: 10)); entry.tap()
        XCTAssertEqual(app.textViews["entry.text"].value as? String, "Fuktspår vid golvanslutning.")
        app.buttons["entry.save"].tap()
        XCTAssertTrue(app.staticTexts["Fuktspår vid golvanslutning."].waitForExistence(timeout: 10))
        let risk = app.staticTexts["Risk för dold fuktskada."]
        for _ in 0..<4 { if risk.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(risk.exists)
        XCTAssertTrue(app.staticTexts["Fortsatt teknisk utredning"].exists)
        capture("34-native-note-catalogue", app: app)
    }

    private func openFieldwork(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["login.email"].waitForExistence(timeout: 10)); app.buttons["login.email"].tap()
        let email = app.textFields["login.email.field"]; XCTAssertTrue(email.waitForExistence(timeout: 10)); email.tap(); email.typeText("ios@example.com")
        let password = app.secureTextFields["login.password.field"]; password.tap(); password.typeText("test-password\n")
        XCTAssertTrue(app.buttons["tab.inspections"].waitForExistence(timeout: 10)); app.buttons["tab.inspections"].tap()
        let inspection = app.staticTexts["Lovisagatan 2"].firstMatch; XCTAssertTrue(inspection.waitForExistence(timeout: 10)); inspection.tap()
        XCTAssertTrue(app.buttons["inspection.findings"].waitForExistence(timeout: 10)); app.buttons["inspection.findings"].tap()
        XCTAssertTrue(app.buttons["work.add-finding"].waitForExistence(timeout: 10))
    }

}
