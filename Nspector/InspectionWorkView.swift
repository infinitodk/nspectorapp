import SwiftUI
import QuickLook

@MainActor @Observable
final class InspectionWorkStore {
    var state: InspectionWorkState?
    var loading = false
    var error: String?
    func load(api: APIClient, path: String, onError: (Error) -> Void = { _ in }) async {
        loading = true; error = nil
        defer { loading = false }
        do { let next: InspectionWorkState = try await api.request(path); try Task.checkCancellation(); state = next }
        catch { if !Task.isCancelled { self.error = error.localizedDescription; onError(error) } }
    }
}
private struct WorkEditorSelection: Identifiable {
    let kind: String
    var finding: WorkFinding? = nil
    var note: WorkNote? = nil
    var id: String { "\(kind):\(finding?.id ?? note?.id ?? 0)" }
}
struct InspectionWorkView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let inspection: Inspection
    let spaceID: Int
    var initialRoomNode: Int? = nil
    @State private var model = InspectionWorkStore()
    @State private var roomID: Int?
    @State private var editing: WorkEditorSelection?
    @State private var addingRoom = false
    @State private var reviewingRoom: WorkRoom?
    @State private var scanningRoom: WorkRoom?
    @State private var deleting: WorkEditorSelection?
    @State private var previewURL: URL?
    @State private var downloading: Int?
    @State private var deletingFile: WorkspaceDocument?
    private var path: String { "\(spaceID)/inspections/\(inspection.id)/work" }
    var body: some View {
        Page {
            BackButton(title: inspection.reference) { dismiss() }
            SectionTitle(title: "Besikta", subtitle: inspection.address ?? "Adress saknas")
            if let state = model.state {
                if !state.started && state.canEdit {
                    Button { Task { await action("/start") } } label: { Label("Starta besiktningen", systemImage: "play.fill") }.buttonStyle(PrimaryButton()).accessibilityIdentifier("work.start")
                }
                if !state.canEdit { EmptyCard(title: state.publishing ? "Utlåtandet skapas" : "Läsvisning", message: state.publishing ? "Du kan fortsätta läsa medan rapporten färdigställs." : "Besiktningen är låst eller din behörighet tillåter inte ändringar.") }
                HStack {
                    Menu {
                        Button("Alla platser") { roomID = nil }
                        ForEach(state.rooms) { room in Button(room.name) { roomID = room.id } }
                    } label: { Label(state.rooms.first { $0.id == roomID }?.name ?? "Alla platser", systemImage: "door.left.hand.open").font(.subheadline.weight(.semibold)).padding(.vertical, 12) }.accessibilityIdentifier("work.rooms")
                    Spacer()
                    if state.canEdit { Button { addingRoom = true } label: { Label("Nytt rum", systemImage: "plus") }.font(.subheadline.weight(.semibold)).frame(minHeight: 44).accessibilityIdentifier("work.add-room") }
                }
                if let room = state.rooms.first(where: { $0.id == roomID }) {
                    Button { reviewingRoom = room } label: { DetailActionRow(title: room.name, subtitle: room.reviewLabel + (room.included ? "" : " · Ingår inte i uppdraget"), icon: room.status == nil ? "circle.dashed" : "checkmark.circle") }.buttonStyle(.plain).disabled(!state.canEdit)
                    Button { scanningRoom = room } label: { Label(room.roomScan == nil ? "Skanna rum med LiDAR" : "Visa rumsskanning", systemImage: "viewfinder").frame(minHeight: 44) }.disabled(!state.canEdit && room.roomScan == nil).accessibilityIdentifier("work.scan-room")
                }
                let findings = state.findings.filter { roomID == nil || $0.errorGroupId == roomID }
                let notes = state.notes.filter { roomID == nil || $0.errorGroupId == roomID }
                SectionTitle(title: "Fel", subtitle: "\(findings.count) registrerade")
                ForEach(findings) { finding in
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            Button { editing = WorkEditorSelection(kind: "findings", finding: finding) } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    Text(finding.type ?? "–").font(.subheadline.bold()).padding(8).background(NSP.background, in: RoundedRectangle(cornerRadius: 9))
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("Fel \(finding.position ?? finding.id) · \(roomName(finding.errorGroupId, state: state))").font(.caption).foregroundStyle(NSP.muted)
                                        Text(finding.note).font(.body).foregroundStyle(NSP.ink).frame(maxWidth: .infinity, alignment: .leading)
                                        if finding.stopsWork { Text("Stoppar arbetet").font(.caption.weight(.semibold)).foregroundStyle(NSP.amber) }
                                    }
                                    if state.canEdit { Image(systemName: "pencil").foregroundStyle(NSP.link) }
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(!state.canEdit).accessibilityIdentifier("work.finding.\(finding.id)")
                            files(finding.files)
                            if state.canEdit { Button("Ta bort fel", role: .destructive) { deleting = WorkEditorSelection(kind: "findings", finding: finding) }.font(.caption).frame(minHeight: 32) }
                        }.padding(16)
                    }
                }
                if state.isOverlatelse {
                    SectionTitle(title: "Noteringar", subtitle: "\(notes.count) noteringar, riskanalyser och utredningar")
                    ForEach(notes) { note in
                        Card {
                            VStack(alignment: .leading, spacing: 12) {
                                Button { editing = WorkEditorSelection(kind: "notes", note: note) } label: {
                                    VStack(alignment: .leading, spacing: 7) {
                                        Text(roomName(note.errorGroupId, state: state)).font(.caption).foregroundStyle(NSP.muted)
                                        Text(note.text).foregroundStyle(NSP.ink)
                                        if note.raEnabled { Label("Riskanalys", systemImage: "exclamationmark.triangle").font(.caption.weight(.semibold)).foregroundStyle(NSP.amber); Text(note.raText ?? "").font(.subheadline).foregroundStyle(NSP.muted) }
                                        if note.ftuEnabled { Label("Fortsatt teknisk utredning", systemImage: "magnifyingglass").font(.caption.weight(.semibold)).foregroundStyle(NSP.link) }
                                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }.buttonStyle(.plain).disabled(!state.canEdit).accessibilityIdentifier("work.note.\(note.id)")
                                files(note.files)
                                if state.canEdit { Button("Ta bort notering", role: .destructive) { deleting = WorkEditorSelection(kind: "notes", note: note) }.font(.caption).frame(minHeight: 32) }
                            }.padding(16)
                        }
                    }
                }
                if findings.isEmpty && notes.isEmpty { EmptyCard(title: "Inga poster här ännu", message: "Registrera ett fel eller en notering, eller markera platsen som genomgången.") }
                NavigationLink { InspectionFactsView(path: path, inspection: inspection) } label: { DetailActionRow(title: "Besiktningsuppgifter", subtitle: state.isOverlatelse ? "Datum, väder och byggnadsbeskrivning" : "Bekräfta besiktningsdagen", icon: "building.2.crop.circle") }.buttonStyle(.plain).accessibilityIdentifier("work.facts")
                NavigationLink { InspectionFinishView(path: path, inspection: inspection, spaceID: spaceID) } label: { Label("Granska & färdigställ", systemImage: "checkmark.seal") }.buttonStyle(PrimaryButton()).accessibilityIdentifier("work.review")
            }
            if model.loading { ProgressView().frame(maxWidth: .infinity) }
            if let error = model.error { LoadErrorView(message: error) { Task { await load() } } }
        }
        .safeAreaInset(edge: .bottom) {
            if let state = model.state, state.canEdit {
                HStack(spacing: 10) {
                    Button { editing = WorkEditorSelection(kind: "findings") } label: { Label("Nytt fel", systemImage: "plus") }.buttonStyle(PrimaryButton()).accessibilityIdentifier("work.add-finding")
                    if state.isOverlatelse { Button { editing = WorkEditorSelection(kind: "notes") } label: { Label("Ny notering", systemImage: "text.badge.plus") }.buttonStyle(PrimaryButton()).accessibilityIdentifier("work.add-note") }
                }.padding(.horizontal, 20).padding(.vertical, 10).background(.white)
            }
        }
        .preference(key: AppTabBarHiddenKey.self, value: true)
        .task { await load(); if let node = initialRoomNode { roomID = model.state?.rooms.first { $0.nodeId == node }?.id } }
        .refreshable { await load() }
        .sheet(item: $editing) { selection in
            if let state = model.state { InspectionEntryEditor(path: path, state: state, roomID: roomID, kind: selection.kind, finding: selection.finding, note: selection.note) { await load() } }
        }
        .sheet(isPresented: $addingRoom) { if let state = model.state { WorkRoomEditor(path: path, types: state.roomTypes) { id in roomID = id; await load() } } }
        .fullScreenCover(item: $scanningRoom) { room in RoomScanView(path: path, room: room, canEdit: model.state?.canEdit == true) { await load() } }
        .sheet(item: $reviewingRoom) { room in WorkRoomReviewEditor(path: path, room: room) { await load() } }
        .alert("Ta bort posten?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Avbryt", role: .cancel) { deleting = nil }
            Button("Ta bort", role: .destructive) { if let selection = deleting { Task { await action("/\(selection.kind)/\(selection.finding?.id ?? selection.note!.id)", method: "DELETE"); deleting = nil } } }
        } message: { Text("Posten tas bort från besiktningens aktuella underlag.") }
        .alert("Ta bort bilden?", isPresented: Binding(get: { deletingFile != nil }, set: { if !$0 { deletingFile = nil } })) {
            Button("Avbryt", role: .cancel) { deletingFile = nil }
            Button("Ta bort", role: .destructive) { if let file = deletingFile { Task { await action("/files/\(file.id)", method: "DELETE"); deletingFile = nil } } }
        } message: { Text("Bilden tas bort från besiktningens aktuella underlag.") }
        .quickLookPreview($previewURL)
        .onChange(of: previewURL) { old, new in if let old, old != new { try? FileManager.default.removeItem(at: old.deletingLastPathComponent()) } }
    }
    @ViewBuilder private func files(_ files: [WorkspaceDocument]) -> some View {
        ForEach(files) { file in
            HStack {
                Button { Task { await preview(file) } } label: { HStack { Image(systemName: "photo"); Text(file.name).lineLimit(1); Spacer(); if downloading == file.id { ProgressView() } else { Image(systemName: "arrow.down.circle") } }.font(.subheadline).foregroundStyle(NSP.link).padding(.vertical, 6).contentShape(Rectangle()) }.disabled(downloading != nil)
                if model.state?.canEdit == true { Button { deletingFile = file } label: { Image(systemName: "trash").foregroundStyle(.red).frame(width: 44, height: 44) }.accessibilityLabel("Ta bort \(file.name)") }
            }
        }
    }

    private func roomName(_ id: Int?, state: InspectionWorkState) -> String { state.rooms.first { $0.id == id }?.name ?? "Okategoriserade" }
    private func load() async { guard let api = store.client else { return }; await model.load(api: api, path: path, onError: store.handle) }
    private func action(_ endpoint: String, method: String = "POST") async {
        guard let api = store.client else { return }
        do { let _: WorkMutationResponse = try await api.json(path + endpoint, method: method, body: [String: String]()); await load() }
        catch { model.error = error.localizedDescription; store.handle(error) }
    }
    private func preview(_ file: WorkspaceDocument) async {
        guard let api = store.client else { return }
        downloading = file.id; defer { downloading = nil }
        do { previewURL = try await api.downloadAttachment(path + "/files/\(file.id)", name: file.name) }
        catch { model.error = error.localizedDescription; store.handle(error) }
    }
}
