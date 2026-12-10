import Foundation

struct MimerScope: Equatable, Identifiable {
    var projectId: Int? = nil
    var inspectionId: Int? = nil
    var title = "Kontoret"
    var id: String { "\(projectId ?? 0):\(inspectionId ?? 0)" }
    var query: [URLQueryItem] {
        [("project_id", projectId), ("inspection_id", inspectionId)].compactMap { key, value in value.map { URLQueryItem(name: key, value: String($0)) } }
    }
}
struct MimerLine: Decodable, Identifiable {
    let id: Int
    let role: String
    let content: String
    var sources: [String]? = nil
}
struct MimerBudget: Decodable {
    let percent: Int
    let warn: Bool
    let exceeded: Bool
    let resetsAt: String
}
struct MimerHistory: Decodable {
    let messages: [MimerLine]
    let budget: MimerBudget
    let readOnly: Bool
}
struct MimerQuestion: Encodable {
    var requestId = UUID().uuidString
    let message: String
    let projectId: Int?
    let inspectionId: Int?
}
struct MimerReply: Decodable {
    let userMessageId: Int
    let messageId: Int
    let message: String
    let sources: [String]
    let choices: [String]
    let budget: MimerBudget
    let readOnly: Bool
}

extension APIClient {
    func askMimer(spaceID: Int, question: MimerQuestion) async throws -> MimerReply {
        let encoder = JSONEncoder(); encoder.keyEncodingStrategy = .convertToSnakeCase
        var request = URLRequest(url: server.appendingPathComponent("api/mobile/v1/\(spaceID)/mimer/messages"))
        request.httpMethod = "POST"; request.httpBody = try encoder.encode(question); request.timeoutInterval = 300
        request.setValue("application/json", forHTTPHeaderField: "Accept"); request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("sv", forHTTPHeaderField: "Accept-Language")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await session.data(for: request)
        try validate(data: data, response: response)
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(MimerReply.self, from: data)
    }
}
