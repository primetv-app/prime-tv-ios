import SwiftUI

@main
struct PrimeTVApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup {
            Group {
                switch state.phase {
                case .login:
                    LoginView()
                case .loading(let message):
                    LoadingView(message: message)
                case .ready:
                    MainView()
                }
            }
            .environmentObject(state)
            .tint(Theme.green)
        }
    }
}
