import XCTest
@testable import Nspector

@MainActor
final class ConversationTests: XCTestCase {
    private var client: APIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ConversationProtocol.self]
        return APIClient(server: URL(string: "https://example.com")!, token: "token", session: URLSession(configuration: configuration))
    }

    func testOlderPagesAndRefreshMergeWithoutLosingHistory() async throws {
        let store = ConversationStore()
        try await store.load(api: client, path: "1/messages/project/1")
        XCTAssertEqual(store.messages.map(\.id), [2, 3])
        XCTAssertTrue(store.hasMore)
        try await store.load(api: client, path: "1/messages/project/1", older: true)
        XCTAssertEqual(store.messages.map(\.id), [1, 2, 3])
        XCTAssertFalse(store.hasMore)
        try await store.load(api: client, path: "1/messages/project/1")
        XCTAssertEqual(store.messages.map(\.id), [1, 2, 3])
    }

    func testFailedSendKeepsDraftAndRetryUsesSameRequestID() async throws {
        let store = ConversationStore()
        try await store.load(api: client, path: "1/messages/project/1")
        store.draft.text = "Bevara mitt meddelande"
        let failedClient = APIClient(server: URL(string: "https://example.com")!, token: "token", session: client.session)
        do { try await store.send(api: failedClient, path: "fail"); XCTFail("Expected rejection") }
        catch { XCTAssertEqual((error as? APIError)?.status, 503) }
        XCTAssertEqual(store.draft.text, "Bevara mitt meddelande")
        let sent = try await store.send(api: failedClient, path: "retry")
        XCTAssertEqual(sent.body, "Bevara mitt meddelande")
        XCTAssertTrue(store.draft.text.isEmpty)
    }

    func testComposerRequiresSMSRecipientsAndRefusesSMSAttachments() async throws {
        let store = ConversationStore()
        try await store.load(api: client, path: "1/messages/project/1")
        store.channel = "sms"
        store.draft.text = "Hej"
        XCTAssertFalse(store.canSend)
        store.recipients = [SMSRecipient(number: "+46701112233", contactId: nil)]
        XCTAssertTrue(store.canSend)
        store.draft.text = String(repeating: "a", count: 1001)
        XCTAssertFalse(store.canSend)
    }

    func testFileImportRejectsUnsupportedTypesAndOversizedFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bad = directory.appendingPathComponent("script.html")
        try Data("<html>no</html>".utf8).write(to: bad)
        XCTAssertThrowsError(try MessageFileImport.prepare(bad))
        let huge = directory.appendingPathComponent("huge.pdf")
        FileManager.default.createFile(atPath: huge.path, contents: nil)
        let handle = try FileHandle(forWritingTo: huge)
        try handle.truncate(atOffset: UInt64(MessageFileImport.maxBytes + 1)); try handle.close()
        XCTAssertThrowsError(try MessageFileImport.prepare(huge))
    }
}

private final class ConversationProtocol: URLProtocol {
    private static var failedRequestID: String?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer token")
        let path = request.url!.lastPathComponent
        let body = Self.bodyData(request).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let message: (Int) -> [String: Any] = { id in ["id": id, "body": "Meddelande \(id)", "author": "Anna", "is_mine": false, "editable": false, "channel": "portal", "date": "2026-12-10 09:00", "files": [], "sms": []] }
        let object: [String: Any]
        if path == "fail" {
            Self.failedRequestID = body["request_id"] as? String
            XCTAssertNotNil(Self.failedRequestID)
            object = ["message": "Tillfälligt serverfel"]
        } else if path == "retry" {
            XCTAssertEqual(body["request_id"] as? String, Self.failedRequestID)
            var sent = message(4); sent["body"] = body["body"]
            object = ["message": sent]
        } else {
            let older = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.contains(where: { $0.name == "before_id" }) == true
            object = ["id": 1, "kind": "project", "title": "Testgatan", "reference": "P1", "can_send": true, "sms": ["enabled": true, "dry_run": true, "default_channel": "portal", "recipients": [], "price_per_part": 1.5, "max_recipients": 20], "messages": older ? [message(1)] : [message(2), message(3)], "has_more": !older]
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: path == "fail" ? 503 : 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: object))
        client?.urlProtocolDidFinishLoading(self)
    }
    private static func bodyData(_ request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            result.append(contentsOf: buffer.prefix(count))
        }
        return result
    }
    override func stopLoading() {}
}
