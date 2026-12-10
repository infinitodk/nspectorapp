import SwiftUI

enum NSP {
    static let navy = Color(hex: 0x101A45)
    static let ink = Color(hex: 0x0F1736)
    static let muted = Color(hex: 0x4C5672)
    static let background = Color(hex: 0xF4F6FB)
    static let line = Color(hex: 0xE1E5EF)
    static let link = Color(hex: 0x2B5FA3)
    static let green = Color(hex: 0x166534)
    static let amber = Color(hex: 0xA84A06)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content.frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(NSP.line, lineWidth: 1))
    }
}

private struct WorkspaceSectionKey: EnvironmentKey {
    static let defaultValue: WorkspaceSection? = nil
}
extension EnvironmentValues {
    var workspaceSection: WorkspaceSection? {
        get { self[WorkspaceSectionKey.self] }
        set { self[WorkspaceSectionKey.self] = newValue }
    }
}
extension View {
    @ViewBuilder func workspaceNavigation(_ navigation: WorkspaceNavigator?) -> some View {
        if let navigation { environment(navigation) }
        else { self }
    }
    func workspaceSection(_ section: WorkspaceSection) -> some View { environment(\.workspaceSection, section) }
}

struct Page<Content: View>: View {
    @Environment(WorkspaceNavigator.self) private var navigation: WorkspaceNavigator?
    @Environment(\.workspaceSection) private var section
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }.background(NSP.background).scrollDismissesKeyboard(.interactively)
            .accessibilityIdentifier("page.content")
            .safeAreaInset(edge: .top, spacing: 0) {
                if let navigation {
                    WorkspaceHeader(navigator: navigation, section: section) {
                        if section == navigation.section && navigation.section != .overview { navigation.select(.overview) }
                        else { dismiss() }
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .preference(key: WorkspaceUnsavedChangesKey.self, value: navigation?.hasUnsavedChanges == true)
    }
}

struct WorkspaceUnsavedChangesKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

struct ScreenHeader: View {
    let title: String
    var subtitle: String? = nil
    @State private var showAccount = false
    @Environment(SessionStore.self) private var store
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(NSP.muted) }
                Text(title).font(.system(size: 28, weight: .bold)).tracking(-0.5).foregroundStyle(NSP.navy)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 4)
            Button { showAccount = true } label: {
                Text(store.account?.initials ?? "").font(.system(size: 14, weight: .bold))
                    .foregroundStyle(NSP.navy).frame(width: 44, height: 44)
                    .background(Color(hex: 0xE3EAFB), in: RoundedRectangle(cornerRadius: 14))
            }.accessibilityLabel("Konto och organisation").accessibilityIdentifier("account.open")
        }.frame(minHeight: 44)
            .sheet(isPresented: $showAccount) { AccountView() }
    }
}

struct SearchBox: View {
    @Binding var text: String
    var prompt = "Sök adress, kund eller referens"
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(NSP.muted)
            TextField(prompt, text: $text).font(.system(size: 16)).autocorrectionDisabled()
                .accessibilityLabel("Sök").accessibilityIdentifier("search.input")
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(NSP.muted) }
                    .accessibilityLabel("Rensa sökning")
            }
        }.padding(.horizontal, 14).frame(minHeight: 48)
            .background(.white, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(NSP.line, lineWidth: 1))
    }
}

struct FilterChips: View {
    let options: [(String, String)]
    @Binding var selection: String
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.0) { option in
                    Button { selection = option.0 } label: {
                        Text(option.1).font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .foregroundStyle(selection == option.0 ? .white : NSP.ink)
                            .background(selection == option.0 ? NSP.navy : .white, in: Capsule())
                            .overlay(Capsule().stroke(selection == option.0 ? NSP.navy : NSP.line, lineWidth: 1))
                    }.buttonStyle(.plain).accessibilityIdentifier("filter.\(option.0)").accessibilityAddTraits(selection == option.0 ? .isSelected : [])
                }
            }
        }.accessibilityIdentifier("filter.options")
    }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 16, weight: .semibold))
            .frame(maxWidth: .infinity).frame(minHeight: 54)
            .foregroundStyle(.white)
            .background(NSP.navy.opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct StatusPill: View {
    let label: String
    var kind: String = "neutral"
    var colors: (Color, Color) {
        switch kind {
        case "completed", "archived", "green": (Color(hex: 0xE3F3E8), NSP.green)
        case "draft", "new", "amber": (Color(hex: 0xFCEFD9), Color(hex: 0x8A4B08))
        case "scheduled", "confirmed", "active", "blue": (Color(hex: 0xE3EAFB), Color(hex: 0x1E3A8A))
        default: (Color(hex: 0xE9ECF3), Color(hex: 0x333C57))
        }
    }
    var body: some View {
        Text(label).font(.system(size: 12, weight: .semibold))
            .foregroundStyle(colors.1).padding(.horizontal, 10).padding(.vertical, 4)
            .background(colors.0, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct LoadErrorView: View {
    let message: String
    let retry: () -> Void
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Label(message, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(NSP.muted)
                Button("Försök igen", action: retry).font(.subheadline.weight(.semibold))
            }.padding(16)
        }
    }
}

struct EmptyCard: View {
    let title: String
    let message: String
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(message).font(.system(size: 14)).foregroundStyle(NSP.muted)
            }.padding(16)
        }
    }
}

struct AppTabBarHiddenKey: PreferenceKey {
    static var defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}
