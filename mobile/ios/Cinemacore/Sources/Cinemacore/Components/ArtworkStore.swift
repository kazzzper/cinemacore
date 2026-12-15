import Foundation
import ImageIO
import UIKit
import CinemacoreCore

/// Artwork in front of the CDN.
///
/// Two layers, because they fail differently: decoded images in `NSCache` make
/// a rail that scrolls back instant, and the original bytes on disk make a cold
/// launch instant. Disk entries are served for `ArtworkCachePolicy.ttl` and then
/// re-fetched, so re-cut art appears without a cache purge.
///
/// Main-actor on purpose: `UIImage` is not `Sendable`, and a poster costs a few
/// hundred kilobytes, so decoding where the view can use it is cheaper than
/// moving it between actors.
@MainActor
final class ArtworkStore {
    static let shared = ArtworkStore()

    private let directory: URL
    private let session: URLSession
    private let memory = NSCache<NSURL, UIImage>()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]
    private var writesSinceTrim = 0

    private init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        directory = base.appendingPathComponent("Artwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: ArtworkCachePolicy.maxBytes,
            directory: base.appendingPathComponent("ArtworkHTTP", isDirectory: true)
        )
        session = URLSession(configuration: configuration)
        memory.totalCostLimit = 64 * 1024 * 1024
    }

    /// What is already decoded. Cheap enough for a view body.
    func cached(_ url: URL) -> UIImage? {
        memory.object(forKey: url as NSURL)
    }

    /// Disk entry is used only while it is fresh; after that the URL is asked
    /// again and the entry replaced.
    func load(_ url: URL) async -> UIImage? {
        if let hit = memory.object(forKey: url as NSURL) { return hit }
        if let running = inFlight[url] { return await running.value }

        let task = Task.detached(priority: .userInitiated) { [directory, session] () -> (UIImage?, Bool) in
            let bytesURL = directory.appendingPathComponent(ArtworkCachePolicy.key(for: url))
            if let stamp = try? bytesURL.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate,
                ArtworkCachePolicy.isFresh(fetchedAt: stamp),
                let data = try? Data(contentsOf: bytesURL),
                let image = Self.downsample(data: data, maxPixelSize: 600) {
                return (image, false)
            }

            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse).map({ $0.statusCode < 400 }) ?? true,
                  data.count <= ArtworkCachePolicy.maxEntryBytes,
                  let image = Self.downsample(data: data, maxPixelSize: 600)
            else { return (nil, false) }

            try? data.write(to: bytesURL, options: .atomic)
            return (image, true)
        }

        let wrapped = Task<UIImage?, Never> { await task.value.0 }
        inFlight[url] = wrapped
        let (image, didWrite) = await task.value
        inFlight[url] = nil

        if let image {
            memory.setObject(image, forKey: url as NSURL, cost: image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0)
        }
        if didWrite {
            writesSinceTrim += 1
            if writesSinceTrim >= 20 {
                writesSinceTrim = 0
                let dir = directory
                Task.detached(priority: .utility) {
                    Self.trimIfNeeded(in: dir)
                }
            }
        }
        return image
    }

    /// Downsamples encoded image bytes off the main thread so a 2000x3000 poster
    /// never allocates a 24 MB bitmap for a 132pt cell.
    nonisolated private static func downsample(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else {
            return UIImage(data: data)
        }
        let thumbOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: cgImage)
    }

    /// Warms the first screenful of a rail without blocking its layout. A small
    /// cap keeps a 30-row Home from starting 300 requests at once.
    func prefetch(_ urls: [URL]) {
        for url in urls.prefix(24) where memory.object(forKey: url as NSURL) == nil {
            Task { _ = await load(url) }
        }
    }

    /// Oldest entries go first. Runs off the main actor on a throttled cadence.
    nonisolated private static func trimIfNeeded(in directory: URL) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: keys
        ) else { return }

        let entries = files.compactMap { url -> (URL, Date, Int)? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  let date = values.contentModificationDate else { return nil }
            return (url, date, values.fileSize ?? 0)
        }
        var total = entries.reduce(0) { sum, entry in sum + entry.2 }
        guard total > ArtworkCachePolicy.maxBytes else { return }

        for entry in entries.sorted(by: { $0.1 < $1.1 }) {
            guard total > ArtworkCachePolicy.maxBytes else { break }
            try? FileManager.default.removeItem(at: entry.0)
            total -= entry.2
        }
    }
}
