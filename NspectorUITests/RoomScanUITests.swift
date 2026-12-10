import XCTest

final class RoomScanUITests: XCTestCase {
    func testSavedRoomCanBeExploredIn3DAndPlanAndItsNarratedVideoCanBePlayed() {
        let app = XCUIApplication()
        app.launchEnvironment["NSPECTOR_UI_TESTING"] = "1"
        app.launchEnvironment["NSPECTOR_TEST_ROOMSCAN"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["login.email"].waitForExistence(timeout: 10)); app.buttons["login.email"].tap()
        let email = app.textFields["login.email.field"]; XCTAssertTrue(email.waitForExistence(timeout: 10))
        email.tap(); email.typeText("ios@example.com")
        let password = app.secureTextFields["login.password.field"]; password.tap(); password.typeText("test-password\n")
        XCTAssertTrue(app.buttons["tab.inspections"].waitForExistence(timeout: 10)); app.buttons["tab.inspections"].tap()
        let inspection = app.staticTexts["Lovisagatan 2"].firstMatch; XCTAssertTrue(inspection.waitForExistence(timeout: 10)); inspection.tap()
        XCTAssertTrue(app.buttons["inspection.findings"].waitForExistence(timeout: 10)); app.buttons["inspection.findings"].tap()
        XCTAssertTrue(app.buttons["work.rooms"].waitForExistence(timeout: 10)); app.buttons["work.rooms"].tap()
        app.buttons["Skyddsrumsdel"].tap()
        XCTAssertTrue(app.buttons["work.scan-room"].waitForExistence(timeout: 10)); app.buttons["work.scan-room"].tap()
        let modes = app.segmentedControls["roomscan.mode"]
        XCTAssertTrue(modes.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "roomscan.model").firstMatch.waitForExistence(timeout: 10))
        capture("29-saved-room-3d", app: app)
        modes.buttons["Plan & mått"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "roomscan.plan").firstMatch.waitForExistence(timeout: 10))
        capture("30-saved-room-plan", app: app)
        modes.buttons["3D-rum"].tap()
        let play = app.buttons["roomscan.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        for _ in 0..<4 { if play.isHittable { break }; app.scrollViews["roomscan.content"].swipeUp() }
        play.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "roomscan.player").firstMatch.waitForExistence(timeout: 10))
        capture("31-room-video-playback", app: app)
        app.navigationBars["Rumsfilm"].buttons["Stäng"].tap()
        XCTAssertTrue(app.buttons["roomscan.play"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
    }
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
