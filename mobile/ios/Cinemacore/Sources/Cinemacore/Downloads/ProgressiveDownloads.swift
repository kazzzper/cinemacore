import CinemacoreCore
import Foundation

/// The bridge between the download engine's growing files and a player.
///
/// The engine appends to `.part`; `AVPlayer` cannot read that while it is still
/// being written unless a range-capable HTTP server fronts it. This owns the
/// one loopback server and the registry it reads, and keeps both in step with
/// the queue the rest of the app already observes.
@MainActor
final class ProgressiveDownloads {
    static let shared = ProgressiveDownloads()

    private let root: URL
    private let store = ProgressiveAssetStore()
    private let server: ProgressiveAssetServer
    private var isRunning = false
    private var prefetches: [String: Task<Void, Never>] = [:]
    /// Item ids whose moov was found and installed. Only a success is final.
    private var attempted: Set<String> = []
    /// A failed probe is retried a few times with a growing delay: a network
    /// drop or a transient proxy error must not lock the item to the 8 MiB
    /// threshold forever, but retrying on every progress emit would be a loop.
    private var prefetchFailures: [String: Int] = [:]
    private var retryNotBefore: [String: Date] = [:]
    private static let maxPrefetchAttempts = 4
    private static let retryBaseDelay: TimeInterval = 15
    private static let retryMaxDelay: TimeInterval = 120

    private init(
        root: URL = CinemacoreApp.downloadsDirectory
            .appendingPathComponent(".progressive", isDirectory: true)
    ) {
        self.root = root
        server = ProgressiveAssetServer(store: store)
    }

    /// Binds the loopback port. Safe to call on every appearance; the server
    /// itself makes a second start a no-op.
    func start() async {
        guard !isRunning else { return }
        do {
            try await server.start()
            isRunning = true
        } catch {
            // Without the server an in-progress file simply is not offered;
            // remote playback is still available, so this is not fatal.
            isRunning = false
        }
    }

    /// Stops the server when the app leaves the foreground. Registered assets
    /// are kept: their files and prefetch results are still valid on return.
    func stop() async {
        guard isRunning else { return }
        await server.stop()
        isRunning = false
    }

    /// Mirrors the queue into the store.
    ///
    /// Only direct files that are not finished can grow under the player. A
    /// completed item is deliberately removed: from that moment the completed
    /// download path owns it and the loopback copy would be a second answer to
    /// the same question.
    func sync(
        _ items: [DownloadItem],
        fileURL: (DownloadItem) -> URL,
        partialURL: (DownloadItem) -> URL
    ) async {
        let eligible = items.filter { !$0.isFinished && $0.container.isDirectDownload }
        let eligibleIDs = Set(eligible.map(\.id))
        let stored = await store.all()
        let existing = Dictionary(
            uniqueKeysWithValues: stored.map { ($0.id, $0) }
        )
        // A file the player is already reading stays registered after it
        // completes, so the loopback URL serves the finished copy instead of
        // answering 404 at the moment the download renames `.part`.
        let completedIDs = Set(items.filter {
            $0.isFinished && $0.container.isDirectDownload && existing[$0.id] != nil
        }.map(\.id))
        let keepIDs = eligibleIDs.union(completedIDs)

        for id in Set(existing.keys).subtracting(keepIDs) {
            await store.remove(id)
            prefetches.removeValue(forKey: id)?.cancel()
            attempted.remove(id)
            prefetchFailures.removeValue(forKey: id)
            retryNotBefore.removeValue(forKey: id)
        }

        var assets: [ProgressiveAsset] = []
        assets.reserveCapacity(eligible.count + completedIDs.count)
        for item in eligible {
            // Preserve metadata a finished prefetch already installed; a later
            // queue emit must not erase the moov location it found.
            let previous = existing[item.id]
            assets.append(ProgressiveAsset(
                id: item.id,
                partialURL: partialURL(item),
                completeURL: fileURL(item),
                totalBytes: item.totalBytes,
                contentType: "video/mp4",
                moovRange: previous?.moovRange,
                moovURL: previous?.moovURL,
                readyThreshold: previous?.readyThreshold ?? Self.defaultThreshold(for: item.totalBytes)
            ))
        }
        for item in items where completedIDs.contains(item.id) {
            guard let previous = existing[item.id] else { continue }
            assets.append(ProgressiveAsset(
                id: item.id,
                partialURL: partialURL(item),
                completeURL: fileURL(item),
                totalBytes: item.totalBytes,
                contentType: previous.contentType,
                moovRange: previous.moovRange,
                moovURL: previous.moovURL,
                readyThreshold: previous.readyThreshold
            ))
        }
        await store.register(assets)

        let now = Date()
        for item in eligible where !attempted.contains(item.id) {
            // Metadata needs a total to prefetch a range out of; an item whose
            // probe has not answered yet waits for the next queue emit.
            guard item.totalBytes > 0 else { continue }
            if (prefetchFailures[item.id] ?? 0) >= Self.maxPrefetchAttempts { continue }
            if let notBefore = retryNotBefore[item.id], now < notBefore { continue }
            startPrefetch(for: item)
        }
    }

