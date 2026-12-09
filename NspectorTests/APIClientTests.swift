import XCTest
@testable import Nspector

final class APIClientTests: XCTestCase {
    func testAppIdentityMatchesAppStoreConnect() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "com.nspector.app")
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, "nspector")
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleDevelopmentRegion") as? String, "sv")
    }

    func testAppDeclaresAllOrientationsForIPadMultitasking() {
        let orientations = Bundle.main.object(forInfoDictionaryKey: "UISupportedInterfaceOrientations") as? [String]
        XCTAssertEqual(Set(orientations ?? []), Set([
            "UIInterfaceOrientationPortrait",
            "UIInterfaceOrientationPortraitUpsideDown",
            "UIInterfaceOrientationLandscapeLeft",
            "UIInterfaceOrientationLandscapeRight"
        ]))
    }

    func testRequiresHTTPSWithoutEmbeddedCredentialsOrPaths() throws {
        XCTAssertEqual(try APIClient.serverURL(" https://example.com/ ").host, "example.com")
        for address in ["http://example.com", "example.com", "https://user:pass@example.com", "https://example.com/api", "https://example.com?token=secret"] {
            XCTAssertThrowsError(try APIClient.serverURL(address))
        }
    }

    func testDecodesPaginatedInspectionsAndSwedishStatus() throws {
        let data = Data(#"{"data":[{"id":1,"name":"SB1 Slutbesiktning","reference":"B1","status":"scheduled","date":null,"display_date":"2026-12-10 09:00","address":"Storgatan 1","city":"Stockholm","inspector":"Anna","errors_count":3}],"meta":{"current_page":1,"last_page":2,"total":26}}"#.utf8)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let result = try decoder.decode(InspectionPage.self, from: data)
        XCTAssertEqual(result.data.first?.statusLabel, "Bokad")
        XCTAssertEqual(result.data.first?.errorsCount, 3)
        XCTAssertEqual(result.data.first?.displayDate, "2026-12-10 09:00")
        XCTAssertEqual(result.meta.lastPage, 2)
        XCTAssertEqual(result.data.first?.shortDate, "10 dec.")
    }

    func testSessionDecodesWithoutTokenOnRestoration() throws {
        let response = try JSONDecoder().decode(SessionResponse.self, from: Data(#"{"user":{"id":1,"name":"Anna","email":"anna@example.com"},"spaces":[{"id":7,"name":"Besiktning AB"}]}"#.utf8))
        XCTAssertNil(response.token)
        XCTAssertEqual(response.spaces.first?.id, 7)
    }

    func testSendsBearerTokenAndEncodesSearch() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let client = APIClient(server: URL(string: "https://example.com")!, token: "test-token", session: URLSession(configuration: configuration))
        let response: SessionResponse = try await client.request("session", query: [URLQueryItem(name: "q", value: "Å & B")])
        XCTAssertEqual(response.user.name, "Anna")
    }

    func testUnauthorizedResponseIsRecognizable() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let client = APIClient(server: URL(string: "https://example.com")!, token: "test-token", session: URLSession(configuration: configuration))
        do {
            let _: SessionResponse = try await client.request("unauthorized")
            XCTFail("Expected rejection")
        } catch let error as APIError { XCTAssertEqual(error.status, 401) }
    }
}

private final class MockURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
        let unauthorized = request.url!.lastPathComponent == "unauthorized"
        if !unauthorized {
            XCTAssertEqual(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "Å & B")
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: unauthorized ? 401 : 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((unauthorized ? #"{"message":"Unauthenticated."}"# : #"{"user":{"id":1,"name":"Anna","email":"anna@example.com"},"spaces":[]}"#).utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
