import SwiftUI

struct InspectionDetailView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let id: Int
    let spaceID: Int
    @State private var inspection: Inspection?
    @State private var error: String?
    @State private var isLoading = false

    var body: some View {
        Page {
            BackButton(title: "Besiktningar") { dismiss() }
            if let inspection {
                VStack(alignment: .leading, spacing: 5) {
                    Text([inspection.reference, inspection.projectReference].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(NSP.muted)
                    Text(inspection.address ?? "Adress saknas").font(.system(size: 28, weight: .bold)).tracking(-0.5).foregroundStyle(NSP.navy)
                    Text([inspection.name, inspection.displayDate, inspection.customer].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 14)).foregroundStyle(NSP.muted).lineSpacing(3)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        StatusPill(label: inspection.statusLabel, kind: inspection.status)
                        if inspection.isApproved == true { StatusPill(label: "Godkänd", kind: "green") }
                        StatusPill(label: inspection.errorsShared == true ? "Fel delade" : "Fel ej delade")
                    }
                }
                NavigationLink {
                    FindingsView(inspection: inspection, spaceID: spaceID)
                } label: {
                    HStack { Text("Fel och noteringar"); Spacer(); Image(systemName: "arrow.right") }.padding(.horizontal, 18)
                }.buttonStyle(PrimaryButton()).accessibilityIdentifier("inspection.findings")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    DetailMetric(title: "FEL", value: String(inspection.errorsCount))
                    DetailMetric(title: "PLATSER", value: inspection.roomsCount.map(String.init) ?? "–")
                    DetailMetric(title: "BILDER", value: inspection.imagesCount.map(String.init) ?? "–")
                    DetailMetric(title: "UTLÅTANDE", value: inspection.reportPublished == true ? "Publicerat" : "Ej publicerat", small: true)
                }
                Card {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Besiktningsuppgifter").font(.system(size: 15, weight: .bold))
                        Divider().overlay(NSP.line)
                        LabeledContent("Besiktningsman", value: inspection.inspector ?? "Ej tilldelad")
                        LabeledContent("Bokad tid", value: inspection.displayDate ?? "Ej bokad")
                        if let city = inspection.city, !city.isEmpty { LabeledContent("Ort", value: city) }
                    }.font(.system(size: 14)).padding(16)
                }
                if let address = inspection.address, let mapURL = mapURL(address: address, city: inspection.city) {
                    Link(destination: mapURL) { Label("Visa adress i Kartor", systemImage: "map").frame(maxWidth: .infinity, alignment: .leading).padding(16) }
                        .foregroundStyle(NSP.link).background(.white, in: RoundedRectangle(cornerRadius: 16))
                }
                if let url = inspection.webUrl {
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Utskick och utlåtande").font(.system(size: 15, weight: .bold))
                            Text("Hantera kallelser, avtal och utlåtande i webbappen.").font(.system(size: 14)).foregroundStyle(NSP.muted)
                            Link("Öppna besiktningen på webben", destination: url).font(.system(size: 14, weight: .semibold)).foregroundStyle(NSP.link)
                        }.padding(16)
                    }
                }
            } else if isLoading { ProgressView("Hämtar besiktning…").frame(maxWidth: .infinity).padding(40) }
            if let error { LoadErrorView(message: error) { Task { await load() } } }
        }.refreshable { await load() }.task { await load() }
    }
    private func load() async {
        guard let api = store.client else { return }
        isLoading = true; error = nil
        defer { isLoading = false }
        do { let response: InspectionDetail = try await api.request("\(spaceID)/inspections/\(id)"); inspection = response.data }
        catch { if !Task.isCancelled { self.error = error.localizedDescription; store.handle(error) } }
    }
    private func mapURL(address: String, city: String?) -> URL? {
        var components = URLComponents(string: "https://maps.apple.com/")!
        components.queryItems = [URLQueryItem(name: "q", value: [address, city].compactMap { $0 }.joined(separator: ", "))]
        return components.url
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
