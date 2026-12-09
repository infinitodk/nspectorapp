import Foundation
import Observation

@MainActor @Observable
final class ConversationStore {
    var conversation: ConversationResponse?
    var messages: [ConversationMessage] = []
    var draft = MessageDraft()
    var channel = "portal"
    var recipients: [SMSRecipient] = []
    var signature = false
    var contactCard = false
    var isLoading = false
    var isLoadingOlder = false
    var isSending = false
    var error: String?
    var hasMore = false
    var preview: SMSPreview?
    private var requestID = UUID().uuidString
    private var initialized = false

    func draftChanged() { requestID = UUID().uuidString; preview = nil }

    func load(api: APIClient, path: String, older: Bool = false) async throws {
        guard older ? !isLoadingOlder : !isLoading else { return }
        if older { isLoadingOlder = true } else { isLoading = true }
        defer { if older { isLoadingOlder = false } else { isLoading = false } }
        let before = older ? messages.first?.id : nil
        let result: ConversationResponse = try await api.request(path, query: before.map { [URLQueryItem(name: "before_id", value: String($0))] } ?? [])
        try Task.checkCancellation()
        conversation = result
        if !older && initialized && result.hasMore && !messages.isEmpty && !result.messages.contains(where: { incoming in messages.contains(where: { $0.id == incoming.id }) }) {
            messages = []
            hasMore = true
        }
        var merged = Dictionary(uniqueKeysWithValues: messages.map { ($0.id, $0) })
        for message in result.messages { merged[message.id] = message }
        messages = merged.values.sorted { $0.id < $1.id }
        if older || !initialized { hasMore = result.hasMore }
        if !initialized {
            channel = result.kind == "phone_thread" ? "sms" : result.sms?.enabled == true ? result.sms?.defaultChannel ?? "portal" : "portal"
            recipients = result.sms?.recipients.filter { $0.default == true && $0.optedOut != true } ?? []
            signature = result.sms?.extras?.signatureDefault ?? false
            initialized = true
        }
    }

    var canSend: Bool {
        guard conversation?.canSend == true, !isSending, draft.text.count <= 1000 else { return false }
        if channel == "sms" {
            return conversation?.sms?.enabled == true && !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !recipients.isEmpty && draft.files.isEmpty
        }
        return !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !draft.files.isEmpty
    }

    private var payload: SendMessagePayload {
        SendMessagePayload(requestId: requestID, channel: channel, body: draft.text, recipients: channel == "sms" ? recipients : nil, confirmed: true, signature: signature, contactCard: contactCard)
    }

    func previewSMS(api: APIClient, path: String) async throws {
        isSending = true
        defer { isSending = false }
        preview = try await api.json(path + "/preview", body: payload)
    }

    @discardableResult
    func send(api: APIClient, path: String) async throws -> ConversationMessage {
        isSending = true; error = nil
        defer { isSending = false }
        let result: SendMessageResponse
        if draft.files.isEmpty { result = try await api.json(path, body: payload) }
        else { result = try await api.uploadMessage(path, payload: payload, files: draft.files) }
        messages.removeAll { $0.id == result.message.id }
        messages.append(result.message)
        messages.sort { $0.id < $1.id }
        for file in draft.files { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        draft = MessageDraft()
        draftChanged()
        if result.message.sms.contains(where: { ["blocked", "failed"].contains($0.status) }) {
            error = "SMS-utskicket innehåller blockerade eller misslyckade mottagare. Se leveransstatus i meddelandet."
        }
        return result.message
    }

    func update(api: APIClient, path: String, message: ConversationMessage, text: String) async throws {
        let updated: UpdatedMessageResponse = try await api.request(path + "/comments/\(message.id)", method: "PATCH", body: ["body": text])
        if let index = messages.firstIndex(where: { $0.id == message.id }) { messages[index] = updated.data }
    }

    func delete(api: APIClient, path: String, message: ConversationMessage) async throws {
        _ = try await api.send(path + "/comments/\(message.id)", method: "DELETE")
        messages.removeAll { $0.id == message.id }
    }

    func removeFile(_ file: PendingAttachment) {
        draft.files.removeAll { $0.id == file.id }
        try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
        draftChanged()
    }
}
