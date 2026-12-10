#if DEBUG
import Foundation
import UIKit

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
    private static let lock = NSLock()
    private static var savedWork: [String: Any]?
    private static var savedChecklist: [String: Any]?
    private static var savedMessages: [[String: Any]]?

    override func startLoading() {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        let path = request.url!.path
        let method = request.httpMethod ?? "GET"
        var responseCode = 200
        var contentType = "application/json"
        var data: Data
        if path.contains("/work") && !path.contains("/files/") {
            if Self.savedWork == nil {
                Self.savedWork = try! JSONSerialization.jsonObject(with: Data(Self.fixtures["work"]!.utf8)) as? [String: Any]
                Self.savedWork!["is_overlatelse"] = ProcessInfo.processInfo.environment["NSPECTOR_TEST_OB"] == "1"
            }
            var work = Self.savedWork!
            let body = Self.bodyData(request).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            if path.hasSuffix("review") {
                let blockers = ProcessInfo.processInfo.environment["NSPECTOR_TEST_REVIEW_BLOCKED"] == "1" ? ["Besiktningsdagen behöver bekräftas."] : []
                data = try! JSONSerialization.data(withJSONObject: ["hard": blockers, "warn": [], "locked": false, "publishing": false, "generation_error": NSNull(), "status": work["status"]!])
            } else if path.hasSuffix("facts") {
                data = Data(Self.fixtures["workFacts"]!.utf8)
            } else if method == "GET" {
                data = try! JSONSerialization.data(withJSONObject: work)
            } else if path.hasSuffix("finish") {
                work["status"] = "completed"
                data = Data(#"{"outcome":"generated"}"#.utf8)
            } else if path.hasSuffix("photos") {
                data = Data(#"{"id":200}"#.utf8)
            } else if path.hasSuffix("start") {
                work["started"] = true
                data = Data(#"{"saved":true}"#.utf8)
            } else if path.hasSuffix("rooms") {
                var rooms = work["rooms"] as! [[String: Any]]
                let id = (rooms.last?["id"] as? Int ?? 0) + 1
                rooms.append(["id": id, "name": body["name"]!, "type": body["type"] ?? NSNull(), "section": body["section"] ?? NSNull(), "floor": body["floor"] ?? NSNull(), "status": NSNull(), "status_note": NSNull(), "included": true, "present": true, "node_id": id])
                work["rooms"] = rooms
                data = try! JSONSerialization.data(withJSONObject: ["id": id])
            } else {
                let kind = path.contains("/notes") ? "notes" : "findings"
                var records = work[kind] as! [[String: Any]]
                if method == "DELETE" {
                    let id = Int(request.url!.lastPathComponent)!
                    records.removeAll { $0["id"] as? Int == id }
                    data = Data(#"{"saved":true}"#.utf8)
                } else {
                    let id = method == "POST" ? (records.last?["id"] as? Int ?? 10) + 1 : Int(request.url!.lastPathComponent)!
                    var record = body
                    record["id"] = id; record["files"] = []
                    if kind == "findings" { record["position"] = id; record["error_group_id"] = body["error_group_id"] ?? NSNull() }
                    records.removeAll { $0["id"] as? Int == id }; records.append(record)
                    data = try! JSONSerialization.data(withJSONObject: ["data": record])
                }
                work[kind] = records
            }
            Self.savedWork = work
        } else if path.contains("/files/") && !path.contains("/messages/") {
            contentType = "application/pdf"
            data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 300, height: 400)).pdfData { context in
                context.beginPage()
                ("Planritning – projektdokument" as NSString).draw(at: CGPoint(x: 20, y: 40), withAttributes: nil)
            }
        } else if path.contains("/checklists") {
            if method == "POST" && path.hasSuffix("checklists") {
                Self.savedChecklist = try! JSONSerialization.jsonObject(with: Data(Self.fixtures["activeChecklist"]!.utf8)) as? [String: Any]
            } else if method == "PATCH" {
                let body = Self.bodyData(request).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
                var items = Self.savedChecklist!["items"] as! [[String: Any]]
                items[0]["result"] = body["result"]
                items[0]["note"] = body["note"]
                items[0]["error_id"] = body["result"] as? String == "failed" ? 3 : NSNull()
                Self.savedChecklist!["items"] = items
            } else if path.hasSuffix("complete") {
                Self.savedChecklist!["status"] = "completed"
            }
            if method == "GET" {
                var payload = try! JSONSerialization.jsonObject(with: Data(Self.fixtures["checklists"]!.utf8)) as! [String: Any]
                payload["checklists"] = Self.savedChecklist.map { [$0] } ?? []
                data = try! JSONSerialization.data(withJSONObject: payload)
            } else { data = Data(#"{"saved":true}"#.utf8) }
        } else if path.contains("/messages/project/") || path.contains("/messages/phone_thread/") {
            var conversation = try! JSONSerialization.jsonObject(with: Data(Self.fixtures["conversation"]!.utf8)) as! [String: Any]
            if Self.savedMessages == nil { Self.savedMessages = conversation["messages"] as? [[String: Any]] }
            var messages = Self.savedMessages!
            let body = Self.bodyData(request).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            if path.contains("/files/") {
                contentType = "application/pdf"
                data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 300, height: 400)).pdfData { context in
                    context.beginPage()
                    ("Planritning – testbilaga" as NSString).draw(at: CGPoint(x: 20, y: 40), withAttributes: nil)
                }
            } else if path.hasSuffix("preview") {
                data = try! JSONSerialization.data(withJSONObject: ["body": body["body"] ?? "", "parts": 1, "recipients": 1, "cost": 1.5])
            } else if path.contains("/comments/") {
                let id = Int(request.url!.lastPathComponent)!
                if method == "DELETE" {
                    messages.removeAll { $0["id"] as? Int == id }
                    responseCode = 204
                    data = Data()
                } else {
                    let index = messages.firstIndex { $0["id"] as? Int == id }!
                    messages[index]["body"] = body["body"] ?? ""
                    data = try! JSONSerialization.data(withJSONObject: ["data": messages[index]])
                }
            } else if method == "POST" {
                var message: [String: Any] = ["id": (messages.last?["id"] as? Int ?? 10) + 1, "body": body["body"] ?? "", "author": "Christian Fynbo", "is_mine": true, "editable": true, "channel": body["channel"] ?? "portal", "date": "2026-12-10 09:02", "files": [], "sms": []]
                if body["channel"] as? String == "sms" {
                    message["editable"] = false
                    message["sms"] = [["id": 1, "status": "queued", "direction": "out", "number": "+46701112233", "error": NSNull(), "parts": 1]]
                }
                messages.append(message)
                responseCode = 201
                data = try! JSONSerialization.data(withJSONObject: ["message": message])
            } else {
                conversation["messages"] = messages
                data = try! JSONSerialization.data(withJSONObject: conversation)
            }
            Self.savedMessages = messages
        } else {
            let key: String
            if path.hasSuffix("session") { key = "session" }
            else if path.hasSuffix("dashboard") { key = "dashboard" }
            else if path.hasSuffix("message-projects") { key = "messageChoices" }
            else if path.hasSuffix("projects") { key = "projects" }
            else if path.hasSuffix("messages") { key = "messages" }
            else if path.hasSuffix("documents") { key = "documents" }
            else if path.range(of: "/projects/[0-9]+/inspections$", options: .regularExpression) != nil { key = "projectInspections" }
            else if path.range(of: "/projects/[0-9]+$", options: .regularExpression) != nil { key = "projectDetail" }
            else if path.hasSuffix("findings") { key = "findings" }
            else if path.hasSuffix("inspections") { key = "inspections" }
            else { key = "detail" }
            if key == "detail" {
                var payload = try! JSONSerialization.jsonObject(with: Data(Self.fixtures[key]!.utf8)) as! [String: Any]
                var detail = payload["data"] as! [String: Any]
                detail["project_id"] = 89; detail["can_view_project"] = true; detail["can_edit"] = true
                detail["can_view_parties"] = true; detail["documents_count"] = 1; detail["checklists_count"] = Self.savedChecklist == nil ? 0 : 1; detail["duration"] = 90
                let project = try! JSONSerialization.jsonObject(with: Data(Self.fixtures["projectDetail"]!.utf8)) as! [String: Any]
                let projectData = project["data"] as! [String: Any]
                detail["parties"] = projectData["parties"]; detail["team"] = projectData["team"]
                payload["data"] = detail
                data = try! JSONSerialization.data(withJSONObject: payload)
            } else { data = Data(Self.fixtures[key]!.utf8) }
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: responseCode, httpVersion: nil, headerFields: ["Content-Type": contentType])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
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
    private static let fixtures: [String: String] = [
        "session": #"{"token":"ui-test-token","user":{"id":1,"name":"Christian Fynbo","email":"ios@example.com"},"spaces":[{"id":1,"name":"Nspector Besiktning"}]}"#,
        "dashboard": #"{"planned_count":2,"new_projects_count":116,"pending_count":80,"today":[],"pending":[{"id":189,"address":"Lovisagatan 2","name":"FB1 BYGG","status":"completed","reference":"B189","date":null,"display_date":"2026-05-13 09:00","city":"Stockholm","inspector":"Christian Fynbo","errors_count":2,"rooms_count":4,"images_count":0,"is_approved":true,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/189"},{"id":581,"address":"Grevgatan 43","name":"Tätskiktsbesiktning","status":"completed","reference":"B581","date":null,"display_date":"2026-01-22 09:00","city":"Stockholm","inspector":"Christian Fynbo","errors_count":0,"rooms_count":4,"images_count":0,"is_approved":true,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/581"},{"id":618,"address":"Luntmakargatan 63","name":"SB1 Slutbesiktning","status":"draft","reference":"B618","date":null,"display_date":null,"city":"Stockholm","inspector":"Christian Fynbo","errors_count":0,"rooms_count":4,"images_count":0,"is_approved":false,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/618"}]}"#,
        "inspections": #"{"data":[{"id":189,"address":"Lovisagatan 2","name":"FB1 BYGG","status":"completed","reference":"B189","date":null,"display_date":"2026-05-13 09:00","city":"Stockholm","inspector":"Christian Fynbo","errors_count":2,"rooms_count":4,"images_count":0,"is_approved":true,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/189"},{"id":581,"address":"Grevgatan 43","name":"Tätskiktsbesiktning","status":"completed","reference":"B581","date":null,"display_date":"2026-01-22 09:00","city":"Stockholm","inspector":"Christian Fynbo","errors_count":0,"rooms_count":4,"images_count":0,"is_approved":true,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/581"},{"id":618,"address":"Luntmakargatan 63","name":"SB1 Slutbesiktning","status":"draft","reference":"B618","date":null,"display_date":null,"city":"Stockholm","inspector":"Christian Fynbo","errors_count":0,"rooms_count":4,"images_count":0,"is_approved":false,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/618"},{"id":485,"address":"Garvar Lundins gränd","name":"VVS-besiktning","status":"scheduled","reference":"B485","date":null,"display_date":"2026-12-11 13:00","city":"Stockholm","inspector":"Christian Fynbo","errors_count":1,"rooms_count":4,"images_count":0,"is_approved":false,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/485"}],"meta":{"current_page":1,"last_page":1,"total":4}}"#,
        "detail": #"{"data":{"id":189,"address":"Lovisagatan 2","name":"FB1 BYGG","status":"completed","reference":"B189","date":null,"display_date":"2026-05-13 09:00","city":"Stockholm","inspector":"Christian Fynbo","errors_count":2,"rooms_count":4,"images_count":0,"is_approved":true,"report_published":false,"errors_shared":false,"project_reference":"P89","customer":"Rakel Hatz AB","web_url":"https://nspector.app/1/inspections/189"}}"#,
        "projects": #"{"data":[{"id":89,"reference":"P89","address":"Lovisagatan 2","customer":"Rakel Hatz AB","status":"active","inspector":"Christian Fynbo","web_url":"https://nspector.app/1/projects/89"},{"id":329,"reference":"P329","address":"Biblioteksgatan 29","customer":"Riksbyggen","status":"new","inspector":null,"web_url":"https://nspector.app/1/projects/329"}],"meta":{"current_page":1,"last_page":1,"total":2}}"#,
        "messages": #"{"data":[{"id":89,"reference":"P89","address":"Lovisagatan 2","author":"Maria Östman","preview":"Hej, rörmokaren är klar under morgondagen och besiktning kan ske på fredag.","date":"2026-12-09 15:42","waiting":true,"unread":true,"web_url":"https://nspector.app/1/messages/89"}],"meta":{"current_page":1,"last_page":1,"total":1}}"#,
        "findings": #"{"rooms":[{"id":1,"name":"Skyddsrumsdel","parent_id":null,"type":"rum"},{"id":2,"name":"Sluss","parent_id":null,"type":"rum"},{"id":3,"name":"Filterrum","parent_id":null,"type":"rum"},{"id":4,"name":"Förråd","parent_id":null,"type":"rum"}],"findings":[{"id":1,"node_id":1,"type":"E","position":1,"status":"open","note":"Spricka i kakel vid golvbrunnen."},{"id":2,"node_id":2,"type":"B","position":2,"status":"open","note":"Dörrens tätning behöver kontrolleras."}],"notes":[],"web_url":"https://nspector.app/1/inspections/189/errors"}"#,
        "work": #"{"is_overlatelse":false,"can_edit":true,"started":false,"status":"scheduled","publishing":false,"generation_error":null,"date":"2026-12-10","date_confirmed":false,"approved":null,"room_types":[{"id":"bathroom","name":"Badrum"},{"id":"kitchen","name":"Kök"}],"classifications":[{"id":"E","name":"Entreprenadfel","extra":null}],"default_classification":"E","rooms":[{"id":1,"node_id":1,"name":"Skyddsrumsdel","type":"bathroom","section":"inside","floor":null,"status":null,"status_note":null,"included":true,"present":true},{"id":2,"node_id":2,"name":"Sluss","type":"hallway","section":"inside","floor":null,"status":null,"status_note":null,"included":true,"present":true}],"findings":[{"id":1,"error_group_id":1,"type":"E","position":1,"status":"open","note":"Spricka i kakel vid golvbrunnen.","stops_work":false,"requirement":null,"amount":null,"investigation":null,"files":[]},{"id":2,"error_group_id":2,"type":"B","position":2,"status":"open","note":"Dörrens tätning behöver kontrolleras.","stops_work":false,"requirement":null,"amount":null,"investigation":null,"files":[]}],"notes":[]}"#,
        "workFacts": #"{"building":null,"outbuildings":[],"weather":null,"conditions":[{"id":"clear","name":"sol/klart"}],"ground":[{"id":"dry","name":"torr"}],"roof":[{"id":"dry","name":"torrt"}]}"#,
        "projectDetail": #"{"data":{"id":89,"reference":"P89","address":"Lovisagatan 2","customer":"Rakel Hatz AB","status":"active","inspector":"Christian Fynbo","city":"Stockholm","zip":"114 42","inspections_count":1,"documents_count":1,"can_view_parties":true,"team":[{"id":1,"name":"Christian Fynbo","role":"Ansvarig"},{"id":2,"name":"Anna Andersson","role":"Projektteam"}],"parties":[{"id":"contact:1","name":"Maria Östman","role":"customer","email":"maria@example.com","phone":"+46701112233"}]}}"#,
        "projectInspections": #"{"data":[{"id":189,"address":"Lovisagatan 2","name":"FB1 BYGG","status":"completed","reference":"B189","date":null,"display_date":"2026-05-13 09:00","city":"Stockholm","inspector":"Christian Fynbo","errors_count":2}],"meta":{"current_page":1,"last_page":1,"total":1}}"#,
        "documents": #"{"data":[{"id":7,"name":"Planritning.pdf","mime":"application/pdf","size":2048,"type":"document","date":"2026-12-10T09:00:00Z"}],"meta":{"current_page":1,"last_page":1,"total":1}}"#,
        "checklists": #"{"can_edit":true,"templates":[{"id":1,"name":"Badrum","items_count":1}],"checklists":[]}"#,
        "activeChecklist": #"{"id":1,"template_id":1,"name":"Badrum","status":"in_progress","items":[{"id":1,"label":"Golvbrunn","section":"Våtrum","result":"unchecked","note":null,"error_id":null}]}"#,
        "conversation": #"{"id":89,"kind":"project","title":"Lovisagatan 2","reference":"P89","can_send":true,"sms":{"enabled":true,"dry_run":true,"default_channel":"portal","recipients":[{"number":"+46701112233","contact_id":1,"name":"Maria Östman","default":true,"opted_out":false}],"price_per_part":1.5,"max_recipients":20,"extras":{"signature":"Mvh Christian, Nspector","signature_default":false,"card_line":null}},"messages":[{"id":10,"body":"Hej! När passar besiktningen?","author":"Maria Östman","is_mine":false,"editable":false,"channel":"portal","date":"2026-12-10 09:00","files":[{"id":7,"name":"Planritning.pdf","mime":"application/pdf","size":2048}],"sms":[],"sort":null}],"has_more":false}"#,
        "messageChoices": #"{"data":[{"id":89,"reference":"P89","address":"Lovisagatan 2","customer_name":"Rakel Hatz AB"}],"meta":{"current_page":1,"last_page":1,"total":1}}"#,
    ]
}
#endif
