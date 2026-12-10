import XCTest

final class WorkspaceNavigationUITests: XCTestCase {
    func testInspectionMenuStaysVisibleAndReplacesDeepNavigation() {
        let app = signedInApp()
        openInspection(app)
        assertSection("overview", in: app)

        app.buttons["inspection.findings"].tap()
        assertSection("work", in: app)
        XCTAssertTrue(app.buttons["work.rooms"].waitForExistence(timeout: 10))
        let headerPosition = app.buttons["workspace.menu"].frame
        app.scrollViews["page.content"].firstMatch.swipeUp()
        XCTAssertTrue(app.buttons["workspace.menu"].isHittable)
        XCTAssertEqual(app.buttons["workspace.menu"].frame.minY, headerPosition.minY, accuracy: 1)
        capture("25-sticky-workspace-header", app: app)

        openMenu(in: app)
        capture("26-workspace-menu", app: app)
        chooseMenuSection("overview", in: app)
        assertSection("overview", in: app)
        XCTAssertTrue(app.buttons["inspection.findings"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["work.add-finding"].exists, "Returning to the existing overview must remove its pushed fieldwork page.")

        for section in ["work", "facts", "review", "documents", "checklists", "parties", "messages"] {
            navigate(to: section, in: app)
            assertSection(section, in: app)
            XCTAssertTrue(app.staticTexts["B189"].exists, "The inspection context must survive a section jump.")
            XCTAssertTrue(app.buttons["workspace.menu"].isHittable)
            switch section {
            case "work": XCTAssertTrue(app.buttons["work.rooms"].waitForExistence(timeout: 10))
            case "facts": XCTAssertTrue(app.staticTexts["Besiktningsdag"].waitForExistence(timeout: 10))
            case "review": XCTAssertTrue(app.buttons["work.finish"].waitForExistence(timeout: 10))
            case "documents": XCTAssertTrue(app.buttons["document.7"].waitForExistence(timeout: 10))
            case "checklists": XCTAssertTrue(app.buttons["checklist.add"].waitForExistence(timeout: 10))
            case "parties": XCTAssertTrue(app.staticTexts["Maria Östman"].waitForExistence(timeout: 10))
            case "messages": XCTAssertTrue(app.textFields["conversation.body"].waitForExistence(timeout: 10))
            default: break
            }
        }

        navigate(to: "project", in: app)
        assertSection("overview", in: app)
        XCTAssertTrue(app.staticTexts["P89"].waitForExistence(timeout: 10))
        navigate(to: "inspections", in: app)
        assertSection("inspections", in: app)
        XCTAssertTrue(app.buttons["project.inspection.189"].waitForExistence(timeout: 10))
        app.buttons["project.inspection.189"].tap()
        assertSection("overview", in: app)
        XCTAssertTrue(app.staticTexts["B189"].waitForExistence(timeout: 10))
    }

    func testLastControlsRemainAboveTabBarActionBarAndKeyboard() {
        let app = signedInApp()
        openInspection(app)
        let map = app.descendants(matching: .any).matching(identifier: "workspace.map").firstMatch
        let tab = app.buttons["tab.overview"]
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        XCTAssertTrue(tab.exists)
        reveal(map, in: app, above: { tab.frame.minY - 5 })
        XCTAssertTrue(map.isHittable)
        XCTAssertLessThanOrEqual(map.frame.maxY, tab.frame.minY - 4, "The last overview control must scroll completely above the app tab bar.")

        navigate(to: "work", in: app)
        let review = app.buttons["work.review"]
        let addFinding = app.buttons["work.add-finding"]
        XCTAssertTrue(review.waitForExistence(timeout: 10))
        XCTAssertTrue(addFinding.waitForExistence(timeout: 10))
        reveal(review, in: app, above: { addFinding.frame.minY })
        XCTAssertTrue(review.isHittable)
        XCTAssertLessThanOrEqual(review.frame.maxY, addFinding.frame.minY, "The final fieldwork control must clear the fixed action bar.")
        XCTAssertTrue(app.buttons["workspace.menu"].isHittable)
        capture("27-workspace-bottom-layout", app: app)

        navigate(to: "messages", in: app)
        let body = app.textFields["conversation.body"]
        XCTAssertTrue(body.waitForExistence(timeout: 10))
        body.tap()
        body.typeText("Kontrollerar layouten.")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
        let send = app.buttons["conversation.send"]
        XCTAssertTrue(send.isHittable)
        XCTAssertLessThanOrEqual(send.frame.maxY, keyboard.frame.minY, "The composer send control must remain above the keyboard.")
        XCTAssertTrue(app.buttons["workspace.menu"].isHittable)
        capture("28-workspace-keyboard-layout", app: app)
    }

    func testMenuWarnsBeforeDiscardingUnsavedInspectionFacts() {
        let app = signedInApp(isOverlatelse: true)
        openInspection(app)
        navigate(to: "facts", in: app)
        assertSection("facts", in: app)
        let temperature = app.textFields["facts.temperature"]
        XCTAssertTrue(temperature.waitForExistence(timeout: 10))
        for _ in 0..<4 {
            if temperature.isHittable { break }
            app.scrollViews["page.content"].firstMatch.swipeUp()
        }
        XCTAssertTrue(temperature.isHittable)
        temperature.tap()
        temperature.typeText("9")

        navigate(to: "documents", in: app)
        let keepEditing = app.buttons["Fortsätt redigera"]
        XCTAssertTrue(keepEditing.waitForExistence(timeout: 10))
        keepEditing.tap()
        assertSection("facts", in: app)
        XCTAssertEqual(temperature.value as? String, "9")

        navigate(to: "documents", in: app)
        let discard = app.buttons["Lämna utan att spara"]
        XCTAssertTrue(discard.waitForExistence(timeout: 10))
        discard.tap()
        assertSection("documents", in: app)
        XCTAssertTrue(app.buttons["document.7"].waitForExistence(timeout: 10))
    }

    func testBlockedReportKeepsNavigationWhenOpeningAndLeavingItsFactsPage() {
        let app = signedInApp(blockedReview: true)
        openInspection(app)
        navigate(to: "review", in: app)
        assertSection("review", in: app)
        let fixFacts = app.buttons["work.fix-facts"]
        XCTAssertTrue(fixFacts.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["work.finish"].isEnabled)
        fixFacts.tap()
        assertSection("facts", in: app)
        XCTAssertTrue(app.staticTexts["Besiktningsdag"].waitForExistence(timeout: 10))
        app.buttons["navigation.back"].tap()
        assertSection("review", in: app)
        XCTAssertTrue(app.buttons["work.fix-facts"].waitForExistence(timeout: 10))
    }

    private func signedInApp(isOverlatelse: Bool = false, blockedReview: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["NSPECTOR_UI_TESTING"] = "1"
        if isOverlatelse { app.launchEnvironment["NSPECTOR_TEST_OB"] = "1" }
        if blockedReview { app.launchEnvironment["NSPECTOR_TEST_REVIEW_BLOCKED"] = "1" }
        app.launch()
        XCTAssertTrue(app.buttons["login.email"].waitForExistence(timeout: 10))
        app.buttons["login.email"].tap()
        let email = app.textFields["login.email.field"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        email.tap()
        email.typeText("ios@example.com")
        let password = app.secureTextFields["login.password.field"]
        password.tap()
        password.typeText("test-password\n")
        XCTAssertTrue(app.buttons["tab.inspections"].waitForExistence(timeout: 10))
        return app
    }

    private func openInspection(_ app: XCUIApplication) {
        app.buttons["tab.inspections"].tap()
        let inspection = app.staticTexts["Lovisagatan 2"].firstMatch
        XCTAssertTrue(inspection.waitForExistence(timeout: 10))
        inspection.tap()
        XCTAssertTrue(app.buttons["inspection.findings"].waitForExistence(timeout: 10))
    }

    private func assertSection(_ section: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts["workspace.section.\(section)"].waitForExistence(timeout: 10), "Expected workspace section \(section)", file: file, line: line)
        XCTAssertTrue(app.buttons["workspace.menu"].isHittable, file: file, line: line)
    }

    private func navigate(to section: String, in app: XCUIApplication) {
        openMenu(in: app)
        chooseMenuSection(section, in: app)
    }

    private func openMenu(in app: XCUIApplication) {
        let menu = app.buttons["workspace.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        XCTAssertTrue(menu.isHittable)
        menu.tap()
        XCTAssertTrue(app.scrollViews["workspace.menu.content"].waitForExistence(timeout: 10))
    }

    private func chooseMenuSection(_ section: String, in app: XCUIApplication) {
        let row = app.buttons["workspace.menu.\(section)"]
        let scroll = app.scrollViews["workspace.menu.content"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        for _ in 0..<5 {
            if row.isHittable { break }
            scroll.swipeUp()
        }
        XCTAssertTrue(row.isHittable, "Menu destination \(section) must be reachable.")
        row.tap()
        XCTAssertTrue(scroll.waitForNonExistence(timeout: 10))
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication, above boundary: () -> CGFloat) {
        for _ in 0..<6 {
            if element.isHittable && element.frame.maxY <= boundary() { break }
            app.scrollViews["page.content"].firstMatch.swipeUp()
        }
    }

    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
