import XCTest
import UIKit
import simd
@testable import Nspector

@MainActor
final class InspectionWorkTests: XCTestCase {
    func testScanProjectsWallEndpointsIntoTheFloorPlaneAndRoundTrips() throws {
        var transform = matrix_identity_float4x4
        transform.columns.3 = SIMD4<Float>(2, 1.2, 4, 1)
        let wall = RoomScanSurface(id: UUID(), kind: "wall", width: 4, height: 2.4, transform: transform)
        XCTAssertEqual(wall.x1, 0); XCTAssertEqual(wall.x2, 4)
        XCTAssertEqual(wall.z1, 4); XCTAssertEqual(wall.z2, 4)
        let scan = RoomScanData(capturedAt: "2026-12-10T09:00:00Z", surfaces: [wall])
        let encoder = JSONEncoder(); encoder.keyEncodingStrategy = .convertToSnakeCase
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        let decoded = try decoder.decode(RoomScanData.self, from: encoder.encode(scan))
        XCTAssertEqual(decoded.version, 1); XCTAssertEqual(decoded.walls.first?.width, 4)
    }
    func testUnsupportedScannerDoesNotCreateACameraSession() async {
        #if targetEnvironment(simulator)
        XCTAssertFalse(RoomScanningCapability.supported)
        let scanner = RoomScanModel()
        await scanner.start()
        XCTAssertNil(scanner.view)
        XCTAssertFalse(scanner.scanning)
        XCTAssertNotNil(scanner.error)
        #endif
    }
    func testFaultPayloadSendsNullRoomWhenMovingToUncategorized() throws {
        let encoder = JSONEncoder(); encoder.keyEncodingStrategy = .convertToSnakeCase
        let payload = WorkFindingPayload(requestId: UUID().uuidString, note: "Fel", type: "E", errorGroupId: nil, status: "open", stopsWork: false, requirement: "", amount: nil, investigation: nil)
        let json = try JSONSerialization.jsonObject(with: encoder.encode(payload)) as! [String: Any]
        XCTAssertTrue(json["error_group_id"] is NSNull)
        XCTAssertTrue(json["amount"] is NSNull)
        XCTAssertEqual(json["note"] as? String, "Fel")
    }
    func testWorkStateLoadsWithoutLeakingJSONResourceWrappers() async throws {
        let client = APIClient(server: URL(string: "https://example.com")!, token: "token", session: TestNetwork.session)
        let store = InspectionWorkStore()
        await store.load(api: client, path: "1/inspections/189/work")
        XCTAssertNil(store.error)
        XCTAssertEqual(store.state?.findings.first?.note, "Spricka i kakel vid golvbrunnen.")
        XCTAssertEqual(store.state?.rooms.first?.nodeId, 1)
    }
    func testPhotoUploadUsesAuthenticatedMultipart() async throws {
        let configuration = URLSessionConfiguration.ephemeral; configuration.protocolClasses = [PhotoProtocol.self]
        let client = APIClient(server: URL(string: "https://example.com")!, token: "photo-token", session: URLSession(configuration: configuration))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Rum.jpg"); try Data("image-bytes".utf8).write(to: url)
        let file = PendingAttachment(url: url, name: "Rum.jpg", mime: "image/jpeg", size: 11)
        let response = try await client.uploadInspectionPhoto("1/inspections/189/work/findings/1/photos", file: file)
        XCTAssertEqual(response.id, 200)
        let second = try await client.uploadInspectionPhoto("1/inspections/189/work/findings/1/photos", file: file)
        XCTAssertEqual(second.id, 200)
    }
}
private final class PhotoProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer photo-token")
        XCTAssertTrue(request.value(forHTTPHeaderField: "Content-Type")?.contains("multipart/form-data; boundary=") == true)
        let response = HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"id":200}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
