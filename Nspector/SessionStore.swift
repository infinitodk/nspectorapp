import Foundation
import Security
import Observation

struct KeychainStore {
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.nspector.app",
         kSecAttrAccount as String: "session"]
    }

    func read() -> SavedSession? {
        var attributes = query
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(attributes as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(SavedSession.self, from: data)
    }

    func save(_ value: SavedSession) throws {
        let data = try JSONEncoder().encode(value)
        let updates = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, updates as CFDictionary)
        if status == errSecItemNotFound {
            var attributes = query
            attributes[kSecValueData as String] = data
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(attributes as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw APIError(status: 0, message: "Inloggningen kunde inte sparas säkert på enheten.") }
    }

    func clear() { SecItemDelete(query as CFDictionary) }
}

@MainActor @Observable
final class SessionStore {
    var account: Account?
    var spaces: [Workspace] = []
    var selectedSpace: Workspace?
    var client: APIClient?
    var isRestoring = true
    var restorationError: String?
    let fieldwork: FieldworkStore
    var messageDrafts: [String: MessageDraft] = [:]
    private let keychain = KeychainStore()
    private let networkSession: URLSession
    private let persistsSession: Bool

    init(networkSession: URLSession = .shared, persistsSession: Bool = true, fieldwork: FieldworkStore? = nil) {
        self.fieldwork = fieldwork ?? FieldworkStore(root: persistsSession ? nil : FileManager.default.temporaryDirectory.appendingPathComponent("test-fieldwork-" + UUID().uuidString), monitoring: persistsSession)
        self.networkSession = networkSession
        self.persistsSession = persistsSession
    }

    func restore() async {
        defer { isRestoring = false }
        guard persistsSession, let saved = keychain.read() else { return }
        guard saved.server.host == AppConfiguration.server.host else { keychain.clear(); return }
        let api = APIClient(server: saved.server, token: saved.token, session: networkSession)
        do {
            let response: SessionResponse = try await api.request("session")
            apply(response, api: api)
        } catch {
            if (error as? APIError)?.status == 401 { keychain.clear() }
            if FieldNetworkError.isOffline(error), let snapshot = try? loadFieldSession(saved) {
                apply(SessionResponse(token: nil, user: snapshot.user, spaces: snapshot.spaces), api: api)
                selectedSpace = snapshot.selectedSpace.flatMap { value in spaces.first { $0.id == value.id } } ?? spaces.first
                fieldwork.activeSpaceID = selectedSpace?.id; fieldwork.usedOfflineCopy()
                return
            }
            restorationError = error.localizedDescription
        }
    }

    func login(server: String, email: String, password: String) async throws {
        var api = APIClient(server: try APIClient.serverURL(server), session: networkSession)
        let response: SessionResponse = try await api.request("session", method: "POST", body: [
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password, "device_name": "Nspector iOS"
        ])
        guard let token = response.token else { throw APIError(status: 0, message: "Servern returnerade ingen inloggning.") }
        api.token = token
        do { if persistsSession { try keychain.save(SavedSession(server: api.server, token: token)) } }
        catch {
            _ = try? await api.send("session", method: "DELETE")
            throw error
        }
        apply(response, api: api)
    }

    private func apply(_ response: SessionResponse, api: APIClient) {
        var api = api; api.fieldwork = fieldwork
        client = api
        account = response.user
        spaces = response.spaces
        selectedSpace = response.spaces.first
        do { try fieldwork.activate(userID: response.user.id, api: api, spaceID: selectedSpace?.id) }
        catch { restorationError = error.localizedDescription }
        api.fieldworkScope = fieldwork.lease; client = api
        fieldwork.onAuthenticationError = { [weak self] in self?.handle($0) }
        if let token = api.token {
            let snapshot = FieldSessionSnapshot(user: response.user, spaces: response.spaces, selectedSpace: selectedSpace, fingerprint: FieldDraft.hash(Data((api.server.absoluteString + token).utf8)))
            do {
                try FileManager.default.createDirectory(at: fieldwork.root, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
                try JSONEncoder().encode(snapshot).write(to: fieldwork.root.appendingPathComponent("last-session.json"), options: [.atomic, .completeFileProtection])
            } catch { restorationError = "Offline-inloggningen kunde inte sparas: " + error.localizedDescription }
        }
        fieldwork.scheduleSync()
    }
    private func loadFieldSession(_ session: SavedSession) throws -> FieldSessionSnapshot {
        let snapshot = try JSONDecoder().decode(FieldSessionSnapshot.self, from: Data(contentsOf: fieldwork.root.appendingPathComponent("last-session.json")))
        guard snapshot.fingerprint == FieldDraft.hash(Data((session.server.absoluteString + session.token).utf8)) else { throw APIError(status: 401, message: "Den sparade inloggningen stämmer inte.") }
        return snapshot
    }

    func handle(_ error: Error) {
        if (error as? APIError)?.status == 401 { clear() }
    }

    func logout() async throws {
        if let client {
            do { _ = try await client.send("session", method: "DELETE") }
            catch {
                if (error as? APIError)?.status != 401 { throw error }
            }
        }
        clear()
    }

    private func clear() {
        if persistsSession { keychain.clear() }
        fieldwork.deactivate()
        for draft in messageDrafts.values {
            for file in draft.files { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        }
        messageDrafts = [:]
        account = nil
        client = nil
        spaces = []
        selectedSpace = nil
    }
}
