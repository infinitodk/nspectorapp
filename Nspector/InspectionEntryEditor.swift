import SwiftUI
import PhotosUI
import UIKit

struct InspectionEntryEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let path: String
    let state: InspectionWorkState
    let kind: String
    let didSave: () async -> Void
    @State private var draft: FieldDraft
    @State private var ready = false
    @State private var submitted = false
    @State private var lastSaved: Date?
    @State private var showLibrary = false
    @State private var chosenTemplate: FieldTemplate?
    @State private var confirmTemplate = false
    private let initialDraft: FieldDraft?
    @State private var selection: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var importing = false
    @State private var saving = false
    @State private var error: String?
    @State private var confirmDiscard = false
    @FocusState private var focused: TextPart?
    private enum TextPart { case description, risk, investigation }
    private var isNote: Bool { kind == "notes" }
    private var extra: String? { state.classifications.first { $0.id == draft.classification }?.extra }
    private var canSave: Bool { ready && !saving && !importing && draft.isValid }
    init(path: String, state: InspectionWorkState, roomID: Int?, kind: String, finding: WorkFinding?, note: WorkNote?, initialDraft: FieldDraft? = nil, didSave: @escaping () async -> Void) {
        self.path = path; self.state = state; self.kind = kind; self.didSave = didSave; self.initialDraft = initialDraft
        var value = FieldDraft(path: path, kind: kind)
        value.savedId = finding?.id ?? note?.id; value.revision = finding?.revision ?? note?.revision
        value.text = finding?.note ?? note?.text ?? ""; value.room = finding?.errorGroupId ?? note?.errorGroupId ?? roomID ?? 0
        value.classification = finding?.type ?? state.defaultClassification ?? ""; value.status = finding?.status ?? note?.status ?? (kind == "notes" ? "noted" : "open")
        value.reason = note?.statusReason ?? ""; value.risk = note?.raEnabled ?? false; value.riskText = note?.raText ?? ""
        value.investigation = note?.ftuEnabled ?? false; value.investigationText = note?.ftuText ?? ""; value.ftuStatus = note?.ftuStatus ?? "proposed"; value.showInReport = note?.showInReport ?? true
        value.stopsWork = finding?.stopsWork ?? false; value.requirement = finding?.requirement ?? ""; value.amount = finding?.amount.map(String.init) ?? ""
        value.performedBy = finding?.investigation?.performedBy ?? ""; value.dueDate = finding?.investigation?.dueDate ?? ""; value.paidBy = finding?.investigation?.paidBy ?? ""
        value.defectCatalogId = finding?.defectCatalogId; value.noteCatalogEntryId = note?.noteCatalogEntryId; value.title = note?.title
        value.markBaseline(); _draft = State(initialValue: initialDraft ?? value)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { showLibrary = true } label: { Label(isNote ? "Välj ur noteringskatalogen" : "Välj standardfel eller egen feltext", systemImage: "text.book.closed") }.accessibilityIdentifier("entry.library")
                    if store.fieldwork.libraries[FieldworkStore.libraryKey(path, isNote: isNote)] == nil { Text("Öppna besiktningen uppkopplad för att hämta biblioteket till enheten.").font(.caption).foregroundStyle(NSP.muted) }
                }
                Section("Plats") {
                    Picker("Rum eller plats", selection: $draft.room) {
                        Text(isNote ? "Välj rum" : "Okategoriserade").tag(0)
                        ForEach(state.rooms) { Text($0.name).tag($0.id) }
                    }.accessibilityIdentifier("entry.room")
                }
                Section(isNote ? "Notering" : "Felbeskrivning") {
                    TextEditor(text: $draft.text).focused($focused, equals: .description).frame(minHeight: 140).accessibilityIdentifier("entry.text")
                    Text("\(draft.text.count)/\(isNote ? 5000 : 10000)").font(.caption).foregroundStyle(NSP.muted)
                }
                if isNote { noteFields } else { findingFields }
                Section("Bilder") {
                    HStack {
                        PhotosPicker(selection: $selection, maxSelectionCount: max(1, 10 - draft.photos.count), matching: .images) { Label("Bildbibliotek", systemImage: "photo.on.rectangle") }.disabled(draft.photos.count >= 10)
                        Spacer()
                        if UIImagePickerController.isSourceTypeAvailable(.camera) { Button { camera = true } label: { Label("Kamera", systemImage: "camera") }.disabled(draft.photos.count >= 10) }
                    }.buttonStyle(.borderless)
                    if importing { ProgressView("Förbereder bilder…") }
                    ForEach(draft.photos) { file in
                        HStack {
                            Label(file.name, systemImage: "photo").font(.subheadline).lineLimit(1)
                            Spacer()
                            Button { remove(file) } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless).accessibilityLabel("Ta bort \(file.name)")
                        }
                    }
                    Text("Bilderna sparas på enheten och laddas upp när anslutningen fungerar. Högst 10 bilder, 25 MB per bild.").font(.caption).foregroundStyle(NSP.muted)
                }
                if let error { Section { Text(error).foregroundStyle(.red).accessibilityIdentifier("entry.error") } }
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(saving || !ready)
            .navigationTitle(isNote ? "Notering" : "Fel").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Klar") { focused = nil }.accessibilityIdentifier("entry.keyboard.done") }
                ToolbarItem(placement: .cancellationAction) { Button("Stäng") { do { try persist(); dismiss() } catch { self.error = error.localizedDescription } }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) { Button(saving ? "Sparar…" : "Spara") { Task { await save() } }.disabled(!canSave).accessibilityIdentifier("entry.save") }
            }
            .toolbar { ToolbarItem(placement: .bottomBar) {
                HStack {
                    if lastSaved != nil { Label("Utkast sparat på enheten", systemImage: "internaldrive").font(.caption).foregroundStyle(NSP.muted) }
                    Spacer()
                    Button("Kasta utkast", role: .destructive) { confirmDiscard = true }.disabled(!ready || saving)
                }
            } }
            .confirmationDialog("Kasta det lokala utkastet?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Kasta utkast", role: .destructive) { do { try store.fieldwork.discardDraft(draft.id); submitted = true; dismiss() } catch { self.error = error.localizedDescription } }
                Button("Fortsätt redigera", role: .cancel) {}
            }
            .sheet(isPresented: $showLibrary, onDismiss: {
                if let template = chosenTemplate {
                    if draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft = template.applying(to: draft); chosenTemplate = nil }
                    else { confirmTemplate = true }
                }
            }) { FieldLibraryPicker(path: path, isNote: isNote) { chosenTemplate = $0; showLibrary = false } }
            .confirmationDialog("Ersätt den nuvarande beskrivningen?", isPresented: $confirmTemplate, titleVisibility: .visible) {
                Button("Ersätt beskrivningen") { if let chosenTemplate { draft = chosenTemplate.applying(to: draft) }; chosenTemplate = nil }
                Button("Behåll beskrivningen", role: .cancel) { chosenTemplate = nil }
            }
            .sheet(isPresented: $camera) { MessageCamera { image in Task { await addCameraImage(image) } }.ignoresSafeArea() }
            .onChange(of: selection) { _, selected in Task { await importPhotos(selected) } }
        }.interactiveDismissDisabled(true)
            .task {
                if let saved = initialDraft ?? store.fieldwork.recovered(draft) { draft = saved }
                draft.room = store.fieldwork.resolvedRoom(path, id: draft.room)
                ready = true
                if store.fieldwork.libraries[FieldworkStore.libraryKey(path, isNote: isNote)] == nil { await store.fieldwork.loadLibrary(path, isNote: isNote) }
            }
            .onChange(of: draft) { _, _ in do { try persist() } catch { self.error = error.localizedDescription } }
            .onDisappear { if ready && !submitted { try? persist() } }
            .onChange(of: scenePhase) { _, phase in if phase != .active { do { try persist() } catch { self.error = error.localizedDescription } } }

    }
    @ViewBuilder private var findingFields: some View {
        Section("Klassning") {
            Picker("Klassning", selection: $draft.classification) {
                Text("Ingen klassning").tag("")
                ForEach(state.classifications) { Text("\($0.id) · \($0.name)").tag($0.id) }
            }.accessibilityIdentifier("entry.classification")
            Picker("Status", selection: $draft.status) {
                Text("Ej åtgärdat").tag("open"); Text("Åtgärdat och godkänt").tag("approved"); Text("Inväntar granskning").tag("pending"); Text("Ej godkänd åtgärd").tag("rejected"); Text("Delvis åtgärdat").tag("partly_resolved"); Text("Omklassificerat").tag("reclassified"); Text("Under diskussion").tag("under_discussion"); Text("Hanteras mellan parterna").tag("handled_between_parties")
            }
            Toggle("Stoppar arbetet", isOn: $draft.stopsWork)
            TextField("Så ska det vara (valfritt)", text: $draft.requirement, axis: .vertical)
        }
        if extra == "belopp" || !draft.amount.isEmpty { Section("Belopp") { TextField("Belopp i kronor", text: $draft.amount).keyboardType(.numberPad) } }
        if extra == "utredning" || !draft.performedBy.isEmpty {
            Section("Särskild utredning") {
                TextField("Utförs av", text: $draft.performedBy)
                TextField("Senast, ÅÅÅÅ-MM-DD", text: $draft.dueDate).autocorrectionDisabled()
                TextField("Bekostas av", text: $draft.paidBy)
            }
        }
    }
    @ViewBuilder private var noteFields: some View {
        Section("Omfattning") {
            Picker("Besiktigat", selection: $draft.status) {
                Text("Noterat").tag("noted"); Text("Delvis besiktigat").tag("partial"); Text("Ej besiktigat").tag("not_inspected")
            }
            if draft.status != "noted" { TextField("Skäl till begränsningen", text: $draft.reason, axis: .vertical).accessibilityIdentifier("entry.reason") }
            Toggle("Visa i utlåtandet", isOn: $draft.showInReport)
        }
        Section("Riskanalys") {
            Toggle("Riskanalys", isOn: $draft.risk).accessibilityIdentifier("entry.risk")
            if draft.risk { TextEditor(text: $draft.riskText).focused($focused, equals: .risk).frame(minHeight: 90).accessibilityIdentifier("entry.risk-text"); Text("Beskriv risken och varför den bedöms finnas.").font(.caption).foregroundStyle(NSP.muted) }
        }
        Section("Fortsatt teknisk utredning") {
            Toggle("Föreslå utredning", isOn: $draft.investigation)
            if draft.investigation {
                TextEditor(text: $draft.investigationText).focused($focused, equals: .investigation).frame(minHeight: 90)
                Picker("Utredningens status", selection: $draft.ftuStatus) { Text("Föreslagen").tag("proposed"); Text("Beställd").tag("ordered"); Text("Utförd").tag("done") }
            }
        }
    }
    private func persist() throws {
        guard ready, !submitted else { return }
        var copy = draft; copy.updatedAt = Date()
        try store.fieldwork.saveDraft(copy); lastSaved = Date()
    }
    private func save() async {
        guard canSave else { return }; saving = true; error = nil
        defer { saving = false }
        do {
            try persist(); try store.fieldwork.submit(draft); submitted = true
            await didSave(); dismiss()
        } catch { self.error = error.localizedDescription }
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
        guard draft.photos.count < 10, ["image/jpeg", "image/png", "image/webp", "image/heic", "image/heif"].contains(file.mime), file.size <= 25 * 1024 * 1024 else { throw APIError(status: 0, message: "Välj högst 10 bilder på maximalt 25 MB per bild.") }
        let local = try store.fieldwork.adopt(file)
        var next = draft; next.photos.append(local)
        do { try store.fieldwork.saveDraft(next); draft = next }
        catch { store.fieldwork.clean([local]); throw error }
        if (try? store.fieldwork.fileURL(local)) != file.url { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
    }
    private func remove(_ file: FieldFile) {
        var next = draft; next.photos.removeAll { $0.id == file.id }
        do { try store.fieldwork.saveDraft(next); draft = next; store.fieldwork.clean([file]) }
        catch { self.error = error.localizedDescription }
    }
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
        saving = true; defer { saving = false }
        do { let id = try store.fieldwork.enqueueRoom(path: path, name: name, type: type, section: section, floor: floor); await saved(id); dismiss() }
        catch { self.error = error.localizedDescription }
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
                    ToolbarItem(placement: .confirmationAction) { Button("Spara") { Task { await save() } }.disabled(saving || (status != "no_remarks" && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) || note.count > 2000) }
                }
        }.interactiveDismissDisabled(saving)
    }
    private func save() async {
        saving = true; defer { saving = false }
        do { try store.fieldwork.enqueueCommand(path: path, kind: .roomStatus, room: room, body: ["status": status, "status_note": note]); await saved(); dismiss() }
        catch { self.error = error.localizedDescription }
    }

}
