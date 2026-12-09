import SwiftUI

struct DashboardView: View {
    @Environment(SessionStore.self) private var store
    let openInspections: (String) -> Void
    let openProjects: () -> Void
    @State private var dashboard: Dashboard?
    @State private var error: String?
    @State private var isLoading = false
    @State private var search = ""

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let salutation = hour < 10 ? "God morgon" : hour < 18 ? "Hej" : "God kväll"
        return "\(salutation), \(store.account?.firstName ?? "")"
    }
    private var todayLabel: String {
        let label = Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "sv_SE")))
        return label.prefix(1).uppercased() + label.dropFirst()
    }

    var body: some View {
        NavigationStack {
            Page {
                ScreenHeader(title: greeting, subtitle: todayLabel)
                if store.selectedSpace == nil {
                    EmptyCard(title: "Ingen organisation", message: "Ditt konto har ingen organisation med besiktningsbehörighet.")
                } else {
                    Text(store.selectedSpace?.name ?? "").font(.system(size: 13, weight: .medium)).foregroundStyle(NSP.muted)
                    if let error { LoadErrorView(message: error) { Task { await load() } } }
                    if let dashboard {
                        HStack(alignment: .top, spacing: 10) {
                            Button { openInspections("planned") } label: { StatTile(value: dashboard.plannedCount, title: "Föreslagna tider", caption: "Att följa upp", highlighted: true) }
                            Button(action: openProjects) { StatTile(value: dashboard.newProjectsCount, title: "Nya uppdrag", caption: "Nya projekt") }
                            Button { openInspections("pending") } label: { StatTile(value: dashboard.pendingCount, title: "Utlåtanden kvar", caption: "Att skicka klart") }
                        }.buttonStyle(.plain)
                        if dashboard.today.isEmpty {
                            EmptyCard(title: "I dag", message: "Inga egna besiktningar i dag. En bra dag att skriva klart utlåtanden.")
                        } else {
                            Card {
                                VStack(spacing: 0) {
                                    sectionHeader("I dag")
                                    ForEach(dashboard.today) { inspection in inspectionLink(inspection) }
                                }
                            }
                        }
                        Card {
                            VStack(spacing: 0) {
                                HStack {
                                    Text("Skriv klart").font(.system(size: 15, weight: .bold))
                                    Spacer()
                                    Button("Visa alla \(dashboard.pendingCount)") { openInspections("pending") }
                                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(NSP.link)
                                }.padding(16)
                                if dashboard.pending.isEmpty {
                                    Divider().overlay(NSP.line)
                                    Text("Inga utlåtanden väntar på att skickas.").font(.system(size: 14)).foregroundStyle(NSP.muted).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                                }
                                ForEach(dashboard.pending) { inspection in inspectionLink(inspection) }
                            }
                        }
                    } else if isLoading { ProgressView("Hämtar översikt…").frame(maxWidth: .infinity).padding(40) }
                }
            }.refreshable { await load() }.task { await load() }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(.system(size: 15, weight: .bold)).frame(maxWidth: .infinity, alignment: .leading).padding(16)
    }
    private func inspectionLink(_ inspection: Inspection) -> some View {
        NavigationLink {
            InspectionDetailView(id: inspection.id, spaceID: store.selectedSpace!.id)
        } label: {
            VStack(spacing: 0) {
                Divider().overlay(NSP.line)
                HStack(spacing: 12) {
                    Text(inspection.reference).font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 7).padding(.vertical, 6).background(Color(hex: 0xE9ECF3), in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(inspection.address ?? "Adress saknas").font(.system(size: 15, weight: .semibold))
                        Text("\(inspection.displayDate ?? "Ej bokad") · \(inspection.errorsCount) fel")
                            .font(.system(size: 12)).foregroundStyle(NSP.muted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(NSP.muted)
                }.padding(.horizontal, 16).padding(.vertical, 12)
            }
        }.buttonStyle(.plain)
    }
    private func load() async {
        guard let api = store.client, let space = store.selectedSpace else { return }
        isLoading = true; error = nil
        defer { isLoading = false }
        do { dashboard = try await api.request("\(space.id)/dashboard") }
        catch { if !Task.isCancelled { self.error = error.localizedDescription; store.handle(error) } }
    }
}

struct StatTile: View {
    let value: Int
    let title: String
    let caption: String
    var highlighted = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(value)).font(.system(size: 28, weight: .bold)).foregroundStyle(NSP.navy)
            Text(title).font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true).frame(minHeight: 34, alignment: .topLeading)
            Text(caption).font(.system(size: 12)).foregroundStyle(NSP.muted)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 14)
            .background(highlighted ? Color(hex: 0xEEF3FC) : .white, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(highlighted ? Color(hex: 0xCBD9F2) : NSP.line, lineWidth: 1))
    }
}
