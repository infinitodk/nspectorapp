import Foundation

struct ProjectDetails: Decodable { let data: ProjectOverview }
struct ProjectOverview: Decodable {
    let id: Int
    let reference: String
    let address: String?
    let customer: String?
    let status: String
    let inspector: String?
    let city: String?
    let zip: String?
    let inspectionsCount: Int
    let documentsCount: Int
    let canViewParties: Bool
    let parties: [ProjectParty]?
    let team: [WorkspaceMember]
    var statusLabel: String { Project.label(for: status) }
}
struct ProjectParty: Decodable, Identifiable {
    let id: String
    let name: String
    let role: String
    let email: String?
    let phone: String?
    var roleLabel: String {
        switch role {
        case "customer", "client": "Uppdragsgivare"
        case "contractor": "Entreprenör"
        case "owner": "Fastighetsägare"
        case "contact": "Kontaktperson"
        case "buyer": "Köpare"
        case "seller": "Säljare"
        default: role
        }
    }
    func url(scheme: String, value: String?) -> URL? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.path = scheme == "tel" ? value.filter { $0.isNumber || $0 == "+" } : value
        return components.url
    }
}
struct WorkspaceMember: Decodable, Identifiable {
    let id: Int
    let name: String
    let role: String
}
struct WorkspaceDocument: Decodable, Identifiable {
    let id: Int
    let name: String
    let mime: String?
    let size: Int
    let type: String?
    let date: String?
    var subtitle: String {
        [type == "report" ? "Utlåtande" : "Dokument", size > 0 ? ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file) : nil].compactMap { $0 }.joined(separator: " · ")
    }
}
struct ChecklistsResponse: Decodable {
    let canEdit: Bool
    let templates: [ChecklistChoice]
    let checklists: [InspectionChecklist]
}
struct ChecklistChoice: Decodable, Identifiable {
    let id: Int
    let name: String
    let itemsCount: Int
}
struct InspectionChecklist: Decodable, Identifiable {
    let id: Int
    let templateId: Int
    let name: String
    let status: String
    let items: [ChecklistPoint]
    var checkedCount: Int { items.filter { $0.result != "unchecked" }.count }
}
struct ChecklistPoint: Decodable, Identifiable {
    let id: Int
    let label: String
    let section: String?
    let result: String
    let note: String?
    let errorId: Int?
}
struct SavedResponse: Decodable { let saved: Bool }
struct StartChecklist: Encodable { let checklistTemplateId: Int }
struct UpdateChecklistPoint: Encodable {
    let checklistItemId: Int
    let result: String
    let note: String
}

extension FindingsResponse {
    func roomIDs(in root: Int) -> Set<Int> {
        var result: Set<Int> = [root]
        var pending = [root]
        while let parent = pending.popLast() {
            for room in rooms where room.parentId == parent && !result.contains(room.id) {
                result.insert(room.id); pending.append(room.id)
            }
        }
        return result
    }
    func findings(in room: Int?) -> [Finding] {
        guard let room else { return findings }
        let ids = roomIDs(in: room)
        return findings.filter { $0.nodeId.map(ids.contains) == true }
    }
    func notes(in room: Int?) -> [InspectionNote] {
        guard let room else { return notes }
        let ids = roomIDs(in: room)
        let groups = Set(rooms.filter { ids.contains($0.id) }.compactMap(\.errorGroupId))
        return notes.filter { $0.errorGroupId.map(groups.contains) == true }
    }
    func path(for room: Room) -> String {
        var names: [String] = []
        var seen: Set<Int> = [room.id]
        var parent = room.parentId
        while let id = parent, !seen.contains(id), let room = rooms.first(where: { $0.id == id }) {
            seen.insert(id); names.insert(room.name, at: 0); parent = room.parentId
        }
        return names.isEmpty ? room.type.capitalized : names.joined(separator: " › ")
    }
}
