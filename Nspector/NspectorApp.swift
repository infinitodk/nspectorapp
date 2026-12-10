import SwiftUI

@main
struct NspectorApp: App {
    @State private var store: SessionStore

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["NSPECTOR_UI_TESTING"] == "1" {
            let fieldwork = ProcessInfo.processInfo.environment["NSPECTOR_TEST_FIELD_ROOT"].map { name in FieldworkStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("ui-fieldwork-" + name), monitoring: false) }
            _store = State(initialValue: SessionStore(networkSession: TestNetwork.session, persistsSession: false, fieldwork: fieldwork))
            return
        }
        #endif
        _store = State(initialValue: SessionStore())
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if store.isRestoring {
                    VStack(spacing: 20) {
                        Image("Wordmark").resizable().scaledToFit().frame(width: 164, height: 41)
                        ProgressView("Öppnar Nspector…")
                    }.task { await store.restore() }
                } else if store.account == nil {
                    LoginView()
                } else {
                    HomeView()
                }
            }
            .environment(store)
            .tint(NSP.link)
            .foregroundStyle(NSP.ink)
            .preferredColorScheme(store.account == nil && !store.isRestoring ? .dark : .light)
        }
    }
}
