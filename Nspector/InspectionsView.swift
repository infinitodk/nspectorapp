import SwiftUI

struct InspectionsView: View {
    @Environment(SessionStore.self) private var store
    @State private var data = PagedStore<Inspection>()
    @State private var search = ""
    @State private var filter: String
    init(initialFilter: String = "all") { _filter = State(initialValue: initialFilter) }
    private var loadKey: String { "\(store.selectedSpace?.id ?? 0):\(search):\(filter)" }

    var body: some View {
        Page {
            ScreenHeader(title: "Besiktningar")
            if let space = store.selectedSpace {
                let saved = store.fieldwork.savedInspections(spaceID: space.id)
                if !saved.isEmpty {
                    DisclosureGroup("På enheten · \(saved.count) besiktningar") {
                        ForEach(saved) { inspection in
                            NavigationLink(value: AppWorkspaceRoute.inspection(id: inspection.id, spaceID: space.id)) {
                                Label(inspection.address ?? inspection.reference, systemImage: "internaldrive")
                            }.font(.subheadline).padding(.vertical, 7)
                        }
                    }.font(.subheadline.weight(.semibold)).foregroundStyle(NSP.navy).accessibilityIdentifier("field.saved-inspections")
                }
            }
            SearchBox(text: $search)
            FilterChips(options: [("all", "Alla"), ("open", "Pågående"), ("done", "Slutförda")] + specialFilter, selection: $filter)
            if let error = data.error { LoadErrorView(message: error) { Task { await load() } } }
            if !data.items.isEmpty {
                Text("\(data.total) besiktningar").font(.system(size: 13)).foregroundStyle(NSP.muted)
                Card {
                    LazyVStack(spacing: 0) {
                        ForEach(data.items) { inspection in
                            NavigationLink(value: AppWorkspaceRoute.inspection(id: inspection.id, spaceID: store.selectedSpace!.id)) { InspectionRow(inspection: inspection) }.buttonStyle(.plain)
                            if inspection.id != data.items.last?.id { Divider().overlay(NSP.line) }
                        }
                    }
                }
            } else if !data.isLoading && data.error == nil {
                EmptyCard(title: "Inga besiktningar", message: store.selectedSpace == nil ? "Du saknar besiktningsbehörighet i en organisation." : "Inga besiktningar matchar den här vyn.")
            }
            if data.isLoading { ProgressView().frame(maxWidth: .infinity).padding() }
            if data.page < data.lastPage && data.page > 0 {
                Button("Visa fler besiktningar") { Task { await load(reset: false) } }.buttonStyle(PrimaryButton()).disabled(data.isLoading)
            }
        }
        .refreshable { await load() }
        .task(id: loadKey) {
            if !search.isEmpty { do { try await Task.sleep(for: .milliseconds(300)) } catch { return } }
            await load()
        }
    }
    private var specialFilter: [(String, String)] {
        filter == "pending" ? [("pending", "Utlåtanden kvar")] : filter == "planned" ? [("planned", "Föreslagna tider")] : []
    }
    private func load(reset: Bool = true) async {
        guard let api = store.client, let space = store.selectedSpace else { return }
        await data.load(api: api, path: "\(space.id)/inspections", query: [URLQueryItem(name: "q", value: search), URLQueryItem(name: "filter", value: filter)], reset: reset, onError: store.handle)
    }
}

struct InspectionRow: View {
    let inspection: Inspection
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(inspection.address ?? "Adress saknas").font(.system(size: 16, weight: .semibold)).foregroundStyle(NSP.ink)
                Text("\(inspection.reference) · \(inspection.name)").font(.system(size: 13)).foregroundStyle(NSP.muted)
                    .lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 5) {
                StatusPill(label: inspection.statusLabel, kind: inspection.status).fixedSize(horizontal: true, vertical: false)
                Text(inspection.shortDate).font(.system(size: 12)).foregroundStyle(NSP.muted)
                    .multilineTextAlignment(.trailing)
            }
        }.padding(.horizontal, 16).padding(.vertical, 13).frame(minHeight: 72).contentShape(Rectangle())
    }
}
