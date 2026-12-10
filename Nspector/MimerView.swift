import SwiftUI
import UIKit

struct MimerView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AppNavigationStore.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var model: MimerStore
    @State private var choosingContext = false
    @FocusState private var composing: Bool
    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if model.messages.isEmpty && !model.loading { welcome }
                        if model.loading { ProgressView("Hämtar din konversation…").frame(maxWidth: .infinity).padding(32) }
                        ForEach(model.messages) { message in bubble(message) }
                        if let pending = model.pendingText {
                            bubble(MimerLine(id: -1, role: "user", content: pending))
                            HStack(spacing: 12) {
                                MimerAvatar(working: true, size: 44)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Mimer tänker…").font(.subheadline.weight(.semibold))
                                    Text("Du kan fortsätta arbeta medan svaret tas fram.").font(.caption).foregroundStyle(NSP.muted)
                                }
                                Spacer(); ProgressView()
                            }.padding(16).background(.white, in: RoundedRectangle(cornerRadius: 18)).accessibilityIdentifier("mimer.thinking")
                        }
                        if !model.sending && !model.choices.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(model.choices, id: \.self) { choice in prompt(choice) }
                            }
                        }
                        if let budget = model.budget, budget.warn || budget.exceeded {
                            Label(budget.exceeded ? "Månadens AI-utrymme är förbrukat. Fylls på \(budget.resetsAt)." : "\(budget.percent) % av månadens AI-utrymme är använt.", systemImage: "info.circle").font(.caption).foregroundStyle(NSP.amber)
                        }
                        if let error = model.error {
                            VStack(alignment: .leading, spacing: 9) {
                                Text(error).font(.subheadline).foregroundStyle(NSP.muted).accessibilityIdentifier("mimer.error")
                                if !model.sending { Button("Försök igen") { Task { if model.loaded && !model.text.isEmpty && !model.unavailable { await model.send() } else { await model.load(force: true) } } }.font(.subheadline.weight(.semibold)).accessibilityIdentifier("mimer.retry") }
                            }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.white, in: RoundedRectangle(cornerRadius: 18))
                        }
                        Color.clear.frame(height: 1).id("mimer.bottom")
                    }.padding(20).frame(maxWidth: 760).frame(maxWidth: .infinity)
                }.scrollDismissesKeyboard(.interactively).accessibilityIdentifier("mimer.conversation")
                    .refreshable { await model.load(force: true) }
                    .onChange(of: model.messages.count) { _, _ in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { reader.scrollTo("mimer.bottom", anchor: .bottom) } }
                    .onChange(of: model.sending) { _, _ in reader.scrollTo("mimer.bottom", anchor: .bottom) }
            }
        }
        .background(NSP.background)
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $choosingContext) { MimerContextPicker { scope in model.select(scope); choosingContext = false; Task { await model.load() } } }
        .task(id: session.selectedSpace?.id) {
            guard let api = session.client, let user = session.account, let space = session.selectedSpace else { return }
            model.configure(api: api, userID: user.id, spaceID: space.id)
            let sessionStore = session
            model.onAuthenticationError = { [weak sessionStore] error in sessionStore?.handle(error) }
            await model.load()
        }
        .environment(\.openURL, OpenURLAction { url in
            if let route = nativeRoute(url) { composing = false; navigation.open(route); return .handled }
            return .systemAction
        })
    }
    private var header: some View {
        VStack(spacing: 13) {
            HStack(spacing: 12) {
                MimerAvatar(working: model.sending, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Mimer").font(.system(size: 26, weight: .bold)).foregroundStyle(NSP.navy)
                    Text("Din kollega i fält").font(.caption).foregroundStyle(NSP.muted)
                }
                Spacer()
                if session.fieldwork.isOffline { Image(systemName: "wifi.slash").foregroundStyle(NSP.muted).accessibilityLabel("Offline") }
            }
            Button { composing = false; choosingContext = true } label: {
                HStack(spacing: 9) {
                    Image(systemName: model.scope.projectId == nil ? "building.2" : model.scope.inspectionId == nil ? "folder" : "checklist")
                    Text(model.scope.title).font(.subheadline.weight(.medium)).lineLimit(1)
                    Spacer(minLength: 4); Image(systemName: "chevron.down").font(.caption.weight(.bold))
                }.foregroundStyle(NSP.navy).padding(.horizontal, 14).frame(minHeight: 44).background(NSP.background, in: RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain).disabled(model.sending).accessibilityIdentifier("mimer.context")
        }.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 14).frame(maxWidth: 760).frame(maxWidth: .infinity).background(.white)
            .overlay(alignment: .bottom) { NSP.line.frame(height: 1) }
    }
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                HStack { Text("LITE HJÄLP. MER FLYT.").font(.system(size: 10, weight: .bold)).tracking(1.7); Spacer(); Image(systemName: "sparkles") }.foregroundStyle(Color(hex: 0xBFD5FF))
                Text("Vad vill du få\nkoll på i dag?").font(.system(size: 30, weight: .semibold)).tracking(-0.7).foregroundStyle(.white)
                Text("Fråga om dina projekt, få överblick eller hjälp att formulera det du ser på plats.").font(.subheadline).foregroundStyle(Color(hex: 0xD5DFF3)).fixedSize(horizontal: false, vertical: true)
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading).background(LinearGradient(colors: [NSP.navy, Color(hex: 0x244D7A)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 24))
            VStack(alignment: .leading, spacing: 10) {
                Text("BÖRJA HÄR").font(.system(size: 10, weight: .bold)).tracking(1.2).foregroundStyle(NSP.muted)
                prompt(model.scope.projectId == nil ? "Vad har jag för besiktningar i dag?" : "Sammanfatta projektet")
                prompt(model.scope.projectId == nil ? "Vilka projekt behöver min uppmärksamhet?" : "Vilka fel återstår att åtgärda?")
                prompt("Hjälp mig formulera en tydlig felbeskrivning")
            }
            Text("Mimer läser och ger förslag. Du lägger själv in ändringar i besiktningen. Kontrollera alltid underlaget innan du använder ett svar.").font(.caption).foregroundStyle(NSP.muted).fixedSize(horizontal: false, vertical: true)
        }.accessibilityIdentifier("mimer.welcome")
    }
    private func prompt(_ text: String) -> some View {
        Button { model.text = text; composing = false; Task { await model.send() } } label: {
            HStack { Text(text).font(.subheadline).multilineTextAlignment(.leading); Spacer(minLength: 8); Image(systemName: "arrow.up.left").font(.caption.weight(.semibold)) }.foregroundStyle(NSP.navy).padding(15).frame(maxWidth: .infinity, alignment: .leading).background(.white, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(NSP.line, lineWidth: 1))
        }.buttonStyle(.plain).disabled(!model.loaded || model.sending || model.budget?.exceeded == true || model.unavailable).accessibilityIdentifier("mimer.prompt.\(text)")
    }
    private func bubble(_ message: MimerLine) -> some View {
        let mine = message.role == "user"
        return HStack {
            if mine { Spacer(minLength: 32) }
            VStack(alignment: .leading, spacing: 12) {
                if !mine { Label(message.role == "event" ? "Händelse" : "Mimer", systemImage: "sparkles").font(.caption.weight(.semibold)).foregroundStyle(NSP.link) }
                Text(mine ? AttributedString(message.content) : (try? AttributedString(markdown: message.content, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(message.content))
                    .font(.system(size: 16)).lineSpacing(4).textSelection(.enabled).tint(NSP.link)
                if let sources = message.sources, !sources.isEmpty {
                    Text("Källor: " + sources.joined(separator: " · ")).font(.caption).foregroundStyle(NSP.muted)
                }
                if message.role == "assistant" {
                    Button { UIPasteboard.general.string = message.content } label: { Label("Kopiera svar", systemImage: "doc.on.doc").font(.caption) }.buttonStyle(.plain).foregroundStyle(NSP.link).accessibilityIdentifier("mimer.copy.\(message.id)")
                }
            }.padding(16).foregroundStyle(mine ? Color.white : NSP.ink)
                .background(mine ? NSP.navy : .white, in: RoundedRectangle(cornerRadius: 19))
                .accessibilityElement(children: .contain).accessibilityIdentifier("mimer.message.\(message.id)")
            if !mine { Spacer(minLength: 16) }
        }
    }
    private var composer: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Fråga Mimer…", text: $model.text, axis: .vertical).lineLimit(1...5).font(.system(size: 16)).focused($composing).padding(.vertical, 12).padding(.leading, 14).accessibilityIdentifier("mimer.input").disabled(model.sending)
                Button { composing = false; Task { await model.send() } } label: {
                    Image(systemName: "arrow.up").font(.system(size: 18, weight: .semibold)).frame(width: 44, height: 44).foregroundStyle(.white).background(model.canSend ? NSP.navy : NSP.muted.opacity(0.35), in: Circle())
                }.buttonStyle(.plain).disabled(!model.canSend).padding(5).accessibilityLabel("Skicka till Mimer").accessibilityIdentifier("mimer.send")
            }.background(NSP.background, in: RoundedRectangle(cornerRadius: 28)).overlay(RoundedRectangle(cornerRadius: 28).stroke(NSP.line, lineWidth: 1))
            if model.text.count > 1800 { Text("\(model.text.count)/2000 tecken").font(.caption2).foregroundStyle(model.text.count > 2000 ? .red : NSP.muted).frame(maxWidth: .infinity, alignment: .trailing) }
        }.padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: 760).frame(maxWidth: .infinity).background(.white)
    }
    private func nativeRoute(_ url: URL) -> AppWorkspaceRoute? {
        guard url.scheme == "https", url.host == session.client?.server.host, let space = session.selectedSpace?.id else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count >= 3, Int(parts[0]) == space, let id = Int(parts[2]), id > 0 else { return nil }
        if parts[1] == "projects" && parts.count == 3 { return .project(id: id, spaceID: space) }
        if parts[1] == "inspections" {
            if parts.count == 3 { return .inspection(id: id, spaceID: space) }
            if parts.count == 4 && ["errors", "findings"].contains(parts[3]) { return .inspection(id: id, spaceID: space, section: .work) }
        }
        return nil
    }
}

struct MimerAvatar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let working: Bool
    let size: CGFloat
    @State private var breathe = false
    var body: some View {
        Image(working ? "MimerWorking" : "MimerReady").resizable().scaledToFit().frame(width: size, height: size)
            .scaleEffect(working && breathe && !reduceMotion ? 0.92 : 1)
            .animation(working && !reduceMotion ? .easeInOut(duration: 1.4).repeatForever(autoreverses: true) : .default, value: breathe)
            .onAppear { breathe = true }.onChange(of: working) { _, _ in breathe.toggle() }.accessibilityHidden(true)
    }
}
