import SwiftUI

enum WorkspaceSection: String, CaseIterable, Hashable, Identifiable {
    case overview, work, places, checklists, facts, review, documents, parties, messages, inspections, project

    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: "Översikt"
        case .work: "Besikta"
        case .places: "Fastighet & platser"
        case .checklists: "Checklista"
        case .facts: "Besiktningsuppgifter"
        case .review: "Granska & färdigställ"
        case .documents: "Dokument & utlåtanden"
        case .parties: "Kontakter & team"
        case .messages: "Meddelanden"
        case .inspections: "Besiktningar"
        case .project: "Till projektet"
        }
    }
    var icon: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .work: "list.bullet.clipboard"
        case .places: "building.2"
        case .checklists: "checklist"
        case .facts: "doc.text.magnifyingglass"
        case .review: "checkmark.seal"
        case .documents: "doc.on.doc"
        case .parties: "person.2"
        case .messages: "bubble.left.and.bubble.right"
        case .inspections: "checkmark.rectangle.stack"
        case .project: "folder"
        }
    }
    var subtitle: String {
        switch self {
        case .overview: "Status och samlad information"
        case .work: "Rum, fel, noteringar och bilder"
        case .places: "Byggnader, våningar och rum"
        case .checklists: "Kontrollpunkter och avvikelser"
        case .facts: "Datum och besiktningsunderlag"
        case .review: "Granska underlaget och skapa utlåtande"
        case .documents: "Ritningar, filer och utlåtanden"
        case .parties: "Uppdragsgivare och projektteam"
        case .messages: "Projektets konversation"
        case .inspections: "Alla besiktningar i projektet"
        case .project: "Öppna projektets översikt"
        }
    }
}

struct WorkspaceContext: Equatable {
    enum Kind { case inspection, project }
    var kind: Kind
    var reference: String
    var address: String
    var projectReference: String? = nil
    var canOpenProject = false
    var canMessage = false

    var label: String { kind == .inspection ? "Besiktning" : "Projekt" }
    var sections: [WorkspaceSection] {
        switch kind {
        case .inspection:
            [.overview, .work, .places, .checklists, .facts, .review, .documents, .parties]
                + (canMessage ? [.messages] : []) + (canOpenProject ? [.project] : [])
        case .project:
            [.overview, .inspections, .parties, .documents] + (canMessage ? [.messages] : [])
        }
    }
}

@MainActor @Observable
final class WorkspaceNavigator {
    var context: WorkspaceContext
    var section: WorkspaceSection = .overview
    var hasUnsavedChanges = false
    var onSelect: ((WorkspaceSection) -> Void)?

    init(context: WorkspaceContext) { self.context = context }

    var visibleSection: WorkspaceSection { section }

    @discardableResult
    func select(_ destination: WorkspaceSection) -> Bool {
        guard context.sections.contains(destination) else { return false }
        section = destination
        onSelect?(destination)
        return true
    }

}

struct WorkspaceHeader: View {
    let navigator: WorkspaceNavigator
    var section: WorkspaceSection? = nil
    var title: String? = nil
    let back: () -> Void
    var onProject: (() -> Void)? = nil
    @State private var menuPresented = false
    @State private var queuedDestination: WorkspaceSection?
    @State private var pendingAction: NavigationAction?
    private var currentSection: WorkspaceSection { section ?? navigator.visibleSection }

    private enum NavigationAction: Equatable {
        case back
        case section(WorkspaceSection)
    }

    var body: some View {
        HStack(spacing: 10) {
            Button { request(.back) } label: {
                Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(NSP.link)
                .accessibilityLabel("Tillbaka").accessibilityIdentifier("navigation.back")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(navigator.context.reference).fontWeight(.bold)
                    Text("·")
                    Text(title ?? currentSection.title)
                        .accessibilityIdentifier("workspace.section.\(currentSection.rawValue)")
                }.font(.caption).foregroundStyle(NSP.muted).lineLimit(1)
                Text(navigator.context.address.isEmpty ? navigator.context.label : navigator.context.address)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(NSP.navy).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button { menuPresented = true } label: {
                Image(systemName: "line.3.horizontal").font(.system(size: 19, weight: .medium))
                    .foregroundStyle(NSP.navy).frame(width: 44, height: 44)
                    .background(NSP.background, in: RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain).accessibilityLabel(navigator.context.kind == .inspection ? "Öppna besiktningsmeny" : "Öppna projektmeny")
                .accessibilityIdentifier("workspace.menu")
        }
        .padding(.leading, 8).padding(.trailing, 16).padding(.vertical, 8)
        .frame(maxWidth: 800).frame(maxWidth: .infinity)
        .background(.white)
        .overlay(alignment: .bottom) { NSP.line.frame(height: 1) }
        .sheet(isPresented: $menuPresented, onDismiss: {
            if let destination = queuedDestination { queuedDestination = nil; request(.section(destination)) }
        }) {
            WorkspaceMenu(navigator: navigator, currentSection: currentSection) { destination in
                queuedDestination = destination
                menuPresented = false
            }
        }
        .confirmationDialog("Lämna utan att spara?", isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }), titleVisibility: .visible) {
            Button("Lämna utan att spara", role: .destructive) {
                guard let action = pendingAction else { return }
                pendingAction = nil
                navigator.hasUnsavedChanges = false
                perform(action)
            }
            Button("Fortsätt redigera", role: .cancel) { pendingAction = nil }
        } message: { Text("Dina osparade ändringar på den här sidan går förlorade.") }
    }

    private func request(_ action: NavigationAction) {
        if case .section(let destination) = action, destination == currentSection { return }
        if navigator.hasUnsavedChanges { pendingAction = action }
        else { perform(action) }
    }

    private func perform(_ action: NavigationAction) {
        switch action {
        case .back: back()
        case .section(let destination):
            if destination == .project, let onProject { onProject() }
            else { navigator.select(destination) }
        }
    }
}

