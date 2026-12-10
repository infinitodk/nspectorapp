import SwiftUI
import PhotosUI
import UIKit

struct InspectionEntryEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let path: String
    let state: InspectionWorkState
    let kind: String
    let didSave: () async -> Void
    @State private var savedID: Int?
    @State private var requestID = UUID().uuidString
    @State private var text: String
    @State private var room: Int
    @State private var classification: String
    @State private var status: String
    @State private var reason: String
    @State private var risk: Bool
    @State private var riskText: String
    @State private var investigation: Bool
    @State private var investigationText: String
    @State private var ftuStatus: String
    @State private var showInReport: Bool
    @State private var stopsWork: Bool
    @State private var requirement: String
    @State private var amount: String
    @State private var performedBy: String
    @State private var dueDate: String
    @State private var paidBy: String
    @State private var photos: [PendingAttachment] = []
    @State private var selection: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var importing = false
    @State private var saving = false
    @State private var error: String?
    @State private var confirmDiscard = false
    @FocusState private var focused: TextPart?
    private enum TextPart { case description, risk, investigation }
    private var isNote: Bool { kind == "notes" }
    private var extra: String? { state.classifications.first { $0.id == classification }?.extra }
    private var canSave: Bool {
        !saving && !importing && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= (isNote ? 5000 : 10000)
        && (!isNote || (room != 0 && (!risk || !riskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) && (status == "noted" || !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)))
        && (amount.isEmpty || Int(amount) != nil)
    }
    init(path: String, state: InspectionWorkState, roomID: Int?, kind: String, finding: WorkFinding?, note: WorkNote?, didSave: @escaping () async -> Void) {
        self.path = path; self.state = state; self.kind = kind; self.didSave = didSave
        _savedID = State(initialValue: finding?.id ?? note?.id)
        _text = State(initialValue: finding?.note ?? note?.text ?? "")
        _room = State(initialValue: finding?.errorGroupId ?? note?.errorGroupId ?? roomID ?? 0)
        _classification = State(initialValue: finding?.type ?? state.defaultClassification ?? "")
        _status = State(initialValue: finding?.status ?? note?.status ?? (kind == "notes" ? "noted" : "open"))
        _reason = State(initialValue: note?.statusReason ?? "")
        _risk = State(initialValue: note?.raEnabled ?? false); _riskText = State(initialValue: note?.raText ?? "")
        _investigation = State(initialValue: note?.ftuEnabled ?? false); _investigationText = State(initialValue: note?.ftuText ?? "")
        _ftuStatus = State(initialValue: note?.ftuStatus ?? "proposed"); _showInReport = State(initialValue: note?.showInReport ?? true)
        _stopsWork = State(initialValue: finding?.stopsWork ?? false); _requirement = State(initialValue: finding?.requirement ?? "")
        _amount = State(initialValue: finding?.amount.map(String.init) ?? "")
        _performedBy = State(initialValue: finding?.investigation?.performedBy ?? ""); _dueDate = State(initialValue: finding?.investigation?.dueDate ?? ""); _paidBy = State(initialValue: finding?.investigation?.paidBy ?? "")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Plats") {
                    Picker("Rum eller plats", selection: $room) {
                        Text(isNote ? "Välj rum" : "Okategoriserade").tag(0)
                        ForEach(state.rooms) { Text($0.name).tag($0.id) }
                    }.accessibilityIdentifier("entry.room")
                }
                Section(isNote ? "Notering" : "Felbeskrivning") {
                    TextEditor(text: $text).focused($focused, equals: .description).frame(minHeight: 140).accessibilityIdentifier("entry.text")
                    Text("\(text.count)/\(isNote ? 5000 : 10000)").font(.caption).foregroundStyle(NSP.muted)
                }
                if isNote { noteFields } else { findingFields }
                Section("Bilder") {
                    HStack {
                        PhotosPicker(selection: $selection, maxSelectionCount: max(1, 10 - photos.count), matching: .images) { Label("Bildbibliotek", systemImage: "photo.on.rectangle") }.disabled(photos.count >= 10)
                        Spacer()
                        if UIImagePickerController.isSourceTypeAvailable(.camera) { Button { camera = true } label: { Label("Kamera", systemImage: "camera") }.disabled(photos.count >= 10) }
                    }.buttonStyle(.borderless)
                    if importing { ProgressView("Förbereder bilder…") }
                    ForEach(photos) { file in
                        HStack {
                            Label(file.name, systemImage: "photo").font(.subheadline).lineLimit(1)
                            Spacer()
                            Button { remove(file) } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless).accessibilityLabel("Ta bort \(file.name)")
                        }
                    }
                    Text("Bilderna laddas upp när du sparar. Högst 10 bilder, 25 MB per bild.").font(.caption).foregroundStyle(NSP.muted)
                }
                if let error { Section { Text(error).foregroundStyle(.red).accessibilityIdentifier("entry.error") } }
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(saving)
            .navigationTitle(isNote ? "Notering" : "Fel").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Klar") { focused = nil }.accessibilityIdentifier("entry.keyboard.done") }
                ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { confirmDiscard = true }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) { Button(saving ? "Sparar…" : "Spara") { Task { await save() } }.disabled(!canSave).accessibilityIdentifier("entry.save") }
            }
            .confirmationDialog("Lämna utan att spara?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Lämna", role: .destructive) { for file in photos { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }; dismiss() }
                Button("Fortsätt redigera", role: .cancel) {}
            }
            .sheet(isPresented: $camera) { MessageCamera { image in Task { await addCameraImage(image) } }.ignoresSafeArea() }
            .onChange(of: selection) { _, selected in Task { await importPhotos(selected) } }
        }.interactiveDismissDisabled(true)
    }
    @ViewBuilder private var findingFields: some View {
        Section("Klassning") {
            Picker("Klassning", selection: $classification) {
                Text("Ingen klassning").tag("")
                ForEach(state.classifications) { Text("\($0.id) · \($0.name)").tag($0.id) }
            }.accessibilityIdentifier("entry.classification")
            Picker("Status", selection: $status) {
                Text("Ej åtgärdat").tag("open"); Text("Åtgärdat och godkänt").tag("approved"); Text("Inväntar granskning").tag("pending"); Text("Ej godkänd åtgärd").tag("rejected"); Text("Delvis åtgärdat").tag("partly_resolved"); Text("Omklassificerat").tag("reclassified"); Text("Under diskussion").tag("under_discussion"); Text("Hanteras mellan parterna").tag("handled_between_parties")
            }
            Toggle("Stoppar arbetet", isOn: $stopsWork)
            TextField("Så ska det vara (valfritt)", text: $requirement, axis: .vertical)
        }
        if extra == "belopp" || !amount.isEmpty { Section("Belopp") { TextField("Belopp i kronor", text: $amount).keyboardType(.numberPad) } }
        if extra == "utredning" || !performedBy.isEmpty {
            Section("Särskild utredning") {
                TextField("Utförs av", text: $performedBy)
                TextField("Senast, ÅÅÅÅ-MM-DD", text: $dueDate).autocorrectionDisabled()
                TextField("Bekostas av", text: $paidBy)
            }
        }
    }
    @ViewBuilder private var noteFields: some View {
        Section("Omfattning") {
            Picker("Besiktigat", selection: $status) {
                Text("Noterat").tag("noted"); Text("Delvis besiktigat").tag("partial"); Text("Ej besiktigat").tag("not_inspected")
            }
            if status != "noted" { TextField("Skäl till begränsningen", text: $reason, axis: .vertical).accessibilityIdentifier("entry.reason") }
            Toggle("Visa i utlåtandet", isOn: $showInReport)
        }
        Section("Riskanalys") {
            Toggle("Riskanalys", isOn: $risk).accessibilityIdentifier("entry.risk")
            if risk { TextEditor(text: $riskText).focused($focused, equals: .risk).frame(minHeight: 90).accessibilityIdentifier("entry.risk-text"); Text("Beskriv risken och varför den bedöms finnas.").font(.caption).foregroundStyle(NSP.muted) }
        }
        Section("Fortsatt teknisk utredning") {
            Toggle("Föreslå utredning", isOn: $investigation)
            if investigation {
                TextEditor(text: $investigationText).focused($focused, equals: .investigation).frame(minHeight: 90)
                Picker("Utredningens status", selection: $ftuStatus) { Text("Föreslagen").tag("proposed"); Text("Beställd").tag("ordered"); Text("Utförd").tag("done") }
            }
        }
    }
    private func save() async {
        guard let api = store.client, canSave else { return }
        saving = true; error = nil
        defer { saving = false }
        do {
            let endpoint = path + "/\(kind)" + (savedID.map { "/\($0)" } ?? "")
            let response: WorkMutationResponse
            if isNote {
                response = try await api.json(endpoint, method: savedID == nil ? "POST" : "PATCH", body: WorkNotePayload(requestId: requestID, errorGroupId: room, text: text, status: status, statusReason: reason, raEnabled: risk, raText: riskText, ftuEnabled: investigation, ftuText: investigationText, ftuStatus: ftuStatus, showInReport: showInReport))
            } else {
                response = try await api.json(endpoint, method: savedID == nil ? "POST" : "PATCH", body: WorkFindingPayload(requestId: requestID, note: text, type: classification.isEmpty ? nil : classification, errorGroupId: room == 0 ? nil : room, status: status, stopsWork: stopsWork, requirement: requirement, amount: Int(amount), investigation: extra == "utredning" || !performedBy.isEmpty ? WorkInvestigation(performedBy: performedBy, dueDate: dueDate.isEmpty ? nil : dueDate, paidBy: paidBy) : nil))
            }
            savedID = response.savedID ?? savedID
            guard let savedID else { throw APIError(status: 0, message: "Posten kunde inte identifieras. Uppdatera listan innan du försöker igen.") }
            while let file = photos.first {
                _ = try await api.uploadInspectionPhoto(path + "/\(kind)/\(savedID)/photos", file: file)
                remove(file)
            }
            await didSave(); dismiss()
        } catch { self.error = (savedID != nil && !photos.isEmpty ? "Texten är sparad. Återstående bilder kunde inte laddas upp. Försök spara igen.\n" : "") + error.localizedDescription; store.handle(error) }
    }
    private func importPhotos(_ selected: [PhotosPickerItem]) async {
        importing = true; defer { importing = false; selection = [] }
        for item in selected {
            do { if let imported = try await item.loadTransferable(type: ImportedMessageFile.self) { try accept(MessageFileImport.prepare(imported.url, alreadyCopied: true)) } }
            catch { self.error = error.localizedDescription }
        }
    }
    private func addCameraImage(_ image: UIImage) async {
        do {
            guard let data = image.jpegData(compressionQuality: 0.9) else { throw APIError(status: 0, message: "Bilden kunde inte läsas.") }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("Besiktning.jpg"); try data.write(to: url)
            try accept(MessageFileImport.prepare(url, alreadyCopied: true))
        } catch { self.error = error.localizedDescription }
    }
    private func accept(_ file: PendingAttachment) throws {
        guard photos.count < 10, ["image/jpeg", "image/png", "image/webp", "image/heic", "image/heif"].contains(file.mime), file.size <= 25 * 1024 * 1024 else { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()); throw APIError(status: 0, message: "Välj högst 10 bilder på maximalt 25 MB per bild.") }
        photos.append(file)
    }
    private func remove(_ file: PendingAttachment) { photos.removeAll { $0.id == file.id }; try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
}

