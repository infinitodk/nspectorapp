import SwiftUI

struct MimerContextPicker: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    let pick: (MimerScope) -> Void
    @State private var projects = PagedStore<Project>()
    @State private var search = ""
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { pick(MimerScope()) } label: { Label("Hela kontoret", systemImage: "building.2").foregroundStyle(NSP.navy) }.accessibilityIdentifier("mimer.scope.office")
                }
                Section("Välj projekt eller besiktning") {
                    ForEach(projects.items) { project in
                        NavigationLink { MimerProjectContext(project: project, pick: pick) } label: {
                            VStack(alignment: .leading, spacing: 5) { Text(project.address ?? project.reference).font(.subheadline.weight(.semibold)); Text(project.reference).font(.caption).foregroundStyle(NSP.muted) }
                        }.accessibilityIdentifier("mimer.scope.project.\(project.id)")
                    }
                    if projects.isLoading { ProgressView() }
                    if let error = projects.error { Text(error).font(.caption).foregroundStyle(NSP.muted); Button("Försök igen") { Task { await load() } } }
                    if projects.items.isEmpty && !projects.isLoading && projects.error == nil { Text("Inga projekt matchar sökningen.").foregroundStyle(NSP.muted) }
                    if projects.page < projects.lastPage { Button("Visa fler projekt") { Task { await load(reset: false) } } }
                }
            }.searchable(text: $search, prompt: "Sök projekt eller adress")
                .navigationTitle("Mimers sammanhang").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Stäng") { dismiss() } } }
                .task(id: search) { if !search.isEmpty { do { try await Task.sleep(for: .milliseconds(300)) } catch { return } }; await load() }
        }
    }
    private func load(reset: Bool = true) async {
        guard let api = session.client, let space = session.selectedSpace else { return }
        await projects.load(api: api, path: "\(space.id)/projects", query: [URLQueryItem(name: "q", value: search), URLQueryItem(name: "filter", value: "all")], reset: reset, onError: session.handle)
    }
}
private struct MimerProjectContext: View {
    @Environment(SessionStore.self) private var session
    let project: Project
    let pick: (MimerScope) -> Void
    @State private var inspections = PagedStore<Inspection>()
    var body: some View {
        List {
            Section {
                Button { pick(MimerScope(projectId: project.id, title: project.reference + " · " + (project.address ?? "Projekt"))) } label: {
                    Label("Hela projektet", systemImage: "folder").foregroundStyle(NSP.navy)
                }.accessibilityIdentifier("mimer.scope.whole-project")
            }
            Section("Besiktningar") {
                ForEach(inspections.items) { inspection in
                    Button { pick(MimerScope(projectId: project.id, inspectionId: inspection.id, title: inspection.reference + " · " + (inspection.address ?? inspection.name))) } label: {
                        VStack(alignment: .leading, spacing: 5) { Text(inspection.name).font(.subheadline.weight(.semibold)); Text(inspection.reference + " · " + (inspection.displayDate ?? "Ej bokad")).font(.caption).foregroundStyle(NSP.muted) }.foregroundStyle(NSP.navy)
                    }.accessibilityIdentifier("mimer.scope.inspection.\(inspection.id)")
                }
                if inspections.isLoading { ProgressView() }
                if let error = inspections.error { Text(error).font(.caption).foregroundStyle(NSP.muted) }
                if inspections.page < inspections.lastPage { Button("Visa fler besiktningar") { Task { await load(reset: false) } } }
            }
        }.navigationTitle(project.reference).task { await load() }
    }
    private func load(reset: Bool = true) async {
        guard let api = session.client, let space = session.selectedSpace else { return }
        await inspections.load(api: api, path: "\(space.id)/projects/\(project.id)/inspections", reset: reset, onError: session.handle)
    }
}
