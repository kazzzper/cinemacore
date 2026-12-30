import SwiftUI
import Observation
import CinemacoreCore

/// The app's shared state: which catalog is in use, the user's library, and the
/// settings that outlive a launch.
///
/// Deliberately thin — it owns wiring, not behaviour. Per-screen logic lives in
/// the `CinemacoreCore` view models, which are unit-tested on Linux.
@MainActor
@Observable
final class AppModel {
    private(set) var repository: any CatalogRepository
    let library: any LibraryStoring
    /// Local feature telemetry, persisted beside the library so one directory
    /// holds all on-device state.
    let features: FeatureTracker
    /// The flags this device currently has on.
    ///
    /// The Feature tracking switches are real preferences, so the shell has to
    /// read them: a feature turned off is removed from the app, not left in
    /// place doing nothing.
    private(set) var enabledFeatures: Set<Feature> =
        Set(Feature.allCases.filter(\.isEnabledByDefault))
    private(set) var settings = LibrarySettings()
    /// False until the stored preferences have been read.
    ///
    /// The root uses this, not `bootstrapped`, to decide between the launch mark
    /// and the first screen: a local file read must not be confused with a
    /// catalogue that has not answered.
    private(set) var settingsLoaded = false
    /// Human-readable description of where catalog data came from.
    private(set) var sourceNote = ""
    private(set) var bootstrapped = false
    private(set) var watchlistIDs: Set<String> = []
    /// Resume points, newest first, mirrored for the Home rail.
    ///
    /// Home used to depend on the provider returning a "Continue Watching" row.
    /// A tokenless session or a renamed rail made that row vanish; the points
    /// are already on disk, so the app owns the rail instead.
    private(set) var history: [ResumePoint] = []
    /// The download queue, mirrored from the engine so SwiftUI can observe a
    /// plain array instead of an `AsyncStream`.
    private(set) var downloads: [DownloadItem] = []
    /// In-progress downloads whose bytes are playable through the loopback
    /// server. Kept beside the queue so a row can offer Play without a task.
    private(set) var progressiveReadyIDs: Set<String> = []
    /// Where downloaded files land. Public so the screen can explain a sandbox
    /// that refuses writes; the engine owns everything inside it.
    let downloadsDirectory: URL
    /// Incremented whenever the catalog source changes.
    ///
    /// Screen view models capture the repository when they are constructed, so
    /// switching gateways has to invalidate them; the root view keys off this.
    private(set) var repositoryGeneration = 0

    /// Whether the first-run walkthrough still has to be shown.
    var hasCompletedOnboarding: Bool { settings.hasCompletedOnboarding }

    /// True while a source switch is resolving.
    ///
    /// Deliberately *not* `bootstrapped = false`: clearing that flag removes
    /// `RootView` from the window and leaves a bare background, which is why a
    /// provider switch looked like the app had hung and needed a relaunch. The
    /// previous catalogue stays on screen (and stays usable) until the new one
    /// is ready.
    private(set) var isSwitchingSource = false
    /// Why the last switch could not resolve, so Settings can say so and offer
    /// a retry.
    private(set) var sourceSwitchError: String?

    /// A gate screen raised from the Lab screen for review.
    ///
    /// These overlays normally appear only when the gateway demands them, which
    /// cannot happen until the provider layer is live.
    var previewGate: GatePreview?

    private let downloadsEngine: DownloadEngine
    @ObservationIgnored private let progressive = ProgressiveDownloads.shared
    /// Cancelled in `deinit`, so observation is not wanted here: nothing renders
    /// the task handle, and the macro would put it behind an accessor that a
    /// non-isolated `deinit` cannot reach.
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    init(
        repository: any CatalogRepository = UnavailableCatalogRepository(),
        library: any LibraryStoring,
        sourceNote: String = "",
        downloadsDirectory: URL = CinemacoreApp.downloadsDirectory,
        featuresDirectory: URL = CinemacoreApp.libraryDirectory
    ) {
        self.repository = repository
        self.library = library
        self.features = FeatureTracker(directory: featuresDirectory)
        self.sourceNote = sourceNote
        self.downloadsDirectory = downloadsDirectory
        self.downloadsEngine = DownloadEngine(
            directory: downloadsDirectory,
            transport: URLSessionDownloadTransport(),
            transfer: BackgroundDownloads.shared.transfer
        )
    }

    private let resourceGateResolver = ResourceGateResolver()
    private let thenkiriDetector = ThenkiriDetector()

