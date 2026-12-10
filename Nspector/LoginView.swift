import SwiftUI

struct LoginView: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    private let server = AppConfiguration.server.absoluteString
    @State private var email = ""
    @State private var password = ""
    @State private var error: String?
    @State private var isLoading = false
    @State private var showEmail = false
    @State private var appeared = false
    @FocusState private var focus: Field?
    private enum Field { case email, password }
    private var canLogin: Bool { !isLoading && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty }
    private let secondary = Color(hex: 0xB4BEDC)

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let wide = geometry.size.width > 700 && geometry.size.width > geometry.size.height
                ZStack {
                    LoginAnimatedBackground(formProgress: showEmail ? 1 : 0, isTyping: focus != nil).ignoresSafeArea()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            Spacer(minLength: heroSpace(height: geometry.size.height, wide: wide))
                            brand.padding(.bottom, showEmail ? 16 : 20)
                            if showEmail { emailForm.transition(.opacity.combined(with: .offset(y: 16))) }
                            else { welcome.transition(.opacity.combined(with: .offset(y: 16))) }
                        }
                        .padding(.horizontal, 28).padding(.bottom, wide ? 28 : 20)
                        .frame(maxWidth: 480)
                        .frame(minHeight: geometry.size.height, alignment: wide ? .center : .bottom)
                        .frame(maxWidth: .infinity, alignment: wide ? .trailing : .center)
                        .padding(.trailing, wide ? geometry.size.width * 0.06 : 0)
                        .opacity(appeared ? 1 : 0).offset(y: appeared ? 0 : 16)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .scrollIndicators(.hidden)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .background(Color(hex: 0x060A1F))
            .preferredColorScheme(.dark)
            .task {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.85)) { appeared = true }
            }
        }
    }
    private var brand: some View {
        HStack(spacing: 11) {
            Image("LoginMark").resizable().scaledToFit().frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 11)).accessibilityHidden(true)
            Text("Nspector").font(.system(.title3, design: .default, weight: .bold)).tracking(-0.4)
        }.foregroundStyle(.white).accessibilityElement(children: .ignore).accessibilityLabel("Nspector")
    }
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Hela besiktnings-")
                Text("verksamheten.")
                Text("Ett system.").foregroundStyle(Color(hex: 0x7DB8F0))
            }.font(.system(.largeTitle, design: .default, weight: .bold)).tracking(-0.9).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text("Från första kontakt till sista kontroll.").font(.subheadline).foregroundStyle(secondary).padding(.top, 12).padding(.bottom, 26)
            Button { changeStep(email: true) } label: {
                HStack { Text("Fortsätt med e-post"); Image(systemName: "arrow.right").font(.subheadline.weight(.semibold)) }
            }.buttonStyle(LoginButtonStyle()).accessibilityIdentifier("login.email")
            webLogin.padding(.top, 12)
            Text("Dina projekt. Dina besiktningar. Alltid med dig.").font(.caption).foregroundStyle(secondary.opacity(0.7)).frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.top, 22)
        }.foregroundStyle(.white)
    }
    private var emailForm: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { changeStep(email: false) } label: { Label("Tillbaka", systemImage: "chevron.left").font(.subheadline.weight(.medium)).frame(minHeight: 44).contentShape(Rectangle()) }
                .foregroundStyle(Color(hex: 0x9CC8F5)).disabled(isLoading).accessibilityIdentifier("login.back")
            Text("Logga in med e-post").font(.system(.title2, design: .default, weight: .bold)).tracking(-0.5).padding(.top, 4)
            Text("Välkommen till Nspector.").font(.subheadline).foregroundStyle(secondary).padding(.top, 6)
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("E-postadress").font(.subheadline.weight(.semibold))
                    TextField("namn@foretag.se", text: $email)
                        .textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($focus, equals: .email).submitLabel(.next).onSubmit { focus = .password }
                        .modifier(LoginFieldStyle(focused: focus == .email)).accessibilityIdentifier("login.email.field")
                }
                VStack(alignment: .leading, spacing: 7) {
                    Text("Lösenord").font(.subheadline.weight(.semibold))
                    SecureField("Ditt lösenord", text: $password).textContentType(.password)
                        .focused($focus, equals: .password).submitLabel(.go).onSubmit { login() }
                        .modifier(LoginFieldStyle(focused: focus == .password)).accessibilityIdentifier("login.password.field")
                }
                if let message = error ?? store.restorationError {
                    Label(message, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(Color(hex: 0xFFC1B6))
                        .accessibilityIdentifier("login.error")
                }
                Button(action: login) {
                    HStack(spacing: 10) {
                        if isLoading { ProgressView().tint(Color(hex: 0x101A45)) }
                        Text(isLoading ? "Loggar in…" : "Logga in")
                        if !isLoading { Image(systemName: "arrow.right").font(.subheadline.weight(.semibold)) }
                    }
                }.buttonStyle(LoginButtonStyle()).disabled(!canLogin).accessibilityIdentifier("login.submit")
            }.padding(.top, 22)
            webLogin.padding(.top, 12)
            Text("Använd ditt befintliga Nspector-konto.").font(.caption).foregroundStyle(secondary.opacity(0.8)).frame(maxWidth: .infinity).padding(.top, 18)
        }.foregroundStyle(.white)
    }
    private var webLogin: some View {
        Link(destination: AppConfiguration.server.appendingPathComponent("login")) {
            HStack(spacing: 8) { Text("Fler inloggningssätt"); Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)) }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(.white.opacity(0.035), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.24), lineWidth: 1))
                .contentShape(Capsule())
        }.accessibilityLabel("Fler inloggningssätt på webben")
    }
    private func heroSpace(height: CGFloat, wide: Bool) -> CGFloat {
        if wide || typeSize.isAccessibilitySize { return 20 }
        if focus != nil { return 12 }
        return showEmail ? 120 : max(150, min(height * 0.34, 300))
    }
    private func changeStep(email: Bool) {
        focus = nil
        withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.88)) { showEmail = email }
    }
    private func login() {
        guard canLogin else { return }
        focus = nil; isLoading = true; error = nil; store.restorationError = nil
        Task {
            defer { isLoading = false }
            do { try await store.login(server: server, email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password); password = "" }
            catch { self.error = error.localizedDescription }
        }
    }
}

private struct LoginFieldStyle: ViewModifier {
    let focused: Bool
    func body(content: Content) -> some View {
        content.font(.body).foregroundStyle(.white).tint(Color(hex: 0x9CC8F5)).padding(.horizontal, 16).frame(minHeight: 54)
            .background(.white.opacity(focused ? 0.1 : 0.065), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(focused ? Color(hex: 0x9CC8F5) : .white.opacity(0.24), lineWidth: focused ? 1.4 : 1))
    }
}
private struct LoginButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(.body, design: .default, weight: .semibold)).foregroundStyle(Color(hex: 0x101A45))
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(.white.opacity(enabled ? 1 : 0.45), in: Capsule())
            .contentShape(Capsule())
            .shadow(color: Color(hex: 0x70ADFF).opacity(enabled ? 0.18 : 0), radius: 22, y: 5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.65), value: configuration.isPressed)
    }
}
