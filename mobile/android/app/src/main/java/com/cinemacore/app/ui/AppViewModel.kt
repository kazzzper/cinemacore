package com.cinemacore.app.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.cinemacore.app.AppContainer
import com.cinemacore.app.data.DownloadRequest
import com.cinemacore.app.data.DownloadService
import com.cinemacore.app.data.Feature
import com.cinemacore.app.data.FeatureEvent
import com.cinemacore.app.data.ResourceGateException
import com.cinemacore.app.domain.AppSettings
import com.cinemacore.app.domain.CatalogRepository
import com.cinemacore.app.domain.DownloadGrouping
import com.cinemacore.app.domain.CinemacoreError
import com.cinemacore.app.domain.DownloadItem
import com.cinemacore.app.domain.DownloadQueueOutcome
import com.cinemacore.app.domain.DownloadSortKey
import com.cinemacore.app.domain.DownloadTarget
import com.cinemacore.app.domain.DownloadTuning
import com.cinemacore.app.domain.LibraryData
import com.cinemacore.app.domain.LibraryEntry
import com.cinemacore.app.domain.PlaybackPolicy
import com.cinemacore.app.domain.ProviderRegion
import com.cinemacore.app.domain.PlaybackRequest
import com.cinemacore.app.domain.ResourceDetector
import com.cinemacore.app.domain.ResumePoint
import com.cinemacore.app.domain.SourceMode
import com.cinemacore.app.domain.StreamRendition
import com.cinemacore.app.domain.Subject
import com.cinemacore.app.domain.VideoQualityPreference
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

/**
 * Process-level state: the resolved catalogue, the user's library, preferences
 * and the download queue's identity. Screen loading/error state stays in each
 * screen's own view model.
 */
class CinemacoreViewModel(private val container: AppContainer) : ViewModel() {
    var repository: CatalogRepository by mutableStateOf(container.repository)
        private set

    var sourceNote: String by mutableStateOf(container.lastResolution.note)
        private set

    var isAvailable: Boolean by mutableStateOf(false)
        private set

    var settings: AppSettings by mutableStateOf(container.settings.value)
        private set

    var library: LibraryData by mutableStateOf(container.library.value)
        private set

    var repositoryGeneration: Int by mutableIntStateOf(0)
        private set

    /** Serializes ``bootstrap()`` results: only the newest resolve may install. */
    private var bootstrapGeneration = 0

    var bootstrapped: Boolean by mutableStateOf(false)
        private set

    /**
     * True while a source change is resolving.
     *
     * The switch runs on [viewModelScope], not the screen's coroutine scope, so
     * leaving Settings cannot cancel it half-way.
     */
    var isSwitchingSource: Boolean by mutableStateOf(false)
        private set

    /**
     * The flags this device currently has on. The Feature tracking switches are
     * real preferences, so the shell reads them: a feature turned off is
     * removed, not left on screen doing nothing.
     */
    var enabledFeatures: Set<Feature> by mutableStateOf(emptySet())
        private set

    var gatewayVersion: String? by mutableStateOf(null)
        private set

    val downloads: StateFlow<List<DownloadItem>> = container.downloads.items

    val downloadsDirectory = container.downloadsDirectory
    val subtitleCache = container.subtitleCache
    val features = container.features
    val player get() = container.player

    init {
        reloadFeatures()
        viewModelScope.launch {
            container.settings.settings.collect { settings = it }
        }
        viewModelScope.launch {
            container.library.data.collect { library = it }
        }
        container.downloads.captionProvider = { item ->
            runCatching {
                repository.play(item.subjectId, item.season, item.episode)
            }.getOrNull()?.subtitles?.let { tracks ->
                if (tracks.isEmpty()) {
                    emptyList()
                } else {
                    subtitleCache.store(
                        tracks = tracks,
                        cookie = item.cookie,
                        idPrefix = item.id,
                        targetDirectory = downloadsDirectory,
                        scope = if (item.episode != null && item.episode > 0) {
                            "${item.season ?: 0}:${item.episode}"
                        } else null,
                    )
                }
            }.orEmpty()
        }
        viewModelScope.launch { bootstrap() }
    }

