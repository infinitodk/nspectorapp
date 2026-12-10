import SwiftUI
import QuickLook

struct ProjectDetailView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let id: Int
    let spaceID: Int
    var initialSection: WorkspaceSection = .overview
    @Environment(AppNavigationStore.self) private var appNavigation
    @State private var navigation = WorkspaceNavigator(context: WorkspaceContext(kind: .project, reference: "Projekt", address: "Hämtar projekt…", canMessage: true))
    @State private var project: ProjectOverview?
    @State private var inspections = PagedStore<Inspection>()
    @State private var refreshVersion = 0
    @State private var error: String?
    @State private var loading = false
    private var path: String { "\(spaceID)/projects/\(id)" }
    var body: some View {
        Group {
            if navigation.section == .messages, project != nil { ConversationView(route: ConversationRoute(kind: "project", id: id)) }
            else { detailPage }
        }
        .environment(navigation).workspaceSection(navigation.section)
        .task { navigation.section = initialSection; await load() }
    }
    private var tab: Binding<String> { Binding(get: { navigation.section.rawValue }, set: { if let section = WorkspaceSection(rawValue: $0) { navigation.select(section) } }) }
    private var detailPage: some View {
        Page {
            if let project {
                SectionTitle(title: navigation.section.title, subtitle: [project.zip, project.city].compactMap { $0 }.joined(separator: " "))
                StatusPill(label: project.statusLabel, kind: project.status)
                FilterChips(options: [("overview", "Översikt"), ("inspections", "Besiktningar"), ("parties", "Kontakter & team"), ("documents", "Dokument")], selection: tab)
                switch navigation.section {
                case .inspections: inspectionList
                case .parties:
                    TeamCard(members: project.team)
                    PartiesCard(parties: project.parties ?? [], canView: project.canViewParties)
                case .documents: DocumentsList(path: path).id(refreshVersion)
                default:
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        Button { navigation.select(.inspections) } label: { DetailMetric(title: "BESIKTNINGAR", value: "\(project.inspectionsCount)") }.buttonStyle(.plain).accessibilityIdentifier("project.inspections")
                        Button { navigation.select(.documents) } label: { DetailMetric(title: "DOKUMENT", value: "\(project.documentsCount)") }.buttonStyle(.plain)
                    }
                    Card {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Projektuppgifter").font(.headline)
                            LabeledContent("Uppdragsgivare", value: project.customer ?? "Ej angiven")
                            LabeledContent("Ansvarig", value: project.inspector ?? "Ej tilldelad")
                            if let city = project.city { LabeledContent("Ort", value: city) }
                        }.font(.subheadline).padding(16)
                    }
                    NavigationLink { ConversationView(route: ConversationRoute(kind: "project", id: id)).workspaceNavigation(navigation) } label: { Label("Meddelanden", systemImage: "bubble.left.and.bubble.right") }.buttonStyle(PrimaryButton())
                    AddressLink(address: project.address, city: project.city)
                    SectionTitle(title: "Besiktningar", subtitle: "\(project.inspectionsCount) i projektet")
                    inspectionRows(Array(inspections.items.prefix(3)))
                    if project.inspectionsCount > 3 { Button("Visa alla besiktningar") { navigation.select(.inspections) }.foregroundStyle(NSP.link) }
                }
            }
            if loading && project == nil { ProgressView("Hämtar projekt…").frame(maxWidth: .infinity).padding(40) }
            if let error { LoadErrorView(message: error) { Task { await load() } } }
        }.refreshable { await load(); refreshVersion += 1 }
    }
    @ViewBuilder private var inspectionList: some View {
        SectionTitle(title: "Besiktningar", subtitle: "\(inspections.total) i projektet")
        inspectionRows(inspections.items)
        if inspections.page < inspections.lastPage {
            Button("Visa fler besiktningar") { Task { await loadInspections(reset: false) } }.buttonStyle(PrimaryButton()).disabled(inspections.isLoading)
        }
    }
    @ViewBuilder private func inspectionRows(_ items: [Inspection]) -> some View {
        if let error = inspections.error { LoadErrorView(message: error) { Task { await loadInspections() } } }
        if inspections.isLoading { ProgressView().frame(maxWidth: .infinity) }
        if items.isEmpty && !inspections.isLoading && inspections.error == nil { EmptyCard(title: "Inga besiktningar ännu", message: "Projektets besiktningar visas här när de har skapats.") }
        else if !items.isEmpty {
            Card {
                VStack(spacing: 0) {
                    ForEach(items) { inspection in
                        NavigationLink(value: AppWorkspaceRoute.inspection(id: inspection.id, spaceID: spaceID)) { InspectionRow(inspection: inspection) }.buttonStyle(.plain).accessibilityIdentifier("project.inspection.\(inspection.id)")
                        if inspection.id != items.last?.id { Divider() }
                    }
                }
            }
        }
    }
    private func load() async {
        guard let api = store.client else { return }
        loading = true; error = nil
        defer { loading = false }
        do {
            let response: ProjectDetails = try await api.request(path); project = response.data
            navigation.context = WorkspaceContext(kind: .project, reference: response.data.reference, address: response.data.address ?? "Adress saknas", canMessage: true)
            navigation.onSelect = { [appNavigation, id, spaceID] section in appNavigation.open(.project(id: id, spaceID: spaceID, section: section)) }
        }
        catch { if !Task.isCancelled { self.error = error.localizedDescription; store.handle(error) } }
        await loadInspections()
    }
    private func loadInspections(reset: Bool = true) async {
        guard let api = store.client else { return }
        await inspections.load(api: api, path: path + "/inspections", reset: reset, onError: store.handle)
    }
}

