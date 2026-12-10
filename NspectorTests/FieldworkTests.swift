import XCTest
@testable import Nspector

@MainActor
final class FieldworkTests: XCTestCase {
    private var root: URL!
    private let path = "1/inspections/189/work"
    private var api: APIClient!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("field-tests-" + UUID().uuidString)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FieldProtocol.self]
        api = APIClient(server: URL(string: "https://example.com")!, token: "token", session: URLSession(configuration: configuration))
        FieldProtocol.handler = { _ in .json(Self.work()) }
    }
    override func tearDown() async throws {
        api.session.invalidateAndCancel()
        try? FileManager.default.removeItem(at: root)
        FieldProtocol.handler = nil
    }
    private func store(user: Int = 1) throws -> FieldworkStore {
        let result = FieldworkStore(root: root, monitoring: false); result.isActive = false
        try result.activate(userID: user, api: api, spaceID: 1)
        return result
    }
    private func photo(_ name: String) throws -> PendingAttachment {
        let url = root.appendingPathComponent(name)
        try Data(name.utf8).write(to: url)
        return PendingAttachment(url: url, name: name, mime: "image/jpeg", size: name.utf8.count)
    }
    private func draft() -> FieldDraft {
        var result = FieldDraft(path: path, kind: "findings"); result.markBaseline(); result.text = "Fall mot golvbrunn saknas"; result.room = 1
        return result
    }
    func testDraftAndStablePhotoIDsSurviveRestartAndAreIsolatedByAccount() throws {
        let first = try store(); let input = try photo("bad.jpg")
        let file = try first.adopt(input); var entry = draft(); entry.photos = [file]
        try first.saveDraft(entry); try FileManager.default.removeItem(at: input.url)
        first.deactivate()
        let second = try store()
        XCTAssertEqual(second.drafts(path).first?.text, entry.text)
        XCTAssertEqual(try second.attachment(file).id, input.id)
        XCTAssertEqual(try Data(contentsOf: second.fileURL(file)), Data("bad.jpg".utf8))
        XCTAssertTrue(second.hasUnsent(path))
        let another = try store(user: 2)
        XCTAssertTrue(another.drafts(path).isEmpty); XCTAssertTrue(another.archive.jobs.isEmpty)
        try second.discardDraft(entry.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try second.fileURL(file).path))
        XCTAssertFalse(second.hasUnsent(path))
    }
    func testCorruptJournalIsKeptIntactAndCannotBeOverwritten() throws {
        let first = try store(); try first.saveDraft(draft()); first.deactivate()
        let folder = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).first!
        let journal = folder.appendingPathComponent("journal.json"); let corrupt = Data("incomplete journal".utf8)
        try corrupt.write(to: journal)
        let second = FieldworkStore(root: root, monitoring: false)
        XCTAssertThrowsError(try second.activate(userID: 1, api: api, spaceID: 1))
        XCTAssertNotNil(second.storageError)
        XCTAssertThrowsError(try second.saveDraft(draft()))
        XCTAssertEqual(try Data(contentsOf: journal), corrupt)
    }
    func testLostCreateResponseAndInterruptedPhotosResumeWithoutDuplicatingWork() async throws {
        let first = try store(); var entry = draft()
        entry.photos = [try first.adopt(photo("one.jpg")), try first.adopt(photo("two.jpg"))]
        try first.saveDraft(entry); try first.submit(entry)
        XCTAssertThrowsError(try first.discardRejected(first.jobs(path)[0].id))
        let requestID = entry.requestId; let secondID = entry.photos[1].id.uuidString
        var posts: [String] = []; var uploads: [String] = []; var loseCreate = true; var loseSecondPhoto = true
        FieldProtocol.handler = { request in
            if request.httpMethod == "GET" { return .json(Self.work()) }
            let body = FieldProtocol.body(request)
            if request.url!.path.hasSuffix("photos") {
                let text = String(decoding: body, as: UTF8.self); uploads.append(text)
                if text.contains(secondID) && loseSecondPhoto { loseSecondPhoto = false; return .failure(URLError(.networkConnectionLost)) }
                return .json(["id": 80])
            }
            let values = try! JSONSerialization.jsonObject(with: body) as! [String: Any]
            posts.append(values["request_id"] as! String)
            if loseCreate { loseCreate = false; return .failure(URLError(.networkConnectionLost)) }
            return .json(["data": ["id": 41]])
        }
        first.isActive = true; await first.sync()
        XCTAssertEqual(first.jobs(path).count, 1); XCTAssertFalse(first.jobs(path)[0].textCommitted)
        first.deactivate()
        let second = try store(); second.isActive = true; await second.sync()
        XCTAssertEqual(posts, [requestID, requestID])
        XCTAssertEqual(second.jobs(path)[0].remoteID, 41)
        XCTAssertTrue(second.jobs(path)[0].textCommitted)
        XCTAssertEqual(second.jobs(path)[0].files.map(\.id), [entry.photos[1].id])
        second.deactivate()
        let third = try store(); third.isActive = true; await third.sync()
        XCTAssertTrue(third.jobs(path).isEmpty); XCTAssertFalse(third.hasUnsent(path))
        XCTAssertEqual(posts.count, 2)
        XCTAssertEqual(uploads.filter { $0.contains(entry.photos[0].id.uuidString) }.count, 1)
        XCTAssertEqual(uploads.filter { $0.contains(secondID) }.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try third.fileURL(entry.photos[1]).path))
    }
    func testRevisionConflictKeepsTextAndPhotosAndNeverReopensAmbiguousSubmission() async throws {
        let field = try store(); var entry = draft(); entry.savedId = 8; entry.revision = String(repeating: "a", count: 64)
        entry.photos = [try field.adopt(photo("local.jpg"))]; try field.submit(entry)
        var sentRevision: String?
        FieldProtocol.handler = { request in
            if request.httpMethod == "GET" { return .json(Self.work()) }
            let values = try! JSONSerialization.jsonObject(with: FieldProtocol.body(request)) as! [String: Any]
            sentRevision = values["expected_revision"] as? String
            return .json(["message": "Changed at the office"], status: 409)
        }
        field.isActive = true; await field.sync()
        XCTAssertEqual(sentRevision, entry.revision)
        let job = try XCTUnwrap(field.jobs(path).first)
        XCTAssertTrue(job.blocked); XCTAssertEqual(job.errorStatus, 409)
        XCTAssertEqual(job.draft?.text, entry.text); XCTAssertEqual(job.files.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try field.fileURL(entry.photos[0]).path))
        XCTAssertThrowsError(try field.reopen(job.id)); XCTAssertTrue(field.hasUnsent(path))
        try field.discardRejected(job.id)
        XCTAssertFalse(field.hasUnsent(path)); XCTAssertFalse(FileManager.default.fileExists(atPath: try field.fileURL(entry.photos[0]).path))
    }
    func testLocalRoomIsUploadedBeforeItsFindingAndMappingSurvivesRestart() async throws {
        let field = try store(); let room = try field.enqueueRoom(path: path, name: "Nytt kök", type: "kitchen", section: "inside", floor: "1")
        var entry = draft(); entry.room = room; try field.submit(entry)
        var order: [String] = []; var roomID: Int?
        FieldProtocol.handler = { request in
            if request.httpMethod == "GET" { return .json(Self.work()) }
            if request.url!.path.hasSuffix("rooms") { order.append("room"); return .json(["id": 99]) }
            order.append("finding")
            roomID = (try! JSONSerialization.jsonObject(with: FieldProtocol.body(request)) as! [String: Any])["error_group_id"] as? Int
            return .json(["data": ["id": 40]])
        }
        XCTAssertEqual(field.addingLocalRooms(to: try Self.state(), path: path).rooms.last?.id, room)
        field.isActive = true; await field.sync()
        XCTAssertEqual(order, ["room", "finding"]); XCTAssertEqual(roomID, 99)
        field.deactivate(); let restored = try store()
        XCTAssertEqual(restored.resolvedRoom(path, id: room), 99); XCTAssertTrue(restored.jobs(path).isEmpty)
    }
    func testAllLibraryPagesAreSavedAtomicallyAndRemainSearchableOffline() async throws {
        let field = try store(); var failPageTwo = false
        FieldProtocol.handler = { request in
            let page = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems?.first?.value ?? "1"
            if failPageTwo && page == "2" { return .failure(URLError(.notConnectedToInternet)) }
            return .json(["data": [["id": "defect-" + page, "defect_catalog_id": Int(page)!, "title": "Golvbrunn " + page, "text": "Fall mot golvbrunn saknas", "category": "Badrum"]], "favorites": [2], "recents": [1], "phrases": [], "meta": ["current_page": Int(page)!, "last_page": 2, "total": 2]])
        }
        await field.loadLibrary(path)
        XCTAssertEqual(field.libraries[path]?.entries.count, 2)
        XCTAssertTrue(field.libraries[path]!.entries[0].matches("GOLVBRUNN badrum"))
        failPageTwo = true; await field.loadLibrary(path)
        XCTAssertEqual(field.libraries[path]?.entries.count, 2); XCTAssertNotNil(field.libraryErrors[path])
        field.deactivate(); let restored = try store()
        XCTAssertEqual(restored.libraries[path]?.entries.count, 2)
        XCTAssertEqual(restored.libraries[path]?.favorites, [2])
        await restored.loadLibrary(path, isNote: true)
        XCTAssertEqual(restored.libraries[path]?.entries.count, 2)
        XCTAssertNil(restored.libraries[FieldworkStore.libraryKey(path, isNote: true)])
        let entry = restored.libraries[path]!.entries[1].applying(to: draft())
        let payload = try JSONSerialization.jsonObject(with: entry.payload(roomID: 1)) as! [String: Any]
        XCTAssertEqual(payload["defect_catalog_id"] as? Int, 2)
    }
    func testNoteTemplateCopiesRiskAndInvestigationAndValidatesRequiredReason() throws {
        let template = FieldTemplate(id: "note-12", noteCatalogEntryId: 12, title: "Fukt", text: "Fuktspår", raEnabled: true, raText: "Risk för dold fukt", ftuEnabled: true, ftuText: "Fuktkontroll", status: "partial")
        var entry = template.applying(to: FieldDraft(path: path, kind: "notes")); entry.room = 1
        XCTAssertFalse(entry.isValid); entry.reason = "Skymd yta"; XCTAssertTrue(entry.isValid)
        let payload = try JSONSerialization.jsonObject(with: entry.payload(roomID: 1)) as! [String: Any]
        XCTAssertEqual(payload["note_catalog_entry_id"] as? Int, 12); XCTAssertEqual(payload["ra_text"] as? String, "Risk för dold fukt")
        XCTAssertEqual(payload["ftu_enabled"] as? Bool, true); XCTAssertEqual(payload["title"] as? String, "Fukt")
    }
    func testOfflineGETFallsBackButPermissionErrorsNeverDo() async throws {
        let field = try store(); try field.record(Data("cached".utf8), path: path)
        var bound = api!; bound.fieldwork = field; bound.fieldworkScope = field.lease
        FieldProtocol.handler = { _ in .failure(URLError(.notConnectedToInternet)) }
        let cached = try await bound.send(path)
        XCTAssertEqual(cached, Data("cached".utf8))
        for status in [401, 403, 404] {
            FieldProtocol.handler = { _ in .json(["message": "Rejected"], status: status) }
            do { _ = try await bound.send(path); XCTFail("Should refuse cached access") }
            catch let error as APIError { XCTAssertEqual(error.status, status) }
        }
        XCTAssertFalse(FieldworkStore.canCache("session")); XCTAssertFalse(FieldworkStore.canCache(path + "/review"))
    }
    func testDelayedAccountResponseCannotWriteIntoAnotherAccountsCache() async throws {
        let field = try store(); var old = api!; old.fieldwork = field; old.fieldworkScope = field.lease
        let received = expectation(description: "request received"); let release = DispatchSemaphore(value: 0)
        FieldProtocol.handler = { _ in received.fulfill(); release.wait(); return .json(Self.work()) }
        let task = Task { try await old.send(path) }
        await fulfillment(of: [received], timeout: 3)
        try field.activate(userID: 2, api: api, spaceID: 1)
        release.signal(); _ = try await task.value
        XCTAssertNil(field.cached(path))
    }
    func testNarratedCaptureIsCopiedBeforeTemporaryFilesAreDeletedAndResumesAfterRestart() async throws {
        let field = try store(); let input = try photo("room.mp4")
        let media = LocalRoomScanMedia(kind: "video", file: input)
        let room = try Self.state().rooms[0]; let captureID = UUID().uuidString
        try field.stashCapture(path: path, room: room, scan: nil, media: [media], captureId: captureID, lease: field.lease)
        try FileManager.default.removeItem(at: input.url); XCTAssertTrue(field.hasUnsent(path)); field.deactivate()
        let restored = try store(); XCTAssertEqual(restored.capture(path: path, roomID: room.id)?.captureId, captureID)
        try restored.submitCapture(path: path, roomID: room.id)
        XCTAssertNotNil(restored.captureForViewing(path: path, roomID: room.id))
        XCTAssertNil(restored.capture(path: path, roomID: room.id))
        var uploaded = false
        FieldProtocol.handler = { request in
            if request.httpMethod == "GET" { return .json(Self.work()) }
            XCTAssertTrue(request.url!.path.hasSuffix("/scan/files")); uploaded = true
            return .json(["id": 90, "kind": "video", "name": "room.mp4", "mime": "video/mp4", "size": 8, "capture_id": captureID])
        }
        restored.isActive = true; await restored.sync()
        XCTAssertTrue(uploaded); XCTAssertTrue(restored.jobs(path).isEmpty); XCTAssertFalse(restored.hasUnsent(path))
    }
    func testSuccessfulReauthenticationUnblocksOnlyAuthenticationFailures() async throws {
        let field = try store(); try field.submit(draft())
        FieldProtocol.handler = { _ in .json(["message": "Expired"], status: 401) }
        field.isActive = true; await field.sync(); XCTAssertEqual(field.jobs(path).first?.errorStatus, 401)
        field.deactivate(); let restored = try store()
        XCTAssertEqual(restored.jobs(path).first?.blocked, false)
    }
    func testRoomReviewAndGeometryCarryStableReceiptIDsAndTheirOriginalRevision() throws {
        let field = try store(); let room = try Self.state().rooms[0]
        try field.enqueueCommand(path: path, kind: .roomStatus, room: room, body: ["status": "no_remarks", "status_note": "Old limitation"])
        let review = field.jobs(path)[0]
        let values = try JSONSerialization.jsonObject(with: review.body!) as! [String: String]
        XCTAssertEqual(values["request_id"], review.id.uuidString)
        XCTAssertEqual(values["expected_revision"], FieldworkStore.roomRevision(room))
        XCTAssertEqual(values["status_note"], "")
        let scan = RoomScanData(capturedAt: "2026-12-10T09:00:00Z", surfaces: [], captureId: UUID().uuidString)
        try field.stashCapture(path: path, room: room, scan: scan, media: [], captureId: scan.captureId!, lease: field.lease)
        try field.submitCapture(path: path, roomID: room.id)
        let job = field.jobs(path)[1]
        let geometry = try JSONSerialization.jsonObject(with: job.body!) as! [String: Any]
        XCTAssertEqual(geometry["expected_revision"] as? String, "none")
        XCTAssertEqual(geometry["request_id"] as? String, job.id.uuidString)
        XCTAssertEqual(geometry["capture_id"] as? String, scan.captureId)
    }
    func testPreparedInspectionCanBeFoundWithoutLoadingTheOnlineList() throws {
        let field = try store()
        let detail = Data(#"{"data":{"id":189,"name":"Slutbesiktning","reference":"B189","status":"scheduled","address":"Storgatan 1","errors_count":0}}"#.utf8)
        try field.record(detail, path: "1/inspections/189")
        XCTAssertTrue(field.savedInspections(spaceID: 1).isEmpty)
        try field.record(JSONSerialization.data(withJSONObject: Self.work()), path: path)
        XCTAssertEqual(field.savedInspections(spaceID: 1).map(\.id), [189])
        XCTAssertTrue(field.savedInspections(spaceID: 2).isEmpty)
        var entry = draft(); entry.requirement = String(repeating: "x", count: 1001); XCTAssertFalse(entry.isValid)
        entry.requirement = ""; entry.dueDate = "2026-02-31"; XCTAssertFalse(entry.isValid)
        entry.dueDate = "2026-02-28"; XCTAssertTrue(entry.isValid)
    }
    func testLostRoomReviewAcknowledgementCanBeRetriedAfterAnOfficeChange() async throws {
        let field = try store(); let room = try Self.state().rooms[0]
        try field.enqueueCommand(path: path, kind: .roomStatus, room: room, body: ["status": "partial", "status_note": "Skymd yta"])
        var attempts = 0
        FieldProtocol.handler = { request in
            if request.httpMethod == "GET" {
                var state = Self.work()
                if attempts > 0 { state["rooms"] = [["id": 1, "name": "Badrum", "included": true, "present": true, "status": "not_inspected", "status_note": "Office change"]] }
                return .json(state)
            }
            attempts += 1
            return attempts == 1 ? .failure(URLError(.networkConnectionLost)) : .json(["saved": true])
        }
        field.isActive = true; await field.sync(); XCTAssertEqual(field.jobs(path).count, 1)
        await field.sync(); XCTAssertEqual(attempts, 2); XCTAssertTrue(field.jobs(path).isEmpty)
    }
    nonisolated private static func work() -> [String: Any] {
        ["is_overlatelse": false, "can_edit": true, "started": true, "status": "scheduled", "publishing": false, "date_confirmed": true, "room_types": [], "classifications": [], "rooms": [["id": 1, "name": "Badrum", "included": true, "present": true]], "findings": [], "notes": []]
    }
    private static func state() throws -> InspectionWorkState {
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(InspectionWorkState.self, from: JSONSerialization.data(withJSONObject: work()))
    }
}

private final class FieldProtocol: URLProtocol {
    enum Reply {
        case value(Data, Int)
        case failure(Error)
        static func json(_ value: [String: Any], status: Int = 200) -> Reply { .value(try! JSONSerialization.data(withJSONObject: value), status) }
    }
    private static let lock = NSLock()
    static var handler: ((URLRequest) -> Reply)?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock(); let handler = Self.handler; Self.lock.unlock()
        switch handler?(request) ?? .failure(URLError(.badServerResponse)) {
        case .failure(let error): client?.urlProtocol(self, didFailWithError: error)
        case .value(let data, let status):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
    static func body(_ request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open(); defer { stream.close() }
        var data = Data(); var buffer = [UInt8](repeating: 0, count: 8192)
        while stream.hasBytesAvailable { let count = stream.read(&buffer, maxLength: buffer.count); if count <= 0 { break }; data.append(buffer, count: count) }
        return data
    }
}
