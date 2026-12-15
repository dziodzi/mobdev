import Foundation

enum AppConfig {
    static let baseURL: URL = {
        guard let url = URL(string: "http://faerytea.name:8008/") else {
            preconditionFailure("Invalid server URL")
        }
        return url
    }()

    static let pageSize = 20
    static let keychainService = "com.antondementiev.chatsapp.session"

    static let pollInterval: UInt64 = 30_000_000_000
    static let maxPolledChannels = 15

    static let maxCachedMessagesPerChannel = 300
    static let maxCachedChannels = 30
    static let thumbnailCacheLimit = 30 * 1024 * 1024
    static let fullImageCacheLimit = 100 * 1024 * 1024

    static var cacheRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Accounts", isDirectory: true)
    }
}
