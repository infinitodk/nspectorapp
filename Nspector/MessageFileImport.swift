import Foundation
import CoreTransferable
import UniformTypeIdentifiers

struct ImportedMessageFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .data) { received in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("message-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(received.file.lastPathComponent)
            try FileManager.default.copyItem(at: received.file, to: url)
            return ImportedMessageFile(url: url)
        }
    }
}

enum MessageFileImport {
    static let maxBytes = 200 * 1024 * 1024
    static let extensions: Set<String> = ["jpg", "jpeg", "png", "webp", "gif", "heic", "heif", "mp4", "mov", "m4v", "pdf"]

    static func prepare(_ source: URL, alreadyCopied: Bool = false) throws -> PendingAttachment {
        var accepted = false
        defer {
            if alreadyCopied && !accepted { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        }
        let secured = source.startAccessingSecurityScopedResource()
        defer { if secured { source.stopAccessingSecurityScopedResource() } }
        let ext = source.pathExtension.lowercased()
        guard extensions.contains(ext) else { throw APIError(status: 0, message: "Välj en bild, video eller PDF-fil.") }
        let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maxBytes else { throw APIError(status: 0, message: "En bilaga får vara högst 200 MB.") }
        let url: URL
        if alreadyCopied { url = source }
        else {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("message-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            url = directory.appendingPathComponent(source.lastPathComponent)
            try FileManager.default.copyItem(at: source, to: url)
        }
        let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
        accepted = true
        return PendingAttachment(url: url, name: source.lastPathComponent, mime: mime, size: size)
    }
}
