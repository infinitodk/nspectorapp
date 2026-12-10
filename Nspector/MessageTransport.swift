import Foundation

extension APIClient {
    func json<T: Decodable, Body: Encodable>(_ path: String, method: String = "POST", body: Body) async throws -> T {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        var request = messageRequest(path, method: method)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(body)
        let (data, response) = try await session.data(for: request)
        try validate(data: data, response: response)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: data)
    }

    func uploadMessage(_ path: String, payload: SendMessagePayload, files: [PendingAttachment]) async throws -> SendMessageResponse {
        let boundary = "Nspector-\(UUID().uuidString)"
        let temporary = try await Task.detached {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".multipart")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            let output = try FileHandle(forWritingTo: url)
            do {
                func write(_ value: String) throws { try output.write(contentsOf: Data(value.utf8)) }
                for (key, value) in ["request_id": payload.requestId, "channel": payload.channel, "body": payload.body] {
                    try write("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n")
                }
                for file in files {
                    let name = file.name.replacingOccurrences(of: "\"", with: "_").replacingOccurrences(of: "\r", with: "_").replacingOccurrences(of: "\n", with: "_")
                    try write("--\(boundary)\r\nContent-Disposition: form-data; name=\"files[]\"; filename=\"\(name)\"\r\nContent-Type: \(file.mime)\r\n\r\n")
                    let input = try FileHandle(forReadingFrom: file.url)
                    do {
                        while let chunk = try input.read(upToCount: 65_536), !chunk.isEmpty { try output.write(contentsOf: chunk) }
                        try input.close()
                    } catch { try? input.close(); throw error }
                    try write("\r\n")
                }
                try write("--\(boundary)--\r\n")
                try output.close()
                return url
            } catch {
                try? output.close()
                try? FileManager.default.removeItem(at: url)
                throw error
            }
        }.value
        defer { try? FileManager.default.removeItem(at: temporary) }
        var request = messageRequest(path, method: "POST")
        request.timeoutInterval = 180
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.upload(for: request, fromFile: temporary)
        try validate(data: data, response: response)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(SendMessageResponse.self, from: data)
    }

    func downloadAttachment(_ path: String, name: String, timeout: TimeInterval = 30) async throws -> URL {
        var request = messageRequest(path); request.timeoutInterval = timeout
        let (temporary, response) = try await session.download(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let data = (try? Data(contentsOf: temporary)) ?? Data()
            try? FileManager.default.removeItem(at: temporary)
            try validate(data: data, response: response)
            throw APIError(status: 0, message: "Filen kunde inte hämtas.")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("preview-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sanitized = name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\\", with: "_").replacingOccurrences(of: "\n", with: "_").replacingOccurrences(of: "\r", with: "_")
        let fileName = sanitized.isEmpty || sanitized == "." || sanitized == ".." ? "Bilaga" : sanitized
        let destination = directory.appendingPathComponent(fileName)
        try FileManager.default.moveItem(at: temporary, to: destination)
        return destination
    }

    private func messageRequest(_ path: String, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: server.appendingPathComponent("api/mobile/v1/" + path))
        request.httpMethod = method
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("sv", forHTTPHeaderField: "Accept-Language")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return request
    }
}

extension APIClient {
    func uploadInspectionPhoto(_ path: String, file: PendingAttachment) async throws -> WorkMutationResponse {
        guard file.mime.hasPrefix("image/"), file.size <= 25 * 1024 * 1024 else { throw APIError(status: 0, message: "Välj en bild på högst 25 MB.") }
        let boundary = "Nspector-\(UUID().uuidString)"
        let temporary = try await Task.detached {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".multipart")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            let output = try FileHandle(forWritingTo: url)
            do {
                let name = file.name.replacingOccurrences(of: "\"", with: "_").replacingOccurrences(of: "\r", with: "_").replacingOccurrences(of: "\n", with: "_")
                try output.write(contentsOf: Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"client_upload_id\"\r\n\r\n\(file.id.uuidString)\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\nContent-Type: \(file.mime)\r\n\r\n".utf8))
                let input = try FileHandle(forReadingFrom: file.url)
                defer { try? input.close() }
                while let data = try input.read(upToCount: 65_536), !data.isEmpty { try output.write(contentsOf: data) }
                try output.write(contentsOf: Data("\r\n--\(boundary)--\r\n".utf8)); try output.close()
                return url
            } catch { try? output.close(); try? FileManager.default.removeItem(at: url); throw error }
        }.value
        defer { try? FileManager.default.removeItem(at: temporary) }
        var request = messageRequest(path, method: "POST")
        request.timeoutInterval = 180
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.upload(for: request, fromFile: temporary)
        try validate(data: data, response: response)
        return try JSONDecoder().decode(WorkMutationResponse.self, from: data)
    }
}

extension APIClient {
    func uploadRoomScanMedia(_ path: String, item: LocalRoomScanMedia, captureId: String) async throws -> RoomScanMedia {
        let file = item.file
        guard ["model", "video"].contains(item.kind), file.size > 0, file.size <= RoomVideoSettings.maximumBytes else { throw APIError(status: 0, message: "Rumsfilen måste vara mindre än 64 MB.") }
        let boundary = "Nspector-\(UUID().uuidString)"
        let temporary = try await Task.detached {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".multipart")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            let output = try FileHandle(forWritingTo: url)
            do {
                for (key, value) in ["kind": item.kind, "client_upload_id": file.id.uuidString, "capture_id": captureId] {
                    try output.write(contentsOf: Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n".utf8))
                }
                let name = file.name.replacingOccurrences(of: "\"", with: "_").replacingOccurrences(of: "\r", with: "_").replacingOccurrences(of: "\n", with: "_")
                try output.write(contentsOf: Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\nContent-Type: \(file.mime)\r\n\r\n".utf8))
                let input = try FileHandle(forReadingFrom: file.url); defer { try? input.close() }
                while let data = try input.read(upToCount: 65_536), !data.isEmpty { try output.write(contentsOf: data) }
                try output.write(contentsOf: Data("\r\n--\(boundary)--\r\n".utf8)); try output.close()
                return url
            } catch { try? output.close(); try? FileManager.default.removeItem(at: url); throw error }
        }.value
        defer { try? FileManager.default.removeItem(at: temporary) }
        var request = messageRequest(path, method: "POST"); request.timeoutInterval = 300
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.upload(for: request, fromFile: temporary)
        try validate(data: data, response: response)
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(RoomScanMedia.self, from: data)
    }
}