struct WorkRoomEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let path: String
    let types: [WorkChoice]
    let saved: (Int) async -> Void
    @State private var name = ""
    @State private var type = ""
    @State private var section = "inside"
    @State private var floor = ""
    @State private var saving = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                TextField("Rummets namn", text: $name).accessibilityIdentifier("room.name")
                Picker("Rumstyp", selection: $type) { Text("Ej angiven").tag(""); ForEach(types) { Text($0.name).tag($0.id) } }
                Picker("Placering", selection: $section) { Text("Invändigt").tag("inside"); Text("Utvändigt").tag("outside"); Text("Vind").tag("attic") }
                TextField("Våningsplan (valfritt)", text: $floor)
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle("Nytt rum").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() }.disabled(saving) }
                    ToolbarItem(placement: .confirmationAction) { Button(saving ? "Sparar…" : "Spara") { Task { await save() } }.disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("room.save") }
                }
        }.interactiveDismissDisabled(saving)
    }
    private func save() async {
        guard let api = store.client else { return }; saving = true; defer { saving = false }
        do {
            var body = ["name": name, "section": section, "floor": floor]; if !type.isEmpty { body["type"] = type }
            let response: WorkMutationResponse = try await api.request(path + "/rooms", method: "POST", body: body)
            guard let id = response.id else { return }; await saved(id); dismiss()
        } catch { self.error = error.localizedDescription; store.handle(error) }
    }
}
struct WorkRoomReviewEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let path: String
    let room: WorkRoom
    let saved: () async -> Void
    @State private var status: String
    @State private var note: String
    @State private var saving = false
    @State private var error: String?
    init(path: String, room: WorkRoom, saved: @escaping () async -> Void) {
        self.path = path; self.room = room; self.saved = saved
        _status = State(initialValue: room.status ?? "no_remarks"); _note = State(initialValue: room.statusNote ?? "")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section(room.name) { Picker("Bedömning", selection: $status) { Text("Utan anmärkning").tag("no_remarks"); Text("Delvis besiktigat").tag("partial"); Text("Ej besiktigat").tag("not_inspected") } }
                if status != "no_remarks" { Section("Skäl") { TextEditor(text: $note).frame(minHeight: 120) } }
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle("Genomgång av plats").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() }.disabled(saving) }
                    ToolbarItem(placement: .confirmationAction) { Button("Spara") { Task { await save() } }.disabled(saving || (status != "no_remarks" && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)) }
                }
        }.interactiveDismissDisabled(saving)
    }
    private func save() async {
        guard let api = store.client else { return }; saving = true; defer { saving = false }
        do { let _: WorkMutationResponse = try await api.request(path + "/rooms/\(room.id)/status", method: "PATCH", body: ["status": status, "status_note": note]); await saved(); dismiss() }
        catch { self.error = error.localizedDescription; store.handle(error) }
    }
}