    deinit {
        updatesTask?.cancel()
    }

    /// True when the resolved source can answer. False means offline or
    /// unavailable, and screens show the offline state instead of a catalog.
    var isAvailable: Bool { !(repository is UnavailableCatalogRepository) }

    /// Resolves the catalog, then loads persisted state.
    ///
    /// Resolution happens once here rather than per screen so the source is
    /// decided (and labelled) exactly once.
    func bootstrap() async {
        guard !bootstrapped else { return }
        settings = await library.settings()
        settingsLoaded = true
        await downloadsEngine.applyTuning(DownloadTuning(
            maxConcurrent: settings.maxConcurrentDownloads,
            connectionsPerFile: settings.connectionsPerFile
        ))
        // Downloads used to open ungrouped, which scattered a show's episodes
        // down the screen. Existing documents stored that default, so treat
        // `.none` as the old default once and open on the show browser.
        if !settings.downloadGroupingMigrated {
            await updateSettings { settings in
                if settings.downloadGrouping == .none {
                    settings.downloadGrouping = .episode
                }
                settings.downloadGroupingMigrated = true
            }
        }

        // The mode this resolve was started for. The onboarding walkthrough can
        // finish while the first probe is still running, and installing the mode
        // the viewer just replaced would undo their choice.
        let mode = settings.sourceMode
        let resolution = await resolveCatalog()
        // A cancelled resolution reports the source as unavailable; committing
        // that would demote a live session for a launch already abandoned, so a
        // cancelled bootstrap leaves the source alone.
        //
        // The guard is deliberately scoped to the swap below and not the whole
        // tail: `bootstrapped` gates the entire UI, so returning here without
        // setting it strands the app on a blank background with no way back.
        if !Task.isCancelled, settings.sourceMode == mode {
            repository = resolution.repository
            sourceNote = resolution.note
            repositoryGeneration += 1
        }

        await reloadEnabledFeatures()
        await refreshWatchlistIDs()
        await reloadHistory()
        await startDownloads()
        bootstrapped = true
    }

    /// The current settings, resolved into a catalogue.
    private func resolveCatalog() async -> CatalogResolver.Resolution {
        // Built-in mode is the default and needs no gateway at all; the gateway
        // is a deliberate override whose URL only matters when chosen.
        let gatewayConfigured = settings.gatewayURL ?? LibrarySettings.defaultGatewayURL
        let resolver = CatalogResolver(
            mode: settings.sourceMode,
            gatewayURL: settings.sourceMode == .gateway ? URL(string: gatewayConfigured) : nil,
            region: settings.resolvedProviderRegion.code
        )
        return await resolver.resolve()
    }

    /// How long a source switch may spend resolving.
    ///
    /// Built-in mode probes MovieBox's host pool before it commits, and a
    /// network that drops every host turns that probe into a minute of
    /// "Switching source…" with no way out. Past this the switch still lands —
    /// it just reports that the source has not answered.
    private static let switchResolveLimit: Duration = .seconds(10)

    /// ``resolveCatalog()`` with a ceiling, for the switch path.
    ///
    /// Swift has no `withTimeout`, so the two candidates race: the resolution
    /// and a sleeper. Whichever finishes first wins and the loser is cancelled,
    /// which unwinds an in-flight probe instead of letting it hold the screen.
    private func resolveCatalog(orAfter limit: Duration) async -> CatalogResolver.Resolution {
        let unanswered = CatalogResolver.Resolution(
            repository: UnavailableCatalogRepository(error: .timedOut),
            note: "The new source did not answer in time.",
            isAvailable: false
        )
        return await withTaskGroup(of: CatalogResolver.Resolution.self) { group in
            group.addTask { await self.resolveCatalog() }
            group.addTask {
                try? await Task.sleep(for: limit)
                return unanswered
            }
            let first = await group.next() ?? unanswered
            group.cancelAll()
            return first
        }
    }

