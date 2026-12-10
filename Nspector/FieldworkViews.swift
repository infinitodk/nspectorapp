import SwiftUI

struct FieldLibraryPicker: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let path: String
    let isNote: Bool
    let pick: (FieldTemplate) -> Void
    @State private var search = ""
    @State private var category = ""
    @State private var filter = "all"
    private var key: String { FieldworkStore.libraryKey(path, isNote: isNote) }
    private var library: FieldLibrary? { store.fieldwork.libraries[key] }
    private var entries: [FieldTemplate] {
        guard let library else { return [] }
        let source: [FieldTemplate]
        switch filter {
        case "phrases": source = library.phrases
        case "favorites": source = library.entries.filter { $0.defectCatalogId.map(library.favorites.contains) == true }
        case "recents": source = library.recents.compactMap { id in library.entries.first { $0.defectCatalogId == id } }
        default: source = library.entries
        }
        return source.filter { (category.isEmpty || $0.category == category) && $0.matches(search) }
    }
    var body: some View {
        NavigationStack {
            List {
                if let library {
                    Section {
                        Text("Sparat på enheten · \(library.entries.count) standardtexter").font(.caption).foregroundStyle(NSP.muted)
                        if !isNote {
                            Picker("Visa", selection: $filter) { Text("Alla").tag("all"); Text("Favoriter").tag("favorites"); Text("Senaste").tag("recents"); Text("Mina texter").tag("phrases") }.accessibilityIdentifier("library.filter")
                        }
                        Picker("Kategori", selection: $category) {
                            Text("Alla kategorier").tag("")
                            ForEach(Array(Set(library.entries.compactMap(\.category))).sorted(), id: \.self) { Text($0).tag($0) }
                        }
                    }
                    ForEach(Array(entries.prefix(100))) { entry in
                        Button { pick(entry) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack { Text(entry.title).font(.subheadline.weight(.semibold)); Spacer(); if entry.defectCatalogId.map(library.favorites.contains) == true { Image(systemName: "star.fill").foregroundStyle(NSP.amber) } }
                                Text(entry.text).font(.subheadline).foregroundStyle(NSP.muted).lineLimit(4)
                                if let category = entry.category { Text(category).font(.caption).foregroundStyle(NSP.link) }
                                if entry.raEnabled == true || entry.ftuEnabled == true { Text([entry.raEnabled == true ? "Riskanalys" : nil, entry.ftuEnabled == true ? "Teknisk utredning" : nil].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(NSP.amber) }
                            }.padding(.vertical, 6).foregroundStyle(NSP.ink)
                        }.accessibilityIdentifier("library.entry.\(entry.id)")
                    }
                    if entries.count > 100 { Text("Visar 100 av \(entries.count). Sök eller välj kategori för att precisera.").font(.caption).foregroundStyle(NSP.muted) }
                    if entries.isEmpty { Text("Inga texter matchar sökningen.").foregroundStyle(NSP.muted) }
                } else if !store.fieldwork.downloadingLibraries.contains(key) {
                    Text("Biblioteket är inte hämtat ännu. Hämta det uppkopplad innan du besiktigar offline.").foregroundStyle(NSP.muted)
                }
                if store.fieldwork.downloadingLibraries.contains(key) { ProgressView("Hämtar hela biblioteket…") }
                if let error = store.fieldwork.libraryErrors[key] { Text(error).font(.caption).foregroundStyle(.red) }
                Button("Uppdatera biblioteket") { Task { await store.fieldwork.loadLibrary(path, isNote: isNote) } }.disabled(store.fieldwork.downloadingLibraries.contains(key)).accessibilityIdentifier("library.refresh")
            }
            .searchable(text: $search, prompt: "Sök standardtext, kategori eller byggnadsdel")
            .navigationTitle(isNote ? "Noteringskatalog" : "Felbibliotek").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Stäng") { dismiss() } } }
            .task { if library == nil { await store.fieldwork.loadLibrary(path, isNote: isNote) } }
        }
    }
}

struct FieldConnectionBanner: View {
    @Environment(SessionStore.self) private var store
    private var pending: Int { store.fieldwork.archive.jobs.filter { $0.path.hasPrefix("\(store.selectedSpace?.id ?? 0)/") }.count }
    var body: some View {
        if store.fieldwork.isOffline || pending > 0 || store.fieldwork.storageError != nil {
            HStack(spacing: 10) {
                Image(systemName: store.fieldwork.storageError != nil ? "exclamationmark.triangle" : store.fieldwork.isOffline ? "wifi.slash" : "arrow.triangle.2.circlepath")
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.fieldwork.storageError ?? (store.fieldwork.isOffline ? "Offline · arbetar med sparade uppgifter" : store.fieldwork.isSyncing ? "Laddar upp sparat arbete…" : "Arbete sparat på enheten")).font(.caption.weight(.semibold))
                    if pending > 0 { Text("\(pending) uppgifter väntar på serverns kvittens").font(.caption2) }
                }.frame(maxWidth: .infinity, alignment: .leading)
                if store.fieldwork.isSyncing { ProgressView() }
                else { Button("Synka") { store.fieldwork.scheduleSync() }.font(.caption.weight(.bold)).accessibilityIdentifier("field.sync") }
            }.foregroundStyle(NSP.navy).padding(.horizontal, 16).padding(.vertical, 9).background(Color(hex: 0xFFF2D8))
                .accessibilityElement(children: .contain).accessibilityIdentifier("field.connection")
        }
    }
}

