import SwiftUI

struct LoginView: View {
    @Environment(SessionStore.self) private var store
    private let server = AppConfiguration.server.absoluteString
    @State private var email = ""
    @State private var password = ""
    @State private var error: String?
    @State private var isLoading = false
    @FocusState private var focus: Field?
    private enum Field { case email, password }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Image("Wordmark").resizable().scaledToFit().frame(width: 164, height: 41)
                        .accessibilityLabel("Nspector").padding(.bottom, 40)
                    Text("Logga in").font(.system(size: 34, weight: .bold)).tracking(-0.7).foregroundStyle(NSP.navy)
                    Text("Välkommen till Nspector.").font(.system(size: 16)).foregroundStyle(NSP.muted).padding(.top, 6)
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("E-postadress").font(.system(size: 14, weight: .semibold))
                            TextField("namn@foretag.se", text: $email)
                                .textContentType(.username).keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .focused($focus, equals: .email).submitLabel(.next).onSubmit { focus = .password }
                                .modifier(LoginFieldStyle())
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Lösenord").font(.system(size: 14, weight: .semibold))
                            SecureField("Ditt lösenord", text: $password).textContentType(.password)
                                .focused($focus, equals: .password).submitLabel(.go).onSubmit { login() }
                                .modifier(LoginFieldStyle())
                        }
                        if let message = error ?? store.restorationError {
                            Label(message, systemImage: "exclamationmark.circle").font(.subheadline)
                                .foregroundStyle(.red).accessibilityIdentifier("login.error")
                        }
                        Button(action: login) {
                            HStack(spacing: 10) {
                                if isLoading { ProgressView().tint(.white) }
                                Text(isLoading ? "Loggar in…" : "Logga in")
                            }
                        }.buttonStyle(PrimaryButton()).disabled(isLoading || email.isEmpty || password.isEmpty)
                            .accessibilityIdentifier("login.submit")
                    }.padding(.top, 28)
                    HStack(spacing: 12) {
                        Rectangle().fill(NSP.line).frame(height: 1)
                        Text("eller").font(.system(size: 13)).foregroundStyle(NSP.muted)
                        Rectangle().fill(NSP.line).frame(height: 1)
                    }.padding(.vertical, 22)
                    if let url = try? APIClient.serverURL(server) {
                        Link(destination: url.appendingPathComponent("login")) {
                            Label("Fler inloggningssätt på webben", systemImage: "safari")
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(NSP.ink)
                                .frame(maxWidth: .infinity).frame(minHeight: 52)
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0xC5CBDB), lineWidth: 1))
                        }
                    }
                    Text("Logga in med ditt befintliga konto. BankID och andra inloggningssätt används tills vidare på webben.")
                        .font(.system(size: 13)).foregroundStyle(NSP.muted).lineSpacing(3).padding(.top, 24)
                }.padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 32)
                    .frame(maxWidth: 460).frame(maxWidth: .infinity)
            }.background(.white).toolbar(.hidden, for: .navigationBar)
        }
    }

    private func login() {
        guard !isLoading, !email.isEmpty, !password.isEmpty else { return }
        focus = nil; isLoading = true; error = nil; store.restorationError = nil
        Task {
            defer { isLoading = false }
            do { try await store.login(server: server, email: email, password: password); password = "" }
            catch { self.error = error.localizedDescription }
        }
    }
}

private struct LoginFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.system(size: 16)).padding(.horizontal, 14).frame(minHeight: 52)
            .background(.white, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: 0xC5CBDB), lineWidth: 1))
    }
}