    /// Re-resolves the catalogue after a source change, without ever taking the
    /// UI away.
    ///
    /// This is the fix for "switching providers makes me leave the app": the
    /// old code cleared `bootstrapped`, which unmounted `RootView` and left a
    /// bare background for the whole resolve — and if the new source was slow
    /// or unreachable, that blank screen was the app until it was relaunched.
    /// Now the previous catalogue stays mounted and usable, a progress state is
    /// published, and the new source is installed as soon as it answers.
    ///
    /// The switch always lands on the mode the viewer picked. An earlier guard
    /// kept the previous repository whenever the new probe fell back to demo
    /// data, which left Settings reading "MovieBox" while every screen still
    /// served StreamHype — a switch that only a relaunch could complete. A
    /// source that does not answer is reported instead, and the retry is one
    /// tap away.
    private func switchSource(_ mutate: @Sendable (inout LibrarySettings) -> Void) async {
        guard !isSwitchingSource else { return }
        isSwitchingSource = true
        sourceSwitchError = nil
        defer { isSwitchingSource = false }

        await updateSettings(mutate)
        let resolution = await resolveCatalog(orAfter: Self.switchResolveLimit)
        guard !Task.isCancelled else { return }

        repository = resolution.repository
        sourceNote = resolution.note
        repositoryGeneration += 1
        await refreshWatchlistIDs()
        let available = resolution.isAvailable
        sourceSwitchError = available ? nil : resolution.note
        await recordSourceMode(failed: !available)
    }

    /// Records the source the app actually settled on.
    ///
    /// Only after the switch resolves: a mode the app failed to reach is not
    /// adoption, and counting it would make a broken gateway look popular.
    private func recordSourceMode(failed: Bool) async {
        let feature: Feature = switch settings.sourceMode {
        case .builtIn: .builtInSource
        case .streamHype: .streamHypeSource
        case .gateway: .gatewaySource
        }
        await features.record(feature, kind: failed ? .failed : .used)
    }

    /// Starts the engine exactly once per process.
    ///
    /// Re-running `bootstrap()` (a gateway switch) must not reload the queue or
    /// spawn a second observer — the queue is independent of the catalog source.
    private func startDownloads() async {
        guard updatesTask == nil else { return }
        // Captions are saved with the episode, not with a separate tap. The
        // provider closure reads the current repository at completion, so a
        // source switch mid-queue resolves against the right catalog.
        await downloadsEngine.setCaptionProvider { [weak self] item in
            await self?.captions(for: item) ?? []
        }
        // The loopback server must be listening before the first queue emit is
        // synced, otherwise an already-growing file would have no URL.
        await progressive.start()
        let engine = downloadsEngine
        let stream = await engine.updates()
        updatesTask = Task { [weak self] in
            for await items in stream {
                guard let self else { return }
                self.downloads = items
                await self.syncProgressive(items)
            }
        }
        // Subscribed before the queue is read, so an item that starts the moment
        // it lands cannot slip past the observer.
        downloads = await engine.load()
        await syncProgressive(downloads)
        await engine.start()
    }

    /// Points the app at a different gateway and re-resolves.
    func setGatewayURL(_ url: String?) async {
        await switchSource {
            $0.gatewayURL = url
            $0.catalogSourceMode = CatalogResolver.SourceMode.gateway.rawValue
        }
    }

    /// Switches the catalog source (built-in or gateway) and re-resolves.
    /// Changing the provider region invalidates the guest session (the token is
    /// region-bound), so it re-resolves through the same switch path as a source
    /// change: the old catalogue stays mounted until the new one answers.
    func setProviderRegion(_ code: String) async {
        guard let resolved = ProviderRegion.resolve(code) else { return }
        guard resolved.code != settings.resolvedProviderRegion.code else { return }
        await switchSource { $0.providerRegion = resolved.code }
    }

    func setSourceMode(_ mode: CatalogResolver.SourceMode) async {
        await switchSource { $0.catalogSourceMode = mode.rawValue }
    }

    /// Retries a source switch that failed, without changing the settings.
    func retrySourceSwitch() async {
        await switchSource { _ in }
    }

    /// Ends the first-run walkthrough, applying the catalogue it landed on.
    ///
    /// The flag is persisted first: a source that is slow or unreachable must
    /// not bring the walkthrough back on the next launch. A failed resolve is
    /// then reported where the switch lives, with a retry, rather than as a
    /// reason to start over.
    func completeOnboarding(sourceMode: CatalogResolver.SourceMode) async {
        await updateSettings { $0.hasCompletedOnboarding = true }
        guard settings.sourceMode != sourceMode else { return }
        await switchSource { $0.catalogSourceMode = sourceMode.rawValue }
    }

    /// The live gateway's reported build version, or `nil` when it is not
    /// reachable. `/version` is contract-defined (`contracts/openapi.yaml`).
    func gatewayVersion() async -> String? {
        let configured = settings.gatewayURL ?? LibrarySettings.defaultGatewayURL
        guard let url = URL(string: configured) else { return nil }
        let client = APIClient(baseURL: url, timeout: 4)
        return (try? await client.send(APIRequest(path: "/version"), as: APIClient.Version.self))?
            .version
    }

