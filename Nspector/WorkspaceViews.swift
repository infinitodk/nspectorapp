import SwiftUI

struct ProjectsView: View {
    @Environment(SessionStore.self) private var store
    @State private var data = PagedStore<Project>()
    @State private var search = ""
    @State private var filter: String
    init(initialFilter: String = "all") { _filter = State(initialValue: initialFilter) }
    private var loadKey: String { "\(store.selectedSpace?.id ?? 0):\(search):\(filter)" }
    var body: some View {
        NavigationStack {
            Page {
                ScreenHeader(title: "Projekt")
                SearchBox(text: $search)
                FilterChips(options: [("all", "Alla"), ("new", "Nya"), ("active", "Aktiva")], selection: $filter)
                if let error = data.error { LoadErrorView(message: error) { Task { await load() } } }
                if !data.items.isEmpty {
                    Text("\(data.total) projekt").font(.system(size: 13)).foregroundStyle(NSP.muted)
                    Card {
                        LazyVStack(spacing: 0) {
                            ForEach(data.items) { project in
                                NavigationLink {
                                    ProjectDetailView(id: project.id, spaceID: store.selectedSpace!.id)
                                } label: {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(project.address ?? "Adress saknas").font(.system(size: 16, weight: .semibold))
                                            Text("\(project.reference) · \(project.customer ?? "Kund saknas")").font(.system(size: 13)).foregroundStyle(NSP.muted).lineLimit(1)
                                        }.frame(maxWidth: .infinity, alignment: .leading)
                                        StatusPill(label: project.statusLabel, kind: project.status)
                                    }.padding(16)
                                }.buttonStyle(.plain)
                                if project.id != data.items.last?.id { Divider().overlay(NSP.line) }
                            }
                        }
                    }
                }
                if data.isLoading { ProgressView().frame(maxWidth: .infinity).padding() }
                if data.items.isEmpty && !data.isLoading && data.error == nil { EmptyCard(title: "Inga projekt", message: "Inga projekt matchar den här vyn.") }
                if data.page < data.lastPage && data.page > 0 {
                    Button("Visa fler projekt") { Task { await load(reset: false) } }.buttonStyle(PrimaryButton()).disabled(data.isLoading)
                }
            }.refreshable { await load() }
                .task(id: loadKey) {
                    if !search.isEmpty { do { try await Task.sleep(for: .milliseconds(300)) } catch { return } }
                    await load()
                }
        }
    }
    private func load(reset: Bool = true) async {
        guard let api = store.client, let space = store.selectedSpace else { return }
        await data.load(api: api, path: "\(space.id)/projects", query: [URLQueryItem(name: "q", value: search), URLQueryItem(name: "filter", value: filter)], reset: reset, onError: store.handle)
    }
}

struct BackButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "chevron.left").font(.system(size: 16, weight: .medium)).foregroundStyle(NSP.link).frame(minHeight: 44)
        }.accessibilityIdentifier("navigation.back")
    }
}