    suspend fun bootstrap() {
        migrateDownloadGrouping()
        // The mode this resolve is for. A switch can land while the launch
        // probe is still in flight, and installing the mode the viewer just
        // replaced is exactly the "restart to apply" bug again.
        val mode = container.settings.value.sourceMode
        val generation = ++bootstrapGeneration
        // `runCatching` would also swallow `CancellationException`, and the
        // fallback then reinstalled the *previous* resolution under a newly
        // chosen mode.
        val resolution = try {
            container.bootstrap()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            container.lastResolution
        }
        // A newer resolve (or a source change) owns the repository now. The
        // flag still flips: leaving it false would strand the shell when the
        // newer resolve is the one that failed.
        if (generation == bootstrapGeneration && container.settings.value.sourceMode == mode) {
            repository = resolution.repository
            sourceNote = resolution.note
            isAvailable = resolution.available
            repositoryGeneration++
        }
        bootstrapped = true
        container.downloads.start()
        if (container.downloads.activeCount() > 0) DownloadService.start(container.context)
    }

    /** Re-runs the launch resolve after a boot that outlived a normal wait. */
    fun retryBootstrap() {
        viewModelScope.launch { bootstrap() }
    }

    /**
     * Downloads used to open ungrouped, scattering a show's episodes down the
     * screen. Existing documents stored that default, so replace `.none` once
     * and let the queue open on the show browser.
     */
    private suspend fun migrateDownloadGrouping() {
        val current = container.settings.settings.value
        if (current.downloadGroupingMigrated) return
        container.settings.update { settings ->
            settings.copy(
                downloadGrouping = if (settings.downloadGrouping == DownloadGrouping.NONE) {
                    DownloadGrouping.EPISODE
                } else {
                    settings.downloadGrouping
                },
                downloadGroupingMigrated = true,
            )
        }
    }

    /**
     * Applies a source change on the ViewModel's own scope.
     *
     * The screens used to launch the switch in `rememberCoroutineScope`, so
     * tapping a source card and then navigating away cancelled the resolve after
     * the mode had been persisted: settings said MovieBox, the catalog stayed on
     * StreamHype, and only a relaunch applied it. A navigation must not abort a
     * switch the viewer asked for.
     */
    fun setSourceMode(mode: SourceMode) = switchSource {
        container.settings.setSource(mode)
    }

    fun setGatewayUrl(url: String) = switchSource {
        container.settings.applyGateway(url)
    }

    /**
     * Changing the region invalidates the guest token (it is region-bound), so
     * it re-resolves through the same switch path as a source change.
     */
    fun setProviderRegion(code: String) {
        val resolved = ProviderRegion.resolve(code) ?: return
        if (resolved.code == container.settings.value.providerRegionCode) return
        switchSource {
            container.settings.update { it.copy(providerRegion = resolved.code) }
        }
    }

    /**
     * Ends the first-run walkthrough, applying the catalogue it landed on.
     *
     * The flag is persisted first: a source that is slow or unreachable must
     * not bring the walkthrough back on the next launch.
     */
    fun completeOnboarding(mode: SourceMode) {
        viewModelScope.launch {
            try {
                container.settings.update { it.copy(hasCompletedOnboarding = true) }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                // The flag did not persist, so the walkthrough returns next
                // launch; the source choice still applies now.
            }
            if (container.settings.value.sourceMode != mode) {
                applySourceChange { container.settings.setSource(mode) }
            }
        }
    }

    suspend fun setTmdbKey(key: String) {
        container.settings.setTmdbKey(key)
        if (settings.sourceMode == SourceMode.STREAM_HYPE) {
            resetPlayback()
            bootstrap()
        }
    }

    private fun switchSource(change: suspend () -> Unit) {
        viewModelScope.launch { applySourceChange(change) }
    }

    private suspend fun applySourceChange(change: suspend () -> Unit) {
        if (isSwitchingSource) return
        isSwitchingSource = true
        try {
            change()
            resetPlayback()
            bootstrap()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            // Keep the previous catalogue rather than taking the app down;
            // the hub's status card reports what is actually in effect.
        } finally {
            isSwitchingSource = false
        }
    }

    private fun resetPlayback() {
        runCatching {
            player.stop()
            player.clearMediaItems()
        }
    }

    suspend fun probeGatewayVersion() {
        gatewayVersion = container.gatewayVersion()
    }

    fun isInWatchlist(subjectId: String): Boolean =
        library.watchlist.any { it.subject.id == subjectId }

    suspend fun toggleWatchlist(subject: Subject): Boolean =
        container.library.toggleWatchlist(subject)

    suspend fun removeFromWatchlist(subjectId: String) =
        container.library.removeFromWatchlist(subjectId)

