import Foundation

struct WorkChoice: Codable, Identifiable { let id: String; let name: String; var extra: String? = nil }
struct InspectionWorkState: Decodable {
    let isOverlatelse: Bool
    let canEdit: Bool
    var started: Bool
    let status: String
    let publishing: Bool
    let generationError: String?
    let date: String?
    let dateConfirmed: Bool
    var approved: Bool? = nil
    let roomTypes: [WorkChoice]
    let classifications: [WorkChoice]
    let defaultClassification: String?
    var rooms: [WorkRoom]
    let findings: [WorkFinding]
    let notes: [WorkNote]
}
struct WorkRoom: Decodable, Identifiable {
    let id: Int
    let name: String
    let type: String?
    let section: String?
    let floor: String?
    let status: String?
    let statusNote: String?
    let included: Bool
    let present: Bool
    var nodeId: Int? = nil
    var roomScan: RoomScanData? = nil
    var scanMedia: [RoomScanMedia]? = nil
    var reviewLabel: String {
        switch status { case "no_remarks": "Utan anmärkning"; case "partial": "Delvis besiktigat"; case "not_inspected": "Ej besiktigat"; default: "Ej genomgånget" }
    }
}
struct WorkFinding: Decodable, Identifiable {
    var revision: String? = nil
    var defectCatalogId: Int? = nil
    let id: Int
    let errorGroupId: Int?
    let type: String?
    let position: Int?
    let status: String?
    let note: String
    let stopsWork: Bool
    let requirement: String?
    let amount: Int?
    let investigation: WorkInvestigation?
    let files: [WorkspaceDocument]
}
struct WorkInvestigation: Codable {
    var performedBy: String? = nil
    var dueDate: String? = nil
    var paidBy: String? = nil
}
struct WorkNote: Decodable, Identifiable {
    var revision: String? = nil
    var noteCatalogEntryId: Int? = nil
    var title: String? = nil
    let id: Int
    let errorGroupId: Int
    let text: String
    let status: String
    let statusReason: String?
    let raEnabled: Bool
    let raText: String?
    let ftuEnabled: Bool
    let ftuText: String?
    let ftuStatus: String?
    let showInReport: Bool
    let files: [WorkspaceDocument]
}
struct WorkMutationResponse: Decodable {
    var id: Int? = nil
    var data: SavedID? = nil
    var outcome: String? = nil
    struct SavedID: Decodable { let id: Int }
    var savedID: Int? { id ?? data?.id }
}
struct WorkFindingPayload: Encodable {
    let requestId: String
    let note: String
    let type: String?
    let errorGroupId: Int?
    let status: String
    let stopsWork: Bool
    let requirement: String
    let amount: Int?
    let investigation: WorkInvestigation?
    enum CodingKeys: String, CodingKey { case requestId, note, type, errorGroupId, status, stopsWork, requirement, amount, investigation }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(requestId, forKey: .requestId); try c.encode(note, forKey: .note)
        try c.encode(type, forKey: .type); try c.encode(errorGroupId, forKey: .errorGroupId)
        try c.encode(status, forKey: .status); try c.encode(stopsWork, forKey: .stopsWork); try c.encode(requirement, forKey: .requirement)
        try c.encode(amount, forKey: .amount); try c.encode(investigation, forKey: .investigation)
    }
}
struct WorkNotePayload: Encodable {
    let requestId: String
    let errorGroupId: Int
    let text: String
    let status: String
    let statusReason: String
    let raEnabled: Bool
    let raText: String
    let ftuEnabled: Bool
    let ftuText: String
    let ftuStatus: String
    let showInReport: Bool
}
struct WorkReview: Decodable {
    let hard: [String]
    let warn: [String]
    let locked: Bool
    let publishing: Bool
    let generationError: String?
    let status: String
}
struct WorkFacts: Decodable {
    let building: WorkBuilding?
    let outbuildings: [WorkOutbuilding]
    let weather: WorkWeather?
    let conditions: [WorkChoice]
    let ground: [WorkChoice]
    let roof: [WorkChoice]
}
struct WorkWeather: Decodable {
    let temperature: Int?
    let condition: String?
    let ground: String?
    let roof: String?
    let confirmedAt: String?
}
struct WorkBuilding: Decodable { let fields: [WorkBuildingField]; let filled: Int; let confirmed: Int; let total: Int }
struct WorkOutbuilding: Decodable, Identifiable {
    let key: String; let name: String; let fields: [WorkBuildingField]
    var id: String { key }
}
struct WorkBuildingField: Decodable, Identifiable {
    let name: String
    let label: String
    let multiple: Bool
    let value: String?
    let values: [String]
    let other: String?
    let display: String?
    let confirmed: Bool
    let options: [WorkFieldOption]
    var id: String { name }
}
struct WorkFieldOption: Decodable, Identifiable { let name: String; let label: String; var id: String { name } }
