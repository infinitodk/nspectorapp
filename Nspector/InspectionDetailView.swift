import SwiftUI

struct InspectionDetailView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let id: Int
    let spaceID: Int
    @State private var inspection: Inspection?
    @State private var tab = "overview"
    @State private var refreshVersion = 0
    @State private var error: String?
    @State private var isLoading = false
    private var path: String { "\(spaceID)/inspections/\(id)" }

    var body: some View {
        Page {
            BackButton(title: "Besiktningar") { dismiss() }
            if let inspection {
                DetailHeading(reference: [inspection.reference, inspection.projectReference].compactMap { $0 }.joined(separator: " · "), title: inspection.address ?? "Adress saknas", subtitle: inspection.name)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        StatusPill(label: inspection.statusLabel, kind: inspection.status)
                        if inspection.isApproved == true { StatusPill(label: "Godkänd", kind: "green") }
                        StatusPill(label: inspection.errorsShared == true ? "Fel delade" : "Fel ej delade")
                    }
                }
                FilterChips(options: [("overview", "Översikt"), ("places", "Platser"), ("parties", "Kontakter & team"), ("documents", "Dokument")], selection: $tab)
                switch tab {
                case "places": InspectionPlacesView(inspection: inspection, spaceID: spaceID).id(refreshVersion)
                case "parties":
                    TeamCard(members: inspection.team ?? [])
                    PartiesCard(parties: inspection.parties ?? [], canView: inspection.canViewParties == true)
                case "documents": DocumentsList(path: path).id(refreshVersion)
                default: overview(inspection)
                }
            } else if isLoading { ProgressView("Hämtar besiktning…").frame(maxWidth: .infinity).padding(40) }
            if let error { LoadErrorView(message: error) { Task { await load() } } }
        }.refreshable { await load(); refreshVersion += 1 }.task { await load() }
    }
    @ViewBuilder private func overview(_ inspection: Inspection) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text("Besiktningsuppgifter").font(.headline)
                LabeledContent("Bokad tid", value: inspection.displayDate ?? "Ej bokad")
                if let duration = inspection.duration { LabeledContent("Planerad längd", value: "\(duration) minuter") }
                LabeledContent("Besiktningsman", value: inspection.inspector ?? "Ej tilldelad")
                LabeledContent("Uppdragsgivare", value: inspection.customer ?? "Ej angiven")
            }.font(.subheadline).padding(16)
        }
        NavigationLink { FindingsView(inspection: inspection, spaceID: spaceID) } label: {
            HStack { Label("Fel och noteringar", systemImage: "list.bullet.clipboard"); Spacer(); Text("\(inspection.errorsCount)"); Image(systemName: "arrow.right") }.padding(.horizontal, 18)
        }.buttonStyle(PrimaryButton()).accessibilityIdentifier("inspection.findings")
        NavigationLink { InspectionChecklistsView(inspectionID: id, spaceID: spaceID) } label: {
            DetailActionRow(title: "Checklista", subtitle: "Kontrollera punkter och registrera avvikelser", icon: "checklist", count: inspection.checklistsCount)
        }.buttonStyle(.plain).accessibilityIdentifier("inspection.checklists")
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            Button { tab = "places" } label: { DetailMetric(title: "PLATSER", value: inspection.roomsCount.map(String.init) ?? "–") }.buttonStyle(.plain).accessibilityIdentifier("inspection.places")
            Button { tab = "documents" } label: { DetailMetric(title: "DOKUMENT", value: inspection.documentsCount.map(String.init) ?? "–") }.buttonStyle(.plain)
            DetailMetric(title: "BILDER", value: inspection.imagesCount.map(String.init) ?? "–")
            DetailMetric(title: "UTLÅTANDE", value: inspection.reportPublished == true ? "Publicerat" : "Ej publicerat", small: true)
        }
        if inspection.canViewProject == true, let projectID = inspection.projectId {
            NavigationLink { ProjectDetailView(id: projectID, spaceID: spaceID) } label: { DetailActionRow(title: "Projektet", subtitle: inspection.projectReference ?? "Öppna projekt", icon: "folder") }.buttonStyle(.plain)
            NavigationLink { ConversationView(route: ConversationRoute(kind: "project", id: projectID)) } label: { DetailActionRow(title: "Meddelanden", subtitle: "Projektets konversation", icon: "bubble.left.and.bubble.right") }.buttonStyle(.plain)
        }
        AddressLink(address: inspection.address, city: inspection.city)
    }
    private func load() async {
        guard let api = store.client else { return }
        isLoading = true; error = nil
        defer { isLoading = false }
        do { let response: InspectionDetail = try await api.request(path); inspection = response.data }
        catch { if !Task.isCancelled { self.error = error.localizedDescription; store.handle(error) } }
    }
}

struct DetailActionRow: View {
    let title: String
    let subtitle: String
    let icon: String
    var count: Int? = nil
    var body: some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.title2).foregroundStyle(NSP.link).frame(width: 32)
                VStack(alignment: .leading, spacing: 4) { Text(title).font(.subheadline.weight(.semibold)); Text(subtitle).font(.caption).foregroundStyle(NSP.muted) }.frame(maxWidth: .infinity, alignment: .leading)
                if let count { Text("\(count)").font(.subheadline).foregroundStyle(NSP.muted) }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(NSP.muted)
            }.padding(16)
        }
    }
}
struct DetailMetric: View {
    let title: String
    let value: String
    var small = false
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 12, weight: .semibold)).tracking(0.7).foregroundStyle(NSP.muted)
                Text(value).font(.system(size: small ? 17 : 24, weight: .semibold)).foregroundStyle(NSP.navy).frame(minHeight: 30)
            }.padding(.horizontal, 16).padding(.vertical, 14)
        }
    }
}

struct InspectionPlacesView: View {
    @Environment(SessionStore.self) private var store
    let inspection: Inspection
    let spaceID: Int
    @State private var response: FindingsResponse?
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Fastighet & platser", subtitle: "Välj en plats för att se dess fel och noteringar.")
            if let response {
                if response.rooms.isEmpty { EmptyCard(title: "Inga platser", message: "Besiktningen har ännu ingen platsstruktur.") }
                ForEach(response.rooms) { room in
                    NavigationLink { FindingsView(inspection: inspection, spaceID: spaceID, initialRoom: room.id) } label: {
                        DetailActionRow(title: room.name, subtitle: response.path(for: room), icon: room.parentId == nil ? "building.2" : "door.left.hand.open", count: response.findings(in: room.id).count)
                    }.buttonStyle(.plain).accessibilityIdentifier("inspection.place.\(room.id)")
                }
                NavigationLink { FindingsView(inspection: inspection, spaceID: spaceID) } label: { Label("Visa alla fel och noteringar", systemImage: "list.bullet") }.buttonStyle(PrimaryButton())
            } else if error == nil { ProgressView().frame(maxWidth: .infinity) }
            if let error { LoadErrorView(message: error) { Task { await load() } } }
        }.task { await load() }
    }
    private func load() async {
        guard let api = store.client else { return }
        error = nil
        do { response = try await api.request("\(spaceID)/inspections/\(inspection.id)/findings") }
        catch { if !Task.isCancelled { self.error = error.localizedDescription; store.handle(error) } }
    }
}
