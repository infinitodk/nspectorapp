import Foundation
import Observation
import Network

@MainActor @Observable
final class FieldworkStore {
    private(set) var archive = FieldArchive()
    private(set) var libraries: [String: FieldLibrary] = [:]
    private(set) var downloadingLibraries: Set<String> = []
    private(set) var libraryErrors: [String: String] = [:]
    private(set) var isOffline = false
    private(set) var isSyncing = false
    private(set) var lastSynced: Date?
    private(set) var storageError: String?
    var activeSpaceID: Int?
    var isActive = true
    var onAuthenticationError: ((Error) -> Void)?
    let root: URL
    private var directory: URL?
    private(set) var lease = UUID()
    private var generation: UUID { lease }
    private var connected = true
    var networkUnavailable: Bool { !connected }
    private var api: APIClient?
    private var monitor: NWPathMonitor?
    private var syncTask: Task<Void, Never>?
    private var usable = false

    init(root: URL? = nil, monitoring: Bool = true) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Fieldwork", isDirectory: true)
        if monitoring {
            let monitor = NWPathMonitor(); self.monitor = monitor
            monitor.pathUpdateHandler = { [weak self] path in
                let online = path.status == .satisfied
                Task { @MainActor in
                    self?.connected = online; self?.isOffline = !online
                    if online { self?.scheduleSync() }
                }
            }
            monitor.start(queue: DispatchQueue(label: "nspector.field-network"))
        }
    }
    func activate(userID: Int, api: APIClient, spaceID: Int?) throws {
        deactivate()
        let folder = root.appendingPathComponent(FieldDraft.hash(Data((api.server.absoluteString + "|\(userID)").utf8)), isDirectory: true)
        do {
            try prepare(folder)
            let journal = folder.appendingPathComponent("journal.json")
            let saved = FileManager.default.fileExists(atPath: journal.path) ? try JSONDecoder().decode(FieldArchive.self, from: Data(contentsOf: journal)) : FieldArchive()
            guard saved.version == 1 else { throw APIError(status: 0, message: "Det lokala arbetsformatet kan inte läsas. Sparade uppgifter har behållits.") }
            archive = saved; directory = folder; self.api = api; activeSpaceID = spaceID; usable = true
            for path in saved.libraryPaths {
                if let value = try? JSONDecoder().decode(FieldLibrary.self, from: Data(contentsOf: file("library", key: path, directory: folder))) { libraries[path] = value }
            }
            try commit { state in
                for index in state.jobs.indices where state.jobs[index].errorStatus == 401 { state.jobs[index].blocked = false; state.jobs[index].error = nil; state.jobs[index].errorStatus = nil }
            }
            storageError = nil
        } catch { storageError = error.localizedDescription; throw error }
    }
    func deactivate() {
        lease = UUID(); syncTask?.cancel(); syncTask = nil
        api = nil; directory = nil; usable = false; activeSpaceID = nil
        archive = FieldArchive(); libraries = [:]; downloadingLibraries = []; libraryErrors = [:]; isSyncing = false; lastSynced = nil; storageError = nil
    }
    private func prepare(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        var url = folder; try url.setResourceValues(values)
    }
    private func file(_ prefix: String, key: String, directory: URL) -> URL { directory.appendingPathComponent(prefix + "-" + FieldDraft.hash(Data(key.utf8)) + ".json") }
    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        do { let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys; try encoder.encode(value).write(to: url, options: [.atomic, .completeFileProtection]); storageError = nil }
        catch { storageError = "Kan inte spara på enheten: " + error.localizedDescription; throw error }
    }
    private func commit(_ edit: (inout FieldArchive) throws -> Void) throws {
        guard usable, let directory else { throw APIError(status: 0, message: storageError ?? "Det lokala arbetslagret är inte tillgängligt.") }
        var next = archive; try edit(&next)
        try write(next, to: directory.appendingPathComponent("journal.json")); archive = next
    }
    static func canCache(_ path: String) -> Bool {
        path.range(of: #"^\d+/(dashboard|projects(/\d+(/inspections)?)?|inspections(/\d+(/(work|findings|checklists))?)?)$"#, options: .regularExpression) != nil
    }
    static func cacheKey(_ path: String, query: [URLQueryItem]) -> String {
        var components = URLComponents(); components.queryItems = query.sorted { ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "") }
        return path + "?" + (components.percentEncodedQuery ?? "")
    }
    func cached(_ path: String, query: [URLQueryItem] = []) -> FieldCacheRecord? {
        guard usable, Self.canCache(path), let directory else { return nil }
        return try? JSONDecoder().decode(FieldCacheRecord.self, from: Data(contentsOf: file("cache", key: Self.cacheKey(path, query: query), directory: directory)))
    }
    func record(_ data: Data, path: String, query: [URLQueryItem] = []) throws {
        guard usable, Self.canCache(path), let directory else { return }
        try write(FieldCacheRecord(data: data, date: Date()), to: file("cache", key: Self.cacheKey(path, query: query), directory: directory))
        if path.range(of: #"^\d+/inspections/\d+$"#, options: .regularExpression) != nil {
            try commit { $0.packs[path + "/work"] = FieldCacheRecord(data: data, date: Date()) }
        }
        isOffline = false
    }
    func usedOfflineCopy() { isOffline = true }
    func cachedState(_ path: String) -> InspectionWorkState? {
        guard let data = cached(path)?.data else { return nil }
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try? decoder.decode(InspectionWorkState.self, from: data)
    }
    func savedInspections(spaceID: Int) -> [Inspection] {
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        return archive.packs.filter { $0.key.hasPrefix("\(spaceID)/") && cached($0.key) != nil }
            .sorted { $0.value.date > $1.value.date }
            .compactMap { try? decoder.decode(InspectionDetail.self, from: $0.value.data).data }
    }
    func jobs(_ path: String) -> [FieldJob] { archive.jobs.filter { $0.path == path } }
    func drafts(_ path: String) -> [FieldDraft] { archive.drafts.values.filter { $0.path == path && $0.hasChanges }.sorted { $0.updatedAt > $1.updatedAt } }
    func hasUnsent(_ path: String) -> Bool { !jobs(path).isEmpty || !drafts(path).isEmpty || archive.captures.values.contains { $0.path == path } }
    func pendingTarget(_ path: String, kind: String, id: Int) -> Bool { jobs(path).contains { $0.draft?.kind == kind && $0.draft?.savedId == id } }
    func recovered(_ draft: FieldDraft) -> FieldDraft? { archive.drafts.values.first { $0.key == draft.key } }
    func saveDraft(_ draft: FieldDraft) throws {
        try commit { if draft.hasChanges { $0.drafts[draft.id.uuidString] = draft } else { $0.drafts.removeValue(forKey: draft.id.uuidString) } }
    }
    func discardDraft(_ id: UUID) throws {
        let files = archive.drafts[id.uuidString]?.photos ?? []
        try commit { $0.drafts.removeValue(forKey: id.uuidString) }
        clean(files)
    }
    func fileURL(_ item: FieldFile) throws -> URL {
        guard let directory else { throw APIError(status: 0, message: "Logga in för att öppna den sparade filen.") }
        let url = directory.appendingPathComponent(item.relativePath).standardizedFileURL
        guard url.path.hasPrefix(directory.appendingPathComponent("files").path + "/") else { throw APIError(status: 0, message: "Den lokala filsökvägen är ogiltig.") }
        return url
    }
    func attachment(_ file: FieldFile) throws -> PendingAttachment { PendingAttachment(id: file.id, url: try fileURL(file), name: file.name, mime: file.mime, size: file.size) }
    func adopt(_ input: PendingAttachment) throws -> FieldFile {
        guard usable, let directory else { throw APIError(status: 0, message: "Det lokala arbetslagret är inte tillgängligt.") }
        let ext = input.url.pathExtension.lowercased().filter { $0.isLetter || $0.isNumber }
        let relative = "files/" + input.id.uuidString + "." + (ext.isEmpty || ext.count > 8 ? "bin" : ext)
        let result = FieldFile(id: input.id, name: input.name, mime: input.mime, size: input.size, relativePath: relative)
        let target = directory.appendingPathComponent(relative)
        if target.standardizedFileURL != input.url.standardizedFileURL {
            try prepare(directory.appendingPathComponent("files", isDirectory: true))
            if !FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.copyItem(at: input.url, to: target)
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: target.path)
            }
        }
        return result
    }
    func clean(_ files: [FieldFile]) {
        let referenced = Set(archive.drafts.values.flatMap(\.photos).map(\.id) + archive.jobs.flatMap(\.files).map(\.id) + archive.captures.values.flatMap(\.files).map(\.id))
        for file in files where !referenced.contains(file.id) { if let url = try? fileURL(file) { try? FileManager.default.removeItem(at: url) } }
    }
    func submit(_ draft: FieldDraft) throws {
        guard draft.isValid else { throw APIError(status: 0, message: "Kontrollera beskrivningen och de obligatoriska fälten.") }
        if let id = draft.savedId, pendingTarget(draft.path, kind: draft.kind, id: id) { throw APIError(status: 0, message: "En tidigare ändring väntar på uppladdning. Den är säkert sparad på enheten.") }
        var job = FieldJob(path: draft.path, kind: .entry); job.draft = draft; job.files = draft.photos; job.remoteID = draft.savedId
        try commit { $0.jobs.append(job); $0.drafts.removeValue(forKey: draft.id.uuidString) }
        scheduleSync()
    }
    func enqueueRoom(path: String, name: String, type: String, section: String, floor: String) throws -> Int {
        let local = -Int.random(in: 1...Int.max / 4)
        var values = ["request_id": UUID().uuidString, "name": name, "section": section, "floor": floor]; if !type.isEmpty { values["type"] = type }
        var job = FieldJob(path: path, kind: .room); job.roomID = local; job.body = try JSONSerialization.data(withJSONObject: values)
        try commit { $0.jobs.append(job) }; scheduleSync(); return local
    }
    func enqueueCommand(path: String, kind: FieldJob.Kind, room: WorkRoom? = nil, body: [String: String] = [:]) throws {
        if jobs(path).contains(where: { $0.kind == kind && $0.roomID == room?.id }) { throw APIError(status: 0, message: "En tidigare ändring väntar redan på uppladdning.") }
        var job = FieldJob(path: path, kind: kind); job.roomID = room?.id
        var values = body; values["request_id"] = job.id.uuidString
        if let room { job.baseRoomRevision = Self.roomRevision(room); values["expected_revision"] = job.baseRoomRevision }
        if kind == .roomStatus && values["status"] == "no_remarks" { values["status_note"] = "" }
        job.body = try JSONSerialization.data(withJSONObject: values)
        try commit { $0.jobs.append(job) }; scheduleSync()
    }
    func resolvedRoom(_ path: String, id: Int) -> Int { archive.roomMappings[path + "|\(id)"] ?? id }
    func addingLocalRooms(to source: InspectionWorkState, path: String) -> InspectionWorkState {
        var state = source
        for job in jobs(path) where job.kind == .room && job.remoteID == nil {
            if let local = job.roomID, let body = job.body, let values = try? JSONSerialization.jsonObject(with: body) as? [String: String] {
                state.rooms.append(WorkRoom(id: local, name: values["name"] ?? "Nytt rum", type: values["type"], section: values["section"], floor: values["floor"], status: nil, statusNote: nil, included: true, present: true))
            }
        }
        if jobs(path).contains(where: { $0.kind == .start }) { state.started = true }
        return state
    }
    static func roomRevision(_ room: WorkRoom) -> String { FieldDraft.hash(Data([room.status ?? "", room.statusNote ?? ""].joined(separator: "|").utf8)) }
    func capture(path: String, roomID: Int) -> FieldCaptureDraft? { archive.captures[path + "|\(roomID)"] }
    func captureForViewing(path: String, roomID: Int) -> FieldCaptureDraft? {
        if let saved = capture(path: path, roomID: roomID) { return saved }
        guard let job = jobs(path).first(where: { $0.kind == .scan && resolvedRoom(path, id: $0.roomID ?? 0) == roomID }), let captureId = job.captureId else { return nil }
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        let scan = job.body.flatMap { try? decoder.decode(RoomScanData.self, from: $0) }
        return FieldCaptureDraft(path: path, roomID: roomID, captureId: captureId, scan: scan, files: job.files, fileKinds: job.fileKinds, baseRevision: job.baseRoomRevision ?? "none")
    }
    func stashCapture(path: String, room: WorkRoom, scan: RoomScanData?, media: [LocalRoomScanMedia], captureId: String, lease: UUID) throws {
        guard self.lease == lease else { throw CancellationError() }
        if capture(path: path, roomID: room.id)?.captureId == captureId { return }
        var files: [FieldFile] = []; var kinds: [String: String] = [:]
        do {
            for item in media { let file = try adopt(item.file); files.append(file); kinds[file.id.uuidString] = item.kind }
            let saved = FieldCaptureDraft(path: path, roomID: room.id, captureId: captureId, scan: scan, files: files, fileKinds: kinds, baseRevision: room.roomScan?.captureId ?? room.roomScan?.capturedAt ?? "none")
            let old = archive.captures[saved.key]?.files ?? []
            try commit { $0.captures[saved.key] = saved }; clean(old)
        } catch { clean(files); throw error }
    }
    func discardCapture(path: String, roomID: Int) throws {
        let key = path + "|\(roomID)"; let files = archive.captures[key]?.files ?? []
        try commit { $0.captures.removeValue(forKey: key) }; clean(files)
    }
    func submitCapture(path: String, roomID: Int) throws {
        guard let capture = capture(path: path, roomID: roomID) else { throw APIError(status: 0, message: "Skanningen behöver först sparas på enheten.") }
        var job = FieldJob(path: path, kind: .scan); job.roomID = roomID; job.captureId = capture.captureId
        job.files = capture.files; job.fileKinds = capture.fileKinds; job.baseRoomRevision = capture.baseRevision
        if let scan = capture.scan {
            let encoder = JSONEncoder(); encoder.keyEncodingStrategy = .convertToSnakeCase
            var values = try JSONSerialization.jsonObject(with: encoder.encode(scan)) as! [String: Any]
            values["expected_revision"] = capture.baseRevision; values["request_id"] = job.id.uuidString
            job.body = try JSONSerialization.data(withJSONObject: values, options: .sortedKeys)
        }
        try commit { $0.jobs.append(job); $0.captures.removeValue(forKey: capture.key) }; scheduleSync()
    }
    func retry(_ id: UUID) throws { try commit { if let index = $0.jobs.firstIndex(where: { $0.id == id }) { $0.jobs[index].blocked = false; $0.jobs[index].error = nil; $0.jobs[index].errorStatus = nil } }; scheduleSync() }
    func reopen(_ id: UUID) throws {
        guard let job = archive.jobs.first(where: { $0.id == id }), !job.attempted, let draft = job.draft else { throw APIError(status: 0, message: "Uppladdningen kan redan ha nått servern. Vänta på synk eller kopiera texten innan du skapar en ny post.") }
        try commit { $0.drafts[draft.id.uuidString] = draft; $0.jobs.removeAll { $0.id == id } }
    }
    func discardRejected(_ id: UUID) throws {
        guard let job = archive.jobs.first(where: { $0.id == id }), job.blocked else {
            throw APIError(status: 0, message: "Uppladdningen kan redan ha nått servern. Synka innan du tar bort det lokala arbetet.")
        }
        try commit { $0.jobs.removeAll { $0.id == id } }; clean(job.files)
    }
    private func update(_ id: UUID, _ action: (inout FieldJob) -> Void) throws {
        try commit { if let index = $0.jobs.firstIndex(where: { $0.id == id }) { action(&$0.jobs[index]) } }
    }
    func scheduleSync() {
        guard connected, isActive, api != nil, !isSyncing else { return }
        syncTask = Task { await sync() }
    }
    func sync() async {
        guard !isSyncing, connected, isActive, var api, let space = activeSpaceID else { return }
        api.fieldwork = nil
        let token = generation; isSyncing = true
        defer { if generation == token { isSyncing = false } }
        for original in archive.jobs where !original.blocked && original.path.hasPrefix("\(space)/") {
            guard generation == token, activeSpaceID == space, !Task.isCancelled, isActive else { return }
            do {
                let bytes = try await api.send(original.path)
                guard generation == token, activeSpaceID == space else { return }
                let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
                let state = try decoder.decode(InspectionWorkState.self, from: bytes)
                guard state.canEdit else { throw APIError(status: 423, message: "Besiktningen är låst eller din behörighet har ändrats. Dina uppgifter finns kvar på enheten.") }
                try record(bytes, path: original.path)
                var job = archive.jobs.first { $0.id == original.id } ?? original
                if !job.textCommitted {
                    try update(job.id) { $0.attempted = true }
                    let response: WorkMutationResponse
                    switch job.kind {
                    case .entry:
                        guard let draft = job.draft else { throw APIError(status: 422, message: "Uppgiften saknar ett lokalt utkast.") }
                        if draft.savedId != nil && draft.revision == nil { throw APIError(status: 409, message: "Öppna originalposten uppkopplad innan den ändras. Ditt utkast har behållits.") }
                        let room = resolvedRoom(job.path, id: draft.room)
                        guard room >= 0 else { throw APIError(status: 409, message: "Rummet behöver laddas upp först.") }
                        response = try await api.fieldJSON(job.path + "/\(draft.kind)" + (draft.savedId.map { "/\($0)" } ?? ""), method: draft.savedId == nil ? "POST" : "PATCH", data: draft.payload(roomID: room))
                    case .room:
                        response = try await api.fieldJSON(job.path + "/rooms", method: "POST", data: job.body ?? Data())
                    case .start:
                        response = state.started ? WorkMutationResponse() : try await api.fieldJSON(job.path + "/start", method: "POST", data: Data("{}".utf8))
                    case .roomStatus:
                        let roomID = resolvedRoom(job.path, id: job.roomID ?? 0)
                        guard let room = state.rooms.first(where: { $0.id == roomID }) else { throw APIError(status: 409, message: "Rummet kunde inte hittas. Din bedömning finns kvar på enheten.") }
                        let desired = job.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] } ?? [:]
                        let alreadySaved = room.status == desired["status"] && (room.statusNote ?? "") == (desired["status_note"] ?? "")
                        response = alreadySaved ? WorkMutationResponse() : try await api.fieldJSON(job.path + "/rooms/\(roomID)/status", method: "PATCH", data: job.body ?? Data())
                    case .scan:
                        response = WorkMutationResponse()
                    }
                    guard generation == token, activeSpaceID == space else { return }
                    let id = response.savedID ?? job.remoteID
                    if job.kind == .entry || job.kind == .room { guard id != nil else { throw APIError(status: 0, message: "Serverns kvittens saknade postens ID. Uppgiften har behållits.") } }
                    try update(job.id) { $0.remoteID = id; $0.textCommitted = true; $0.error = nil }
                    if job.kind == .room, let local = job.roomID, let id { try commit { $0.roomMappings[job.path + "|\(local)"] = id } }
                    job = archive.jobs.first { $0.id == original.id }!
                }
                if job.kind == .room, let local = job.roomID, let id = job.remoteID, archive.roomMappings[job.path + "|\(local)"] == nil { try commit { $0.roomMappings[job.path + "|\(local)"] = id } }
                if job.kind == .scan {
                    let roomID = resolvedRoom(job.path, id: job.roomID ?? 0)
                    guard let room = state.rooms.first(where: { $0.id == roomID }) else { throw APIError(status: 409, message: "Skanningens rum kunde inte hittas. Filerna finns kvar på enheten.") }
                    if job.body != nil && !job.files.isEmpty {
                        let current = room.roomScan?.captureId ?? room.roomScan?.capturedAt ?? "none"
                        guard current == job.baseRoomRevision || current == job.captureId else { throw APIError(status: 409, message: "En ny skanning finns redan för rummet. Dina filer är sparade på enheten.") }
                    }
                }
                for file in job.files {
                    guard generation == token, activeSpaceID == space, !Task.isCancelled else { return }
                    if job.kind == .scan, let captureId = job.captureId, let kind = job.fileKinds[file.id.uuidString] {
                        let roomID = resolvedRoom(job.path, id: job.roomID ?? 0)
                        let _: RoomScanMedia = try await api.uploadRoomScanMedia(job.path + "/rooms/\(roomID)/scan/files", item: LocalRoomScanMedia(kind: kind, file: attachment(file)), captureId: captureId)
                    } else {
                        guard let draft = job.draft, let id = job.remoteID else { throw APIError(status: 422, message: "Bilden saknar en sparad post.") }
                        _ = try await api.uploadInspectionPhoto(job.path + "/\(draft.kind)/\(id)/photos", file: attachment(file))
                    }
                    guard generation == token, activeSpaceID == space else { return }
                    try update(job.id) { $0.files.removeAll { $0.id == file.id } }; clean([file])
                }
                if job.kind == .scan, let body = job.body {
                    let roomID = resolvedRoom(job.path, id: job.roomID ?? 0)
                    let _: WorkMutationResponse = try await api.fieldJSON(job.path + "/rooms/\(roomID)/scan", method: "PUT", data: body)
                    guard generation == token, activeSpaceID == space else { return }
                }
                let refreshed = try await api.send(job.path)
                guard generation == token, activeSpaceID == space else { return }
                try record(refreshed, path: job.path)
                try commit { $0.jobs.removeAll { $0.id == job.id } }; clean(job.files); lastSynced = Date()
            } catch {
                guard generation == token, activeSpaceID == space else { return }
                let status = (error as? APIError)?.status
                let blocked = status.map { [401, 403, 404, 409, 410, 422, 423].contains($0) } ?? false
                try? update(original.id) { $0.error = error.localizedDescription; $0.blocked = blocked; $0.errorStatus = status }
                if FieldNetworkError.isOffline(error) { isOffline = true }
                if status == 401 { onAuthenticationError?(error); return }
                if !blocked { return }
            }
        }
    }
    static func libraryKey(_ path: String, isNote: Bool) -> String { isNote ? path + "|notes" : path }
    func loadLibrary(_ path: String, isNote: Bool = false) async {
        let key = Self.libraryKey(path, isNote: isNote)
        guard connected, var api, let directory else { return }
        guard !downloadingLibraries.contains(key) else { return }
        downloadingLibraries.insert(key); libraryErrors[key] = nil
        api.fieldwork = nil; let token = generation
        defer { if generation == token { downloadingLibraries.remove(key) } }
        do {
            var page = 1; var entries: [FieldTemplate] = []; var first: FieldLibraryPage?
            repeat {
                let response: FieldLibraryPage = try await api.request(path + "/library", query: [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "kind", value: isNote ? "notes" : "findings")])
                guard generation == token, !Task.isCancelled else { return }
                if first == nil { first = response }; entries.append(contentsOf: response.data)
                if page >= response.meta.lastPage { break }; page += 1
                guard page <= 200 else { throw APIError(status: 0, message: "Biblioteket är för stort för den här hämtningen.") }
            } while true
            guard let first else { return }
            let library = FieldLibrary(entries: entries, favorites: first.favorites, recents: first.recents, phrases: first.phrases)
            try write(library, to: file("library", key: key, directory: directory))
            try commit { if !$0.libraryPaths.contains(key) { $0.libraryPaths.append(key) } }
            libraries[key] = library; isOffline = false
        } catch { if generation == token { libraryErrors[key] = error.localizedDescription; if FieldNetworkError.isOffline(error) { isOffline = true }; if (error as? APIError)?.status == 401 { onAuthenticationError?(error) } } }
    }
}
