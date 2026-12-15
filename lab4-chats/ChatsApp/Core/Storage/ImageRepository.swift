import Observation
import UIKit

@MainActor
@Observable
final class ImageRepository {
    @ObservationIgnored private let api: ChatAPI
    @ObservationIgnored private let memory = NSCache<NSString, UIImage>()
    @ObservationIgnored private let thumbnails: DiskImageCache
    @ObservationIgnored private let fullImages: DiskImageCache
    @ObservationIgnored private var inFlight: [String: Task<UIImage, Error>] = [:]

    init(api: ChatAPI, thumbnails: DiskImageCache, fullImages: DiskImageCache) {
        self.api = api
        self.thumbnails = thumbnails
        self.fullImages = fullImages
        memory.countLimit = 150
    }

    func cachedImage(link: String, size: ImageSize) -> UIImage? {
        memory.object(forKey: key(link, size) as NSString)
    }

    func image(link: String, size: ImageSize) async throws -> UIImage {
        let key = key(link, size)
        if let cached = memory.object(forKey: key as NSString) {
            return cached
        }
        if let running = inFlight[key] {
            return try await running.value
        }

        let api = self.api
        let disk = size == .thumbnail ? thumbnails : fullImages
        let task = Task.detached(priority: .userInitiated) { () throws -> UIImage in
            if let data = disk.data(for: link), let image = UIImage(data: data) {
                return image
            }
            let data = try await api.imageData(link: link, size: size)
            guard let image = UIImage(data: data) else { throw APIError.invalidResponse }
            disk.store(data, for: link)
            return image
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }

        let image = try await task.value
        memory.setObject(image, forKey: key as NSString)
        return image
    }

    private func key(_ link: String, _ size: ImageSize) -> String {
        "\(size == .thumbnail ? "thumb" : "full")|\(link)"
    }
}
