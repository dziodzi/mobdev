import Foundation
import UserNotifications

struct NotificationRoute: Equatable {
    static let accountKey = "account"
    static let channelKey = "channel"

    let account: String
    let channel: String

    init(account: String, channel: String) {
        self.account = account
        self.channel = channel
    }

    init?(userInfo: [AnyHashable: Any]) {
        guard let account = userInfo[Self.accountKey] as? String,
              let channel = userInfo[Self.channelKey] as? String else { return nil }
        self.init(account: account, channel: channel)
    }
}

protocol NotificationScheduling {
    func requestAuthorization() async -> Bool
    func notifyNewMessages(account: String, channel: String, count: Int) async
    func removeAll(account: String) async
}

struct UserNotificationService: NotificationScheduling {
    private var center: UNUserNotificationCenter { .current() }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func notifyNewMessages(account: String, channel: String, count: Int) async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }

        let content = UNMutableNotificationContent()
        content.title = ChannelName.display(channel)
        content.body = String(localized: "notification.body \(count)")
        content.sound = .default
        content.threadIdentifier = channel
        content.userInfo = [NotificationRoute.accountKey: account, NotificationRoute.channelKey: channel]

        let request = UNNotificationRequest(identifier: identifier(account: account, channel: channel), content: content, trigger: nil)
        try? await center.add(request)
    }

    func removeAll(account: String) async {
        let delivered = await center.deliveredNotifications()
        let deliveredIDs = delivered
            .filter { NotificationRoute(userInfo: $0.request.content.userInfo)?.account == account }
            .map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: deliveredIDs)

        let pending = await center.pendingNotificationRequests()
        let pendingIDs = pending
            .filter { NotificationRoute(userInfo: $0.content.userInfo)?.account == account }
            .map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: pendingIDs)
    }

    private func identifier(account: String, channel: String) -> String {
        "\(Hashing.sha256(account)).\(Hashing.sha256(channel))"
    }
}
