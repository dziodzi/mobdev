import Foundation

final class DiskImageCache {
    private let directory: URL
    private let limitBytes: Int
    private let lock = NSLock()

    init(directory: URL, limitBytes: Int) {
        self.directory = directory
        self.limitBytes = limitBytes
    }

    func data(for key: String) -> Data? {
        let url = fileURL(for: key)
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: url) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return data
    }

    func store(_ data: Data, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: fileURL(for: key), options: .atomic)
        removeLeastRecentlyUsed()
    }

    func totalSize() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return files().reduce(0) { $0 + $1.size }
    }

    private func removeLeastRecentlyUsed() {
        var entries = files()
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > limitBytes else { return }
        entries.sort { $0.date < $1.date }
        for entry in entries where total > limitBytes {
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    private func files() -> [(url: URL, size: Int, date: Date)] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)) ?? []
        return urls.map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return (url, values?.fileSize ?? 0, values?.contentModificationDate ?? .distantPast)
        }
    }

    private func fileURL(for key: String) -> URL {
        directory.appendingPathComponent(Hashing.sha256(key))
    }
}