    // MARK: - Library

    @discardableResult
    func toggleWatchlist(_ subject: Subject) async -> Bool {
        let added = await library.toggleWatchlist(subject)
        await refreshWatchlistIDs()
        return added
    }

    /// Re-reads the cached ids after a watchlist mutation that did not go
    /// through ``toggleWatchlist(_:)``, so the detail screen's bookmark state
    /// cannot disagree with the store.
    func refreshWatchlistIDs() async {
        watchlistIDs = Set(await library.watchlist().map(\.subject.id))
    }

    func isInWatchlist(_ subjectID: String) -> Bool {
        watchlistIDs.contains(subjectID)
    }

    func record(_ point: ResumePoint) async {
        await library.record(point)
        await reloadHistory()
    }

    /// Re-reads the resume points the Home rail draws from.
    ///
    /// The read is a local document, so this is cheap enough to run whenever
    /// Home appears; it is what keeps the rail honest after history is edited
    /// on another screen.
    func reloadHistory() async {
        history = await library.history()
    }

    func resumePoint(for id: String) async -> ResumePoint? {
        await library.resumePoint(for: id)
    }

    /// Wipes every resume point.
    ///
    /// Home's rail, History and the season card all read this one document, so
    /// they are refreshed together rather than each going stale on its own.
    func clearWatchHistory() async {
        await library.clearHistory()
        await reloadHistory()
    }

    // MARK: - Settings

    func isEnabled(_ feature: Feature) -> Bool {
        enabledFeatures.contains(feature)
    }

    /// Re-reads the local toggles after Settings changes one.
    func reloadEnabledFeatures() async {
        enabledFeatures = Set(await features.enabledFeatures())
    }

    func updateSettings(_ transform: @Sendable (inout LibrarySettings) -> Void) async {
        await library.updateSettings(transform)
        settings = await library.settings()
        await downloadsEngine.applyTuning(DownloadTuning(
            maxConcurrent: settings.maxConcurrentDownloads,
            connectionsPerFile: settings.connectionsPerFile
        ))
    }

    // MARK: - Downloads

    /// Re-reads the queue. `updates()` keeps ``downloads`` current; this is the
    /// pull-to-refresh resync for the moment an app returns from suspension.
    func syncDownloads() async {
        downloads = await downloadsEngine.items()
    }

    /// Total bytes every download has cost on disk.
    func bytesOnDisk() async -> Int64 {
        await downloadsEngine.bytesOnDisk()
    }

    /// The caption tracks a finished download should carry.
    ///
    /// Resolved at completion through the active catalog: captions live on a
    /// separate endpoint, and a title the provider has none for simply saves
    /// none from it. A failure here must never touch the episode that did
    /// download.
    private func captions(for item: DownloadItem) async -> [DownloadedSubtitle] {
        var tracks: [SubtitleTrack]
        if let info = try? await repository.playInfo(
            subjectID: item.subjectID,
            season: item.season,
            episode: item.episode
        ), !info.subtitles.isEmpty {
            tracks = info.subtitles
        } else {
            // The player fills the picker from OpenSubtitles when the provider
            // publishes no captions, so a download that kept only provider
            // tracks would lose the subtitles the viewer was watching a minute
            // earlier — and play offline with an empty subtitle sheet.
            //
            // The row carries no year, and Cinemeta uses it to tell a remake
            // from its original; the catalog's own record is the only place
            // that has it.
            let subject = try? await repository.detail(id: item.subjectID)
            tracks = await FreeSubtitles().tracks(for: FreeSubtitleRequest(
                title: subject?.title ?? item.title,
                year: subject?.year,
                isSeries: subject?.isSeries ?? (item.season != nil),
                season: item.season,
                episode: item.episode,
                language: settings.preferredLanguage
            ))
        }
        guard !tracks.isEmpty else { return [] }
        // The provider answers some series with one title-keyed caption URL for
        // every episode. Without the episode in the cache key the second
        // download reused the first one's file (the cache hands back an
        // existing usable file), so it saved the wrong dialogue.
        let scope = item.season.map { "\($0):\(item.episode ?? 0)" }
        return await SubtitleArchive(directory: downloadsDirectory).store(
            tracks,
            headers: MediaRequest.headers(cookie: item.cookie, referer: item.referer),
            scope: scope
        )
    }