    /// The loopback URL for an in-progress item, or `nil` before the server has
    /// started (or once the asset has completed).
    func url(for item: DownloadItem) async -> URL? {
        await server.url(for: item.id)
    }

    func isReady(_ item: DownloadItem) async -> Bool {
        await store.isReady(item.id)
    }

    /// Re-publishes one item after its on-disk bytes were edited in place.
    ///
    /// An HEVC repair patches the `.part` file (and the prefetched `moov` copy)
    /// without changing their sizes, so the store's ranges stay valid but its
    /// cached index would otherwise keep serving the old sample entry.
    func refresh(_ itemID: String) async {
        guard let asset = await store.asset(itemID) else { return }
        if let moovURL = asset.moovURL {
            _ = HEVCRewrite().repairInPlace(at: moovURL)
        }
        await store.register(asset)
    }

    // MARK: - Metadata

    private static func defaultThreshold(for totalBytes: Int64) -> Int64 {
        guard totalBytes > 0 else { return MP4Progressive.defaultReadyBytes }
        return min(totalBytes, MP4Progressive.defaultReadyBytes)
    }

    private func startPrefetch(for item: DownloadItem) {
        guard prefetches[item.id] == nil, !attempted.contains(item.id) else { return }

        prefetches[item.id] = Task { [weak self] in
            guard let self else { return }
            defer { self.prefetches[item.id] = nil }

            let metadata = try? await MP4Progressive.metadata(
                url: item.remoteURL,
                headers: MediaRequest.headers(cookie: item.cookie, referer: item.referer),
                totalBytes: item.totalBytes,
                cacheDirectory: self.root
            )
            guard !Task.isCancelled else { return }

            guard let metadata, metadata.moovRange != nil else {
                self.recordPrefetchFailure(for: item.id)
                return
            }

            // The item may have completed or been removed while the probe ran;
            // the store's current entry is the authority on both.
            guard let asset = await self.store.asset(item.id) else { return }
            await self.store.register(ProgressiveAsset(
                id: asset.id,
                partialURL: asset.partialURL,
                completeURL: asset.completeURL,
                totalBytes: asset.totalBytes,
                contentType: asset.contentType,
                moovRange: metadata.moovRange,
                moovURL: metadata.moovURL,
                readyThreshold: metadata.readyThreshold
            ))
            self.attempted.insert(item.id)
            self.prefetchFailures.removeValue(forKey: item.id)
            self.retryNotBefore.removeValue(forKey: item.id)
        }
    }

    private func recordPrefetchFailure(for id: String) {
        let failures = (prefetchFailures[id] ?? 0) + 1
        prefetchFailures[id] = failures
        let delay = min(
            Self.retryBaseDelay * pow(2, Double(failures - 1)),
            Self.retryMaxDelay
        )
        retryNotBefore[id] = Date().addingTimeInterval(delay)
    }
}
