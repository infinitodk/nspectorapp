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
    private static var savedMessages: [[String: Any]]?

    override func startLoading() {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        let path = request.url!.path
        let method = request.httpMethod ?? "GET"
        var responseCode = 200
        var contentType = "application/json"
        var data: Data
        if path.contains("/messages/project/") || path.contains("/messages/phone_thread/") {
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
            else if path.hasSuffix("findings") { key = "findings" }
            else if path.hasSuffix("inspections") { key = "inspections" }
            else { key = "detail" }
            data = Data(Self.fixtures[key]!.utf8)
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
        "conversation": #"{"id":89,"kind":"project","title":"Lovisagatan 2","reference":"P89","can_send":true,"sms":{"enabled":true,"dry_run":true,"default_channel":"portal","recipients":[{"number":"+46701112233","contact_id":1,"name":"Maria Östman","default":true,"opted_out":false}],"price_per_part":1.5,"max_recipients":20,"extras":{"signature":"Mvh Christian, Nspector","signature_default":false,"card_line":null}},"messages":[{"id":10,"body":"Hej! När passar besiktningen?","author":"Maria Östman","is_mine":false,"editable":false,"channel":"portal","date":"2026-12-10 09:00","files":[{"id":7,"name":"Planritning.pdf","mime":"application/pdf","size":2048}],"sms":[],"sort":null}],"has_more":false}"#,
        "messageChoices": #"{"data":[{"id":89,"reference":"P89","address":"Lovisagatan 2","customer_name":"Rakel Hatz AB"}],"meta":{"current_page":1,"last_page":1,"total":1}}"#,
    ]
}
#endif
