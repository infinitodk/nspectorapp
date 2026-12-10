import XCTest
@testable import Nspector

@MainActor
final class MimerTests: XCTestCase {
    private var api: APIClient!
    override func setUp() async throws {
        let configuration = URLSessionConfiguration.ephemeral; configuration.protocolClasses = [MimerProtocol.self]
        api = APIClient(server: URL(string: "https://example.com")!, token: "mimer-token", session: URLSession(configuration: configuration))
        MimerProtocol.handler = { _ in .json(Self.history) }
    }
    override func tearDown() async throws { api.session.invalidateAndCancel(); MimerProtocol.handler = nil }
    private func model() -> MimerStore {
        let model = MimerStore(); model.configure(api: api, userID: 1, spaceID: 1); return model
    }
    func testNativeTabAndExistingBrandAssetsAreAvailable() {
        XCTAssertEqual(AppTab.allCases.map(\.rawValue), ["overview", "inspections", "mimer", "projects", "messages"])
        XCTAssertEqual(AppTab.mimer.title, "Mimer")
        XCTAssertNotNil(UIImage(named: "MimerReady")); XCTAssertNotNil(UIImage(named: "MimerWorking"))
    }
    func testLoadsPersonalHistoryAndSendsBearerTokenAndChosenContext() async throws {
        let model = model(); model.select(MimerScope(projectId: 7, inspectionId: 8, title: "B8"))
        var payload: [String: Any] = [:]
        MimerProtocol.handler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer mimer-token")
            if request.httpMethod == "GET" {
                XCTAssertTrue(request.url!.absoluteString.contains("project_id=7")); XCTAssertTrue(request.url!.absoluteString.contains("inspection_id=8"))
                return .json(Self.history)
            }
            payload = try! JSONSerialization.jsonObject(with: MimerProtocol.body(request)) as! [String: Any]
            return .json(Self.reply)
        }
        await model.load(); model.text = " Vilka fel återstår? "; await model.send()
        XCTAssertEqual(payload["project_id"] as? Int, 7); XCTAssertEqual(payload["inspection_id"] as? Int, 8)
        XCTAssertEqual(payload["message"] as? String, "Vilka fel återstår?")
        XCTAssertNotNil(UUID(uuidString: payload["request_id"] as! String))
        XCTAssertEqual(model.messages.map(\.role), ["user", "assistant"]); XCTAssertEqual(model.messages[1].sources, ["Fellistan"])
        XCTAssertEqual(model.choices, ["Visa projektet"]); XCTAssertEqual(model.text, "")
    }
    func testInterruptedAnswerKeepsDraftAndReusesRequestIDOnRetry() async {
        let model = model(); var attempts = 0; var ids: [String] = []
        MimerProtocol.handler = { request in
            if request.httpMethod == "GET" { return .json(Self.history) }
            attempts += 1
            let body = try! JSONSerialization.jsonObject(with: MimerProtocol.body(request)) as! [String: Any]
            ids.append(body["request_id"] as! String)
            return attempts == 1 ? .failure(URLError(.networkConnectionLost)) : .json(Self.reply)
        }
        await model.load(); model.text = "Min fråga"; await model.send()
        XCTAssertEqual(model.text, "Min fråga"); XCTAssertTrue(model.messages.isEmpty); XCTAssertNotNil(model.error)
        await model.send()
        XCTAssertEqual(ids.count, 2); XCTAssertEqual(ids[0], ids[1]); XCTAssertEqual(model.messages.count, 2)
        model.text = "Min fråga"; await model.send(); XCTAssertNotEqual(ids[1], ids[2])
    }
    func testOfficeAndContextChangesClearAnswersAndKeepDraftsWithinTheirOwnScope() async {
        let model = model(); await model.load(); model.text = "Kontorets utkast"
        model.select(MimerScope(projectId: 7, title: "P7")); XCTAssertEqual(model.text, ""); XCTAssertFalse(model.loaded)
        await model.load(); model.text = "Projektets utkast"
        model.select(MimerScope()); XCTAssertEqual(model.text, "Kontorets utkast")
        model.configure(api: api, userID: 1, spaceID: 2)
        XCTAssertTrue(model.messages.isEmpty); XCTAssertEqual(model.text, ""); XCTAssertEqual(model.scope, MimerScope())
    }
    func testDelayedResponseCannotAppearInAnotherOfficesConversation() async {
        let model = model(); await model.load(); model.text = "Gammal fråga"
        let received = expectation(description: "AI request received"); let release = DispatchSemaphore(value: 0)
        MimerProtocol.handler = { _ in received.fulfill(); release.wait(); return .json(Self.reply) }
        let task = Task { await model.send() }
        await fulfillment(of: [received], timeout: 3)
        model.configure(api: api, userID: 2, spaceID: 2); release.signal(); await task.value
        XCTAssertTrue(model.messages.isEmpty); XCTAssertEqual(model.text, ""); XCTAssertNil(model.error)
    }
    func testLimitsFailuresAndDisabledOfficesDoNotDiscardTheQuestion() async {
        let model = model(); await model.load(); model.text = String(repeating: "a", count: 2001)
        XCTAssertFalse(model.canSend); model.text = "Hjälp mig"
        MimerProtocol.handler = { _ in .json(["message": "Månadens AI-utrymme är förbrukat."], status: 429) }
        await model.send(); XCTAssertEqual(model.error, "Månadens AI-utrymme är förbrukat."); XCTAssertEqual(model.text, "Hjälp mig")
        MimerProtocol.handler = { _ in .json(["message": "Unavailable"], status: 404) }
        await model.load(force: true); XCTAssertTrue(model.unavailable); XCTAssertFalse(model.canSend)
    }
    func testAuthenticationFailureIsForwardedAndUnrestrictedResponsesAreNotPresented() async {
        let model = model(); var expired = false
        model.onAuthenticationError = { _ in expired = true }
        MimerProtocol.handler = { _ in .json(["message": "Expired"], status: 401) }
        await model.load(); XCTAssertTrue(expired); XCTAssertFalse(model.loaded)
        var history = Self.history; history["read_only"] = false
        MimerProtocol.handler = { _ in .json(history) }
        await model.load(); XCTAssertFalse(model.loaded); XCTAssertTrue(model.messages.isEmpty)
    }
    nonisolated private static var budget: [String: Any] { ["percent": 0, "warn": false, "exceeded": false, "resets_at": "2027-01-01"] }
    nonisolated private static var history: [String: Any] { ["messages": [], "budget": budget, "read_only": true] }
    nonisolated private static var reply: [String: Any] { ["user_message_id": 1, "message_id": 2, "message": "Två fel återstår.", "sources": ["Fellistan"], "choices": ["Visa projektet"], "budget": budget, "read_only": true] }
}

private final class MimerProtocol: URLProtocol {
    enum Reply {
        case value(Data, Int), failure(Error)
        static func json(_ value: [String: Any], status: Int = 200) -> Reply { .value(try! JSONSerialization.data(withJSONObject: value), status) }
    }
    static var handler: ((URLRequest) -> Reply)?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        switch Self.handler?(request) ?? .failure(URLError(.badServerResponse)) {
        case .failure(let error): client?.urlProtocol(self, didFailWithError: error)
        case .value(let data, let status):
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
    static func body(_ request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open(); defer { stream.close() }
        var result = Data(); var buffer = [UInt8](repeating: 0, count: 8192)
        while stream.hasBytesAvailable { let count = stream.read(&buffer, maxLength: buffer.count); if count <= 0 { break }; result.append(buffer, count: count) }
        return result
    }
}
