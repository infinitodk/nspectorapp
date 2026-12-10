import SwiftUI

struct InspectionFinishView: View {
    @Environment(WorkspaceNavigator.self) private var navigation: WorkspaceNavigator?
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let path: String
    let inspection: Inspection
    let spaceID: Int
    @State private var review: WorkReview?
    @State private var sending = false
    @State private var publish = false
    @State private var confirm = false
    @State private var error: String?
    var body: some View {
        Page {
            BackButton(title: "Besikta") { dismiss() }
            SectionTitle(title: "Granska & färdigställ", subtitle: inspection.reference + " · " + (inspection.address ?? ""))
            if store.fieldwork.hasUnsent(path) {
                EmptyCard(title: "Lokalt arbete återstår", message: "Spara dina utkast och synka alla uppgifter och bilder innan utlåtandet färdigställs.").accessibilityIdentifier("field.finish-blocked")
            }
            if let review {
                if review.publishing { Card { Label("Utlåtandet skapas…", systemImage: "hourglass").font(.headline).padding(20) }; Text("Besiktningen blir slutförd när PDF:en har skapats.").font(.subheadline).foregroundStyle(NSP.muted) }
                else if review.status == "completed" {
                    Card { Label("Besiktningen är slutförd", systemImage: "checkmark.seal.fill").font(.headline).foregroundStyle(NSP.green).padding(20) }
                    NavigationLink { WorkReportDocumentsView(path: "\(spaceID)/inspections/\(inspection.id)").workspaceNavigation(navigation) } label: { Label("Visa utlåtande och dokument", systemImage: "doc.text") }.buttonStyle(PrimaryButton()).accessibilityIdentifier("work.report-documents")
                }
                if let generationError = review.generationError { EmptyCard(title: "Utlåtandet kunde inte färdigställas", message: generationError == "notify" ? "PDF:en skapades men ett utskick misslyckades." : "Rapportgenereringen misslyckades. Försök igen när felet är åtgärdat.") }
                if !review.hard.isEmpty {
                    SectionTitle(title: "Åtgärda före färdigställande")
                    ForEach(Array(review.hard.enumerated()), id: \.offset) { _, issue in Card { Label(issue, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(NSP.amber).padding(16) } }
                    NavigationLink { InspectionFactsView(path: path, inspection: inspection).workspaceNavigation(navigation) } label: { Label("Öppna besiktningsuppgifter", systemImage: "slider.horizontal.3") }.buttonStyle(PrimaryButton()).accessibilityIdentifier("work.fix-facts")
                } else if !review.publishing && !review.locked {
                    EmptyCard(title: "Kontrollerna är klara", message: "Utlåtandet skapas med besiktningens aktuella uppgifter, fel, noteringar och bilder.")
                }
                if !review.warn.isEmpty {
                    SectionTitle(title: "Varningar att ta ställning till")
                    ForEach(Array(review.warn.enumerated()), id: \.offset) { _, warning in Text(warning).font(.subheadline).foregroundStyle(NSP.amber) }
                }
                if !review.locked && !review.publishing {
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("Publicera i portalen", isOn: $publish).font(.subheadline.weight(.semibold))
                            Text(publish ? "Parter med åtkomst kan läsa det färdiga utlåtandet i portalen. Inga mejl eller SMS skickas från den här åtgärden." : "Skapa PDF:en för egen granskning. Du kan publicera den senare.").font(.caption).foregroundStyle(NSP.muted)
                        }.padding(16)
                    }
                    Button { confirm = true } label: { Label(sending ? "Färdigställer…" : review.status == "completed" ? "Skapa ny PDF" : "Färdigställ besiktningen", systemImage: "checkmark.seal") }
                        .buttonStyle(PrimaryButton()).disabled(sending || !review.hard.isEmpty || store.fieldwork.hasUnsent(path) || store.fieldwork.isOffline).accessibilityIdentifier("work.finish")
                }
                if review.locked { EmptyCard(title: "Utlåtandet är låst", message: "Det publicerade eller schemalagda utlåtandet måste öppnas som en ny version innan innehållet kan ändras.") }
            } else if error == nil { ProgressView("Kontrollerar underlaget…").frame(maxWidth: .infinity).padding() }
            if let error { LoadErrorView(message: error) { Task { await load() } } }
        }.workspaceSection(.review).refreshable { await load() }
            .task {
                await load()
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(4)) } catch { return }
                    if scenePhase == .active && review?.publishing == true { await load() }
                }
            }
            .alert(publish ? "Färdigställ och publicera?" : "Skapa det färdiga utlåtandet?", isPresented: $confirm) {
                Button("Avbryt", role: .cancel) {}
                Button(review?.warn.isEmpty == false ? "Färdigställ med varningar" : "Färdigställ") { Task { await finish() } }
            } message: { Text((review?.warn ?? []).joined(separator: "\n") + (publish ? "\nUtlåtandet blir tillgängligt för projektets parter." : "\nUtlåtandet sparas som PDF utan publicering.")) }
    }
    private func load() async {
        guard let api = store.client else { return }; error = nil
        do { review = try await api.request(path + "/review") } catch { if !Task.isCancelled { self.error = error.localizedDescription; store.handle(error) } }
    }
    private func finish() async {
        guard !store.fieldwork.hasUnsent(path), !store.fieldwork.isOffline else { error = "Synka det lokala arbetet innan du färdigställer besiktningen."; return }
        guard let api = store.client else { return }; sending = true; error = nil; defer { sending = false }
        do { let _: WorkMutationResponse = try await api.json(path + "/finish", body: FinishPayload(confirmed: true, publishAnyway: review?.warn.isEmpty == false, publish: publish)); await load() }
        catch { self.error = error.localizedDescription; store.handle(error) }
    }
    private struct FinishPayload: Encodable { let confirmed: Bool; let publishAnyway: Bool; let publish: Bool }
}

