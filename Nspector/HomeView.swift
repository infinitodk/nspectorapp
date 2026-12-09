import SwiftUI

enum AppTab: String, CaseIterable {
    case overview, inspections, projects, messages
    var title: String {
        switch self { case .overview: "Översikt"; case .inspections: "Besiktningar"; case .projects: "Projekt"; case .messages: "Meddelanden" }
    }
    var icon: String {
        switch self { case .overview: "square.grid.2x2"; case .inspections: "checklist"; case .projects: "folder"; case .messages: "bubble.left" }
    }
}

struct HomeView: View {
    @State private var tab: AppTab = .overview
    @State private var inspectionFilter = "all"
    @State private var projectFilter = "all"
    @State private var hideTabBar = false
    @Environment(SessionStore.self) private var store
    var body: some View {
        Group {
            switch tab {
            case .overview:
                DashboardView { filter in inspectionFilter = filter; tab = .inspections }
                    openProjects: { projectFilter = "new"; tab = .projects }
            case .inspections: InspectionsView(initialFilter: inspectionFilter)
            case .projects: ProjectsView(initialFilter: projectFilter)
            case .messages: MessagesView()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !hideTabBar {
                HStack(spacing: 0) {
                    ForEach(AppTab.allCases, id: \.self) { item in
                        Button {
                            if item == .inspections { inspectionFilter = "all" }
                            if item == .projects { projectFilter = "all" }
                            tab = item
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
                    .background(.white).overlay(alignment: .top) { NSP.line.frame(height: 1) }
            }
        }
        .onPreferenceChange(AppTabBarHiddenKey.self) { hideTabBar = $0 }
        .id(store.selectedSpace?.id)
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