struct FieldLocalWork: View {
    @Environment(SessionStore.self) private var store
    let path: String
    let open: (FieldDraft) -> Void
    var viewScan: (Int) -> Void = { _ in }
    @State private var discarding: UUID?
    @State private var error: String?
    var body: some View {
        let fieldwork = store.fieldwork
        if let message = fieldwork.storageError { LoadErrorView(message: message) {} }
        if fieldwork.cached(path) != nil { Label("Besiktningen är sparad på enheten", systemImage: "internaldrive").font(.caption).foregroundStyle(NSP.muted) }
        ForEach(fieldwork.drafts(path)) { draft in
            Button { open(draft) } label: {
                DetailActionRow(title: draft.text.isEmpty ? "Ofärdigt utkast" : draft.text, subtitle: "Utkast · bara sparat på enheten", icon: "square.and.pencil", count: draft.photos.count)
            }.buttonStyle(.plain).accessibilityIdentifier("field.draft.\(draft.kind)")
        }
        ForEach(fieldwork.jobs(path)) { job in
            Card {
                VStack(alignment: .leading, spacing: 9) {
                    Label(job.blocked ? "Behöver åtgärdas · sparat på enheten" : "Väntar på uppladdning", systemImage: job.blocked ? "exclamationmark.circle" : "arrow.up.circle").font(.caption.weight(.semibold)).foregroundStyle(job.blocked ? NSP.amber : NSP.link)
                    Text(job.title).font(.subheadline).textSelection(.enabled)
                    if !job.files.isEmpty { Text("\(job.files.count) bilder eller filer kvar att ladda upp").font(.caption).foregroundStyle(NSP.muted) }
                    if let message = job.error { Text(message).font(.caption).foregroundStyle(NSP.muted) }
                    if job.kind == .scan, let room = job.roomID { Button("Visa sparad skanning") { viewScan(fieldwork.resolvedRoom(path, id: room)) }.font(.caption.weight(.semibold)) }
                    HStack {
                        Button("Försök synka") { do { try fieldwork.retry(job.id) } catch { self.error = error.localizedDescription } }.disabled(fieldwork.isSyncing)
                        if !job.attempted, job.draft != nil { Spacer(); Button("Redigera utkast") { do { try fieldwork.reopen(job.id); if let draft = job.draft { open(draft) } } catch { self.error = error.localizedDescription } } }
                    }.font(.caption.weight(.semibold))
                    if job.blocked { Button("Kasta lokal ändring", role: .destructive) { discarding = job.id }.font(.caption) }
                }.padding(16)
            }.confirmationDialog("Kasta den lokala ändringen?", isPresented: Binding(get: { discarding == job.id }, set: { if !$0 { discarding = nil } }), titleVisibility: .visible) {
                Button("Kasta lokal ändring", role: .destructive) { do { try fieldwork.discardRejected(job.id); discarding = nil } catch { self.error = error.localizedDescription } }
                Button("Behåll", role: .cancel) { discarding = nil }
            } message: { Text("Texten och kvarvarande bilder tas bort från enheten. Uppgifter som redan nått servern påverkas inte. Kopiera texten först om du vill behålla den.") }
            .accessibilityIdentifier("field.pending.\(job.kind.rawValue)")
        }
        if let error { Text(error).font(.caption).foregroundStyle(.red) }
    }
}

struct FieldInspectionDownload: View {
    @Environment(SessionStore.self) private var store
    let path: String
    @State private var downloading = false
    @State private var error: String?
    private var workPath: String { path + "/work" }
    private var ready: Bool {
        store.fieldwork.cached(workPath) != nil && store.fieldwork.libraries[workPath] != nil &&
        (store.fieldwork.cachedState(workPath)?.isOverlatelse != true || store.fieldwork.libraries[FieldworkStore.libraryKey(workPath, isNote: true)] != nil)
    }
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label(ready ? "Redo att besiktiga offline" : "Förbered för arbete utan täckning", systemImage: ready ? "checkmark.icloud" : "arrow.down.circle").font(.subheadline.weight(.semibold)).foregroundStyle(NSP.navy)
                Text("Spara rum, fel, noteringar och hela textbiblioteket på enheten. Dokument och tidigare uppladdade bilder behöver uppkoppling.").font(.caption).foregroundStyle(NSP.muted)
                if let date = store.fieldwork.cached(workPath)?.date, ready { Text("Senast hämtat \(date.formatted(date: .abbreviated, time: .shortened))").font(.caption2).foregroundStyle(NSP.muted) }
                if downloading { ProgressView("Hämtar besiktning och bibliotek…") }
                else { Button(ready ? "Uppdatera sparad besiktning" : "Spara på enheten") { Task { await download() } }.font(.subheadline.weight(.semibold)).accessibilityIdentifier("field.download") }
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
            }.padding(16)
        }
    }
    private func download() async {
        guard var api = store.client else { return }
        api.fieldwork = nil; downloading = true; error = nil
        let lease = store.fieldwork.lease
        defer { downloading = false }
        do {
            let detail = try await api.send(path)
            guard store.fieldwork.lease == lease else { return }
            try store.fieldwork.record(detail, path: path)
            let work = try await api.send(workPath)
            guard store.fieldwork.lease == lease else { return }
            let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
            let state = try decoder.decode(InspectionWorkState.self, from: work)
            try store.fieldwork.record(work, path: workPath)
            await store.fieldwork.loadLibrary(workPath)
            if state.isOverlatelse { await store.fieldwork.loadLibrary(workPath, isNote: true) }
            if let message = store.fieldwork.libraryErrors[FieldworkStore.libraryKey(workPath, isNote: state.isOverlatelse)] { error = message }
            if let message = store.fieldwork.libraryErrors[workPath] { error = message }
        } catch { self.error = error.localizedDescription; store.handle(error); if FieldNetworkError.isOffline(error) { store.fieldwork.usedOfflineCopy() } }
    }
}