private struct EditingBuildingField: Identifiable {
    let field: WorkBuildingField
    var building: String? = nil
    var id: String { (building ?? "main") + field.name }
}
struct InspectionFactsView: View {
    @Environment(WorkspaceNavigator.self) private var navigation: WorkspaceNavigator?
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let path: String
    let inspection: Inspection
    @State private var facts: WorkFacts?
    @State private var work: InspectionWorkState?
    @State private var date = Date()
    @State private var temperature = ""
    @State private var condition = "clear"
    @State private var ground = "dry"
    @State private var roof = "dry"
    @State private var field: EditingBuildingField?
    @State private var saving = false
    @State private var error: String?
    @State private var savedDraft: String?
    private var draftSignature: String { [String(date.timeIntervalSinceReferenceDate), temperature, condition, ground, roof].joined(separator: "|") }
    private var canEdit: Bool { work?.canEdit == true && !saving }
    var body: some View {
        Page {
            BackButton(title: "Besikta") { dismiss() }
            SectionTitle(title: "Besiktningsuppgifter", subtitle: inspection.reference)
            if let facts, let work {
                Card {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("Besiktningsdag", systemImage: "calendar").font(.headline)
                        DatePicker("Utförd den", selection: $date, displayedComponents: .date).environment(\.locale, Locale(identifier: "sv_SE"))
                        if work.dateConfirmed { Label("Bekräftad", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(NSP.green) }
                        Button("Bekräfta dagen") { Task { await saveDate() } }.buttonStyle(PrimaryButton()).disabled(!canEdit)
                    }.padding(16)
                }
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Beslut").font(.headline)
                        Text(work.approved == nil ? "Ej bedömd" : work.approved == true ? "Godkänd" : "Ej godkänd").font(.subheadline).foregroundStyle(NSP.muted)
                        HStack {
                            Button("Godkänd") { Task { await saveDecision(true) } }.buttonStyle(.borderedProminent)
                            Button("Ej godkänd") { Task { await saveDecision(false) } }.buttonStyle(.bordered)
                        }.disabled(!canEdit)
                    }.padding(16)
                }
                if work.isOverlatelse {
                    Card {
                        VStack(alignment: .leading, spacing: 14) {
                            Label("Väderlek", systemImage: "cloud.sun").font(.headline)
                            TextField("Temperatur °C", text: $temperature).keyboardType(.numbersAndPunctuation).textFieldStyle(.roundedBorder).accessibilityIdentifier("facts.temperature")
                            Picker("Väder", selection: $condition) { ForEach(facts.conditions) { Text($0.name).tag($0.id) } }
                            Picker("Mark", selection: $ground) { ForEach(facts.ground) { Text($0.name).tag($0.id) } }
                            Picker("Tak", selection: $roof) { ForEach(facts.roof) { Text($0.name).tag($0.id) } }
                            if facts.weather?.confirmedAt != nil { Label("Väderleken är bekräftad", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(NSP.green) }
                            Button("Stämmer – bekräfta väderlek") { Task { await saveWeather() } }.buttonStyle(PrimaryButton()).disabled(!canEdit || Int(temperature) == nil)
                        }.padding(16)
                    }
                    if let building = facts.building {
                        SectionTitle(title: "Byggnadsbeskrivning", subtitle: "\(building.confirmed) av \(building.total) bekräftade")
                        ForEach(building.fields) { field in fieldRow(field, building: nil) }
                        Button("Bekräfta ifyllda uppgifter") { Task { await saveSimple(["kind": "confirm_building"]) } }.buttonStyle(PrimaryButton()).disabled(!canEdit)
                    }
                    ForEach(facts.outbuildings) { building in
                        SectionTitle(title: building.name)
                        ForEach(building.fields) { field in fieldRow(field, building: building.key) }
                    }
                }
            } else if error == nil { ProgressView().frame(maxWidth: .infinity) }
            if saving { ProgressView("Sparar…").frame(maxWidth: .infinity) }
            if let error { LoadErrorView(message: error) { Task { await load() } } }
        }.workspaceSection(.facts).task { await load() }.refreshable { if navigation?.hasUnsavedChanges != true { await load() } }
            .onChange(of: draftSignature) { _, value in if let savedDraft { navigation?.hasUnsavedChanges = value != savedDraft } }
            .onDisappear { navigation?.hasUnsavedChanges = false }
            .sheet(item: $field) { selection in WorkBuildingFieldEditor(path: path, field: selection.field, building: selection.building) { await load() } }
    }
    private func fieldRow(_ field: WorkBuildingField, building: String?) -> some View {
        Button { self.field = EditingBuildingField(field: field, building: building) } label: {
            Card {
                HStack {
                    VStack(alignment: .leading, spacing: 5) { Text(field.label).font(.subheadline.weight(.semibold)); Text(field.display ?? "Ej ifyllt").font(.subheadline).foregroundStyle(NSP.muted) }.frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: field.confirmed ? "checkmark.circle.fill" : "pencil.circle").foregroundStyle(field.confirmed ? NSP.green : NSP.link)
                }.padding(16).contentShape(Rectangle())
            }
        }.buttonStyle(.plain).disabled(!canEdit)
    }
    private func load() async {
        guard let api = store.client else { return }; error = nil
        do {
            let next: WorkFacts = try await api.request(path + "/facts")
            let state: InspectionWorkState = try await api.request(path)
            facts = next; work = state
            let parser = DateFormatter(); parser.dateFormat = "yyyy-MM-dd"; parser.locale = Locale(identifier: "en_US_POSIX"); parser.timeZone = TimeZone(identifier: "Europe/Stockholm")
            date = state.date.flatMap { parser.date(from: $0) } ?? Date()
            temperature = next.weather?.temperature.map(String.init) ?? ""
            condition = next.weather?.condition ?? "clear"; ground = next.weather?.ground ?? "dry"; roof = next.weather?.roof ?? "dry"
            savedDraft = draftSignature; navigation?.hasUnsavedChanges = false
        } catch { if !Task.isCancelled { self.error = error.localizedDescription; store.handle(error) } }
    }
    private func saveDate() async {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(identifier: "Europe/Stockholm"); formatter.dateFormat = "yyyy-MM-dd"
        await saveSimple(["kind": "date", "date": formatter.string(from: date)])
    }
    private func saveSimple(_ body: [String: String]) async {
        guard let api = store.client else { return }; saving = true; defer { saving = false }
        do { let _: WorkMutationResponse = try await api.request(path + "/facts", method: "PATCH", body: body); await load() }
        catch { self.error = error.localizedDescription; store.handle(error) }
    }
    private func saveDecision(_ approved: Bool) async {
        guard let api = store.client else { return }; saving = true; defer { saving = false }
        do { let _: WorkMutationResponse = try await api.json(path + "/facts", method: "PATCH", body: DecisionPayload(kind: "decision", approved: approved)); await load() }
        catch { self.error = error.localizedDescription; store.handle(error) }
    }
    private struct DecisionPayload: Encodable { let kind: String; let approved: Bool }
    private func saveWeather() async {
        guard let api = store.client, let temperature = Int(temperature) else { return }; saving = true; defer { saving = false }
        do { let _: WorkMutationResponse = try await api.json(path + "/facts", method: "PATCH", body: WeatherPayload(kind: "weather", temperature: temperature, condition: condition, ground: ground, roof: roof)); await load() }
        catch { self.error = error.localizedDescription; store.handle(error) }
    }
    private struct WeatherPayload: Encodable { let kind: String; let temperature: Int; let condition: String; let ground: String; let roof: String }
}

