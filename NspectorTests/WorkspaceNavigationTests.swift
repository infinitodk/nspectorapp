import XCTest
import SwiftUI
@testable import Nspector

@MainActor
final class WorkspaceNavigationTests: XCTestCase {
    private func inspection(canOpenProject: Bool = true, canMessage: Bool = true) -> WorkspaceNavigator {
        WorkspaceNavigator(context: WorkspaceContext(kind: .inspection, reference: "B618", address: "Luntmakargatan 63", projectReference: "P89", canOpenProject: canOpenProject, canMessage: canMessage))
    }

    func testMenuSelectionReplacesTheActualAppPathIncludingDeepPages() throws {
        let navigation = inspection()
        let appNavigation = AppNavigationStore()
        appNavigation.open(.inspection(id: 618, spaceID: 1))
        appNavigation.path.append("deep-facts-page")
        XCTAssertEqual(appNavigation.path.count, 2)
        var selectedEntry: AppWorkspaceEntry?
        navigation.onSelect = { section in
            XCTAssertEqual(navigation.section, section)
            selectedEntry = appNavigation.open(.inspection(id: 618, spaceID: 1, section: section))
        }
        XCTAssertTrue(navigation.select(.documents))
        let entry = try XCTUnwrap(selectedEntry)
        XCTAssertEqual(entry.route, .inspection(id: 618, spaceID: 1, section: .documents))
        XCTAssertEqual(appNavigation.path, NavigationPath([entry]))
        XCTAssertEqual(navigation.visibleSection, .documents)
    }

    func testRepeatedWorkspaceJumpsDoNotAccumulateNavigationHistoryAndResetReturnsToTheRoot() {
        let navigation = AppNavigationStore()
        for section in [WorkspaceSection.work, .facts, .documents, .checklists, .review, .work] {
            navigation.path.append("deep-page")
            let entry = navigation.open(.inspection(id: 618, spaceID: 1, section: section))
            XCTAssertEqual(navigation.path.count, 1)
            XCTAssertEqual(entry.route, .inspection(id: 618, spaceID: 1, section: section))
            XCTAssertEqual(navigation.path, NavigationPath([entry]))
        }
        let entry = navigation.open(.project(id: 89, spaceID: 1, section: .inspections))
        XCTAssertEqual(entry.route, .project(id: 89, spaceID: 1, section: .inspections))
        XCTAssertEqual(navigation.path, NavigationPath([entry]))
        navigation.reset()
        XCTAssertTrue(navigation.path.isEmpty)
    }

    func testReopeningTheSameDestinationCreatesANewIdentityAndClearsDeepPages() {
        let navigation = AppNavigationStore()
        let route = AppWorkspaceRoute.inspection(id: 618, spaceID: 1, section: .overview)
        let originalEntry = navigation.open(route)
        navigation.path.append("view-based-work-page")
        XCTAssertEqual(navigation.path.count, 2)

        let reopenedEntry = navigation.open(route)

        XCTAssertNotEqual(originalEntry.id, reopenedEntry.id)
        XCTAssertNotEqual(originalEntry, reopenedEntry)
        XCTAssertEqual(originalEntry.route, reopenedEntry.route)
        XCTAssertEqual(reopenedEntry.route, route)
        XCTAssertEqual(navigation.path, NavigationPath([reopenedEntry]))
        XCTAssertEqual(navigation.path.count, 1)
    }

    func testRestrictedInspectionCannotNavigateToAnUnavailableProjectOrMessages() {
        let navigation = inspection(canOpenProject: false, canMessage: false)
        var received: [WorkspaceSection] = []
        navigation.onSelect = { received.append($0) }
        XCTAssertFalse(navigation.context.sections.contains(.project))
        XCTAssertFalse(navigation.context.sections.contains(.messages))
        XCTAssertFalse(navigation.select(.project))
        XCTAssertFalse(navigation.select(.messages))
        XCTAssertEqual(navigation.section, .overview)
        XCTAssertTrue(received.isEmpty)
    }

    func testOnlyValidatedSelectionsCallTheParentRouterAndLeaveTheCurrentPathOtherwise() {
        let navigation = inspection(canOpenProject: false)
        let appNavigation = AppNavigationStore()
        let initialRoute = AppWorkspaceRoute.inspection(id: 618, spaceID: 1, section: .work)
        let initialEntry = appNavigation.open(initialRoute)
        var received: [WorkspaceSection] = []
        navigation.onSelect = { section in
            received.append(section)
            appNavigation.open(.inspection(id: 618, spaceID: 1, section: section))
        }
        XCTAssertFalse(navigation.select(.project))
        XCTAssertEqual(appNavigation.path, NavigationPath([initialEntry]))
        XCTAssertTrue(navigation.select(.documents))
        XCTAssertEqual(received, [.documents])
        XCTAssertEqual(appNavigation.path.count, 1)
    }

    func testProjectMenuContainsOnlyProjectDestinationsAndEnforcesItsOwnPermissions() {
        let navigation = WorkspaceNavigator(context: WorkspaceContext(kind: .project, reference: "P89", address: "Lovisa", canMessage: true))
        XCTAssertEqual(navigation.context.sections, [.overview, .inspections, .parties, .documents, .messages])
        XCTAssertFalse(navigation.select(.review))
        XCTAssertFalse(navigation.select(.work))
        XCTAssertTrue(navigation.select(.messages))
        XCTAssertEqual(navigation.visibleSection, .messages)
        navigation.context.canMessage = false
        XCTAssertFalse(navigation.select(.messages))
    }
}
