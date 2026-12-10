import XCTest
@testable import Nspector

@MainActor
final class WorkspaceDetailTests: XCTestCase {
    private var decoder: JSONDecoder {
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase; return decoder
    }
    func testRestrictedInspectionCanDecodeWithoutProjectAccessOrParties() throws {
        let json = #"{"id":1,"name":"Slutbesiktning","reference":"B1","status":"planned","errors_count":0,"project_id":null,"can_view_project":false,"can_view_parties":false,"team":[],"documents_count":0}"#
        let inspection = try decoder.decode(Inspection.self, from: Data(json.utf8))
        XCTAssertNil(inspection.projectId)
        XCTAssertEqual(inspection.canViewProject, false)
        XCTAssertNil(inspection.parties)
    }
    func testRoomFilteringIncludesDescendantsAndHandlesCycles() throws {
        let json = #"{"rooms":[{"id":1,"name":"Hus","type":"building","parent_id":3},{"id":2,"name":"Våning","type":"floor","parent_id":1},{"id":3,"name":"Badrum","type":"room","parent_id":2,"error_group_id":30},{"id":4,"name":"Garage","type":"room","parent_id":null,"error_group_id":40}],"findings":[{"id":1,"node_id":3,"note":"Spricka"},{"id":2,"node_id":4,"note":"Dörr"}],"notes":[{"id":1,"room":"Badrum","error_group_id":30,"text":"Begränsad åtkomst","status":"partial"},{"id":2,"room":"Garage","error_group_id":40,"text":"Notering","status":"noted"}],"web_url":"https://example.com"}"#
        let response = try decoder.decode(FindingsResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.findings(in: 1).map(\.id), [1])
        XCTAssertEqual(response.findings(in: nil).count, 2)
        XCTAssertEqual(response.roomIDs(in: 1), [1, 2, 3])
        XCTAssertEqual(response.notes(in: 1).map(\.id), [1])
        XCTAssertEqual(response.notes(in: nil).count, 2)
        XCTAssertEqual(response.path(for: response.rooms[2]), "Hus › Våning")
    }
    func testChecklistStartsSavesAndCompletesThroughTransport() async throws {
        let client = APIClient(server: URL(string: "https://example.com")!, token: "test", session: TestNetwork.session)
        let store = InspectionChecklistStore()
        let path = "1/inspections/189/checklists"
        try await store.load(api: client, path: path)
        XCTAssertTrue(store.response!.checklists.isEmpty)
        try await store.save(api: client, path: path, endpoint: "", body: StartChecklist(checklistTemplateId: 1))
        XCTAssertEqual(store.response?.checklists.first?.checkedCount, 0)
        try await store.save(api: client, path: path, endpoint: "/1/entries", method: "PATCH", body: UpdateChecklistPoint(checklistItemId: 1, result: "failed", note: "På plats"))
        XCTAssertEqual(store.response?.checklists.first?.checkedCount, 1)
        XCTAssertEqual(store.response?.checklists.first?.items.first?.note, "På plats")
        XCTAssertEqual(store.response?.checklists.first?.items.first?.errorId, 3)
        try await store.save(api: client, path: path, endpoint: "/1/complete", body: [String: String]())
        XCTAssertEqual(store.response?.checklists.first?.status, "completed")
        XCTAssertFalse(store.saving)
    }
    func testProjectAndDocumentsDecodeAndPhoneURLIsNormalized() async throws {
        let client = APIClient(server: URL(string: "https://example.com")!, token: "test", session: TestNetwork.session)
        let project: ProjectDetails = try await client.request("1/projects/89")
        XCTAssertEqual(project.data.inspectionsCount, 1)
        XCTAssertEqual(project.data.team.count, 2)
        XCTAssertEqual(project.data.parties?.first?.roleLabel, "Uppdragsgivare")
        let documents: PagedResponse<WorkspaceDocument> = try await client.request("1/projects/89/documents")
        XCTAssertEqual(documents.data.first?.name, "Planritning.pdf")
        let party = ProjectParty(id: "1", name: "Anna", role: "customer", email: nil, phone: "+46 (70) 111 22 33")
        XCTAssertEqual(party.url(scheme: "tel", value: party.phone)?.absoluteString, "tel:+46701112233")
        XCTAssertNil(party.url(scheme: "mailto", value: nil))
    }
}
