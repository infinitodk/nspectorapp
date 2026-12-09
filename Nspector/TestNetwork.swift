#if DEBUG
import Foundation

enum TestNetwork {
    static var session: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TestURLProtocol.self]
        return URLSession(configuration: configuration)
    }
}

private final class TestURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url!.path
        let key: String
        if path.hasSuffix("session") { key = "session" }
        else if path.hasSuffix("dashboard") { key = "dashboard" }
        else if path.hasSuffix("projects") { key = "projects" }
        else if path.hasSuffix("messages") { key = "messages" }
        else if path.hasSuffix("findings") { key = "findings" }
        else if path.hasSuffix("inspections") { key = "inspections" }
        else { key = "detail" }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.fixtures[key]!.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
    private static let fixtures: [String: String] = [
        "session": #"{"token":"ui-test-token","user":{"id":1,"name":"Christian Fynbo","email":"ios@example.com"},"spaces":[{"id":1,"name":"Nspector Besiktning"}]}"#,
        "dashboard": #"{"planned_count":2,"new_projects_count":116,"pending_count":80,"today":[],"pending":[{"id":189,"address":"Lovisagatan 2","name":"FB1 BYGG","status":"completed","reference":"B189","date":null,"display_date":"2026-05-13 09:00","city":"Stockholm","inspector":"Christian Fynbo","errors_count":2,"rooms_count":4,"images_count":0,"is_approved":true,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/189"},{"id":581,"address":"Grevgatan 43","name":"Tätskiktsbesiktning","status":"completed","reference":"B581","date":null,"display_date":"2026-01-22 09:00","city":"Stockholm","inspector":"Christian Fynbo","errors_count":0,"rooms_count":4,"images_count":0,"is_approved":true,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/581"},{"id":618,"address":"Luntmakargatan 63","name":"SB1 Slutbesiktning","status":"draft","reference":"B618","date":null,"display_date":null,"city":"Stockholm","inspector":"Christian Fynbo","errors_count":0,"rooms_count":4,"images_count":0,"is_approved":false,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/618"}]}"#,
        "inspections": #"{"data":[{"id":189,"address":"Lovisagatan 2","name":"FB1 BYGG","status":"completed","reference":"B189","date":null,"display_date":"2026-05-13 09:00","city":"Stockholm","inspector":"Christian Fynbo","errors_count":2,"rooms_count":4,"images_count":0,"is_approved":true,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/189"},{"id":581,"address":"Grevgatan 43","name":"Tätskiktsbesiktning","status":"completed","reference":"B581","date":null,"display_date":"2026-01-22 09:00","city":"Stockholm","inspector":"Christian Fynbo","errors_count":0,"rooms_count":4,"images_count":0,"is_approved":true,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/581"},{"id":618,"address":"Luntmakargatan 63","name":"SB1 Slutbesiktning","status":"draft","reference":"B618","date":null,"display_date":null,"city":"Stockholm","inspector":"Christian Fynbo","errors_count":0,"rooms_count":4,"images_count":0,"is_approved":false,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/618"},{"id":485,"address":"Garvar Lundins gränd","name":"VVS-besiktning","status":"scheduled","reference":"B485","date":null,"display_date":"2026-12-11 13:00","city":"Stockholm","inspector":"Christian Fynbo","errors_count":1,"rooms_count":4,"images_count":0,"is_approved":false,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/485"}],"meta":{"current_page":1,"last_page":1,"total":4}}"#,
        "detail": #"{"data":{"id":189,"address":"Lovisagatan 2","name":"FB1 BYGG","status":"completed","reference":"B189","date":null,"display_date":"2026-05-13 09:00","city":"Stockholm","inspector":"Christian Fynbo","errors_count":2,"rooms_count":4,"images_count":0,"is_approved":true,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/189"}}"#,
        "projects": #"{"data":[{"id":89,"reference":"P89","address":"Lovisagatan 2","customer":"Rakel Hatz AB","status":"active","inspector":"Christian Fynbo","web_url":"https://nspector.app/1/projects/89"},{"id":329,"reference":"P329","address":"Biblioteksgatan 29","customer":"Riksbyggen","status":"new","inspector":null,"web_url":"https://nspector.app/1/projects/329"}],"meta":{"current_page":1,"last_page":1,"total":2}}"#,
        "messages": #"{"data":[{"id":89,"reference":"P89","address":"Lovisagatan 2","author":"Maria Östman","preview":"Hej, rörmokaren är klar under morgondagen och besiktning kan ske på fredag.","date":"2026-12-09 15:42","waiting":true,"unread":true,"web_url":"https://nspector.app/1/messages/89"}],"meta":{"current_page":1,"last_page":1,"total":1}}"#,
        "findings": #"{"rooms":[{"id":1,"name":"Skyddsrumsdel","parent_id":null,"type":"rum"},{"id":2,"name":"Sluss","parent_id":null,"type":"rum"},{"id":3,"name":"Filterrum","parent_id":null,"type":"rum"},{"id":4,"name":"Förråd","parent_id":null,"type":"rum"}],"findings":[{"id":1,"node_id":1,"type":"E","position":1,"status":"open","note":"Spricka i kakel vid golvbrunnen."},{"id":2,"node_id":2,"type":"B","position":2,"status":"open","note":"Dörrens tätning behöver kontrolleras."}],"notes":[],"web_url":"https://nspector.app/1/inspections/189/errors"}"#,
    ]
}
#endif