struct WorkBuildingFieldEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let path: String
    let field: WorkBuildingField
    let building: String?
    let saved: () async -> Void
    @State private var choices: Set<String>
    @State private var text: String
    @State private var mode: String
    @State private var saving = false
    @State private var error: String?
    init(path: String, field: WorkBuildingField, building: String?, saved: @escaping () async -> Void) {
        self.path = path; self.field = field; self.building = building; self.saved = saved
        _choices = State(initialValue: ["vet_ej", "ej_tillampligt"].contains(field.value ?? "") ? [] : Set(field.values)); _text = State(initialValue: ["vet_ej", "ej_tillampligt"].contains(field.value ?? "") ? "" : field.other ?? (field.options.isEmpty ? field.value ?? "" : ""))
        _mode = State(initialValue: field.value == "vet_ej" ? "vet_ej" : field.value == "ej_tillampligt" ? "ej_tillampligt" : "value")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Svar", selection: $mode) { Text("Ange uppgift").tag("value"); Text("Vet ej").tag("vet_ej"); Text("Ej tillämpligt").tag("ej_tillampligt") }
                }
                if mode == "value" {
                    if !field.options.isEmpty {
                        Section(field.multiple ? "Välj ett eller flera" : "Välj ett alternativ") {
                            ForEach(field.options) { option in
                                Button {
                                    if field.multiple { if choices.contains(option.name) { choices.remove(option.name) } else { choices.insert(option.name) } }
                                    else { choices = [option.name]; text = "" }
                                } label: { HStack { Text(option.label); Spacer(); if choices.contains(option.name) { Image(systemName: "checkmark").foregroundStyle(NSP.link) } }.foregroundStyle(NSP.ink).contentShape(Rectangle()) }
                            }
                        }
                    }
                    Section(field.options.isEmpty ? "Uppgift" : "Annat (fritext)") { TextField("Beskriv", text: $text, axis: .vertical) }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle(field.label).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() }.disabled(saving) }
                    ToolbarItem(placement: .confirmationAction) { Button("Spara & bekräfta") { Task { await save() } }.disabled(saving || (mode == "value" && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && choices.isEmpty)) }
                }
        }.interactiveDismissDisabled(saving)
    }
    private func save() async {
        guard let api = store.client else { return }; saving = true; defer { saving = false }
        let value: FieldValue
        if mode != "value" { value = .text(mode) }
        else if field.multiple { value = .many(choices.sorted() + (text.isEmpty ? [] : [text])) }
        else { value = .text(text.isEmpty ? choices.sorted().first ?? "" : text) }
        do { let _: WorkMutationResponse = try await api.json(path + "/facts", method: "PATCH", body: FieldPayload(kind: "building", building: building, name: field.name, value: value)); await saved(); dismiss() }
        catch { self.error = error.localizedDescription; store.handle(error) }
    }
    private struct FieldPayload: Encodable { let kind: String; let building: String?; let name: String; let value: FieldValue }
    private enum FieldValue: Encodable {
        case text(String), many([String])
        func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); switch self { case .text(let value): try c.encode(value); case .many(let value): try c.encode(value) } }
    }
}

private struct WorkReportDocumentsView: View {
    @Environment(\.dismiss) private var dismiss
    let path: String
    var body: some View { Page { BackButton(title: "Granskning") { dismiss() }; DocumentsList(path: path) }.workspaceSection(.documents) }
}