private struct WorkspaceMenu: View {
    @Environment(\.dismiss) private var dismiss
    let navigator: WorkspaceNavigator
    let currentSection: WorkspaceSection
    let select: (WorkspaceSection) -> Void

    private var groups: [(String, [WorkspaceSection])] {
        let available = navigator.context.sections
        let groups: [(String, [WorkspaceSection])] = navigator.context.kind == .inspection
            ? [("BESIKTNING", [.overview, .work, .places, .checklists]), ("UNDERLAG & AVSLUT", [.facts, .review, .documents]), ("SAMARBETE", [.parties, .messages, .project])]
            : [("PROJEKT", [.overview, .inspections]), ("UNDERLAG & SAMARBETE", [.documents, .parties, .messages])]
        return groups.map { ($0.0, $0.1.filter { available.contains($0) }) }.filter { !$0.1.isEmpty }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: navigator.context.kind == .inspection ? "checkmark.rectangle.stack" : "folder")
                            .font(.system(size: 22)).foregroundStyle(.white)
                            .frame(width: 48, height: 48).background(NSP.navy, in: RoundedRectangle(cornerRadius: 14))
                        VStack(alignment: .leading, spacing: 5) {
                            Text("\(navigator.context.label) \(navigator.context.reference)").font(.caption.weight(.semibold)).foregroundStyle(NSP.muted)
                            Text(navigator.context.address.isEmpty ? "Adress saknas" : navigator.context.address).font(.title3.bold()).foregroundStyle(NSP.navy).fixedSize(horizontal: false, vertical: true)
                            if let reference = navigator.context.projectReference { Text("Projekt \(reference)").font(.caption).foregroundStyle(NSP.muted) }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
                        .background(.white, in: RoundedRectangle(cornerRadius: 18))
                    ForEach(groups, id: \.0) { group in
                        VStack(alignment: .leading, spacing: 9) {
                            Text(group.0).font(.system(size: 11, weight: .bold)).tracking(1).foregroundStyle(NSP.muted).padding(.horizontal, 4)
                            VStack(spacing: 2) {
                                ForEach(group.1) { destination in
                                    menuRow(destination)
                                }
                            }.padding(6).background(.white, in: RoundedRectangle(cornerRadius: 18))
                        }
                    }
                }.padding(20).frame(maxWidth: 640).frame(maxWidth: .infinity)
            }.background(NSP.background).accessibilityIdentifier("workspace.menu.content")
                .navigationTitle(navigator.context.kind == .inspection ? "Besiktningsmeny" : "Projektmeny")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Stäng") { dismiss() }.accessibilityIdentifier("workspace.menu.close") } }
        }
        .presentationDragIndicator(.visible)
        .presentationDetents([.large])
    }

    private func menuRow(_ destination: WorkspaceSection) -> some View {
        let selected = currentSection == destination
        return Button { select(destination) } label: {
            HStack(spacing: 13) {
                Image(systemName: destination.icon).font(.system(size: 20, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .white : NSP.link)
                    .frame(width: 40, height: 40)
                    .background(selected ? NSP.navy : NSP.background, in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 3) {
                    Text(destination.title).font(.subheadline.weight(.semibold)).foregroundStyle(NSP.navy)
                    Text(destination.subtitle).font(.caption).foregroundStyle(NSP.muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : destination == .project ? "arrow.up.right" : "chevron.right")
                    .font(.system(size: selected ? 19 : 12, weight: .semibold)).foregroundStyle(selected ? NSP.link : NSP.muted)
            }.padding(.horizontal, 10).padding(.vertical, 9)
                .background(selected ? Color(hex: 0xEDF2FB) : .clear, in: RoundedRectangle(cornerRadius: 13))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityIdentifier("workspace.menu.\(destination.rawValue)")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