    suspend fun setWatchlistCategory(subjectId: String, category: String?) =
        container.library.setWatchlistCategory(subjectId, category)

    suspend fun moveWatchlistItem(subjectId: String, delta: Int) {
        container.library.moveWatchlistItem(subjectId, delta)
        updateSettings { it.copy(watchlistSortKey = com.cinemacore.app.domain.WatchlistSortKey.CUSTOM) }
    }

    suspend fun clearWatchlist() {
        container.library.clearWatchlist()
    }

    suspend fun recordResume(
        request: PlaybackRequest,
        positionMs: Long,
        durationMs: Long,
    ) {
        if (durationMs <= 0 || positionMs < 5_000) return
        val subject = Subject(
            id = request.subjectId,
            title = request.title,
            poster = request.poster,
            kind = if (request.isSeries) "series" else "movie",
        )
        container.library.recordResume(
            subject = subject,
            season = request.season,
            episode = request.episode,
            episodeTitle = request.episodeTitle,
            positionMs = positionMs,
            durationMs = durationMs,
        )
    }

    fun resumeFor(request: PlaybackRequest): ResumePoint? =
        container.library.resumeFor(request.subjectId, request.season, request.episode)
            ?: container.library.latestResumeFor(request.subjectId)

    suspend fun removeHistory(key: String) = container.library.removeHistory(key)

    suspend fun clearHistory() = container.library.clearHistory()

    suspend fun updateSettings(transform: (AppSettings) -> AppSettings) {
        val next = container.settings.update(transform)
        container.downloads.configure(next.downloadTuning)
    }

    suspend fun setPlaybackSpeed(speed: Float) = updateSettings { it.copy(playbackSpeed = speed) }

    suspend fun setAutoPlayNext(enabled: Boolean) = updateSettings { it.copy(autoPlayNext = enabled) }

    suspend fun setLiveTvEnabled(enabled: Boolean) =
        updateSettings { it.copy(liveTvEnabled = enabled) }

    suspend fun setOttHubEnabled(enabled: Boolean) =
        updateSettings { it.copy(ottHubEnabled = enabled) }

    suspend fun setResourceDetectorsEnabled(enabled: Boolean) =
        updateSettings { it.copy(resourceDetectorsEnabled = enabled) }

    suspend fun setMaxConcurrentDownloads(value: Int) =
        updateSettings { it.copy(maxConcurrentDownloads = DownloadTuning.clampConcurrent(value)) }

    suspend fun setConnectionsPerFile(value: Int) =
        updateSettings { it.copy(connectionsPerFile = DownloadTuning.clampConnections(value)) }

    suspend fun setVideoQuality(preference: VideoQualityPreference) =
        updateSettings { it.copy(videoQuality = preference) }

    suspend fun setPreferredLanguage(language: String) =
        updateSettings {
            it.copy(
                preferredLanguage = language,
                // Clearing the language must not leave a lock with nothing to
                // lock to.
                lockSubtitleLanguage = it.lockSubtitleLanguage && language.isNotBlank(),
            )
        }

    suspend fun setLockSubtitleLanguage(locked: Boolean) =
        updateSettings { it.copy(lockSubtitleLanguage = locked) }

    suspend fun setDownloadSort(key: DownloadSortKey, ascending: Boolean, grouping: DownloadGrouping) {
        updateSettings {
            it.copy(
                downloadSortKey = key,
                downloadSortAscending = ascending,
                downloadGrouping = grouping,
            )
        }
    }