    /// Caption tracks stored beside a downloaded episode.
    func subtitleTracks(for item: DownloadItem) -> [SubtitleTrack] {
        downloadsEngine.subtitleTracks(for: item)
    }

    /// Where a finished download lives on disk.
    ///
    /// The engine owns the path layout, so the player asks it for the file
    /// rather than rebuilding the name the engine wrote.
    func localFileURL(for item: DownloadItem) -> URL {
        downloadsEngine.fileURL(for: item)
    }

    /// The in-progress `.part` backing a still-downloading item. Its committed
    /// prefix is what the loopback server serves (and what an HEVC repair
    /// patches in place).
    func partialFileURL(for item: DownloadItem) -> URL {
        downloadsEngine.partialURL(for: item)
    }

    /// The loopback URL for a direct download that is still growing.
    ///
    /// `nil` when the server is stopped or the item is no longer registered,
    /// which is exactly when the player must use the CDN instead.
    func progressiveURL(for item: DownloadItem) async -> URL? {
        await progressive.url(for: item)
    }

    /// Whether enough committed bytes (and, when known, the moov atom) exist to
    /// start streaming this partial file.
    func isProgressiveReady(_ item: DownloadItem) async -> Bool {
        await progressive.isReady(item)
    }

    /// Re-publishes one in-progress item after its bytes were patched in place.
    func refreshProgressiveAsset(_ itemID: String) async {
        await progressive.refresh(itemID)
    }

    /// Re-registers the queue with the loopback store and refreshes the set the
    /// Downloads screen gates its Play button on.
    private func syncProgressive(_ items: [DownloadItem]) async {
        let engine = downloadsEngine
        await progressive.sync(
            items,
            fileURL: { engine.fileURL(for: $0) },
            partialURL: { engine.partialURL(for: $0) }
        )

        var ready: Set<String> = []
        for item in items where !item.isFinished {
            if await progressive.isReady(item) { ready.insert(item.id) }
        }
        progressiveReadyIDs = ready
    }

