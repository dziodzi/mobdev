import CryptoKit
import Foundation

struct ChannelSnapshot: Codable, Equatable {
    var messages: [Message]
    var hasMoreOlder: Bool
}

struct ChannelMeta: Codable, Equatable {
    var lastReadId: Int?
    var lastSeenId: Int?
    var isMuted = false
    var lastOpenedAt: Date?
}

struct AccountMeta: Codable, Equatable {
    var notificationsEnabled = false
    var channels: [String: ChannelMeta] = [:]
}

enum Hashing {
    static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

final class AccountCache {
    let directory: URL
    private let messagesDirectory: URL
    private let maxMessagesPerChannel: Int
    private let maxChannels: Int
    private let queue = DispatchQueue(label: "com.antondementiev.chatsapp.account-cache", qos: .utility)
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(root: URL,
         account: String,
         maxMessagesPerChannel: Int = AppConfig.maxCachedMessagesPerChannel,
         maxChannels: Int = AppConfig.maxCachedChannels) {
        directory = root.appendingPathComponent(Hashing.sha256(account), isDirectory: true)
        messagesDirectory = directory.appendingPathComponent("messages", isDirectory: true)
        self.maxMessagesPerChannel = maxMessagesPerChannel
        self.maxChannels = maxChannels
    }

    var thumbnailsDirectory: URL { directory.appendingPathComponent("thumbnails", isDirectory: true) }
    var fullImagesDirectory: URL { directory.appendingPathComponent("images", isDirectory: true) }

    private var channelsURL: URL { directory.appendingPathComponent("channels.json") }
    private var metaURL: URL { directory.appendingPathComponent("meta.json") }

    func loadChannels() -> [String]? {
        read([String].self, from: channelsURL)
    }

    func saveChannels(_ channels: [String]) {
        write(channels, to: channelsURL)
    }

    func loadSnapshot(for channel: String) -> ChannelSnapshot? {
        let url = snapshotURL(for: channel)
        let snapshot = read(ChannelSnapshot.self, from: url)
        if snapshot != nil {
            queue.async {
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
            }
        }
        return snapshot
    }

    func saveSnapshot(_ snapshot: ChannelSnapshot, for channel: String) {
        var trimmed = snapshot
        if trimmed.messages.count > maxMessagesPerChannel {
            trimmed.messages = Array(trimmed.messages.suffix(maxMessagesPerChannel))
            trimmed.hasMoreOlder = true
        }
        let directory = messagesDirectory
        let limit = maxChannels
        write(trimmed, to: snapshotURL(for: channel)) {
            Self.removeLeastRecentlyUsed(in: directory, keeping: limit)
        }
    }

    func loadMeta() -> AccountMeta {
        read(AccountMeta.self, from: metaURL) ?? AccountMeta()
    }

    func saveMeta(_ meta: AccountMeta) {
        write(meta, to: metaURL)
    }

    func deleteAll() {
        let directory = directory
        queue.async {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    func waitForPendingWrites() {
        queue.sync {}
    }

    private func snapshotURL(for channel: String) -> URL {
        messagesDirectory.appendingPathComponent(Hashing.sha256(channel) + ".json")
    }

    private func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        let decoder = decoder
        return queue.sync {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? decoder.decode(T.self, from: data)
        }
    }

    private func write<T: Encodable>(_ value: T, to url: URL, then completion: (() -> Void)? = nil) {
        guard let data = try? encoder.encode(value) else { return }
        queue.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
            completion?()
        }
    }

    private static func removeLeastRecentlyUsed(in directory: URL, keeping limit: Int) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        guard files.count > limit else { return }
        let newestFirst = files.sorted { modificationDate($0) > modificationDate($1) }
        for file in newestFirst.dropFirst(limit) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    static func modificationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}