struct DetailHeading: View {
    let reference: String
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(reference).font(.system(size: 13, weight: .semibold)).foregroundStyle(NSP.muted)
            Text(title).font(.system(size: 28, weight: .bold)).tracking(-0.5).foregroundStyle(NSP.navy).accessibilityAddTraits(.isHeader)
            if !subtitle.isEmpty { Text(subtitle).font(.subheadline).foregroundStyle(NSP.muted) }
        }
    }
}
struct SectionTitle: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 19, weight: .bold)).foregroundStyle(NSP.navy).accessibilityAddTraits(.isHeader)
            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(NSP.muted) }
        }
    }
}
struct TeamCard: View {
    let members: [WorkspaceMember]
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                Text("Besiktningsteam").font(.headline)
                if members.isEmpty { Text("Inget team tilldelat.").foregroundStyle(NSP.muted) }
                ForEach(members) { member in
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.fill").font(.title).foregroundStyle(NSP.link)
                        VStack(alignment: .leading, spacing: 3) { Text(member.name).font(.subheadline.weight(.semibold)); Text(member.role).font(.caption).foregroundStyle(NSP.muted) }
                    }
                }
            }.padding(16)
        }
    }
}
struct PartiesCard: View {
    let parties: [ProjectParty]
    let canView: Bool
    var body: some View {
        if !canView { EmptyCard(title: "Kontakter är begränsade", message: "Din behörighet ger inte tillgång till projektets parter.") }
        else if parties.isEmpty { EmptyCard(title: "Inga kontakter", message: "Projektets parter visas här när de har lagts till.") }
        else {
            Card {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Kontakter").font(.headline)
                    ForEach(parties) { party in
                        VStack(alignment: .leading, spacing: 7) {
                            Text(party.name).font(.subheadline.weight(.semibold))
                            Text(party.roleLabel).font(.caption).foregroundStyle(NSP.muted)
                            if let email = party.email, let url = party.url(scheme: "mailto", value: email) { Link(destination: url) { Label(email, systemImage: "envelope") }.font(.subheadline).foregroundStyle(NSP.link).padding(.vertical, 4) }
                            if let phone = party.phone, let url = party.url(scheme: "tel", value: phone) { Link(destination: url) { Label(phone, systemImage: "phone") }.font(.subheadline).foregroundStyle(NSP.link).padding(.vertical, 4) }
                        }
                        if party.id != parties.last?.id { Divider() }
                    }
                }.padding(16)
            }
        }
    }
}
struct AddressLink: View {
    let address: String?
    let city: String?
    private var url: URL? {
        guard let address, !address.isEmpty else { return nil }
        var components = URLComponents(string: "https://maps.apple.com/")!
        components.queryItems = [URLQueryItem(name: "q", value: [address, city].compactMap { $0 }.joined(separator: ", "))]
        return components.url
    }
    var body: some View {
        if let url { Link(destination: url) { Label("Visa adress i Kartor", systemImage: "map").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading).padding(16) }.foregroundStyle(NSP.link).background(.white, in: RoundedRectangle(cornerRadius: 16)).accessibilityIdentifier("workspace.map") }
    }
}
struct DocumentsList: View {
    @Environment(SessionStore.self) private var store
    let path: String
    @State private var data = PagedStore<WorkspaceDocument>()
    @State private var previewURL: URL?
    @State private var downloading: Int?
    @State private var downloadError: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(title: "Dokument", subtitle: "\(data.total) dokument och utlåtanden")
            if data.items.isEmpty && !data.isLoading && data.error == nil { EmptyCard(title: "Inga dokument", message: "Dokument och utlåtanden visas här när de finns tillgängliga.") }
            ForEach(data.items) { document in
                Button { Task { await preview(document) } } label: {
                    Card {
                        HStack(spacing: 12) {
                            Image(systemName: document.type == "report" ? "doc.text" : "doc").font(.title2).foregroundStyle(NSP.link)
                            VStack(alignment: .leading, spacing: 5) { Text(document.name).font(.subheadline.weight(.semibold)); Text(document.subtitle).font(.caption).foregroundStyle(NSP.muted) }.frame(maxWidth: .infinity, alignment: .leading)
                            if downloading == document.id { ProgressView() } else { Image(systemName: "arrow.down.circle").foregroundStyle(NSP.link) }
                        }.padding(16)
                    }
                }.buttonStyle(.plain).disabled(downloading != nil).accessibilityIdentifier("document.\(document.id)")
            }
            if data.isLoading { ProgressView().frame(maxWidth: .infinity) }
            if let error = data.error { LoadErrorView(message: error) { Task { await load() } } }
            if let downloadError { Text(downloadError).font(.subheadline).foregroundStyle(.red) }
            if data.page < data.lastPage { Button("Visa fler dokument") { Task { await load(reset: false) } }.buttonStyle(PrimaryButton()).disabled(data.isLoading) }
        }.task(id: path) { await load() }.quickLookPreview($previewURL)
            .onChange(of: previewURL) { old, new in
                if let old, old != new { try? FileManager.default.removeItem(at: old.deletingLastPathComponent()) }
            }
    }
    private func load(reset: Bool = true) async {
        guard let api = store.client else { return }
        await data.load(api: api, path: path + "/documents", reset: reset, onError: store.handle)
    }
    private func preview(_ document: WorkspaceDocument) async {
        guard let api = store.client else { return }
        downloading = document.id; downloadError = nil
        defer { downloading = nil }
        do { previewURL = try await api.downloadAttachment(path + "/files/\(document.id)", name: document.name) }
        catch { downloadError = error.localizedDescription; store.handle(error) }
    }
}
