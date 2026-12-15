import SwiftUI

struct RootView: View {
    let session: SessionStore
    let router: NotificationRouter
    let network: NetworkMonitor

    var body: some View {
        content
            .onChange(of: router.pending, initial: true) { _, route in
                guard let route else { return }
                router.clear()
                session.handle(route)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch session.phase {
        case .loggedOut:
            LoginView(session: session)
        case .loggedIn(let chat):
            MainView(chat: chat, network: network, onLogout: { session.logout() })
                .id(chat.id)
        }
    }
}
