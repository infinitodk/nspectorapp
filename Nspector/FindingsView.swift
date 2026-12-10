import SwiftUI

struct FindingsView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let inspection: Inspection
    let spaceID: Int
    @State private var response: FindingsResponse?
    @State private var selectedRoom: Int?
    @State private var error: String?
    @State private var isLoading = false
    init(inspection: Inspection, spaceID: Int, initialRoom: Int? = nil) {
        self.inspection = inspection; self.spaceID = spaceID; _selectedRoom = State(initialValue: initialRoom)
    }
    private var findings: [Finding] {
        guard let response else { return [] }
        return response.findings(in: selectedRoom)
    }
    var body: some View {
        Page {
            HStack {
                BackButton(title: inspection.reference) { dismiss() }
                Spacer()
                Text("\(response?.rooms.count ?? 0) platser · \(response?.findings.count ?? 0) fel")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(NSP.muted)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Fel och noteringar").font(.system(size: 24, weight: .bold)).foregroundStyle(NSP.navy)
                Text(inspection.address ?? "Adress saknas").font(.system(size: 14)).foregroundStyle(NSP.muted)
            }
            if let response {
                if !response.rooms.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        roomButton(id: nil, name: "Alla platser", count: response.findings.count)
                        ForEach(response.rooms) { room in
                            roomButton(id: room.id, name: room.name, count: response.findings(in: room.id).count)
                        }
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(response.rooms.first(where: { $0.id == selectedRoom })?.name ?? "Alla platser").font(.system(size: 16, weight: .bold))
                            Spacer()
                            Text("\(findings.count) fel").font(.system(size: 13)).foregroundStyle(NSP.muted)
                        }.padding(16)
                        Divider().overlay(NSP.line)
                        if findings.isEmpty {
                            Text("Inga registrerade fel på den här platsen.").font(.system(size: 14)).foregroundStyle(NSP.muted).padding(16)
                        }
                        ForEach(findings) { finding in
                            HStack(alignment: .top, spacing: 12) {
                                Text(finding.type ?? "–").font(.system(size: 13, weight: .bold)).foregroundStyle(NSP.navy)
                                    .frame(width: 28, height: 28).background(Color(hex: 0xE9ECF3), in: RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 4) {
                                    if let position = finding.position { Text("Fel \(position)").font(.system(size: 12)).foregroundStyle(NSP.muted) }
                                    Text(finding.note).font(.system(size: 15))
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }.padding(16)
                            if finding.id != findings.last?.id { Divider().overlay(NSP.line) }
                        }
                    }
                }
                if !response.notes(in: selectedRoom).isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Noteringar").font(.system(size: 16, weight: .bold))
                            ForEach(response.notes(in: selectedRoom)) { note in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(note.room ?? "Notering").font(.system(size: 13, weight: .semibold)).foregroundStyle(NSP.muted)
                                    Text(note.text).font(.system(size: 15))
                                }
                            }
                        }.padding(16)
                    }
                }
                Link(destination: response.webUrl) { Label("Registrera och redigera på webben", systemImage: "square.and.pencil") }.buttonStyle(PrimaryButton())
            }
            if isLoading { ProgressView().frame(maxWidth: .infinity).padding(30) }
            if let error { LoadErrorView(message: error) { Task { await load() } } }
        }.refreshable { await load() }.task { await load() }
    }
    private func roomButton(id: Int?, name: String, count: Int) -> some View {
        Button { selectedRoom = id } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(NSP.ink)
                Text("\(count) fel").font(.system(size: 12)).foregroundStyle(NSP.muted)
            }.frame(maxWidth: .infinity, minHeight: 42, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 7)
                .background(selectedRoom == id ? Color(hex: 0xEEF3FC) : .white, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(selectedRoom == id ? NSP.link : NSP.line, lineWidth: 1))
        }.buttonStyle(.plain).accessibilityAddTraits(selectedRoom == id ? .isSelected : [])
    }
    private func load() async {
        guard let api = store.client else { return }
        isLoading = true; error = nil
        defer { isLoading = false }
        do { response = try await api.request("\(spaceID)/inspections/\(inspection.id)/findings") }
        catch { if !Task.isCancelled { self.error = error.localizedDescription; store.handle(error) } }
    }
}
