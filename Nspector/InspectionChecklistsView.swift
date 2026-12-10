import SwiftUI

@MainActor @Observable
final class InspectionChecklistStore {
    var response: ChecklistsResponse?
    var loading = false
    var saving = false
    var error: String?
    func load(api: APIClient, path: String) async throws {
        loading = true
        defer { loading = false }
        response = try await api.request(path)
    }
    func save<Body: Encodable & Sendable>(api: APIClient, path: String, endpoint: String, method: String = "POST", body: Body) async throws {
        saving = true
        defer { saving = false }
        let _: SavedResponse = try await api.json(path + endpoint, method: method, body: body)
        try await load(api: api, path: path)
    }
}
private struct EditingChecklistPoint: Identifiable {
    let checklistID: Int
    let point: ChecklistPoint
    var id: String { "\(checklistID):\(point.id)" }
}
struct InspectionChecklistsView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let inspectionID: Int
    let spaceID: Int
    @State private var model = InspectionChecklistStore()
    @State private var editing: EditingChecklistPoint?
    private var path: String { "\(spaceID)/inspections/\(inspectionID)/checklists" }
    var body: some View {
        Page {
            BackButton(title: "Besiktningen") { dismiss() }
            SectionTitle(title: "Checklista", subtitle: "Kontrollera punkterna på plats. Fel skapar en avvikelse i besiktningens fellista.")
            if let response = model.response {
                if response.canEdit {
                    Menu {
                        ForEach(response.templates) { template in
                            Button("\(template.name) (\(template.itemsCount) punkter)") { Task { await start(template) } }
                                .disabled(response.checklists.contains { $0.templateId == template.id })
                        }
                    } label: { Label("Lägg till checklista", systemImage: "plus.circle").frame(maxWidth: .infinity, minHeight: 50) }
                        .buttonStyle(PrimaryButton()).disabled(model.saving || response.templates.isEmpty).accessibilityIdentifier("checklist.add")
                }
                if response.checklists.isEmpty { EmptyCard(title: "Ingen checklista påbörjad", message: response.templates.isEmpty ? "Det finns inga checklistmallar i organisationen ännu." : "Välj en checklista för att börja kontrollera besiktningen.") }
                ForEach(response.checklists) { checklist in
                    Card {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text(checklist.name).font(.headline)
                                Spacer()
                                if checklist.status == "completed" { StatusPill(label: "Slutförd", kind: "green") }
                            }
                            ProgressView(value: Double(checklist.checkedCount), total: Double(max(checklist.items.count, 1))).tint(NSP.link)
                            Text("\(checklist.checkedCount) av \(checklist.items.count) kontrollerade").font(.caption).foregroundStyle(NSP.muted)
                            ForEach(checklist.items) { point in
                                Divider()
                                Button { editing = EditingChecklistPoint(checklistID: checklist.id, point: point) } label: {
                                    HStack(alignment: .top, spacing: 12) {
                                        Image(systemName: point.result == "ok" ? "checkmark.circle.fill" : point.result == "failed" ? "exclamationmark.circle.fill" : "circle")
                                            .foregroundStyle(point.result == "ok" ? NSP.green : point.result == "failed" ? NSP.amber : NSP.muted).font(.title2)
                                        VStack(alignment: .leading, spacing: 5) {
                                            if let section = point.section, !section.isEmpty { Text(section).font(.caption).foregroundStyle(NSP.muted) }
                                            Text(point.label).font(.subheadline.weight(.semibold)).foregroundStyle(NSP.ink)
                                            if let note = point.note, !note.isEmpty { Text(note).font(.subheadline).foregroundStyle(NSP.muted) }
                                            Text(point.result == "ok" ? "OK" : point.result == "failed" ? "Fel registrerat" : "Ej kontrollerad").font(.caption).foregroundStyle(NSP.muted)
                                        }.frame(maxWidth: .infinity, alignment: .leading)
                                        if response.canEdit { Image(systemName: "chevron.right").foregroundStyle(NSP.muted).font(.caption) }
                                    }.padding(.vertical, 5).contentShape(Rectangle())
                                }.buttonStyle(.plain).disabled(!response.canEdit || model.saving).accessibilityIdentifier("checklist.point.\(point.id)")
                            }
                            if response.canEdit && checklist.status != "completed" {
                                Button("Slutför checklista") { Task { await complete(checklist) } }.buttonStyle(PrimaryButton())
                                    .disabled(model.saving || checklist.checkedCount < checklist.items.count).accessibilityIdentifier("checklist.complete.\(checklist.id)")
                            }
                        }.padding(16)
                    }
                }
            }
            if model.loading || model.saving { ProgressView().frame(maxWidth: .infinity) }
            if let error = model.error { LoadErrorView(message: error) { Task { await load() } } }
        }.workspaceSection(.checklists).refreshable { await load() }.task { await load() }
            .sheet(item: $editing) { selection in
                ChecklistPointEditor(point: selection.point) { result, note in
                    guard let api = store.client else { return }
                    do { try await model.save(api: api, path: path, endpoint: "/\(selection.checklistID)/entries", method: "PATCH", body: UpdateChecklistPoint(checklistItemId: selection.point.id, result: result, note: note)) }
                    catch { store.handle(error); throw error }
                }
            }
    }
    private func load() async {
        guard let api = store.client else { return }
        model.error = nil
        do { try await model.load(api: api, path: path) } catch { if !Task.isCancelled { model.error = error.localizedDescription; store.handle(error) } }
    }
    private func start(_ template: ChecklistChoice) async {
        guard let api = store.client else { return }
        model.error = nil
        do { try await model.save(api: api, path: path, endpoint: "", body: StartChecklist(checklistTemplateId: template.id)) } catch { model.error = error.localizedDescription; store.handle(error) }
    }
    private func complete(_ checklist: InspectionChecklist) async {
        guard let api = store.client else { return }
        model.error = nil
        do { try await model.save(api: api, path: path, endpoint: "/\(checklist.id)/complete", body: EmptyPayload()) } catch { model.error = error.localizedDescription; store.handle(error) }
    }
}
private struct EmptyPayload: Encodable {}
private struct ChecklistPointEditor: View {
    @Environment(\.dismiss) private var dismiss
    let point: ChecklistPoint
    let save: (String, String) async throws -> Void
    @State private var result: String
    @State private var note: String
    @State private var saving = false
    @State private var error: String?
    @State private var confirmRemoval = false
    init(point: ChecklistPoint, save: @escaping (String, String) async throws -> Void) {
        self.point = point; self.save = save
        _result = State(initialValue: point.result); _note = State(initialValue: point.note ?? "")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section { Text(point.label).font(.headline) }
                Section("Resultat") {
                    Picker("Resultat", selection: $result) {
                        Text("Ej kontrollerad").tag("unchecked")
                        Text("OK").tag("ok")
                        Text("Fel").tag("failed")
                    }.pickerStyle(.segmented).accessibilityIdentifier("checklist.result")
                    if result == "failed" { Text("En avvikelse skapas med checklistans feltext. Din anteckning sparas på kontrollpunkten.").font(.caption).foregroundStyle(NSP.muted) }
                }
                Section("Anteckning") {
                    TextEditor(text: $note).frame(minHeight: 120).accessibilityIdentifier("checklist.note")
                    Text("\(note.count)/1000").font(.caption).foregroundStyle(NSP.muted)
                }
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle("Kontrollpunkt").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() }.disabled(saving) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(saving ? "Sparar…" : "Spara") {
                            if point.errorId != nil && result != "failed" { confirmRemoval = true }
                            else { Task { await submit() } }
                        }.disabled(saving || note.count > 1000).accessibilityIdentifier("checklist.save")
                    }
                }
                .alert("Ta bort kopplat fel?", isPresented: $confirmRemoval) {
                    Button("Avbryt", role: .cancel) {}
                    Button("Spara och ta bort", role: .destructive) { Task { await submit() } }
                } message: { Text("När punkten inte längre är Fel tas dess kopplade avvikelse bort från fellistan.") }
        }.interactiveDismissDisabled(saving)
    }
    private func submit() async {
        saving = true; error = nil
        defer { saving = false }
        do { try await save(result, note); dismiss() } catch { self.error = error.localizedDescription }
    }
}