    suspend fun enqueueTargets(subject: Subject, targets: List<DownloadTarget>): DownloadQueueOutcome {
        val requests = mutableListOf<DownloadRequest>()
        var failed = 0
        var reason: String? = null
        for (target in targets) {
            try {
                val info = repository.play(subject.id, target.season, target.episode?.number)
                val ordered = PlaybackPolicy.orderedDirect(info.streams)
                val stream = target.quality
                    ?.let { quality -> ordered.firstOrNull { it.quality == quality } }
                    ?: ordered.firstOrNull()
                if (stream == null) {
                    failed++
                    reason = reason ?: "The provider returned no playable video stream."
                    continue
                }
                val rejection = PlaybackPolicy.downloadRejection(stream, stream.isWeb)
                if (rejection != null) {
                    failed++
                    reason = reason ?: rejection
                    continue
                }
                requests += DownloadRequest(
                    subject = subject,
                    season = target.season,
                    episode = target.episode?.number,
                    episodeTitle = target.episodeTitle ?: target.episode?.displayTitle,
                    stream = stream,
                )
            } catch (error: Exception) {
                failed++
                reason = reason ?: (error as? com.cinemacore.app.domain.CinemacoreError)
                    ?.userMessage ?: error.message
            }
        }
        val results = if (requests.isEmpty()) emptyList() else container.downloads.enqueue(requests)
        val added = results.count { it.added }
        // The queue outcome is what a viewer expects "downloads" to mean: a
        // rejected web embed is a failure of the feature, not of the tap.
        if (added > 0) {
            container.features.record(Feature.DOWNLOADS, FeatureEvent.Kind.USED)
        } else if (failed > 0) {
            container.features.record(Feature.DOWNLOADS, FeatureEvent.Kind.FAILED)
        }
        if (added > 0) DownloadService.start(container.context)
        val message = when {
            requestedMessage(targets.size, added, failed, reason) != null ->
                requestedMessage(targets.size, added, failed, reason)!!
            results.any { !it.added } -> results.first { !it.added }.message
            else -> DownloadQueueOutcome(
                requested = targets.size,
                added = added,
                failed = failed,
                failureReason = reason,
            ).message
        }
        return DownloadQueueOutcome(
            requested = targets.size,
            added = added,
            failed = failed,
            failureReason = message,
        )
    }

    private fun requestedMessage(count: Int, added: Int, failed: Int, reason: String?): String? =
        if (added == 0 && failed > 0) {
            reason ?: "No streams were available for those $count episodes."
        } else {
            null
        }

    /**
     * Detector lookup for Downloads, Detail, and Search screens; empty when off.
     * Uses the gateway route when supported; falls back to the on-device
     * Thenkiri detector in direct mode or when the gateway returns 404.
     * Real failures are propagated so the UI never disguises an error as empty.
     */
    suspend fun findResources(
        title: String,
        year: Int? = null,
        season: Int? = null,
        episode: Int? = null,
    ): List<ResourceDetector> {
        if (!settings.resourceDetectorsEnabled) return emptyList()
        val trimmed = title.trim()
        if (trimmed.isEmpty()) return emptyList()
        val found = if (repository.supportsResourceDetectors) {
            try {
                repository.resourceDetectors(trimmed, year, season, episode)
            } catch (_: CinemacoreError.NotFound) {
                container.thenkiriDetector.find(trimmed, year, season, episode)
            } catch (error: CinemacoreError.Http) {
                if (error.status == 404) {
                    container.thenkiriDetector.find(trimmed, year, season, episode)
                } else {
                    throw error
                }
            }
        } else {
            container.thenkiriDetector.find(trimmed, year, season, episode)
        }
        return fillResourceSizes(found)
    }

    /**
     * Detector hits carry only a gate link; the file size lives on that gate
     * page. Fetch it in small batches so picker rows can show the size before
     * a download is tapped, while a slow or unavailable gate never hides the
     * rest of the list.
     */
    private suspend fun fillResourceSizes(
        resources: List<ResourceDetector>,
    ): List<ResourceDetector> {
        val pending = resources.indices.filter { index ->
            val resource = resources[index]
            resource.isDownload &&
                resource.size.isNullOrBlank() &&
                !resource.url.isNullOrBlank()
        }
        if (pending.isEmpty()) return resources

        val enriched = resources.toMutableList()
        for (batch in pending.chunked(4)) {
            val labels = coroutineScope {
                batch.map { index ->
                    async {
                        val url = resources[index].url.orEmpty()
                        index to container.resourceGate.sizeLabel(url)
                    }
                }.awaitAll()
            }
            for ((index, label) in labels) {
                if (!label.isNullOrBlank()) {
                    enriched[index] = enriched[index].copy(size = label)
                }
            }
        }
        return enriched
    }

