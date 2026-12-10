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
    var draft: FieldDraft? = nil
    var id: String { "\(kind):\(finding?.id ?? note?.id ?? 0)" }
}
struct InspectionWorkView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceNavigator.self) private var navigation: WorkspaceNavigator?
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
            if navigation == nil {
                BackButton(title: inspection.reference) { dismiss() }
                SectionTitle(title: "Besikta", subtitle: inspection.address ?? "Adress saknas")
            }
            FieldLocalWork(path: path, open: { draft in editing = WorkEditorSelection(kind: draft.kind, draft: draft) }, viewScan: { id in
                if let state = model.state { scanningRoom = store.fieldwork.addingLocalRooms(to: state, path: path).rooms.first { $0.id == id } }
            })
            if let serverState = model.state {
                let state = store.fieldwork.addingLocalRooms(to: serverState, path: path)
                workSummary(state)
                if !state.started && state.canEdit {
                    Button { Task { await action("/start") } } label: { Label("Starta besiktningen", systemImage: "play.fill") }.buttonStyle(PrimaryButton()).accessibilityIdentifier("work.start")
                }
                if !state.canEdit { EmptyCard(title: state.publishing ? "Utlåtandet skapas" : "Läsvisning", message: state.publishing ? "Du kan fortsätta läsa medan rapporten färdigställs." : "Besiktningen är låst eller din behörighet tillåter inte ändringar.") }
                roomPicker(state)
                if let room = state.rooms.first(where: { $0.id == roomID }) { selectedRoom(room, state: state) }
                let findings = state.findings.filter { roomID == nil || $0.errorGroupId == roomID }
                let notes = state.notes.filter { roomID == nil || $0.errorGroupId == roomID }
                entryHeading("Fel", count: findings.count, icon: "list.bullet.clipboard")
                ForEach(findings) { finding in findingCard(finding, state: state) }
                if state.isOverlatelse {
                    entryHeading("Noteringar", count: notes.count, icon: "text.alignleft")
                    ForEach(notes) { note in noteCard(note, state: state) }
                }
                if findings.isEmpty && notes.isEmpty { emptyEntries(state) }
                Card {
                    VStack(spacing: 0) {
                        NavigationLink { InspectionFactsView(path: path, inspection: inspection).workspaceNavigation(navigation) } label: {
                            workShortcut(title: "Besiktningsuppgifter", subtitle: state.isOverlatelse ? "Datum, väder och byggnad" : "Bekräfta besiktningsdagen", icon: "building.2.crop.circle")
                        }.buttonStyle(.plain).accessibilityIdentifier("work.facts")
                        Divider().padding(.leading, 54)
                        NavigationLink { InspectionFinishView(path: path, inspection: inspection, spaceID: spaceID).workspaceNavigation(navigation) } label: {
                            workShortcut(title: "Granska & färdigställ", subtitle: "Kontrollera underlaget och skapa utlåtande", icon: "checkmark.seal")
                        }.buttonStyle(.plain).accessibilityIdentifier("work.review")
                    }
                }
            }
            if model.loading { ProgressView().frame(maxWidth: .infinity) }
            if let error = model.error { LoadErrorView(message: error) { Task { await load() } } }
        }
        .workspaceSection(.work)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let state = model.state, state.canEdit {
                HStack(spacing: 10) {
                    Button { editing = WorkEditorSelection(kind: "findings") } label: { Label("Nytt fel", systemImage: "plus") }.buttonStyle(PrimaryButton()).accessibilityIdentifier("work.add-finding")
                    if state.isOverlatelse {
                        Button { editing = WorkEditorSelection(kind: "notes") } label: {
                            Label("Ny notering", systemImage: "text.badge.plus").font(.system(size: 16, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 54).foregroundStyle(NSP.navy)
                                .background(NSP.background, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(NSP.line, lineWidth: 1))
                        }.buttonStyle(.plain).accessibilityIdentifier("work.add-note")
                    }
                }.padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: 760).frame(maxWidth: .infinity)
                    .background(.white).overlay(alignment: .top) { NSP.line.frame(height: 1) }
            }
        }
        .preference(key: AppTabBarHiddenKey.self, value: true)
        .task {
            await load(); if let node = initialRoomNode { roomID = model.state?.rooms.first { $0.nodeId == node }?.id }
            if store.fieldwork.libraries[path] == nil { await store.fieldwork.loadLibrary(path) }
            if model.state?.isOverlatelse == true && store.fieldwork.libraries[FieldworkStore.libraryKey(path, isNote: true)] == nil { await store.fieldwork.loadLibrary(path, isNote: true) }
        }
        .refreshable { await load(force: true) }
        .onChange(of: store.fieldwork.archive.jobs.count) { _, _ in Task { await load() } }
        .onChange(of: store.fieldwork.lastSynced) { _, _ in Task { await load() } }
        .sheet(item: $editing) { selection in
            if let state = model.state { InspectionEntryEditor(path: path, state: store.fieldwork.addingLocalRooms(to: state, path: path), roomID: roomID, kind: selection.kind, finding: selection.finding, note: selection.note, initialDraft: selection.draft) { await load() } }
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
    private func workSummary(_ state: InspectionWorkState) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("PÅ PLATS").font(.system(size: 10, weight: .bold)).tracking(1.2).foregroundStyle(NSP.link)
                Text(state.isOverlatelse ? "Dokumentera besiktningen" : "Fel och platser").font(.headline).foregroundStyle(NSP.navy)
            }
            Spacer(minLength: 4)
            HStack(spacing: 12) {
                summaryMetric(state.rooms.count, title: "platser")
                Rectangle().fill(NSP.line).frame(width: 1, height: 28)
                summaryMetric(state.findings.count, title: "fel")
            }
        }.padding(.vertical, 4)
    }
    private func summaryMetric(_ value: Int, title: String) -> some View {
        VStack(spacing: 2) { Text(value.formatted()).font(.system(size: 20, weight: .semibold)).foregroundStyle(NSP.navy); Text(title).font(.caption2).foregroundStyle(NSP.muted) }
            .accessibilityElement(children: .combine)
    }
    private func roomPicker(_ state: InspectionWorkState) -> some View {
        Card {
            HStack(spacing: 0) {
                Menu {
                    Button("Alla platser") { roomID = nil }
                    ForEach(state.rooms) { room in Button(room.name) { roomID = room.id } }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "door.left.hand.open").font(.system(size: 18)).foregroundStyle(NSP.link)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("AKTUELL PLATS").font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(NSP.muted)
                            Text(state.rooms.first { $0.id == roomID }?.name ?? "Alla platser").font(.subheadline.weight(.semibold)).foregroundStyle(NSP.navy).multilineTextAlignment(.leading)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(NSP.muted)
                    }.padding(14).contentShape(Rectangle())
                }.accessibilityIdentifier("work.rooms")
                if state.canEdit {
                    Rectangle().fill(NSP.line).frame(width: 1, height: 30)
                    Button { addingRoom = true } label: {
                        Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(NSP.link).frame(width: 52, height: 56).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Nytt rum").accessibilityIdentifier("work.add-room")
                }
            }
        }
    }
    private func selectedRoom(_ room: WorkRoom, state: InspectionWorkState) -> some View {
        Card {
            VStack(spacing: 0) {
                Button { reviewingRoom = room } label: {
                    HStack(spacing: 11) {
                        Image(systemName: room.status == nil ? "circle.dashed" : room.status == "no_remarks" ? "checkmark.circle.fill" : "circle.lefthalf.filled")
                            .font(.system(size: 21)).foregroundStyle(room.status == "no_remarks" ? NSP.green : NSP.link)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(room.reviewLabel).font(.subheadline.weight(.semibold)).foregroundStyle(NSP.ink)
                            Text(room.included ? "Bedömning av platsen" : "Ingår inte i uppdraget").font(.caption).foregroundStyle(NSP.muted)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        if state.canEdit { Image(systemName: "chevron.right").font(.caption).foregroundStyle(NSP.muted) }
                    }.padding(14).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!state.canEdit)
                Divider().padding(.leading, 46)
                Button { scanningRoom = room } label: {
                    HStack(spacing: 11) {
                        Image(systemName: "viewfinder").font(.system(size: 18)).frame(width: 21)
                        Text(room.roomScan == nil && (room.scanMedia ?? []).isEmpty ? "Skanna rum med LiDAR" : "Visa rumsskanning").font(.subheadline.weight(.medium))
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.right").font(.caption)
                    }.foregroundStyle(NSP.link).padding(14).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!state.canEdit && room.roomScan == nil && (room.scanMedia ?? []).isEmpty).accessibilityIdentifier("work.scan-room")
            }
        }
    }
    private func entryHeading(_ title: String, count: Int, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(NSP.muted)
            Text(title).font(.headline).foregroundStyle(NSP.navy).accessibilityAddTraits(.isHeader)
            Text(count.formatted()).font(.caption.weight(.semibold)).foregroundStyle(NSP.muted).padding(.horizontal, 7).padding(.vertical, 3).background(NSP.line.opacity(0.55), in: Capsule())
            Spacer()
        }.padding(.top, 6)
    }
    private func findingCard(_ finding: WorkFinding, state: InspectionWorkState) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 6) {
                    Button { editing = WorkEditorSelection(kind: "findings", finding: finding) } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Text(finding.type ?? "–").font(.system(size: 14, weight: .bold)).foregroundStyle(NSP.navy).frame(width: 34, height: 34).background(NSP.background, in: RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 7) {
                                Text("Fel \(finding.position ?? finding.id) · \(roomName(finding.errorGroupId, state: state))").font(.caption).foregroundStyle(NSP.muted)
                                Text(finding.note).font(.subheadline).foregroundStyle(NSP.ink).frame(maxWidth: .infinity, alignment: .leading)
                                if finding.stopsWork { Label("Stoppar arbetet", systemImage: "hand.raised.fill").font(.caption.weight(.semibold)).foregroundStyle(NSP.amber) }
                            }
                        }.padding(.vertical, 4).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(!state.canEdit || store.fieldwork.pendingTarget(path, kind: "findings", id: finding.id)).accessibilityIdentifier("work.finding.\(finding.id)")
                    if state.canEdit && !store.fieldwork.pendingTarget(path, kind: "findings", id: finding.id) { entryMenu(WorkEditorSelection(kind: "findings", finding: finding), title: "fel") }
                }
                if !finding.files.isEmpty { Divider(); files(finding.files) }
            }.padding(14)
        }
    }
    private func noteCard(_ note: WorkNote, state: InspectionWorkState) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 6) {
                    Button { editing = WorkEditorSelection(kind: "notes", note: note) } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(roomName(note.errorGroupId, state: state)).font(.caption).foregroundStyle(NSP.muted)
                            Text(note.text).font(.subheadline).foregroundStyle(NSP.ink)
                            if note.raEnabled {
                                Label("Riskanalys", systemImage: "exclamationmark.triangle").font(.caption.weight(.semibold)).foregroundStyle(NSP.amber)
                                Text(note.raText ?? "").font(.subheadline).foregroundStyle(NSP.muted)
                            }
                            if note.ftuEnabled { Label("Fortsatt teknisk utredning", systemImage: "magnifyingglass").font(.caption.weight(.semibold)).foregroundStyle(NSP.link) }
                        }.padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(!state.canEdit || store.fieldwork.pendingTarget(path, kind: "notes", id: note.id)).accessibilityIdentifier("work.note.\(note.id)")
                    if state.canEdit && !store.fieldwork.pendingTarget(path, kind: "notes", id: note.id) { entryMenu(WorkEditorSelection(kind: "notes", note: note), title: "notering") }
                }
                if !note.files.isEmpty { Divider(); files(note.files) }
            }.padding(14)
        }
    }
    private func entryMenu(_ selection: WorkEditorSelection, title: String) -> some View {
        Menu {
            Button { editing = selection } label: { Label("Redigera \(title)", systemImage: "pencil") }
            Button(role: .destructive) { deleting = selection } label: { Label("Ta bort \(title)", systemImage: "trash") }
        } label: { Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).foregroundStyle(NSP.muted).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .accessibilityLabel("Åtgärder för \(title)")
    }
    private func emptyEntries(_ state: InspectionWorkState) -> some View {
        Card {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "list.bullet.clipboard").font(.system(size: 22)).foregroundStyle(NSP.link).frame(width: 46, height: 46).background(NSP.background, in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 6) {
                    Text("Inga poster här ännu").font(.subheadline.weight(.semibold)).foregroundStyle(NSP.navy)
                    Text(state.canEdit ? (roomID == nil ? "Välj en plats eller lägg till ett rum. Registrera sedan det du hittar med knapparna nedan." : "Registrera det du hittar, eller markera platsen som genomgången.") : "Platsens fel och noteringar visas här när de har registrerats.")
                        .font(.subheadline).foregroundStyle(NSP.muted).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(18)
        }
    }
    private func workShortcut(title: String, subtitle: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(NSP.link).frame(width: 24)
            VStack(alignment: .leading, spacing: 3) { Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(NSP.navy); Text(subtitle).font(.caption).foregroundStyle(NSP.muted) }.frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(NSP.muted)
        }.padding(16).contentShape(Rectangle())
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
    private func load(force: Bool = false) async {
        guard let api = store.client else { return }
        if !force, let cached = store.fieldwork.cachedState(path) { model.state = cached; model.error = nil }
        if force || model.state == nil || (!store.fieldwork.isOffline && store.fieldwork.jobs(path).isEmpty) { await model.load(api: api, path: path, onError: store.handle) }
        if let roomID { self.roomID = store.fieldwork.resolvedRoom(path, id: roomID) }
    }
    private func action(_ endpoint: String, method: String = "POST") async {
        guard let api = store.client else { return }
        do {
            if endpoint == "/start" { try store.fieldwork.enqueueCommand(path: path, kind: .start); await load() }
            else { let _: WorkMutationResponse = try await api.json(path + endpoint, method: method, body: [String: String]()); await load(force: true) }
        }
        catch { model.error = error.localizedDescription; store.handle(error) }
    }
    private func preview(_ file: WorkspaceDocument) async {
        guard let api = store.client else { return }
        downloading = file.id; defer { downloading = nil }
        do { previewURL = try await api.downloadAttachment(path + "/files/\(file.id)", name: file.name) }
        catch { model.error = error.localizedDescription; store.handle(error) }
    }
}
