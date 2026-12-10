import Foundation

struct APIError: LocalizedError {
    let status: Int
    let message: String
    var errorDescription: String? { message }
}

struct APIClient {
    let server: URL
    var token: String?
    var session: URLSession = .shared
    var fieldwork: FieldworkStore? = nil
    var fieldworkScope: UUID? = nil

    static func serverURL(_ value: String) throws -> URL {
        guard let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else {
            throw APIError(status: 0, message: "Ange en giltig serveradress med https:// utan sökväg.")
        }
        return url
    }

    func request<T: Decodable>(_ path: String, method: String = "GET", body: [String: String]? = nil, query: [URLQueryItem] = []) async throws -> T {
        let data = try await send(path, method: method, body: body, query: query)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do { return try decoder.decode(T.self, from: data) }
        catch { throw APIError(status: 0, message: "Serverns svar kunde inte läsas. Kontrollera att mobil-API:t är installerat.") }
    }

    func send(_ path: String, method: String = "GET", body: [String: String]? = nil, query: [URLQueryItem] = []) async throws -> Data {
        var components = URLComponents(url: server.appendingPathComponent("api/mobile/v1/" + path), resolvingAgainstBaseURL: false)!
        components.queryItems = query.isEmpty ? nil : query
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("sv", forHTTPHeaderField: "Accept-Language")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        if method == "GET", let fieldwork, await fieldwork.lease == fieldworkScope, await fieldwork.networkUnavailable, let saved = await fieldwork.cached(path, query: query) { return saved.data }
        do {
            let (data, response) = try await session.data(for: request)
            try validate(data: data, response: response)
            if method == "GET", let fieldwork, await fieldwork.lease == fieldworkScope { try? await fieldwork.record(data, path: path, query: query) }
            return data
        } catch {
            if method == "GET", FieldNetworkError.isOffline(error), let fieldwork, await fieldwork.lease == fieldworkScope {
                await fieldwork.usedOfflineCopy()
                if let saved = await fieldwork.cached(path, query: query) { return saved.data }
            }
            throw error
        }
    }
    func validate(data: Data, response: URLResponse) throws {
        guard let response = response as? HTTPURLResponse else { throw APIError(status: 0, message: "Servern svarade inte.") }
        guard (200..<300).contains(response.statusCode) else {
            let payload = try? JSONDecoder().decode(ServerError.self, from: data)
            let message = switch response.statusCode {
            case 401: "Din session har gått ut. Logga in igen."
            case 403: "Du saknar behörighet att visa detta."
            case 429: payload?.message ?? "För många försök. Vänta en stund och försök igen."
            default: payload?.errors?.values.sorted(by: { $0.joined() < $1.joined() }).first?.first ?? payload?.message ?? "Något gick fel (\(response.statusCode))."
            }
            throw APIError(status: response.statusCode, message: message)
        }
    }

}

private struct ServerError: Decodable {
    let message: String?
    let errors: [String: [String]]?
}

extension APIClient {
    func fieldJSON<T: Decodable>(_ path: String, method: String, data: Data) async throws -> T {
        var request = URLRequest(url: server.appendingPathComponent("api/mobile/v1/" + path))
        request.httpMethod = method; request.httpBody = data; request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept"); request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (bytes, response) = try await session.data(for: request)
        try validate(data: bytes, response: response)
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: bytes)
    }
}
