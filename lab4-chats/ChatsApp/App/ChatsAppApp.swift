import SwiftUI

@main
struct ChatsAppApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var session: SessionStore
    @State private var network = NetworkMonitor()

    init() {
        let dependencies = AppDependencies(
            api: HTTPChatAPI(baseURL: AppConfig.baseURL),
            credentials: KeychainCredentialsStore(service: AppConfig.keychainService),
            storage: UserDefaultsLocalChatStorage(),
            notifier: UserNotificationService(),
            cacheRoot: AppConfig.cacheRoot
        )
        _session = State(initialValue: SessionStore(dependencies: dependencies))
    }

    var body: some Scene {
        WindowGroup {
            RootView(session: session, router: appDelegate.router, network: network)
        }
    }
}