    /**
     * Resolves a detector's gate page on the device and queues the direct file.
     * The direct link is never stored by the gateway or sent anywhere else.
     */
    suspend fun downloadDetectedResource(
        subject: Subject,
        resource: ResourceDetector,
    ): DownloadQueueOutcome {
        if (!settings.resourceDetectorsEnabled) {
            return DownloadQueueOutcome(1, 0, 1, "Resource detectors are switched off.")
        }
        val gate = resource.url?.takeIf { it.isNotBlank() }
            ?: return DownloadQueueOutcome(1, 0, 1, "That download has no page link.")
        if (resource.kind != null && resource.kind != "download") {
            return DownloadQueueOutcome(1, 0, 1, "That resource cannot be downloaded.")
        }
        val resolved = try {
            container.resourceGate.resolve(gate)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: ResourceGateException) {
            return DownloadQueueOutcome(1, 0, 1, error.message ?: "The download link could not be resolved.")
        } catch (error: Exception) {
            return DownloadQueueOutcome(1, 0, 1, "The download link could not be resolved.")
        }
        val stream = StreamRendition(
            quality = resource.quality?.takeIf { it.isNotBlank() } ?: "Download",
            url = resolved.url,
            referer = resolved.referer,
        )
        val results = container.downloads.enqueue(
            listOf(
                DownloadRequest(
                    subject = subject,
                    season = resource.season?.takeIf { it > 0 },
                    episode = resource.episode?.takeIf { it > 0 },
                    episodeTitle = null,
                    stream = stream,
                    totalBytes = resolved.totalBytes.takeIf { it > 0 }
                        ?: PlaybackPolicy.parseSizeBytes(resource.size),
                ),
            ),
        )
        val first = results.firstOrNull()
        val added = if (first?.added == true) 1 else 0
        if (added > 0) DownloadService.start(container.context)
        return DownloadQueueOutcome(
            requested = 1,
            added = added,
            failed = if (added == 1) 0 else 1,
            failureReason = first?.message,
        )
    }

    suspend fun enqueueRendition(
        request: PlaybackRequest,
        rendition: StreamRendition,
    ): DownloadQueueOutcome {
        val rejection = PlaybackPolicy.downloadRejection(rendition, rendition.isWeb)
        if (rejection != null) {
            return DownloadQueueOutcome(1, 0, 1, rejection)
        }
        val subject = Subject(
            id = request.subjectId,
            title = request.title,
            poster = request.poster,
            kind = if (request.isSeries) "series" else "movie",
        )
        val results = container.downloads.enqueue(
            listOf(
                DownloadRequest(
                    subject = subject,
                    season = request.season,
                    episode = request.episode,
                    episodeTitle = request.episodeTitle,
                    stream = rendition,
                ),
            ),
        )
        if (results.any { it.added }) DownloadService.start(container.context)
        val result = results.firstOrNull()
        return DownloadQueueOutcome(
            requested = 1,
            added = if (result?.added == true) 1 else 0,
            failed = if (result?.added == true) 0 else 1,
            failureReason = result?.message,
        )
    }

    /** Re-reads the local toggles after Settings changes one. */
    fun reloadFeatures() {
        viewModelScope.launch {
            enabledFeatures = features.enabledFeatures().toSet()
        }
    }

    fun isEnabled(feature: Feature): Boolean = feature in enabledFeatures

    val watchlist: List<LibraryEntry>
        get() = library.watchlist

    val history: List<ResumePoint>
        get() = library.history

    fun canStoreDownloads(): Boolean =
        downloadsDirectory.isDirectory && downloadsDirectory.canWrite()

    suspend fun pause(id: String) = container.downloads.pause(id)

    suspend fun resume(id: String) {
        container.downloads.resume(id)
        DownloadService.start(container.context)
    }

    suspend fun retry(id: String) {
        container.downloads.retry(id)
        DownloadService.start(container.context)
    }
    suspend fun cancel(id: String) = container.downloads.cancel(id)
    suspend fun remove(id: String) = container.downloads.remove(id)
    suspend fun pauseAll() = container.downloads.pauseAll()

    suspend fun resumeAll() {
        container.downloads.resumeAll()
        DownloadService.start(container.context)
    }
    suspend fun removeCompleted() = container.downloads.removeCompleted()
    fun fileFor(item: DownloadItem) = container.downloads.fileFor(item)

    fun partFileFor(item: DownloadItem) = container.downloads.partFileFor(item)
    fun activeCount(items: List<DownloadItem> = downloads.value) =
        container.downloads.activeCount(items)
    fun bytesOnDisk(): Long = container.downloads.bytesOnDisk()

    companion object {
        fun factory(container: AppContainer): ViewModelProvider.Factory =
            object : ViewModelProvider.Factory {
                @Suppress("UNCHECKED_CAST")
                override fun <T : ViewModel> create(modelClass: Class<T>): T =
                    CinemacoreViewModel(container) as T
            }
    }
}
