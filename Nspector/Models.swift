import Foundation

struct Account: Codable, Equatable {
    let id: Int
    let name: String
    let email: String
}

struct Workspace: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
}

struct SessionResponse: Decodable {
    let token: String?
    let user: Account
    let spaces: [Workspace]
}

struct Inspection: Decodable, Identifiable {
    let id: Int
    let name: String
    let reference: String
    let status: String
    let date: String?
    let displayDate: String?
    let address: String?
    let city: String?
    let inspector: String?
    let errorsCount: Int
    var roomsCount: Int? = nil
    var imagesCount: Int? = nil
    var isApproved: Bool? = nil
    var reportPublished: Bool? = nil
    var errorsShared: Bool? = nil
    var projectReference: String? = nil
    var customer: String? = nil
    var webUrl: URL? = nil

    var projectId: Int? = nil
    var canViewProject: Bool? = nil
    var canEdit: Bool? = nil
    var canViewParties: Bool? = nil
    var duration: Int? = nil
    var documentsCount: Int? = nil
    var checklistsCount: Int? = nil
    var parties: [ProjectParty]? = nil
    var team: [WorkspaceMember]? = nil

    var shortDate: String {
        guard let displayDate else { return "Ej bokad" }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "Europe/Stockholm")
        parser.dateFormat = "yyyy-MM-dd HH:mm"
        guard let parsed = parser.date(from: displayDate) else { return displayDate }
        parser.locale = Locale(identifier: "sv_SE")
        parser.dateFormat = "d MMM"
        return parser.string(from: parsed)
    }

    var statusLabel: String {
        switch status {
        case "draft", "new": "Ej bokad"
        case "planned": "Föreslagen"
        case "scheduled": "Bokad"
        case "completed": "Genomförd"
        case "archived": "Arkiverad"
        case "canceled": "Avbokad"
        default: status
        }
    }
}

struct PagedResponse<Element: Decodable>: Decodable {
    let data: [Element]
    let meta: PageMeta
}
typealias InspectionPage = PagedResponse<Inspection>

struct PageMeta: Decodable {
    let currentPage: Int
    let lastPage: Int
    let total: Int
}

struct InspectionDetail: Decodable { let data: Inspection }

struct SavedSession: Codable {
    let server: URL
    let token: String
}

extension Account {
    var initials: String { name.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined() }
    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
}

struct Dashboard: Decodable {
    let plannedCount: Int
    let newProjectsCount: Int
    let pendingCount: Int
    let today: [Inspection]
    let pending: [Inspection]
}

struct Project: Decodable, Identifiable {
    let id: Int
    let reference: String
    let address: String?
    let customer: String?
    let status: String
    let inspector: String?
    let webUrl: URL
    var statusLabel: String { Self.label(for: status) }
    static func label(for status: String) -> String {
        switch status {
        case "new": "Nytt"
        case "planned": "Planerat"
        case "active": "Aktivt"
        case "confirmed": "Bekräftat"
        case "completed": "Slutfört"
        case "archived": "Arkiverat"
        case "canceled": "Avbokat"
        case "paused": "Pausat"
        case "pending": "Väntande"
        case "awaiting_agreement": "Väntar på avtal"
        case "expired": "Förfallet"
        default: status
        }
    }
}

struct MessageThread: Decodable, Identifiable {
    let id: Int
    let reference: String
    let address: String?
    let author: String
    let preview: String
    let date: String?
    let waiting: Bool
    let unread: Bool
    let webUrl: URL?
    var kind: String? = nil
    var initials: String { author.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined() }
}

struct Room: Decodable, Identifiable {
    let id: Int
    let name: String
    let parentId: Int?
    let type: String
    var errorGroupId: Int? = nil
}

struct Finding: Decodable, Identifiable {
    let id: Int
    let nodeId: Int?
    let type: String?
    let position: Int?
    let status: String?
    let note: String
}

struct InspectionNote: Decodable, Identifiable {
    let id: Int
    let room: String?
    let text: String
    let status: String
    var errorGroupId: Int? = nil
}

struct FindingsResponse: Decodable {
    let rooms: [Room]
    let findings: [Finding]
    let notes: [InspectionNote]
    let webUrl: URL
}
