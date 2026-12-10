import SwiftUI
import PhotosUI
import QuickLook
import UniformTypeIdentifiers

struct ConversationView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let route: ConversationRoute
    @State private var model = ConversationStore()
    @State private var photos: [PhotosPickerItem] = []
    @State private var showFiles = false
    @State private var showCamera = false
    @State private var showRecipients = false
    @State private var showSMSConfirmation = false
    @State private var deleteMessage: ConversationMessage?
    @State private var editMessage: ConversationMessage?
    @State private var moveMessage: ConversationMessage?
    @State private var showLinkProject = false
    @State private var linkedRoute: ConversationRoute?
    @State private var previewURL: URL?
    @State private var downloadingID: Int?
    @State private var importing = false
    @State private var followLatest = true
    @FocusState private var writing: Bool
    private var path: String { "\(store.selectedSpace?.id ?? 0)/messages/\(route.kind)/\(route.id)" }

    var body: some View {
        @Bindable var model = model
        ScrollViewReader { proxy in
            Page {
                BackButton(title: "Meddelanden") { dismiss() }
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.conversation?.reference ?? "Konversation").font(.system(size: 13, weight: .semibold)).foregroundStyle(NSP.muted)
                    Text(model.conversation?.title ?? "Meddelanden").font(.system(size: 26, weight: .bold)).foregroundStyle(NSP.navy)
                }
                if route.kind == "phone_thread" && model.conversation?.canSend == true {
                    Button("Koppla konversationen till ett projekt", systemImage: "folder.badge.plus") { showLinkProject = true }
                        .font(.subheadline.weight(.semibold))
                }
                if model.hasMore {
                    Button(model.isLoadingOlder ? "Hämtar…" : "Visa äldre meddelanden") {
                        let anchor = model.messages.first?.id
                        followLatest = false
                        Task {
                            await load(older: true)
                            if let anchor { proxy.scrollTo(anchor, anchor: .top) }
                        }
                    }.font(.subheadline.weight(.semibold)).disabled(model.isLoadingOlder)
                }
                if model.isLoading && model.conversation == nil { ProgressView("Hämtar konversation…").frame(maxWidth: .infinity).padding(24) }
                if let error = model.error, model.conversation == nil { LoadErrorView(message: error) { Task { await load() } } }
                if model.messages.isEmpty && model.conversation != nil { EmptyCard(title: "Starta konversationen", message: "Skriv ett meddelande nedan för att kontakta projektets deltagare.") }
                ForEach(model.messages) { message in
                    MessageBubble(message: message, downloadingID: downloadingID, download: { attachment in download(attachment) }, canAct: model.conversation?.canSend == true && (message.editable || message.sort != nil)) {
                        messageActions(message)
                    }.id(message.id)

                }
                Color.clear.frame(height: 1).id("latest")
            }
            .workspaceSection(.messages)
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            .refreshable { await load() }
            .onChange(of: model.messages.last?.id) { _, _ in
                if followLatest { withAnimation { proxy.scrollTo("latest", anchor: .bottom) } }
            }
        }
        .preference(key: AppTabBarHiddenKey.self, value: true)
        .task {
            model.draft = store.messageDrafts[path] ?? MessageDraft()
            await load()
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                if !model.isSending { await load(silent: true) }
            }
        }
        .onDisappear { store.messageDrafts[path] = model.draft }
        .onChange(of: model.draft.text) { _, _ in model.draftChanged() }
        .onChange(of: model.recipients) { _, _ in model.draftChanged() }
        .onChange(of: model.channel) { _, _ in model.draftChanged() }
        .onChange(of: model.signature) { _, _ in model.draftChanged() }
        .onChange(of: model.contactCard) { _, _ in model.draftChanged() }
        .navigationDestination(item: $linkedRoute) { ConversationView(route: $0) }
        .sheet(isPresented: $showLinkProject) {
            NewConversationView(title: "Koppla till projekt", hint: "Alla meddelanden flyttas till projektet. Framtida SMS-svar hamnar också där.") { project in
                showLinkProject = false
                guard let api = store.client, let space = store.selectedSpace else { return }
                Task {
                    do {
                        let result: LinkedConversationResult = try await api.request("\(space.id)/message-phone/\(route.id)/project", method: "POST", body: ["project_id": String(project.id)])
                        linkedRoute = ConversationRoute(kind: "project", id: result.projectId)
                    } catch { report(error) }
                }
            }
        }
        .sheet(item: $moveMessage) { message in
            NewConversationView(title: "Flytta SMS", hint: "Välj vilket projekt SMS-svaret tillhör.") { project in
                moveMessage = nil
                guard let api = store.client, let space = store.selectedSpace else { return }
                Task {
                    do {
                        let _: MoveMessageResult = try await api.json("\(space.id)/message-sms/\(message.id)/move", body: MoveMessagePayload(targetId: project.id))
                        if route.kind != "project" || route.id != project.id { model.messages.removeAll { $0.id == message.id } }
                        await load()
                    } catch { report(error) }
                }
            }
        }
        .sheet(isPresented: $showRecipients) {
            if let context = model.conversation?.sms { SMSRecipientsView(context: context, selected: $model.recipients) }
        }
        .sheet(item: $editMessage) { message in
            EditMessageView(message: message) { text in
                guard let api = store.client else { return }
                try await model.update(api: api, path: path, message: message, text: text)
            }
        }
        .sheet(isPresented: $showCamera) {
            MessageCamera { image in
                do {
                    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("message-" + UUID().uuidString)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let file = directory.appendingPathComponent("Foto.jpg")
                    guard let data = image.jpegData(compressionQuality: 0.85) else { throw APIError(status: 0, message: "Fotot kunde inte läsas.") }
                    try data.write(to: file)
                    try appendFile(MessageFileImport.prepare(file, alreadyCopied: true))
                } catch { model.error = error.localizedDescription }
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image, .movie, .pdf], allowsMultipleSelection: true) { result in
            Task {
                do { for url in try result.get() { try appendFile(MessageFileImport.prepare(url)) } }
                catch { model.error = error.localizedDescription }
            }
        }
        .task(id: photos) {
            guard !photos.isEmpty else { return }
            importing = true
            defer { importing = false; photos = [] }
            do {
                for photo in photos {
                    guard let file = try await photo.loadTransferable(type: ImportedMessageFile.self) else { throw APIError(status: 0, message: "Bilagan kunde inte läsas.") }
                    if Task.isCancelled { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()); return }
                    try appendFile(MessageFileImport.prepare(file.url, alreadyCopied: true))
                }
            } catch { model.error = error.localizedDescription }
        }
        .quickLookPreview($previewURL)
        .onChange(of: previewURL) { old, new in
            if new == nil, let old { try? FileManager.default.removeItem(at: old.deletingLastPathComponent()) }
        }
        .alert("Skicka SMS?", isPresented: $showSMSConfirmation) {
            Button("Avbryt", role: .cancel) {}
            Button("Skicka SMS") { send() }
        } message: { Text(model.preview?.confirmation ?? "") }
        .alert("Ta bort meddelandet?", isPresented: Binding(get: { deleteMessage != nil }, set: { if !$0 { deleteMessage = nil } })) {
            Button("Avbryt", role: .cancel) { deleteMessage = nil }
            Button("Ta bort", role: .destructive) {
                guard let message = deleteMessage, let api = store.client else { return }
                Task {
                    do { try await model.delete(api: api, path: path, message: message) }
                    catch { report(error) }
                    deleteMessage = nil
                }
            }
        } message: { Text("Meddelandet tas bort från konversationen. Redan skickade mejlaviseringar kan inte återkallas.") }
    }

    private var composer: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 10) {
            if let error = model.error, model.conversation != nil {
                Label(error, systemImage: "exclamationmark.circle").font(.system(size: 12)).foregroundStyle(.red).accessibilityIdentifier("conversation.error")
            }
            if let conversation = model.conversation {
                if !conversation.canSend {
                    Text("Du kan läsa konversationen men saknar behörighet att svara.").font(.subheadline).foregroundStyle(NSP.muted)
                } else {
                    if conversation.kind == "project" && conversation.sms?.enabled == true {
                        Picker("Kanal", selection: $model.channel) {
                            Text("Meddelande").tag("portal")
                            Text("SMS").tag("sms")
                        }.pickerStyle(.segmented).accessibilityIdentifier("conversation.channel")
                    }
                    if model.channel == "sms" {
                        Button { showRecipients = true } label: {
                            HStack {
                                Label("\(model.recipients.count) mottagare", systemImage: "person.2")
                                Spacer()
                                Image(systemName: "chevron.right")
                            }.font(.system(size: 14, weight: .semibold))
                        }.accessibilityIdentifier("conversation.recipients")
                        if conversation.sms?.enabled != true { Text("SMS är avstängt för organisationen.").font(.caption).foregroundStyle(.red) }
                        if conversation.sms?.dryRun == true { Text("Testläge: SMS skickas inte till mobilnätet.").font(.caption).foregroundStyle(NSP.amber) }
                        HStack {
                            if !(conversation.sms?.extras?.signature ?? "").isEmpty { Toggle("Signatur", isOn: $model.signature) }
                            if conversation.sms?.extras?.cardLine != nil { Toggle("Kontaktkort", isOn: $model.contactCard) }
                        }.font(.caption).toggleStyle(.button)
                        if !model.draft.files.isEmpty { Text("SMS kan inte innehålla bilagor. Ta bort dem eller välj Meddelande.").font(.caption).foregroundStyle(.red) }
                    }
                    if !model.draft.files.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(model.draft.files) { file in
                                    HStack(spacing: 8) {
                                        Image(systemName: "paperclip")
                                        Text(file.name).lineLimit(1).frame(maxWidth: 140)
                                        Button { model.removeFile(file) } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Ta bort \(file.name)")
                                    }.font(.caption).padding(8).background(NSP.background, in: RoundedRectangle(cornerRadius: 10))
                                }
                            }
                        }
                    }
                    HStack(alignment: .bottom, spacing: 10) {
                        TextField("Skriv ett meddelande…", text: $model.draft.text, axis: .vertical)
                            .lineLimit(2...5).font(.system(size: 16)).focused($writing)
                            .padding(12).background(NSP.background, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityIdentifier("conversation.body")
                        Button {
                            writing = false
                            if model.channel == "sms" {
                                guard let api = store.client else { return }
                                Task {
                                    do { try await model.previewSMS(api: api, path: path); showSMSConfirmation = true }
                                    catch { report(error) }
                                }
                            } else { send() }
                        } label: {
                            if model.isSending { ProgressView().tint(.white).frame(width: 46, height: 46) }
                            else { Image(systemName: "arrow.up").font(.system(size: 20, weight: .bold)).foregroundStyle(.white).frame(width: 46, height: 46) }
                        }.background(NSP.navy.opacity(model.canSend ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 14))
                            .disabled(!model.canSend || importing).accessibilityLabel("Skicka").accessibilityIdentifier("conversation.send")
                    }
                    HStack(spacing: 18) {
                        if model.channel == "portal" {
                            PhotosPicker(selection: $photos, maxSelectionCount: max(1, 10 - model.draft.files.count), matching: .any(of: [.images, .videos])) {
                                Label("Bilder", systemImage: "photo")
                            }.disabled(model.draft.files.count >= 10)
                            Button { showFiles = true } label: { Label("Filer", systemImage: "paperclip") }.disabled(model.draft.files.count >= 10)
                            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                Button { showCamera = true } label: { Image(systemName: "camera") }.accessibilityLabel("Ta foto").disabled(model.draft.files.count >= 10)
                            }
                            if importing { ProgressView() }
                        }
                        Spacer(minLength: 0)
                        Text("\(model.draft.text.count)/1000").foregroundStyle(model.draft.text.count > 1000 ? .red : NSP.muted)
                    }.font(.system(size: 12, weight: .medium))
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: .infinity)
        .background(.white).overlay(alignment: .top) { NSP.line.frame(height: 1) }
        .disabled(model.isSending)
    }

    @ViewBuilder
    private func messageActions(_ message: ConversationMessage) -> some View {
        if message.sort != nil {
            if route.kind == "project" { Button("Rätt projekt", systemImage: "checkmark") { confirmProject(message) } }
            Button("Flytta till projekt", systemImage: "folder") { moveMessage = message }
        }
        if message.editable {
            Button("Redigera", systemImage: "pencil") { editMessage = message }
            Button("Ta bort", systemImage: "trash", role: .destructive) { deleteMessage = message }
        }
    }
    private func confirmProject(_ message: ConversationMessage) {
        guard let api = store.client, let space = store.selectedSpace else { return }
        Task {
            do { _ = try await api.send("\(space.id)/message-sms/\(message.id)/confirm", method: "POST", body: [:]); await load() }
            catch { report(error) }
        }
    }
    private func appendFile(_ file: PendingAttachment) throws {
        guard model.draft.files.count < 10 else {
            try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
            throw APIError(status: 0, message: "Du kan bifoga högst 10 filer.")
        }
        model.draft.files.append(file)
        model.draftChanged()
    }
    private func load(older: Bool = false, silent: Bool = false) async {
        guard let api = store.client else { return }
        if !silent { model.error = nil }
        do { try await model.load(api: api, path: path, older: older) }
        catch { if !Task.isCancelled { if !silent { report(error) } else { store.handle(error) } } }
    }
    private func send() {
        guard let api = store.client else { return }
        followLatest = true
        Task {
            do { try await model.send(api: api, path: path); store.messageDrafts[path] = nil }
            catch { report(error) }
        }
    }
    private func report(_ error: Error) { model.error = error.localizedDescription; store.handle(error) }
    private func download(_ attachment: MessageAttachment) {
        guard let api = store.client, downloadingID == nil else { return }
        downloadingID = attachment.id
        Task {
            defer { downloadingID = nil }
            do { previewURL = try await api.downloadAttachment(path + "/files/\(attachment.id)", name: attachment.name) }
            catch { report(error) }
        }
    }
}

