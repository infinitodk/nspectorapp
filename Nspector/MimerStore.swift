import Foundation
import Observation

@MainActor @Observable
final class MimerStore {
    private(set) var scope = MimerScope()
    private(set) var messages: [MimerLine] = []
    private(set) var choices: [String] = []
    private(set) var budget: MimerBudget?
    private(set) var loading = false
    private(set) var sending = false
    private(set) var loaded = false
    private(set) var unavailable = false
    private(set) var error: String?
    private(set) var pendingText: String?
    var text = ""
    var onAuthenticationError: ((Error) -> Void)?
    private var accountKey = ""
    private var generation = UUID()
    private var api: APIClient?
    private var spaceID: Int?
    private var drafts: [String: String] = [:]
    private var retryQuestion: MimerQuestion?
    var canSend: Bool { loaded && !loading && !sending && !unavailable && budget?.exceeded != true && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= 2000 }

    func configure(api: APIClient, userID: Int, spaceID: Int) {
        let key = api.server.absoluteString + "|\(userID)|\(spaceID)"
        guard key != accountKey else { self.api = api; return }
        generation = UUID(); accountKey = key; self.api = api; self.spaceID = spaceID
        scope = MimerScope(); drafts = [:]; text = ""; resetConversation()
    }
    func select(_ scope: MimerScope) {
        guard self.scope != scope else { return }
        drafts[self.scope.id] = text
        generation = UUID(); self.scope = scope; text = drafts[scope.id] ?? ""; resetConversation()
    }
    private func resetConversation() {
        messages = []; choices = []; budget = nil; error = nil; unavailable = false; loaded = false
        loading = false; sending = false; pendingText = nil; retryQuestion = nil
    }
    func load(force: Bool = false) async {
        guard let api, let spaceID, !loading, !sending, force || !loaded else { return }
        let token = generation; loading = true; error = nil
        defer { if token == generation { loading = false } }
        do {
            let response: MimerHistory = try await api.request("\(spaceID)/mimer", query: scope.query)
            guard token == generation, !Task.isCancelled else { return }
            guard response.readOnly else { throw APIError(status: 0, message: "Mimer behöver uppdateras innan den här appversionen kan användas.") }
            messages = response.messages; budget = response.budget; loaded = true; unavailable = false
        } catch { if token == generation && !Task.isCancelled { handle(error) } }
    }
    func send() async {
        guard canSend, let api, let spaceID else { return }
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let question: MimerQuestion
        if let retryQuestion, retryQuestion.message == message, retryQuestion.projectId == scope.projectId, retryQuestion.inspectionId == scope.inspectionId { question = retryQuestion }
        else { question = MimerQuestion(message: message, projectId: scope.projectId, inspectionId: scope.inspectionId) }
        retryQuestion = question; pendingText = message; sending = true; error = nil
        let token = generation
        defer { if token == generation { sending = false; pendingText = nil } }
        do {
            let response = try await api.askMimer(spaceID: spaceID, question: question)
            guard token == generation else { return }
            guard response.readOnly else { throw APIError(status: 0, message: "Mimer behöver uppdateras innan svaret kan visas.") }
            messages.removeAll { $0.id == response.userMessageId || $0.id == response.messageId }
            messages.append(MimerLine(id: response.userMessageId, role: "user", content: message))
            messages.append(MimerLine(id: response.messageId, role: "assistant", content: response.message, sources: response.sources))
            choices = Array(response.choices.prefix(3)); budget = response.budget
            text = ""; drafts[scope.id] = ""; retryQuestion = nil
        } catch { if token == generation { handle(error) } }
    }
    private func handle(_ error: Error) {
        let status = (error as? APIError)?.status
        if status == 404 { unavailable = true; self.error = "Mimer är inte aktiverad för det här kontoret, eller det valda projektet är inte längre tillgängligt." }
        else if FieldNetworkError.isOffline(error) { self.error = "Mimer behöver uppkoppling. Din fråga finns kvar här tills du kan ansluta igen." }
        else { self.error = error.localizedDescription }
        if status == 401 { onAuthenticationError?(error) }
    }
}
