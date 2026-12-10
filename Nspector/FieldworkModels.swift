import Foundation
import CryptoKit

struct FieldFile: Codable, Identifiable, Equatable {
    let id: UUID
    let name: String
    let mime: String
    let size: Int
    let relativePath: String
}

struct FieldDraft: Codable, Identifiable, Equatable {
    var id = UUID()
    var requestId = UUID().uuidString
    var path: String
    var kind: String
    var savedId: Int?
    var revision: String?
    var room = 0
    var text = ""
    var classification = ""
    var status = "open"
    var reason = ""
    var risk = false
    var riskText = ""
    var investigation = false
    var investigationText = ""
    var ftuStatus = "proposed"
    var showInReport = true
    var stopsWork = false
    var requirement = ""
    var amount = ""
    var performedBy = ""
    var dueDate = ""
    var paidBy = ""
    var defectCatalogId: Int?
    var noteCatalogEntryId: Int?
    var title: String?
    var photos: [FieldFile] = []
    var baseline = ""
    var updatedAt = Date()
    var key: String { path + "|" + kind + "|" + (savedId.map(String.init) ?? "new-\(room)") }
    var digest: String {
        var copy = self; copy.baseline = ""; copy.updatedAt = .distantPast
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        return Self.hash((try? encoder.encode(copy)) ?? Data())
    }
    var hasChanges: Bool { digest != baseline }
    var isValid: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= (kind == "notes" ? 5000 : 10000)
        && (kind != "notes" || (room != 0 && (!risk || !riskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) && (status == "noted" || !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)))
        && reason.count <= 2000 && riskText.count <= 5000 && investigationText.count <= 5000
        && requirement.count <= 1000 && performedBy.count <= 255 && paidBy.count <= 255
        && (dueDate.isEmpty || Self.validDate(dueDate))
        && (amount.isEmpty || Int(amount).map { $0 >= 0 && $0 <= 1_000_000_000 } == true)
    }
    private static func validDate(_ value: String) -> Bool {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy-MM-dd"; formatter.isLenient = false
        return value.count == 10 && formatter.date(from: value).map { formatter.string(from: $0) == value } == true
    }
    mutating func markBaseline() { baseline = digest }
    static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    func payload(roomID: Int) throws -> Data {
        var values: [String: Any] = ["request_id": requestId, "error_group_id": roomID == 0 ? NSNull() : roomID]
        if savedId != nil, let revision { values["expected_revision"] = revision }
        if kind == "notes" {
            values.merge(["text": text, "status": status, "status_reason": reason, "ra_enabled": risk, "ra_text": riskText, "ftu_enabled": investigation, "ftu_text": investigationText, "ftu_status": ftuStatus, "show_in_report": showInReport, "note_catalog_entry_id": noteCatalogEntryId as Any? ?? NSNull(), "title": title as Any? ?? NSNull()]) { _, new in new }
        } else {
            values.merge(["note": text, "type": classification.isEmpty ? NSNull() : classification, "status": status, "stops_work": stopsWork, "requirement": requirement, "amount": Int(amount) as Any? ?? NSNull(), "defect_catalog_id": defectCatalogId as Any? ?? NSNull()]) { _, new in new }
            values["investigation"] = performedBy.isEmpty && dueDate.isEmpty && paidBy.isEmpty ? NSNull() : ["performed_by": performedBy, "due_date": dueDate.isEmpty ? NSNull() as Any : dueDate, "paid_by": paidBy]
        }
        return try JSONSerialization.data(withJSONObject: values, options: .sortedKeys)
    }
}

struct FieldJob: Codable, Identifiable {
    enum Kind: String, Codable { case entry, room, roomStatus, start, scan }
    var id = UUID()
    var path: String
    var kind: Kind
    var draft: FieldDraft?
    var roomID: Int?
    var body: Data?
    var files: [FieldFile] = []
    var fileKinds: [String: String] = [:]
    var captureId: String?
    var baseRoomRevision: String?
    var remoteID: Int?
    var textCommitted = false
    var attempted = false
    var blocked = false
    var error: String?
    var errorStatus: Int?
    var createdAt = Date()
    var title: String { draft?.text ?? (kind == .room ? "Nytt rum" : kind == .scan ? "Rumsskanning och film" : kind == .start ? "Starta besiktning" : "Bedömning av rum") }
}
struct FieldCacheRecord: Codable { let data: Data; let date: Date }
struct FieldLibrary: Codable {
    var entries: [FieldTemplate]
    var favorites: [Int]
    var recents: [Int]
    var phrases: [FieldTemplate]
    var downloadedAt = Date()
}
struct FieldTemplate: Codable, Identifiable {
    let id: String
    var defectCatalogId: Int? = nil
    var noteCatalogEntryId: Int? = nil
    var title: String
    var text: String
    var category: String? = nil
    var reference: String? = nil
    var section: String? = nil
    var room: String? = nil
    var raEnabled: Bool? = nil
    var raText: String? = nil
    var ftuEnabled: Bool? = nil
    var ftuText: String? = nil
    var status: String? = nil
    func matches(_ query: String) -> Bool {
        let source = [title, text, category, reference, room].compactMap { $0 }.joined(separator: " ").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "sv_SE"))
        return query.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "sv_SE")).split(whereSeparator: \.isWhitespace).allSatisfy { source.contains($0) }
    }
    func applying(to source: FieldDraft) -> FieldDraft {
        var draft = source; draft.text = text; draft.defectCatalogId = defectCatalogId; draft.noteCatalogEntryId = noteCatalogEntryId
        if source.kind == "notes" { draft.title = title; draft.risk = raEnabled ?? false; draft.riskText = raText ?? ""; draft.investigation = ftuEnabled ?? false; draft.investigationText = ftuText ?? ""; draft.status = status ?? "noted" }
        return draft
    }
}
struct FieldLibraryPage: Decodable { let data: [FieldTemplate]; let meta: PageMeta; let favorites: [Int]; let recents: [Int]; let phrases: [FieldTemplate] }
struct FieldCaptureDraft: Codable {
    var path: String
    var roomID: Int
    var captureId: String
    var scan: RoomScanData?
    var files: [FieldFile]
    var fileKinds: [String: String]
    var baseRevision: String
    var key: String { path + "|\(roomID)" }
}
struct FieldArchive: Codable {
    var version = 1
    var cache: [String: FieldCacheRecord] = [:]
    var drafts: [String: FieldDraft] = [:]
    var jobs: [FieldJob] = []
    var roomMappings: [String: Int] = [:]
    var libraryPaths: [String] = []
    var packs: [String: FieldCacheRecord] = [:]
    var captures: [String: FieldCaptureDraft] = [:]
}
struct FieldSessionSnapshot: Codable {
    let user: Account
    let spaces: [Workspace]
    let selectedSpace: Workspace?
    let fingerprint: String
}

enum FieldNetworkError {
    static func isOffline(_ error: Error) -> Bool {
        guard let error = error as? URLError else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed].contains(error.code)
    }
}