private struct MessageBubble<Actions: View>: View {
    let message: ConversationMessage
    let downloadingID: Int?
    let download: (MessageAttachment) -> Void
    let canAct: Bool
    @ViewBuilder var actions: Actions
    var body: some View {
        HStack {
            if message.isMine { Spacer(minLength: 24) }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(message.isMine ? "Du" : message.author).font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 6)
                    if message.channel == "sms" { Text("SMS").font(.system(size: 10, weight: .bold)).padding(4).background(.white.opacity(0.7), in: Capsule()) }
                    if canAct {
                        Menu { actions } label: { Image(systemName: "ellipsis").frame(width: 32, height: 28) }
                            .accessibilityLabel("Meddelandeåtgärder").accessibilityIdentifier("message.menu.\(message.id)")
                    }
                }.foregroundStyle(NSP.navy)
                if !message.body.isEmpty { Text(message.body).font(.system(size: 15)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                ForEach(message.files) { file in
                    Button { download(file) } label: {
                        HStack(spacing: 8) {
                            if downloadingID == file.id { ProgressView() } else { Image(systemName: file.icon) }
                            VStack(alignment: .leading) {
                                Text(file.name).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                                if file.size > 0 { Text(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file)).font(.caption).foregroundStyle(NSP.muted) }
                            }
                            Spacer()
                            Image(systemName: "arrow.down.circle")
                        }.foregroundStyle(NSP.link).padding(10).background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 10))
                    }.disabled(downloadingID != nil).accessibilityIdentifier("message.file.\(file.id)")
                }
                if let sorting = message.sort {
                    Label("Kontrollera projektet", systemImage: "exclamationmark.triangle").font(.caption.weight(.semibold)).foregroundStyle(NSP.amber)
                    if let reason = sorting.reason { Text(reason).font(.caption).foregroundStyle(NSP.muted) }
                    if canAct { Text("Öppna meddelandemenyn för att bekräfta eller flytta det.").font(.caption).foregroundStyle(NSP.muted) }
                }
                ForEach(message.sms) { delivery in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(delivery.number) · \(delivery.label)").font(.system(size: 11, weight: .medium))
                        if let error = delivery.error, !error.isEmpty { Text(error).font(.system(size: 11)).foregroundStyle(.red) }
                    }.foregroundStyle(["blocked", "failed"].contains(delivery.status) ? .red : NSP.muted)
                }
                Text(message.date).font(.system(size: 11)).foregroundStyle(NSP.muted)
            }.padding(14).frame(maxWidth: 600, alignment: .leading)
                .background(message.isMine ? Color(hex: 0xE3EAFB) : .white, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(NSP.line, lineWidth: message.isMine ? 0 : 1))
            if !message.isMine { Spacer(minLength: 24) }
        }
    }
}

