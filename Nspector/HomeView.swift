import SwiftUI

enum AppTab: String, CaseIterable {
    case overview, inspections, mimer, projects, messages
    var title: String {
        switch self { case .overview: "Översikt"; case .inspections: "Besiktningar"; case .projects: "Projekt"; case .messages: "Meddelanden"; case .mimer: "Mimer" }
    }
    var icon: String {
        switch self { case .overview: "square.grid.2x2"; case .inspections: "checklist"; case .projects: "folder"; case .messages: "bubble.left"; case .mimer: "sparkles" }
    }
}

enum AppWorkspaceRoute: Hashable {
    case inspection(id: Int, spaceID: Int, section: WorkspaceSection = .overview)
    case project(id: Int, spaceID: Int, section: WorkspaceSection = .overview)
}

struct AppWorkspaceEntry: Hashable {
    let id = UUID()
    let route: AppWorkspaceRoute
}

@MainActor @Observable
final class AppNavigationStore {
    var path = NavigationPath()
    @discardableResult
    func open(_ route: AppWorkspaceRoute) -> AppWorkspaceEntry {
        let entry = AppWorkspaceEntry(route: route)
        path = NavigationPath([entry])
        return entry
    }
    func reset() { path = NavigationPath() }
}

struct HomeView: View {
    @State private var tab: AppTab = .overview
    @State private var inspectionFilter = "all"
    @State private var projectFilter = "all"
    @State private var hideTabBar = false
    @State private var navigation = AppNavigationStore()
    @State private var mimer = MimerStore()
    @State private var hasUnsavedChanges = false
    @State private var pendingTab: AppTab?
    @Environment(SessionStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        @Bindable var navigation = navigation
        VStack(spacing: 0) {
            FieldConnectionBanner()
            NavigationStack(path: $navigation.path) {
                Group {
                    switch tab {
                    case .overview:
                        DashboardView { filter in inspectionFilter = filter; changeTab(.inspections) }
                            openProjects: { projectFilter = "new"; changeTab(.projects) }
                    case .inspections: InspectionsView(initialFilter: inspectionFilter)
                    case .projects: ProjectsView(initialFilter: projectFilter)
                    case .messages: MessagesView()
                    case .mimer: MimerView(model: mimer)
                    }
                }
                .navigationDestination(for: AppWorkspaceRoute.self) { workspaceDestination($0) }
                .navigationDestination(for: AppWorkspaceEntry.self) { workspaceDestination($0.route) }
                .navigationDestination(for: ConversationRoute.self) { ConversationView(route: $0) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if !hideTabBar { appTabBar }
        }
        .id(store.selectedSpace?.id)
        .environment(navigation)
        .task(id: store.selectedSpace?.id) {
            store.fieldwork.activeSpaceID = store.selectedSpace?.id; store.fieldwork.isActive = scenePhase == .active
            while !Task.isCancelled {
                await store.fieldwork.sync()
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
            }
        }
        .onChange(of: scenePhase) { _, phase in store.fieldwork.isActive = phase == .active; if phase == .active { store.fieldwork.scheduleSync() } }
        .onPreferenceChange(AppTabBarHiddenKey.self) { hideTabBar = $0 }
        .onPreferenceChange(WorkspaceUnsavedChangesKey.self) { hasUnsavedChanges = $0 }
        .onChange(of: store.selectedSpace?.id) { _, _ in
            navigation.reset(); hideTabBar = false; hasUnsavedChanges = false
            if let api = store.client, let user = store.account, let space = store.selectedSpace { mimer.configure(api: api, userID: user.id, spaceID: space.id) }
            inspectionFilter = "all"; projectFilter = "all"
        }
        .confirmationDialog("Lämna utan att spara?", isPresented: Binding(get: { pendingTab != nil }, set: { if !$0 { pendingTab = nil } }), titleVisibility: .visible) {
            Button("Lämna utan att spara", role: .destructive) { if let destination = pendingTab { pendingTab = nil; changeTab(destination) } }
            Button("Fortsätt redigera", role: .cancel) { pendingTab = nil }
        } message: { Text("Dina osparade ändringar på den här sidan går förlorade.") }
    }
    @ViewBuilder private func workspaceDestination(_ route: AppWorkspaceRoute) -> some View {
        switch route {
        case .inspection(let id, let spaceID, let section): InspectionDetailView(id: id, spaceID: spaceID, initialSection: section)
        case .project(let id, let spaceID, let section): ProjectDetailView(id: id, spaceID: spaceID, initialSection: section)
        }
    }
    private func changeTab(_ destination: AppTab) {
        navigation.reset()
        hideTabBar = false
        tab = destination
    }
    private var appTabBar: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { item in
                Button {
                    if item == .inspections { inspectionFilter = "all" }
                    if item == .projects { projectFilter = "all" }
                    if hasUnsavedChanges { pendingTab = item }
                    else { changeTab(item) }
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: item.icon).font(.system(size: 22, weight: tab == item ? .semibold : .regular))
                        Text(item.title).font(.system(size: 11, weight: tab == item ? .bold : .medium))
                    }.foregroundStyle(tab == item ? NSP.navy : NSP.muted)
                        .frame(maxWidth: .infinity).frame(minHeight: 58)
                }.buttonStyle(.plain).accessibilityIdentifier("tab.\(item.rawValue)")
                    .accessibilityAddTraits(tab == item ? .isSelected : [])
            }
        }.padding(.horizontal, 8).padding(.top, 5)
            .background(Color.white.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { NSP.line.frame(height: 1) }
    }
}

struct AccountView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var isLoggingOut = false
    @State private var error: String?
    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Text(store.account?.initials ?? "").font(.title3.bold()).foregroundStyle(NSP.navy)
                            .frame(width: 48, height: 48).background(Color(hex: 0xE3EAFB), in: Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text(store.account?.name ?? "").font(.headline)
                            Text(store.account?.email ?? "").font(.subheadline).foregroundStyle(NSP.muted)
                        }
                    }.padding(.vertical, 8)
                }
                if !store.spaces.isEmpty {
                    Section("Organisation") {
                        Picker("Aktiv organisation", selection: $store.selectedSpace) {
                            ForEach(store.spaces) { Text($0.name).tag(Optional($0)) }
                        }
                    }
                }
                Section {
                    Button(isLoggingOut ? "Loggar ut…" : "Logga ut", role: .destructive) {
                        isLoggingOut = true
                        Task {
                            defer { isLoggingOut = false }
                            do { try await store.logout(); dismiss() }
                            catch { self.error = error.localizedDescription }
                        }
                    }.disabled(isLoggingOut)
                    if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                }
                Section { Text("Nspector · Version 0.1").font(.footnote).foregroundStyle(NSP.muted) }
            }.scrollContentBackground(.hidden).background(NSP.background)
                .navigationTitle("Konto").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Klar") { dismiss() } } }
        }
    }
}