    /// The app leaving the foreground is the only reason the loopback server
    /// has to stop; its URLs point into sandbox files that are not reachable
    /// from another app anyway.
    func handleScenePhase(_ phase: ScenePhase) async {
        switch phase {
        case .active:
            await progressive.start()
            // Progress may have arrived while the update observer was
            // suspended, so re-derive readiness from the last known queue.
            await syncProgressive(downloads)
        case .background:
            await progressive.stop()
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    /// Whether the download directory can be written to.
    ///
    /// The engine cannot report this itself — `enqueue` never throws, so a
    /// sandbox that denies Application Support would silently queue work that
    /// can never run. The screen asks before it offers the feature.
    func canStoreDownloads() -> Bool {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        if manager.fileExists(atPath: downloadsDirectory.path, isDirectory: &isDirectory) {
            return isDirectory.boolValue && manager.isWritableFile(atPath: downloadsDirectory.path)
        }
        return manager.isWritableFile(atPath: downloadsDirectory.deletingLastPathComponent().path)
    }

    func pause(_ id: String) async { await downloadsEngine.pause(id) }
    func resume(_ id: String) async { await downloadsEngine.resume(id) }
    func retry(_ id: String) async { await downloadsEngine.retry(id) }
    func cancel(_ id: String) async { await downloadsEngine.cancel(id) }
    func remove(_ id: String) async { await downloadsEngine.remove(id) }
    func pauseAll() async { await downloadsEngine.pauseAll() }
    func resumeAll() async { await downloadsEngine.resumeAll() }
    func removeCompleted() async { await downloadsEngine.removeCompleted() }

    /// The qualities a download may be queued at, best-first, or the reason none
    /// can be.
    ///
    /// Only rungs this build can actually keep are offered: a web embed is a
    /// player page, and a manifest has no downloader here, so listing either
    /// would be a choice that fails after the tap. The rejection names the
    /// blocker (the source's own limitation, or the resolve error) rather than
    /// claiming the provider offered nothing. Resolved from the episode the
    /// picker was opened on; the queue re-resolves every target so one episode's
    /// ladder is never assumed to match another's.
    func downloadQualityOptions(
        subjectID: String,
        season: Int?,
        episode: Int?
    ) async -> DownloadQualityOptions {
        do {
            let info = try await repository.playInfo(
                subjectID: subjectID,
                season: season,
                episode: episode
            )
            return PlaybackSourcePolicy.downloadOptions(info.streams)
        } catch {
            return DownloadQualityOptions(choices: [], rejection: error.userMessage)
        }
    }

    /// Resolves each target's `PlayInfo` and queues the rendition the viewer
    /// picked, or the preferred one when they did not pick.
    ///
    /// A label that the provider no longer offers falls back to the preferred
    /// rendition rather than dropping the episode: a season queued at 1080p
    /// should still download the episode whose ladder tops out at 720p.
    ///
    /// Failures are counted rather than thrown: eleven of twelve episodes
    /// queued is worth keeping, and the outcome reports the twelfth.
    func enqueueDownload(subject: Subject, targets: [DownloadTarget]) async -> DownloadQueueOutcome {
        var items: [DownloadItem] = []
        var failed = 0
        var reason: String?

        for target in targets {
            do {
                let info = try await repository.playInfo(
                    subjectID: subject.id,
                    season: target.season,
                    episode: target.episode?.number
                )
                // The same policy the player applies, not `preferredStream`: the
                // provider lists soundtracks beside the video, and a queued
                // audio-only file completes normally and then plays over a black
                // surface — a download that cannot be played, presented as one
                // that can.
                let candidates = PlaybackSourcePolicy.videoCandidates(info.streams)
                let chosen = target.quality.flatMap { label in
                    candidates.first { $0.quality == label }
                }
                guard let stream = chosen ?? candidates.first,
                      let url = stream.urlValue else {
                    failed += 1
                    reason = reason ?? "The provider returned no playable video stream for that episode."
                    continue
                }
                // A web embed is a player page, not media: queued "as a video"
                // it would save an HTML shell that plays nothing. The honest
                // answer is the source's own limitation.
                guard !stream.isWebEmbed else {
                    failed += 1
                    reason = reason ?? "StreamHype titles play in the web player and cannot be downloaded."
                    continue
                }
                guard stream.container.isDirectDownload else {
                    failed += 1
                    reason = reason ?? "The \(stream.container.displayName) downloader is not enabled in this build."
                    continue
                }
                items.append(Self.makeItem(subject: subject, target: target, rendition: stream, url: url))
            } catch {
                // Counted rather than thrown so one bad episode cannot discard a
                // season, but the first cause is kept: "You appear to be offline"
                // is worth more than a bare count.
                failed += 1
                reason = reason ?? error.userMessage
            }
        }

        return await enqueue(items, requested: targets.count, failed: failed, reason: reason)
    }

    /// Queues a rendition the caller already holds.
    ///
    /// The player must not re-resolve: the provider serves one URL per title, and
    /// re-fetching could hand the queue a stream the user never selected.
    func enqueueDownload(
        subject: Subject,
        target: DownloadTarget,
        rendition: StreamRendition
    ) async -> DownloadQueueOutcome {
        guard let url = rendition.urlValue else {
            return DownloadQueueOutcome(
                requested: 1,
                added: 0,
                failed: 1,
                failureReason: "That stream's URL is not usable."
            )
        }
        guard PlaybackSourcePolicy.isVideoCapable(rendition) else {
            return DownloadQueueOutcome(
                requested: 1,
                added: 0,
                failed: 1,
                failureReason: "That source has no video, so there would be nothing to play."
            )
        }
        guard !rendition.isWebEmbed else {
            return DownloadQueueOutcome(
                requested: 1,
                added: 0,
                failed: 1,
                failureReason: "StreamHype titles play in the web player and cannot be downloaded."
            )
        }
        guard rendition.container.isDirectDownload else {
            return DownloadQueueOutcome(
                requested: 1,
                added: 0,
                failed: 1,
                failureReason: "The \(rendition.container.displayName) downloader is not enabled in this build."
            )
        }
        let item = Self.makeItem(subject: subject, target: target, rendition: rendition, url: url)
        return await enqueue([item], requested: 1, failed: 0, reason: nil)
    }

    private func enqueue(
        _ items: [DownloadItem],
        requested: Int,
        failed: Int,
        reason: String?
    ) async -> DownloadQueueOutcome {
        let added = items.isEmpty ? 0 : await downloadsEngine.enqueue(items)
        // One event per tap, not per episode: a season queued in one go is one
        // decision to download, and counting twelve rows would inflate adoption.
        if added > 0 {
            await features.record(.downloads, kind: .used)
        } else if failed > 0 {
            await features.record(.downloads, kind: .failed)
        }
        return DownloadQueueOutcome(
            requested: requested,
            added: added,
            failed: failed,
            failureReason: reason
        )
    }

    private static func makeItem(
        subject: Subject,
        target: DownloadTarget,
        rendition: StreamRendition,
        url: URL
    ) -> DownloadItem {
        let id = downloadID(
            subjectID: subject.id,
            season: target.season,
            episode: target.episode?.number,
            quality: rendition.quality
        )
        let container = MediaContainer.classify(url: url)
        return DownloadItem(
            id: id,
            subjectID: subject.id,
            title: subject.title,
            poster: subject.poster,
            season: target.season,
            episode: target.episode?.number,
            episodeTitle: target.episode?.displayTitle,
            quality: rendition.quality,
            remoteURL: url,
            cookie: rendition.cookie,
            referer: rendition.referer,
            container: container,
            status: .queued,
            totalBytes: rendition.sizeBytes,
            bytesWritten: 0,
            attempts: 0,
            failure: nil,
            createdAt: Date(),
            updatedAt: Date(),
            localFileName: fileName(for: id, container: container)
        )
    }

    /// The engine's stable key: `"<subjectID>-s<S>e<E>-<quality>"`, without the
    /// season/episode pair for a movie.
    // MARK: - Resource detectors

    /// Opt-in detector lookup. Off by default, and off makes no request.
    /// Uses the gateway route when supported; falls back to the on-device
    /// Thenkiri detector in direct mode or when the gateway has no route (404).
    /// Real failures are thrown so the UI never masquerades an error as empty.
    func findResources(
        title: String,
        year: Int? = nil,
        season: Int? = nil,
        episode: Int? = nil
    ) async throws -> [ResourceDetector] {
        guard settings.resourceDetectorsEnabled else { return [] }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let found: [ResourceDetector]
        if repository.supportsResourceDetectors {
            do {
                found = try await repository.resourceDetectors(
                    title: trimmed,
                    year: year,
                    season: season,
                    episode: episode
                )
            } catch let error as CinemacoreError {
                if case .http(status: 404, code: _, message: _) = error {
                    found = try await thenkiriDetector.find(
                        title: trimmed,
                        year: year,
                        season: season,
                        episode: episode
                    )
                } else {
                    throw error
                }
            }
        } else {
            found = try await thenkiriDetector.find(
                title: trimmed,
                year: year,
                season: season,
                episode: episode
            )
        }
        return await fillingResourceSizes(found)
    }

    /// Detector hits carry only a gate link; the file size lives on that gate
    /// page. Fetch it in small batches so picker rows can show the size before
    /// a download is tapped, while a slow or unavailable gate never hides the
    /// rest of the list.
    private func fillingResourceSizes(
        _ resources: [ResourceDetector]
    ) async -> [ResourceDetector] {
        let resolver = resourceGateResolver
        let pending = resources.indices.filter { index in
            let resource = resources[index]
            let hasSize = !(resource.size?
                .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            guard !hasSize, resource.isDownload,
                  let raw = resource.url, URL(string: raw) != nil else {
                return false
            }
            return true
        }
        guard !pending.isEmpty else { return resources }

        var enriched = resources
        let batchSize = 4
        var offset = 0
        while offset < pending.count {
            let batch = Array(pending[offset..<min(offset + batchSize, pending.count)])
            let labels = await withTaskGroup(
                of: (Int, String?).self,
                returning: [Int: String].self
            ) { group in
                for index in batch {
                    guard let raw = resources[index].url, let url = URL(string: raw) else { continue }
                    group.addTask {
                        let label = await resolver.sizeLabel(gateURL: url)
                        return (index, label)
                    }
                }
                var results: [Int: String] = [:]
                for await (index, label) in group {
                    if let label, !label.isEmpty { results[index] = label }
                }
                return results
            }
            for (index, label) in labels {
                enriched[index] = enriched[index].withSize(label)
            }
            offset += batchSize
        }
        return enriched
    }

    /// Resolves a detector's gate page on the device, then queues the direct
    /// file. The gate link is the only thing that crossed the wire to us; the
    /// direct link is bound to this IP and expires, so it is never stored.
    func enqueueResourceDownload(
        subject: Subject,
        resource: ResourceDetector
    ) async -> DownloadQueueOutcome {
        guard settings.resourceDetectorsEnabled else {
            return DownloadQueueOutcome(
                requested: 1, added: 0, failed: 1,
                failureReason: "Resource detectors are switched off."
            )
        }
        guard resource.isDownload, let raw = resource.url, let gateURL = URL(string: raw) else {
            return DownloadQueueOutcome(
                requested: 1, added: 0, failed: 1,
                failureReason: "That download has no page link."
            )
        }
        let resolved: ResolvedResource
        do {
            resolved = try await resourceGateResolver.resolve(gateURL: gateURL)
        } catch let error as ResourceGateError {
            return DownloadQueueOutcome(
                requested: 1, added: 0, failed: 1,
                failureReason: error.message
            )
        } catch {
            return DownloadQueueOutcome(
                requested: 1, added: 0, failed: 1,
                failureReason: "The download link could not be resolved."
            )
        }
        let container = MediaContainer.classify(url: resolved.url)
        guard container.isDirectDownload else {
            return DownloadQueueOutcome(
                requested: 1, added: 0, failed: 1,
                failureReason: "The \(container.displayName) downloader is not enabled in this build."
            )
        }
        let qualityText = resource.quality?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let quality = qualityText.isEmpty ? "Download" : qualityText
        let season = resource.season.flatMap { $0 > 0 ? $0 : nil }
        let episode = resource.episode.flatMap { $0 > 0 ? $0 : nil }
        let id = Self.downloadID(
            subjectID: subject.id,
            season: season,
            episode: episode,
            quality: quality
        )
        let parsedResourceSize = resource.size.flatMap { raw -> Int64? in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let bytes = Int64(trimmed), bytes > 0 { return bytes }
            return ResourceGateResolver.byteCount(fromSize: trimmed)
        } ?? 0
        let totalBytes = resolved.totalBytes > 0 ? resolved.totalBytes : parsedResourceSize
        let item = DownloadItem(
            id: id,
            subjectID: subject.id,
            title: subject.title,
            poster: subject.poster,
            season: season,
            episode: episode,
            episodeTitle: nil,
            quality: quality,
            remoteURL: resolved.url,
            referer: resolved.referer,
            container: container,
            status: .queued,
            totalBytes: totalBytes,
            localFileName: Self.fileName(for: id, container: container)
        )
        return await enqueue([item], requested: 1, failed: 0, reason: nil)
    }

    private static func downloadID(
        subjectID: String,
        season: Int?,
        episode: Int?,
        quality: String
    ) -> String {
        guard let season, let episode else { return "\(subjectID)-\(quality)" }
        return "\(subjectID)-s\(season)e\(episode)-\(quality)"
    }

    /// The engine renames the partial file to this, so it must be safe on a
    /// filesystem: the provider's quality labels are free-form text.
    private static func fileName(for id: String, container: MediaContainer) -> String {
        let stem = String(id.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "-" })
        return "\(stem).\(container.assetExtension)"
    }
}

/// One episode (or a movie) the user asked to download.
struct DownloadTarget: Hashable, Sendable {
    let season: Int?
    let episode: Episode?
    /// The quality label the viewer picked, applied by `enqueueDownload` when
    /// that episode's ladder still carries it.
    let quality: String?

    /// A movie is the target with neither season nor episode.
    init(season: Int? = nil, episode: Episode? = nil, quality: String? = nil) {
        self.season = season
        self.episode = episode
        self.quality = quality
    }

    /// The same target at a quality the picker resolved.
    func at(_ quality: String) -> DownloadTarget {
        DownloadTarget(season: season, episode: episode, quality: quality)
    }
}

/// What one enqueue attempt did, so the UI can report it without guessing.
struct DownloadQueueOutcome: Sendable, Equatable {
    let requested: Int
    let added: Int
    let failed: Int
    /// The first cause behind `failed`, for the case where nothing was queued.
    let failureReason: String?

    /// Already in the queue: `enqueue` skips duplicates by id rather than
    /// replacing them, so a second tap on Download is a no-op.
    var skipped: Int { max(requested - added - failed, 0) }

    /// One line for the confirmation shown after a tap.
    var message: String {
        if requested == 0 { return "Nothing to download." }
        if added == 0 && failed == requested {
            if let failureReason { return failureReason }
            return requested == 1
                ? "No stream was available to download."
                : "No streams were available for those \(requested) episodes."
        }
        var parts: [String] = []
        if added > 0 { parts.append("Queued \(added) \(added == 1 ? "download" : "downloads")") }
        if skipped > 0 { parts.append("\(skipped) already queued") }
        if failed > 0 { parts.append("\(failed) could not be resolved") }
        return parts.joined(separator: " · ") + "."
    }
}