private struct EditMessageView: View {
    @Environment(\.dismiss) private var dismiss
    let message: ConversationMessage
    let save: (String) async throws -> Void
    @State private var text: String
    @State private var error: String?
    @State private var saving = false
    init(message: ConversationMessage, save: @escaping (String) async throws -> Void) {
        self.message = message; self.save = save; _text = State(initialValue: message.body)
    }
    var body: some View {
        NavigationStack {
            Form {
                TextEditor(text: $text).frame(minHeight: 160).accessibilityIdentifier("message.edit.body")
                Text("\(text.count)/1000").foregroundStyle(NSP.muted)
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle("Redigera meddelande").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() }.disabled(saving) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(saving ? "Sparar…" : "Spara") {
                            saving = true
                            Task {
                                defer { saving = false }
                                do { try await save(text); dismiss() } catch { self.error = error.localizedDescription }
                            }
                        }.disabled(saving || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.count > 1000)
                    }
                }
        }.interactiveDismissDisabled(saving)
    }
}

private struct SMSRecipientsView: View {
    @Environment(\.dismiss) private var dismiss
    let context: SMSContext
    @Binding var selected: [SMSRecipient]
    @State private var number = ""
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("Mottagare") {
                    ForEach(context.recipients) { recipient in
                        Button {
                            if selected.contains(where: { $0.number == recipient.number }) { selected.removeAll { $0.number == recipient.number } }
                            else if selected.count < context.maxRecipients && recipient.optedOut != true { selected.append(recipient) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(recipient.name ?? recipient.number).foregroundStyle(NSP.ink)
                                    Text(recipient.number).font(.caption).foregroundStyle(NSP.muted)
                                    if recipient.optedOut == true { Text("Avregistrerad från SMS").font(.caption).foregroundStyle(.red) }
                                }
                                Spacer()
                                if selected.contains(where: { $0.number == recipient.number }) { Image(systemName: "checkmark.circle.fill") }
                            }
                        }
                    }
                    ForEach(selected.filter { r in !context.recipients.contains(where: { $0.number == r.number }) }) { recipient in
                        HStack { Text(recipient.number); Spacer(); Button("Ta bort") { selected.removeAll { $0.number == recipient.number } } }
                    }
                }
                Section("Lägg till mobilnummer") {
                    TextField("+46701234567", text: $number).keyboardType(.phonePad)
                    Button("Lägg till") {
                        let value = number.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !value.isEmpty, selected.count < context.maxRecipients else { error = "Välj högst \(context.maxRecipients) mottagare."; return }
                        if !selected.contains(where: { $0.number == value }) { selected.append(SMSRecipient(number: value, contactId: nil)) }
                        number = ""; error = nil
                    }
                    if let error { Text(error).foregroundStyle(.red) }
                }
                Section { Text("\(selected.count) mottagare. Nummer och utskicksgränser kontrolleras av servern innan SMS köas.").font(.caption).foregroundStyle(NSP.muted) }
            }.navigationTitle("SMS-mottagare").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Klar") { dismiss() } } }
        }
    }
}

struct MessageCamera: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let captured: (UIImage) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: MessageCamera
        init(_ parent: MessageCamera) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.captured(image) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
