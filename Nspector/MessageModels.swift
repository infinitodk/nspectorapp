import Foundation

struct MessageAttachment: Decodable, Identifiable {
    let id: Int
    let name: String
    let mime: String
    let size: Int
    var icon: String { mime.hasPrefix("image/") ? "photo" : mime.hasPrefix("video/") ? "video" : "doc.richtext" }
}

struct SMSDelivery: Decodable, Identifiable {
    let id: Int
    let status: String
    let direction: String
    let number: String
    let error: String?
    let parts: Int
    var label: String {
        switch status {
        case "queued": "Köat"
        case "sent": "Skickat"
        case "delivered": "Levererat"
        case "failed": "Misslyckades"
        case "blocked": "Blockerat"
        case "received": "Mottaget"
        default: status
        }
    }
}

struct SMSRecipient: Codable, Identifiable, Hashable {
    let number: String
    let contactId: Int?
    var name: String? = nil
    var `default`: Bool? = nil
    var optedOut: Bool? = nil
    var id: String { number }
}

struct SMSContext: Decodable {
    let enabled: Bool
    let dryRun: Bool
    let defaultChannel: String
    let recipients: [SMSRecipient]
    let pricePerPart: Double
    let maxRecipients: Int
    let extras: SMSExtrasContext?
}
struct SMSExtrasContext: Decodable {
    let signature: String?
    let signatureDefault: Bool?
    let cardLine: String?
}

struct ConversationMessage: Decodable, Identifiable {
    let id: Int
    let body: String
    let author: String
    let isMine: Bool
    let editable: Bool
    let channel: String
    let date: String
    var sort: MessageSorting? = nil
    let files: [MessageAttachment]
    let sms: [SMSDelivery]
}

struct ConversationResponse: Decodable {
    let id: Int
    let kind: String
    let title: String
    let reference: String
    let canSend: Bool
    let sms: SMSContext?
    let messages: [ConversationMessage]
    let hasMore: Bool
}

struct SendMessagePayload: Encodable {
    let requestId: String
    let channel: String
    let body: String
    let recipients: [SMSRecipient]?
    let confirmed: Bool
    let signature: Bool
    let contactCard: Bool
}
struct SendMessageResponse: Decodable { let message: ConversationMessage }
struct UpdatedMessageResponse: Decodable { let data: ConversationMessage }
struct SMSPreview: Decodable {
    let body: String
    let parts: Int
    let recipients: Int
    let cost: Double
    var confirmation: String {
        "\(recipients) mottagare · \(parts) SMS-delar per mottagare\nBeräknad kostnad exkl. moms: \(cost.formatted(.currency(code: "SEK").locale(Locale(identifier: "sv_SE"))))\n\n\(body)"
    }
}

struct ConversationChoice: Decodable, Identifiable {
    let id: Int
    let reference: String
    let address: String?
    let customerName: String?
}

struct PendingAttachment: Identifiable {
    let id: UUID
    let url: URL
    let name: String
    let mime: String
    let size: Int
    init(id: UUID = UUID(), url: URL, name: String, mime: String, size: Int) { self.id = id; self.url = url; self.name = name; self.mime = mime; self.size = size }
}

struct MessageDraft {
    var text = ""
    var files: [PendingAttachment] = []
}

struct MessageSorting: Decodable {
    let smsId: Int
    let reason: String?
    let options: [SortProjectOption]
}
struct SortProjectOption: Decodable, Identifiable {
    let id: Int
    let reference: String
    let address: String?
    let current: Bool
}
struct MoveMessagePayload: Encodable {
    let targetType = "project"
    let targetId: Int
}
struct MoveMessageResult: Decodable { let moved: Bool }
struct LinkedConversationResult: Decodable { let projectId: Int }
