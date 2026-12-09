import SwiftUI

struct ConversationRoute: Hashable, Identifiable {
    let kind: String
    let id: Int
}

struct MessagesView: View {
    @Environment(SessionStore.self) private var store
    @State private var data = PagedStore<MessageThread>()
    @State private var filter = "all"
    @State private var search = ""
    @State private var path: [ConversationRoute] = []
    @State private var showCompose = false
    private var loadKey: String { "\(search):\(filter)" }

    var body: some View {
        NavigationStack(path: $path) {
            Page {
                ScreenHeader(title: "Meddelanden")
                HStack {
                    Text("Konversationer och SMS").font(.system(size: 14)).foregroundStyle(NSP.muted)
                    Spacer()
                    Button { showCompose = true } label: { Label("Nytt", systemImage: "square.and.pencil").font(.system(size: 14, weight: .semibold)) }
                        .accessibilityIdentifier("messages.compose")
                }
                SearchBox(text: $search, prompt: "Sök projekt, kontakt eller meddelande")
                FilterChips(options: [("all", "Alla"), ("unread", "Olästa"), ("waiting", "Väntar på svar"), ("sms", "SMS"), ("sort", "Att sortera"), ("unknown", "Telefontrådar")], selection: $filter)
                if let error = data.error { LoadErrorView(message: error) { Task { await load() } } }
                if !data.items.isEmpty {
                    Text("\(data.total) konversationer").font(.system(size: 13)).foregroundStyle(NSP.muted)
                    Card {
                        LazyVStack(spacing: 0) {
                            ForEach(data.items) { thread in
                                NavigationLink(value: ConversationRoute(kind: thread.kind ?? "project", id: thread.id)) {
                                    HStack(alignment: .top, spacing: 12) {
                                        Text(thread.initials).font(.system(size: 13, weight: .bold)).foregroundStyle(Color(hex: 0x1E3A8A))
                                            .frame(width: 40, height: 40).background(Color(hex: 0xE3EAFB), in: Circle())
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(alignment: .firstTextBaseline) {
                                                Text(thread.author).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                                                Spacer(minLength: 4)
                                                if thread.unread { Circle().fill(NSP.link).frame(width: 7, height: 7).accessibilityLabel("Oläst") }
                                            }
                                            Text("\(thread.reference) · \(thread.address ?? "Adress saknas")").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0x333C57)).lineLimit(1)
                                            Text(thread.preview.isEmpty ? "Inga meddelanden ännu." : thread.preview).font(.system(size: 14)).foregroundStyle(NSP.muted).lineLimit(2)
                                            if let date = thread.date { Text(date).font(.system(size: 12)).foregroundStyle(NSP.muted) }
                                            if thread.waiting { Text("Väntar på svar").font(.system(size: 12, weight: .semibold)).foregroundStyle(NSP.amber) }
                                        }
                                    }.padding(16).foregroundStyle(NSP.ink)
                                }.buttonStyle(.plain)
                                if thread.id != data.items.last?.id { Divider().overlay(NSP.line) }
                            }
                        }
                    }
                }
                if data.isLoading { ProgressView().frame(maxWidth: .infinity).padding() }
                if data.items.isEmpty && !data.isLoading && data.error == nil { EmptyCard(title: "Inga konversationer", message: "Det finns inga konversationer i den här vyn.") }
                if data.page < data.lastPage && data.page > 0 {
                    Button("Visa fler meddelanden") { Task { await load(reset: false) } }.buttonStyle(PrimaryButton()).disabled(data.isLoading)
                }
            }
            .onChange(of: path) { _, value in
                if value.isEmpty { Task { await load() } }
            }
            .navigationDestination(for: ConversationRoute.self) { ConversationView(route: $0) }
            .sheet(isPresented: $showCompose) {
                NewConversationView { choice in
                    showCompose = false
                    path.append(ConversationRoute(kind: "project", id: choice.id))
                }
            }
            .refreshable { await load() }
            .task(id: loadKey) {
                if !search.isEmpty { do { try await Task.sleep(for: .milliseconds(300)) } catch { return } }
                await load()
            }
        }
    }
    private func load(reset: Bool = true) async {
        guard let api = store.client, let space = store.selectedSpace else { return }
        await data.load(api: api, path: "\(space.id)/messages", query: [URLQueryItem(name: "tab", value: filter), URLQueryItem(name: "q", value: search)], reset: reset, onError: store.handle)
    }
}

struct NewConversationView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var data = PagedStore<ConversationChoice>()
    @State private var search = ""
    var title = "Nytt meddelande"
    var hint = "Välj projektet som meddelandet gäller."
    let pick: (ConversationChoice) -> Void
    var body: some View {
        NavigationStack {
            List {
                Section { Text(hint).foregroundStyle(NSP.muted) }
                ForEach(data.items) { project in
                    Button { pick(project) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(project.address ?? project.reference).font(.headline).foregroundStyle(NSP.ink)
                            Text([project.reference, project.customerName].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(NSP.muted)
                        }.padding(.vertical, 6)
                    }
                }
                if data.isLoading { ProgressView() }
                if let error = data.error { Text(error).foregroundStyle(.red); Button("Försök igen") { Task { await load() } } }
                if data.items.isEmpty && !data.isLoading && data.error == nil { Text("Inga projekt hittades.").foregroundStyle(NSP.muted) }
                if data.page < data.lastPage && data.page > 0 { Button("Visa fler") { Task { await load(reset: false) } }.disabled(data.isLoading) }
            }.searchable(text: $search, prompt: "Sök projekt eller adress")
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } } }
                .task(id: search) {
                    if !search.isEmpty { do { try await Task.sleep(for: .milliseconds(300)) } catch { return } }
                    await load()
                }
        }
    }
    private func load(reset: Bool = true) async {
        guard let api = store.client, let space = store.selectedSpace else { return }
        await data.load(api: api, path: "\(space.id)/message-projects", query: [URLQueryItem(name: "q", value: search)], reset: reset, onError: store.handle)
    }
}
