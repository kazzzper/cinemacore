package com.cinemacore.app.ui.player

import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import com.cinemacore.app.AppContainer
import com.cinemacore.app.R
import com.cinemacore.app.data.DownloadRequest
import com.cinemacore.app.data.DownloadService
import com.cinemacore.app.data.Feature
import com.cinemacore.app.data.FeatureEvent
import com.cinemacore.app.data.FreeSubtitleRequest
import com.cinemacore.app.data.FreeSubtitles
import com.cinemacore.app.data.GrowingFileDataSource
import com.cinemacore.app.domain.CaptionHit
import com.cinemacore.app.domain.CinemacoreError
import com.cinemacore.app.domain.DownloadItem
import com.cinemacore.app.domain.DownloadStatus
import com.cinemacore.app.domain.Dub
import com.cinemacore.app.domain.Episode
import com.cinemacore.app.domain.LoadState
import com.cinemacore.app.domain.MediaContainer
import com.cinemacore.app.domain.PlayInfo
import com.cinemacore.app.domain.PlaybackPolicy
import com.cinemacore.app.domain.ProgressivePlayback
import com.cinemacore.app.domain.PlaybackRequest
import com.cinemacore.app.domain.Season
import com.cinemacore.app.domain.StreamRendition
import com.cinemacore.app.domain.Subject
import com.cinemacore.app.domain.CaptionStatus
import com.cinemacore.app.domain.SubtitleAvailability
import com.cinemacore.app.domain.SubtitleDocument
import com.cinemacore.app.domain.SubtitleProvider
import com.cinemacore.app.domain.SubtitleTiming
import com.cinemacore.app.domain.SubtitleTrack
import com.cinemacore.app.domain.SubtitleTracks
import com.cinemacore.app.domain.SubtitleLanguages
import java.io.File
import java.util.Locale
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.withContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/** Everything the player chrome renders. */
data class PlayerUiState(
    val request: PlaybackRequest,
    val loadState: LoadState<PlayInfo> = LoadState.Idle,
    val streams: List<StreamRendition> = emptyList(),
    val subtitles: List<SubtitleTrack> = emptyList(),
    val webUrl: String? = null,
    /**
     * Bumped for every embed playback, so the screen rebuilds the web view even
     * when two episodes resolve to the same URL.
     *
     * Providers hand the same embed page to consecutive episodes of a series.
     * Keyed only on the URL, a second episode would keep the first one's web
     * view — and its video — on screen while the new clock was never loaded.
     */
    val webGeneration: Int = 0,
    val rendition: StreamRendition? = null,
    /** True while the bytes come from a downloaded or growing local file. */
    val localMedia: Boolean = false,
    /** Quality label stored with that local file, for the options sheet. */
    val localQuality: String? = null,
    val positionMs: Long = 0,
    val durationMs: Long = 0,
    val isPlaying: Boolean = false,
    val isBuffering: Boolean = true,
    /** User intent, unlike [isPlaying] which waits for the first frame. */
    val playWhenReady: Boolean = false,
    val selectedSubtitle: SubtitleTrack? = null,
    /** The cue on screen right now, drawn by the player's own overlay. */
    val activeCue: String? = null,
    /** The viewer's correction for the selected caption file. */
    val subtitleTiming: SubtitleTiming = SubtitleTiming.IDENTITY,
    /** A drift correction the two recorded nudges imply, offered but not taken. */
    val subtitleSyncSuggestion: SubtitleTiming? = null,
    /** What the community caption lookup has to offer, for the picker. */
    val subtitleAvailability: SubtitleAvailability = SubtitleAvailability.IDLE,
    /** T-063 provider caption search hits and whether the field is hidden. */
    val providerCaptionHits: List<CaptionHit> = emptyList(),
    val providerCaptionSearchHidden: Boolean = false,
    val providerCaptionSearching: Boolean = false,
    val speed: Float = 1f,
    val seasons: List<Season> = emptyList(),
    val dubs: List<Dub> = emptyList(),
    val subject: Subject? = null,
    val fullscreen: Boolean = false,
    val controlsVisible: Boolean = true,
    val inPip: Boolean = false,
    val downloadNotice: String? = null,
    val notice: String? = null,
    val autoPlayNext: Boolean = true,
    val fillScreen: Boolean = false,
    val resumePositionMs: Long = 0,
    val volume: Float = 1f,
    val isMuted: Boolean = false,
    val isLocked: Boolean = false,
    val unlockHintVisible: Boolean = false,
    val skipIndicator: SkipIndicator? = null,
    /** Bumped by every action that reveals the chrome, so auto-hide restarts. */
    val controlsEpoch: Int = 0,
) {
    /** Overall CC state for the chrome: any track counts, not only community. */
    val captionStatus: CaptionStatus
        get() = when {
            subtitles.isNotEmpty() -> CaptionStatus.AVAILABLE
            subtitleAvailability == SubtitleAvailability.LOADING ||
                subtitleAvailability == SubtitleAvailability.IDLE -> CaptionStatus.CHECKING
            else -> CaptionStatus.NONE
        }
}

/** The transient pill a double-tap skip leaves on the picture. */
data class SkipIndicator(
    val forward: Boolean,
    val seconds: Int = 10,
)

/**
 * Owns the playback decision and the Media3 listener, but never the player's
 * lifetime: [AppContainer.player] outlives this view model so PiP and the media
 * session keep the same transport.
 */
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
class PlayerViewModel(
    private val container: AppContainer,
    initialRequest: PlaybackRequest,
) : ViewModel() {
    private val appContext = container.context
    private val initialSettings = container.settings.value

    var state by mutableStateOf(
        PlayerUiState(
            request = initialRequest,
            speed = initialSettings.playbackSpeed.coerceIn(MIN_SPEED, MAX_SPEED),
            autoPlayNext = initialSettings.autoPlayNext,
            fillScreen = initialSettings.playerFillScreen,
            volume = container.player.volume.coerceIn(0f, 1f),
            isMuted = container.player.volume <= 0f,
        ),
    )
        private set

    val player: ExoPlayer
        get() = container.player

    private var activeUri: Uri? = null
    private var activeRendition: StreamRendition? = null
    /** Kept so a reprepare (fill-screen, notch) uses the same source factory. */
    private var activeDataSourceFactory: DataSource.Factory? = null
    /**
     * True while the growing `.part` file is what plays. A failure there is not
     * the title's failure: the network copy is still there to fall back to.
     */
    private var isPlayingProgressive = false
    private var ignoresProgressive = false
    private var loadJob: Job? = null
    private var progressJob: Job? = null
    private var cueJob: Job? = null
    private var settingsJob: Job? = null
    private var skipJob: Job? = null
    /// The web embed reports on its own cadence; five seconds matches the
    /// native recorder so both write history at the same rate.
    private var lastWebRecordAt = 0L
    private var unlockJob: Job? = null
    private var subtitleRequestToken = 0
    /** A viewer's pick is never replaced by a late default or merge. */
    private var subtitleChosen = false
    /** The parsed cue list for the selected track, asked once per cue tick. */
    private var subtitleDocument: SubtitleDocument? = null
    /** Where the viewer nudged, and how far the caption sat from the picture there. */
    private var subtitleSyncSamples = mutableListOf<Pair<Double, Double>>()
    /** One in-flight "ask for more", so a second tap is not a second round trip. */
    private var loadingMoreSubtitles = false
    private var lastAudibleVolume = container.player.volume.takeIf { it > 0f } ?: 1f

    private val freeSubtitles: FreeSubtitles
        get() = container.freeSubtitles

    private val listener = object : Player.Listener {
        override fun onIsPlayingChanged(isPlaying: Boolean) {
            state = state.copy(isPlaying = isPlaying, playWhenReady = player.playWhenReady)
            if (!isPlaying) recordProgress()
        }

        override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
            state = state.copy(playWhenReady = playWhenReady)
        }

        override fun onPlaybackStateChanged(playbackState: Int) {
            val duration = player.duration
                .takeIf { it > 0 && it != C.TIME_UNSET }
                ?: 0
            state = state.copy(
                durationMs = duration,
                positionMs = player.currentPosition.coerceAtLeast(0),
                isBuffering = playbackState == Player.STATE_BUFFERING,
            )
            if (playbackState == Player.STATE_ENDED) {
                state = state.copy(
                    isPlaying = false,
                    controlsVisible = !state.isLocked,
                )
                handleEnded()
            }
        }

        override fun onIsLoadingChanged(isLoading: Boolean) {
            state = state.copy(isBuffering = isLoading)
        }

        override fun onPlayerError(error: PlaybackException) {
            if (isPlayingProgressive && !ignoresProgressive) {
                fallbackFromProgressive()
                return
            }
            fail(CinemacoreError.Unknown(error.localizedMessage))
        }
    }

    init {
        player.addListener(listener)
        settingsJob = viewModelScope.launch {
            container.settings.settings.collect { settings ->
                val speed = settings.playbackSpeed.coerceIn(MIN_SPEED, MAX_SPEED)
                state = state.copy(
                    speed = speed,
                    autoPlayNext = settings.autoPlayNext,
                    fillScreen = settings.playerFillScreen,
                )
                if (player.playbackParameters.speed != speed) {
                    player.playbackParameters = PlaybackParameters(speed)
                }
            }
        }
        open(initialRequest)
        progressJob = viewModelScope.launch {
            var lastRecordAt = 0L
            while (isActive) {
                delay(PROGRESS_POLL_MS)
                if (state.webUrl == null && player.mediaItemCount > 0) {
                    val duration = player.duration
                        .takeIf { it > 0 && it != C.TIME_UNSET }
                        ?: 0
                    val position = player.currentPosition.coerceAtLeast(0)
                    if (position != state.positionMs || duration != state.durationMs) {
                        state = state.copy(positionMs = position, durationMs = duration)
                    }
                    if (player.isPlaying) {
                        val now = System.currentTimeMillis()
                        if (now - lastRecordAt >= RECORD_INTERVAL_MS) {
                            lastRecordAt = now
                            recordProgress()
                        }
                    }
                }
            }
        }
    }

    /** Resolves a request again, keeping the user's chrome preferences. */
    fun open(request: PlaybackRequest) {
        recordProgress()
        loadJob?.cancel()
        skipJob?.cancel()
        unlockJob?.cancel()
        subtitleRequestToken++
        subtitleChosen = false
        cueJob?.cancel()
        cueJob = null
        loadingMoreSubtitles = false
        subtitleDocument = null
        subtitleSyncSamples.clear()
        activeUri = null
        activeRendition = null
        val previous = state
        val sameSubject = previous.request.subjectId == request.subjectId
        state = PlayerUiState(
            request = request,
            loadState = LoadState.Loading,
            speed = previous.speed,
            autoPlayNext = previous.autoPlayNext,
            fillScreen = previous.fillScreen,
            fullscreen = previous.fullscreen,
            inPip = previous.inPip,
            subject = previous.subject.takeIf { sameSubject },
            dubs = previous.dubs.takeIf { sameSubject }.orEmpty(),
            seasons = previous.seasons.takeIf { sameSubject }.orEmpty(),
            isBuffering = true,
            volume = previous.volume,
            isMuted = previous.isMuted,
            isLocked = previous.isLocked,
            controlsVisible = !previous.isLocked,
        )
        player.stop()
        player.clearMediaItems()
        player.playWhenReady = false
        loadJob = viewModelScope.launch { load(request) }
    }

    fun retry() {
        val position = state.positionMs
        open(
            state.request.copy(
                startPositionMs = position.takeIf { it > 0 },
            ),
        )
    }

    fun togglePlayPause() {
        if (state.webUrl != null) return
        when {
            player.playbackState == Player.STATE_ENDED -> {
                player.seekTo(0)
                player.play()
            }
            // `isPlaying` is false while the first frames buffer, even though
            // the user already asked to play. Keying on intent keeps the pause
            // button honest during a slow start.
            player.playWhenReady -> player.pause()
            else -> player.play()
        }
    }

    fun seekTo(positionMs: Long) {
        if (state.webUrl != null) return
        val duration = state.durationMs
        val target = if (duration > 0) {
            positionMs.coerceIn(0, duration)
        } else {
            positionMs.coerceAtLeast(0)
        }
        player.seekTo(target)
        state = state.copy(positionMs = target)
    }

    fun seekBy(deltaMs: Long) {
        seekTo(player.currentPosition + deltaMs)
    }

    /**
     * A double-tap on a side skips ten seconds, with the same transient pill
     * iOS uses so the finger covering the scrubber still sees what happened.
     */
    fun doubleTapped(forward: Boolean) {
        if (state.isLocked || state.webUrl != null) return
        val seconds = if (forward) SKIP_STEP_MS else -SKIP_STEP_MS
        seekBy(seconds)
        state = state.copy(
            skipIndicator = SkipIndicator(
                forward = forward,
                seconds = (SKIP_STEP_MS / 1_000).toInt(),
            ),
        )
        skipJob?.cancel()
        skipJob = viewModelScope.launch {
            delay(SKIP_PILL_MS)
            state = state.copy(skipIndicator = null)
        }
    }

    /**
     * A tap on the picture toggles the chrome, unless the lock owns the surface:
     * then the only thing a tap may reveal is the way out of the lock.
     */
    fun surfaceTapped() {
        if (state.inPip) return
        if (state.isLocked) {
            showUnlockHint()
            return
        }
        setControlsVisible(!state.controlsVisible)
    }

    fun toggleLock() {
        val locked = !state.isLocked
        unlockJob?.cancel()
        skipJob?.cancel()
        state = state.copy(
            isLocked = locked,
            unlockHintVisible = false,
            controlsVisible = !locked,
            skipIndicator = null,
            controlsEpoch = state.controlsEpoch + 1,
        )
    }

    private fun showUnlockHint() {
        if (!state.isLocked) return
        state = state.copy(unlockHintVisible = true)
        unlockJob?.cancel()
        unlockJob = viewModelScope.launch {
            delay(UNLOCK_HINT_MS)
            state = state.copy(unlockHintVisible = false)
        }
    }

    /**
     * Edge drags adjust the ExoPlayer level rather than the device stream, which
     * is what the right side of an iOS player does. [revealsControls] is false
     * for the gesture: the level has its own readout, and flashing the chrome
     * over a film the viewer is adjusting would cover it.
     */
    fun setVolume(value: Float, revealsControls: Boolean = true) {
        val clamped = value.coerceIn(0f, 1f)
        player.volume = clamped
        if (clamped > 0f) lastAudibleVolume = clamped
        val reveal = revealsControls && !state.isLocked && !state.inPip
        state = state.copy(
            volume = clamped,
            isMuted = clamped <= 0f,
            controlsVisible = if (reveal) true else state.controlsVisible,
            controlsEpoch = if (reveal) state.controlsEpoch + 1 else state.controlsEpoch,
        )
    }

    fun toggleMute() {
        if (state.isMuted || state.volume <= 0f) {
            setVolume(lastAudibleVolume)
        } else {
            lastAudibleVolume = state.volume
            setVolume(0f)
        }
    }

    fun setSpeed(speed: Float) {
        val clamped = speed.coerceIn(MIN_SPEED, MAX_SPEED)
        state = state.copy(speed = clamped)
        player.playbackParameters = PlaybackParameters(clamped)
        viewModelScope.launch {
            container.settings.update { it.copy(playbackSpeed = clamped) }
        }
    }

    fun setControlsVisible(visible: Boolean) {
        if (!state.inPip && !state.isLocked) {
            state = state.copy(
                controlsVisible = visible,
                controlsEpoch = if (visible) state.controlsEpoch + 1 else state.controlsEpoch,
            )
        }
    }

    fun setFullscreen(fullscreen: Boolean) {
        state = state.copy(fullscreen = fullscreen)
    }

    fun setPipMode(inPip: Boolean) {
        if (inPip) record(Feature.PICTURE_IN_PICTURE, FeatureEvent.Kind.USED)
        state = state.copy(
            inPip = inPip,
            // Leaving PiP must not bypass the lock that was set before it.
            controlsVisible = if (inPip) false else !state.isLocked,
            controlsEpoch = state.controlsEpoch + 1,
        )
    }

    fun selectRendition(rendition: StreamRendition) {
        if (state.webUrl != null || rendition.isWeb) return
        if (activeRendition?.url == rendition.url) {
            state = state.copy(rendition = rendition)
            return
        }
        state = state.copy(rendition = rendition)
        val start = if (player.playbackState == Player.STATE_ENDED) {
            0
        } else {
            player.currentPosition.coerceAtLeast(0)
        }
        prepare(
            uri = Uri.parse(rendition.url),
            rendition = rendition,
            startPositionMs = start,
            playWhenReady = player.playWhenReady || player.isPlaying,
        )
    }

    fun selectSubtitle(track: SubtitleTrack?) {
        subtitleChosen = true
        applySubtitle(track)
    }

    /**
     * T-063: searches the provider's caption index by text. An empty answer or a
     * failing call hides the field instead of offering a dead search box.
     */
    fun searchProviderCaptions(query: String) {
        val trimmed = query.trim()
        if (trimmed.isEmpty() || state.providerCaptionSearching) return
        if (state.webUrl != null) return
        state = state.copy(providerCaptionSearching = true)
        viewModelScope.launch {
            try {
                val hits = container.repository.searchSubtitles(trimmed)
                state = state.copy(
                    providerCaptionHits = hits,
                    providerCaptionSearchHidden = hits.isEmpty(),
                    providerCaptionSearching = false,
                )
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                state = state.copy(
                    providerCaptionHits = emptyList(),
                    providerCaptionSearchHidden = true,
                    providerCaptionSearching = false,
                )
            }
        }
    }

    /**
     * Re-runs the community lookup after it failed, without disturbing
     * playback.
     */
    fun retryCommunitySubtitles() {
        if (state.webUrl != null || state.subtitleAvailability == SubtitleAvailability.LOADING) return
        state = state.copy(subtitleAvailability = SubtitleAvailability.IDLE)
        hydrateCommunitySubtitles(state.request)
    }

    /**
     * Asks the addon for more than the picker's default handful.
     *
     * The addon answers with every release it matched in one response and the
     * picker only shows the first ten, so "keep getting more" is a wider read
     * of the same listing — filtered to the locked language when one is set,
     * because a viewer who asked for Hindi is not helped by more English.
     */
    fun loadMoreCommunitySubtitles() {
        if (state.webUrl != null || loadingMoreSubtitles) return
        loadingMoreSubtitles = true
        val request = state.request
        viewModelScope.launch {
            try {
                val subject = state.subject
                val existing = state.subtitles.count { it.provider == SubtitleProvider.COMMUNITY }
                val lookup = FreeSubtitleRequest(
                    title = subject?.title ?: request.title,
                    year = subject?.year,
                    isSeries = request.isSeries || request.season != null,
                    season = request.season,
                    episode = request.episode,
                    language = preferredSubtitleLanguage,
                )
                val tracks = try {
                    freeSubtitles.tracks(lookup, limit = maxOf(existing + 15, 20))
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (error: Exception) {
                    emptyList()
                }
                if (state.request != request || state.webUrl != null) return@launch
                val wanted = SubtitleTracks.merging(state.subtitles, tracks)
                    .filter { it.provider == SubtitleProvider.COMMUNITY }
                val additions = preferredSubtitleLanguage
                    ?.let { language -> wanted.filter { SubtitleLanguages.matches(it.language, language) } }
                    ?: wanted
                val merged = SubtitleTracks.merging(state.subtitles, additions)
                // The existing rows stay on screen while this runs: unlike the
                // first lookup there is something to read either way.
                state = state.copy(
                    subtitles = merged,
                    subtitleAvailability = SubtitleAvailability.AVAILABLE,
                )
            } finally {
                loadingMoreSubtitles = false
            }
        }
    }

    private fun applySubtitle(track: SubtitleTrack?) {
        if (state.webUrl != null) return
        subtitleRequestToken++
        if (track == null) {
            cueJob?.cancel()
            cueJob = null
            subtitleDocument = null
            subtitleSyncSamples.clear()
            state = state.copy(
                selectedSubtitle = null,
                activeCue = null,
                subtitleTiming = SubtitleTiming.IDENTITY,
                subtitleSyncSuggestion = null,
            )
            return
        }
        val token = subtitleRequestToken
        viewModelScope.launch {
            val file = if (track.url.startsWith("file:")) {
                Uri.parse(track.url).path?.let(::File)?.takeIf { it.exists() }
            } else {
                try {
                    val scope = state.request.let { req ->
                        if (req.episode != null && req.episode > 0) "${req.season ?: 0}:${req.episode}" else null
                    }
                    container.subtitleCache.cached(track, state.rendition?.cookie, scope)
                } catch (cancelled: CancellationException) {
                throw cancelled
                } catch (error: Exception) {
                    null
                }
            }
            if (token != subtitleRequestToken) return@launch
            if (file == null) {
                state = state.copy(
                    notice = appContext.getString(R.string.player_subtitle_failed),
                )
                return@launch
            }
            // Parsing happens off the main thread: a feature film is a few
            // thousand cues, and the player stack occupies the main thread.
            val document = withContext(Dispatchers.IO) {
                runCatching { SubtitleDocument(file.readText()) }.getOrNull()
            }
            if (token != subtitleRequestToken) return@launch
            subtitleDocument = document
            subtitleSyncSamples.clear()
            val key = SubtitleTiming.key(state.request.subjectId, track.language, track.provider)
            state = state.copy(
                selectedSubtitle = track,
                activeCue = null,
                subtitleTiming = container.settings.value.subtitleTiming[key] ?: SubtitleTiming.IDENTITY,
                subtitleSyncSuggestion = null,
                notice = null,
            )
            refreshCue()
            startCueTicker()
            record(
                feature = if (track.provider == SubtitleProvider.COMMUNITY) {
                    Feature.SUBTITLES_COMMUNITY
                } else {
                    Feature.SUBTITLES_PROVIDER
                },
                kind = FeatureEvent.Kind.USED,
                detail = track.language,
            )
        }
    }

    /**
     * Nudges the caption and remembers where it was needed.
     *
     * Two points are what separate a constant offset from drift, so every tap
     * records the playhead and the delay that is now correct there.
     */
    fun adjustSubtitleDelay(delta: Double) {
        if (state.selectedSubtitle == null || state.webUrl != null) return
        state = state.copy(
            subtitleTiming = state.subtitleTiming.copy(
                offset = state.subtitleTiming.offset + delta,
            ).clamped(),
        )
        refreshCue()
        recordSubtitleSyncSample()
        persistSubtitleTiming()
    }

    fun resetSubtitleTiming() {
        if (state.selectedSubtitle == null || state.webUrl != null) return
        state = state.copy(
            subtitleTiming = SubtitleTiming.IDENTITY,
            subtitleSyncSuggestion = null,
        )
        subtitleSyncSamples.clear()
        refreshCue()
        persistSubtitleTiming(remove = true)
    }

    fun applySubtitleSyncSuggestion() {
        val suggestion = state.subtitleSyncSuggestion ?: return
        state = state.copy(
            subtitleTiming = suggestion,
            subtitleSyncSuggestion = null,
        )
        subtitleSyncSamples.clear()
        subtitleChosen = true
        refreshCue()
        persistSubtitleTiming()
    }

    /** The cue that belongs at [positionMs], or null in a gap. */
    private fun refreshCue(positionMs: Long = livePositionMs()) {
        val cue = subtitleDocument
            ?.activeCue(state.subtitleTiming.subtitleTime(positionMs / 1000.0))
            ?.text
        if (cue != state.activeCue) state = state.copy(activeCue = cue)
    }

    /**
     * Four ticks a second while a track is loaded, and none otherwise: a cue
     * shorter than the tick would never be drawn, and there is no reason to
     * wake the main looper for a title with captions off.
     */
    private fun startCueTicker() {
        cueJob?.cancel()
        cueJob = viewModelScope.launch {
            while (isActive) {
                refreshCue()
                delay(CUE_TICK_MS)
            }
        }
    }

    /**
     * The playhead itself, not the half-second polled copy.
     *
     * A cue read from `state.positionMs` would trail the picture by up to the
     * poll interval — half of a caption's life — and a nudge sampled there
     * would record the delay for the wrong frame.
     */
    private fun livePositionMs(): Long =
        if (state.webUrl == null && player.mediaItemCount > 0) {
            player.currentPosition.coerceAtLeast(0)
        } else {
            state.positionMs
        }

    private fun recordSubtitleSyncSample() {
        val position = livePositionMs() / 1000.0
        val delay = state.subtitleTiming.delay(position)
        val index = subtitleSyncSamples.indexOfLast { kotlin.math.abs(it.first - position) < 1 }
        if (index >= 0) {
            subtitleSyncSamples[index] = position to delay
        } else {
            subtitleSyncSamples += position to delay
        }
        if (subtitleSyncSamples.size > 8) subtitleSyncSamples.removeAt(0)
        state = state.copy(subtitleSyncSuggestion = calibration())
    }

    /**
     * The suggestion implied by the two farthest-apart nudges.
     *
     * Farthest apart, not the last two: the widest baseline is the one that
     * separates drift from rounding.
     */
    private fun calibration(): SubtitleTiming? {
        if (subtitleSyncSamples.size < 2) return null
        val first = subtitleSyncSamples.minByOrNull { it.first } ?: return null
        val last = subtitleSyncSamples.maxByOrNull { it.first } ?: return null
        return SubtitleTiming.calibrated(
            positionA = first.first,
            delayA = first.second,
            positionB = last.first,
            delayB = last.second,
        )
    }

    private fun persistSubtitleTiming(remove: Boolean = false) {
        val track = state.selectedSubtitle ?: return
        val key = SubtitleTiming.key(state.request.subjectId, track.language, track.provider)
        val timing = state.subtitleTiming
        viewModelScope.launch {
            container.settings.update { settings ->
                settings.copy(
                    subtitleTiming = if (remove) {
                        settings.subtitleTiming - key
                    } else {
                        settings.subtitleTiming + (key to timing)
                    },
                )
            }
        }
    }

    /**
     * Dubs are separate provider subjects, so switching audio re-resolves the
     * stream instead of selecting an ExoPlayer audio track.
     */
    fun selectDub(dub: Dub) {
        if (dub.subjectId == state.request.subjectId) return
        val position = player.currentPosition.takeIf { it > 0 } ?: state.positionMs
        open(
            state.request.copy(
                subjectId = dub.subjectId,
                downloadId = null,
                localFilePath = null,
                startPositionMs = position.takeIf { it > 0 },
            ),
        )
    }

    fun selectEpisode(episode: Episode) {
        if (
            state.request.season == episode.season &&
            state.request.episode == episode.number
        ) {
            return
        }
        open(
            state.request.copy(
                season = episode.season,
                episode = episode.number,
                episodeTitle = episode.displayTitle,
                downloadId = null,
                localFilePath = null,
                startPositionMs = null,
            ),
        )
    }

    fun setAutoPlayNext(enabled: Boolean) {
        state = state.copy(autoPlayNext = enabled)
        viewModelScope.launch {
            container.settings.update { it.copy(autoPlayNext = enabled) }
        }
    }

    fun setFillScreen(enabled: Boolean) {
        state = state.copy(fillScreen = enabled)
        viewModelScope.launch {
            container.settings.update { it.copy(playerFillScreen = enabled) }
        }
    }

    /**
     * Queues the quality the viewer explicitly picked in the download sheet.
     *
     * The sheet is handed the already-resolved renditions, so this never
     * resolves the title again: a second request could return a URL the viewer
     * did not choose.
     */
    fun download(rendition: StreamRendition) {
        val request = state.request
        if (!request.localFilePath.isNullOrBlank() || request.downloadId != null) {
            state = state.copy(
                downloadNotice = appContext.getString(R.string.player_download_local),
            )
            return
        }
        val rejection = PlaybackPolicy.downloadRejection(rendition, rendition.isWeb)
        if (rejection != null) {
            state = state.copy(downloadNotice = rejection)
            return
        }
        val subject = state.subject?.takeIf { it.id == request.subjectId } ?: Subject(
            id = request.subjectId,
            title = request.title,
            poster = request.poster,
            kind = if (request.isSeries) "series" else "movie",
        )
        viewModelScope.launch {
            val outcome = container.downloads.enqueue(
                listOf(
                    DownloadRequest(
                        subject = subject,
                        season = request.season,
                        episode = request.episode,
                        episodeTitle = request.episodeTitle,
                        stream = rendition,
                    ),
                ),
            ).firstOrNull()
            if (outcome?.added == true) DownloadService.start(container.context)
            state = state.copy(
                downloadNotice = outcome?.message
                    ?: appContext.getString(R.string.player_download_unavailable),
            )
        }
    }

    fun clearNotices() {
        if (state.downloadNotice == null && state.notice == null) return
        state = state.copy(downloadNotice = null, notice = null)
    }

    /** Called by the activity when it leaves the foreground; still safe to call after PiP. */
    fun recordProgress() {
        if (state.webUrl != null) {
            // A web embed has no ExoPlayer behind it; its position is whatever
            // the page last reported, and that is still a resume point.
            recordResume(state.request, state.positionMs, state.durationMs)
            return
        }
        val nativeMedia = player.mediaItemCount > 0
        val position = if (nativeMedia) player.currentPosition else state.positionMs
        val duration = if (nativeMedia) {
            player.duration.takeIf { it > 0 && it != C.TIME_UNSET } ?: state.durationMs
        } else {
            state.durationMs
        }
        recordResume(state.request, position, duration)
    }

    /**
     * A position reported by the embed page's own clock.
     *
     * The web player owns playback, so the page is the only observer: the
     * injected script posts its `currentTime`/`duration` and this stores them in
     * the same resume rows the native player writes, so a StreamHype title and a
     * downloaded one land on the same History row.
     */
    fun webProgress(positionMs: Long, durationMs: Long) {
        if (state.webUrl == null) return
        if (durationMs <= 0 || positionMs <= 0) return
        val clamped = positionMs.coerceIn(0, durationMs)
        state = state.copy(positionMs = clamped, durationMs = durationMs)
        val now = System.currentTimeMillis()
        if (now - lastWebRecordAt < WEB_RECORD_INTERVAL_MS) return
        lastWebRecordAt = now
        recordResume(state.request, clamped, durationMs)
    }

    private fun recordResume(request: PlaybackRequest, position: Long, duration: Long) {
        if (duration <= 0 || position < RESUME_MIN_POSITION_MS) return
        if (position >= duration - RESUME_END_GUARD_MS) return
        val subject = state.subject?.takeIf { it.id == request.subjectId } ?: Subject(
            id = request.subjectId,
            title = request.title,
            poster = request.poster,
            kind = if (request.isSeries) "series" else "movie",
        )
        viewModelScope.launch {
            container.library.recordResume(
                subject = subject,
                season = request.season,
                episode = request.episode,
                episodeTitle = request.episodeTitle,
                positionMs = position,
                durationMs = duration,
            )
        }
    }

    private suspend fun load(request: PlaybackRequest) {
        val localPath = request.localFilePath?.takeIf { it.isNotBlank() }
        if (localPath != null) {
            val file = File(localPath)
            if (file.exists() && file.length() > 0) {
                val item = request.downloadId
                    ?.let { id -> container.downloads.items.value.firstOrNull { it.id == id } }
                playLocal(Uri.fromFile(file), request, item)
            } else {
                fail(
                    CinemacoreError.Unknown(
                        appContext.getString(R.string.player_download_not_ready),
                    ),
                )
            }
            return
        }

        val downloadId = request.downloadId?.takeIf { it.isNotBlank() }
        if (downloadId != null) {
            val item = container.downloads.items.value.firstOrNull { it.id == downloadId }
            if (item != null) {
                val file = container.downloads.fileFor(item)
                if (file.exists() && file.length() > 0) {
                    playLocal(Uri.fromFile(file), request, item)
                    return
                }
                if (
                    !ignoresProgressive &&
                    item.status == DownloadStatus.DOWNLOADING &&
                    ProgressivePlayback.isReady(container.downloads.partFileFor(item))
                ) {
                    playProgressive(item, request)
                    return
                }
                // The file is not ready yet (or its prefix stalled): fall
                // through to the network copy instead of dead-ending here.
            }
        }

        // A finished copy outranks the network. Tapping a downloaded episode
        // used to ask the provider first, so it waited on a round trip — and
        // failed outright with no connection — for bytes already on disk.
        downloadedCopy(request)?.let { item ->
            playLocal(Uri.fromFile(container.downloads.fileFor(item)), request, item)
            return
        }

        // T-070/T-069: an add-on stream is a plain URL. It plays directly with
        // no provider cookie or sign header, and skips catalogue resolution.
        request.directUrl?.takeIf { it.isNotBlank() }?.let { direct ->
            val rendition = StreamRendition(quality = "Auto", url = direct)
            state = state.copy(
                loadState = LoadState.Loaded(PlayInfo(streams = listOf(rendition))),
                streams = listOf(rendition),
                subtitles = emptyList(),
                // Add-on streams do no caption lookup; do not claim checking.
                subtitleAvailability = SubtitleAvailability.UNAVAILABLE,
                webUrl = null,
                rendition = rendition,
                resumePositionMs = 0,
                isBuffering = true,
            )
            prepare(Uri.parse(direct), rendition, 0, playWhenReady = true)
            loadMetadata(request)
            return
        }

        // A running download whose metadata is already committed starts from
        // its prefix; the reader waits for the rest as it arrives.
        if (!ignoresProgressive) {
            inProgressCopy(request)?.let { item ->
                playProgressive(item, request)
                return
            }
        }

        val info = try {
            container.repository.play(request.subjectId, request.season, request.episode)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: CinemacoreError) {
            fail(error)
            return
        } catch (error: Exception) {
            fail(CinemacoreError.Unknown(error.message))
            return
        }
        if (state.request != request) return

        state = state.copy(
            loadState = LoadState.Loaded(info),
            streams = info.streams,
            subtitles = info.subtitles,
        )
        record(Feature.PLAYBACK, FeatureEvent.Kind.USED, info.streams.firstOrNull()?.quality)

        val web = PlaybackPolicy.webRendition(info.streams)
        if (web != null) {
            player.stop()
            player.clearMediaItems()
            state = state.copy(
                webUrl = web.url,
                webGeneration = state.webGeneration + 1,
                rendition = null,
                isPlaying = false,
                isBuffering = false,
                // The embed cannot be told to seek before it has a clock, and
                // the page is handed its start position with the view, so the
                // stored point is read here rather than after first paint.
                positionMs = resumePositionMs(request),
                durationMs = 0,
            )
            loadMetadata(request)
            return
        }

        val rendition = PlaybackPolicy.openingRendition(
            info.streams,
            container.settings.value.videoQuality,
        )
        if (rendition == null) {
            fail(CinemacoreError.Upstream(appContext.getString(R.string.player_no_stream)))
            loadMetadata(request)
            return
        }

        val start = resumePositionMs(request)
        state = state.copy(
            webUrl = null,
            rendition = rendition,
            resumePositionMs = start,
            isBuffering = true,
        )
        prepare(Uri.parse(rendition.url), rendition, start, playWhenReady = true)
        loadMetadata(request)
        applyDefaultSubtitle(request)
        hydrateCommunitySubtitles(request)
    }

    /**
     * A second caption source, so the picker always offers community tracks —
     * whatever the provider returned.
     *
     * It runs even when the provider published captions of its own: those are
     * different files timed to different releases, and the viewer is the one who
     * can tell which matches their copy. The only reason to skip is a community
     * track already in the list.
     *
     * It never blocks playback and reports its own outcome, so the picker can
     * say "none available" and offer a retry instead of silently showing a short
     * list.
     */
    private fun hydrateCommunitySubtitles(request: PlaybackRequest) {
        if (state.subtitles.any { it.provider == SubtitleProvider.COMMUNITY }) {
            state = state.copy(subtitleAvailability = SubtitleAvailability.AVAILABLE)
            return
        }
        viewModelScope.launch {
            state = state.copy(subtitleAvailability = SubtitleAvailability.LOADING)
            val subject = state.subject
            val lookup = FreeSubtitleRequest(
                title = subject?.title ?: request.title,
                year = subject?.year,
                isSeries = request.isSeries || request.season != null,
                season = request.season,
                episode = request.episode,
                language = container.settings.value.preferredLanguage.takeIf { it.isNotBlank() },
            )
            val tracks = try {
                freeSubtitles.tracks(lookup)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                emptyList()
            }
            // The item, the episode and the viewer's own choice can all have
            // moved on while the search was in flight.
            if (state.request != request || state.webUrl != null) return@launch
            if (tracks.isEmpty()) {
                state = state.copy(subtitleAvailability = SubtitleAvailability.UNAVAILABLE)
                return@launch
            }
            // Merged, not replaced: a track the viewer already picked, or one
            // picked while this ran, keeps its place at the top of the list.
            state = state.copy(
                subtitles = SubtitleTracks.merging(state.subtitles, tracks),
                subtitleAvailability = SubtitleAvailability.AVAILABLE,
            )
            if (!subtitleChosen) applyDefaultSubtitle(request)
        }
    }

    /**
     * Starts on a sensible track instead of "off": English first, and on a
     * numbered episode the community file, which is keyed to that episode
     * rather than to the title's first upload.
     */
    private fun applyDefaultSubtitle(request: PlaybackRequest) {
        if (subtitleChosen || state.webUrl != null) return
        val track = SubtitleTracks.defaultTrack(
            tracks = state.subtitles,
            isOriginalAudio = isOriginalAudio(),
            chosen = null,
            prefersCommunity = request.episode != null,
            language = preferredSubtitleLanguage,
            locked = container.settings.value.lockSubtitleLanguage,
        ) ?: return
        if (state.selectedSubtitle?.url == track.url) return
        applySubtitle(track)
    }

    /// The viewer's caption language, when one is set and not blank.
    private val preferredSubtitleLanguage: String?
        get() = container.settings.value.preferredLanguage.takeIf { it.isNotBlank() }

    /// The display name of the preferred caption language, for the picker.
    val subtitleLanguageName: String?
        get() = preferredSubtitleLanguage?.let { SubtitleLanguages.named(it)?.name ?: it }

    /** The current subject speaks the viewer's own language, so captions are optional. */
    private fun isOriginalAudio(): Boolean {
        val dubs = state.dubs
        if (dubs.isEmpty()) return true
        return dubs.firstOrNull { it.subjectId == state.request.subjectId }?.isOriginal ?: true
    }

    /**
     * The finished download for exactly this episode, if there is one.
     *
     * The queue holds at most one entry per episode and quality, so the first
     * completed match is the only sensible pick. Only direct files qualify: a
     * saved manifest is not something the native player can open from disk.
     */
    private fun downloadedCopy(request: PlaybackRequest): DownloadItem? =
        container.downloads.items.value.firstOrNull { item ->
            item.status == DownloadStatus.COMPLETED &&
                item.container.isDirectDownload &&
                item.subjectId == request.subjectId &&
                item.season == request.season &&
                item.episode == request.episode &&
                container.downloads.fileFor(item).let { it.exists() && it.length() > 0 }
        }

    /**
     * A download whose committed prefix already contains its metadata.
     *
     * Only a running download qualifies: the reader parks at the committed end
     * until more bytes arrive, so a paused item would look like a finished file
     * that ends early.
     */
    private fun inProgressCopy(request: PlaybackRequest): DownloadItem? =
        container.downloads.items.value.firstOrNull { item ->
            item.status == DownloadStatus.DOWNLOADING &&
                item.container.isDirectDownload &&
                item.subjectId == request.subjectId &&
                item.season == request.season &&
                item.episode == request.episode &&
                ProgressivePlayback.isReady(container.downloads.partFileFor(item))
        }

    private fun playProgressive(item: DownloadItem, request: PlaybackRequest) {
        val start = resumePositionMs(request)
        val localSubtitles = item.subtitles.map { subtitle ->
            SubtitleTrack(
                language = subtitle.language,
                url = Uri.fromFile(
                    File(container.downloads.downloadsDir(), subtitle.fileName),
                ).toString(),
                format = subtitle.format,
            )
        }
        state = state.copy(
            loadState = LoadState.Loaded(PlayInfo(streams = emptyList())),
            streams = emptyList(),
            subtitles = localSubtitles,
            webUrl = null,
            rendition = null,
            localMedia = true,
            localQuality = item.quality,
            resumePositionMs = start,
            isBuffering = true,
        )
        val complete = {
            container.downloads.items.value
                .firstOrNull { it.id == item.id }
                ?.status == DownloadStatus.COMPLETED
        }
        prepare(
            uri = Uri.fromFile(container.downloads.partFileFor(item)),
            rendition = null,
            startPositionMs = start,
            playWhenReady = true,
            dataSourceFactory = GrowingFileDataSource.Factory(complete),
        )
        loadMetadata(request)
    }

    /**
     * A prefix that stopped growing (paused, failed, or a server that stopped
     * answering) hands the viewer the network copy from where they were, rather
     * than an error for a title that still plays.
     */
    private fun fallbackFromProgressive() {
        ignoresProgressive = true
        isPlayingProgressive = false
        val position = player.currentPosition.coerceAtLeast(0)
        open(
            state.request.copy(
                startPositionMs = position.takeIf { it > 0 },
            ),
        )
        state = state.copy(notice = appContext.getString(R.string.player_progressive_fallback))
    }

    private fun playLocal(
        uri: Uri,
        request: PlaybackRequest,
        download: DownloadItem? = null,
    ) {
        val start = resumePositionMs(request)
        val localSubtitles = download?.subtitles.orEmpty().map { subtitle ->
            SubtitleTrack(
                language = subtitle.language,
                url = Uri.fromFile(
                    File(container.downloads.downloadsDir(), subtitle.fileName),
                ).toString(),
                format = subtitle.format,
            )
        }
        state = state.copy(
            loadState = LoadState.Loaded(PlayInfo(streams = emptyList())),
            streams = emptyList(),
            subtitles = localSubtitles,
            webUrl = null,
            rendition = null,
            localMedia = true,
            localQuality = download?.quality,
            resumePositionMs = start,
            isBuffering = true,
        )
        prepare(uri, rendition = null, startPositionMs = start, playWhenReady = true)
        loadMetadata(request)
    }

    private fun loadMetadata(request: PlaybackRequest) {
        viewModelScope.launch {
            val subject = try {
                container.repository.detail(request.subjectId)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                null
            }
            if (state.request.subjectId != request.subjectId) return@launch
            if (subject != null) {
                state = state.copy(subject = subject, dubs = subject.dubOptions)
            }
        }
        if (request.isSeries || request.season != null) {
            viewModelScope.launch {
                val seasons = try {
                    container.repository.seasons(request.subjectId)
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (error: Exception) {
                    null
                }
                if (state.request.subjectId != request.subjectId) return@launch
                if (seasons != null) state = state.copy(seasons = seasons)
            }
        }
    }

    private fun prepare(
        uri: Uri,
        rendition: StreamRendition?,
        startPositionMs: Long,
        playWhenReady: Boolean,
        dataSourceFactory: DataSource.Factory? = null,
    ) {
        activeUri = uri
        activeRendition = rendition
        activeDataSourceFactory = dataSourceFactory
        isPlayingProgressive = dataSourceFactory != null

        val builder = MediaItem.fromUri(uri).buildUpon()
            .setMediaMetadata(
                MediaMetadata.Builder()
                    .setTitle(state.request.displayTitle)
                    .build(),
            )
        when (rendition?.container) {
            MediaContainer.HLS -> builder.setMimeType(MimeTypes.APPLICATION_M3U8)
            MediaContainer.DASH -> builder.setMimeType(MimeTypes.APPLICATION_MPD)
            else -> Unit
        }
        // The track is deliberately not mounted on the item: Media3 decides when
        // a cue is on screen and cannot be told to shift it, so the overlay in
        // PlayerScreen draws the cues from `subtitleDocument` instead.

        val baseDataSource = OkHttpDataSource.Factory(container.okHttp).apply {
            val headers = buildMap {
                rendition?.cookie
                    ?.takeIf { it.isNotBlank() }
                    ?.let { put("Cookie", it) }
                rendition?.referer
                    ?.takeIf { it.isNotBlank() }
                    ?.let { put("Referer", it) }
            }
            if (headers.isNotEmpty()) setDefaultRequestProperties(headers)
        }
        // The container factory only knows HTTP. Downloads and side-loaded
        // subtitles are file URIs, so route through DefaultDataSource.
        val dataSource = dataSourceFactory
            ?: DefaultDataSource.Factory(container.context, baseDataSource)
        val mediaSource = DefaultMediaSourceFactory(dataSource)
            .createMediaSource(builder.build())

        player.setMediaSource(mediaSource, startPositionMs.coerceAtLeast(0))
        player.playbackParameters = PlaybackParameters(state.speed)
        player.prepare()
        player.playWhenReady = playWhenReady
    }

    private fun reprepare() {
        val uri = activeUri ?: return
        val start = player.currentPosition.coerceAtLeast(0)
        val play = player.playWhenReady || player.isPlaying
        prepare(uri, activeRendition, start, play, activeDataSourceFactory)
    }

    private fun resumePositionMs(request: PlaybackRequest): Long {
        request.startPositionMs?.let { return it.coerceAtLeast(0) }
        val point = container.library.resumeFor(
            subjectId = request.subjectId,
            season = request.season,
            episode = request.episode,
        ) ?: return 0
        val position = point.positionMs
        val duration = point.durationMs
        return if (
            position >= RESUME_MIN_POSITION_MS &&
            (duration <= 0 || position < duration - RESUME_END_GUARD_MS)
        ) {
            position
        } else {
            0
        }
    }

    private fun handleEnded() {
        if (!state.autoPlayNext) return
        val next = nextEpisode() ?: return
        open(
            state.request.copy(
                season = next.season,
                episode = next.number,
                episodeTitle = next.displayTitle,
                downloadId = null,
                localFilePath = null,
                startPositionMs = null,
            ),
        )
    }

    private fun nextEpisode(): Episode? {
        val seasons = state.seasons
        if (seasons.isEmpty()) return null
        val currentSeason = state.request.season ?: seasons.first().number
        val season = seasons.firstOrNull { it.number == currentSeason } ?: return null
        val currentEpisode = state.request.episode
        if (currentEpisode != null) {
            val index = season.episodes.indexOfFirst { it.number == currentEpisode }
            if (index >= 0 && index < season.episodes.lastIndex) {
                return season.episodes[index + 1]
            }
        }
        return seasons
            .firstOrNull { it.number > currentSeason }
            ?.episodes
            ?.firstOrNull()
    }

    private fun fail(error: CinemacoreError) {
        record(Feature.PLAYBACK, FeatureEvent.Kind.FAILED)
        state = state.copy(
            loadState = LoadState.Failed(error),
            isBuffering = false,
            isPlaying = false,
        )
    }

    /**
     * Fire-and-forget by design: recording must never delay a frame or turn a
     * playback error into a second one.
     */
    private fun record(feature: Feature, kind: FeatureEvent.Kind, detail: String? = null) {
        viewModelScope.launch {
            runCatching { container.features.record(feature, kind, detail) }
        }
    }

    override fun onCleared() {
        player.removeListener(listener)
        loadJob?.cancel()
        progressJob?.cancel()
        settingsJob?.cancel()
        skipJob?.cancel()
        unlockJob?.cancel()
        super.onCleared()
    }

    companion object {
        const val MIN_SPEED = 0.25f
        const val MAX_SPEED = 4f
        const val SKIP_STEP_MS = 10_000L
        val SPEED_OPTIONS = listOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 2f)

        private const val PROGRESS_POLL_MS = 500L
        // Four times a second, matching the iOS player's cue observer: a cue
        // shorter than this would be skipped by a slower tick.
        private const val CUE_TICK_MS = 250L
        private const val RECORD_INTERVAL_MS = 10_000L
        private const val RESUME_MIN_POSITION_MS = 5_000L
        private const val WEB_RECORD_INTERVAL_MS = 5_000L
        private const val RESUME_END_GUARD_MS = 10_000L
        private const val SKIP_PILL_MS = 700L
        private const val UNLOCK_HINT_MS = 3_000L

        fun formatTime(milliseconds: Long): String {
            val totalSeconds = (milliseconds / 1000).coerceAtLeast(0)
            val hours = totalSeconds / 3600
            val minutes = (totalSeconds % 3600) / 60
            val seconds = totalSeconds % 60
            return if (hours > 0) {
                String.format(Locale.US, "%d:%02d:%02d", hours, minutes, seconds)
            } else {
                String.format(Locale.US, "%d:%02d", minutes, seconds)
            }
        }

        fun formatSpeed(speed: Float): String =
            if (speed % 1f == 0f) speed.toInt().toString() else speed.toString()

        fun factory(
            container: AppContainer,
            request: PlaybackRequest,
        ): ViewModelProvider.Factory = object : ViewModelProvider.Factory {
            @Suppress("UNCHECKED_CAST")
            override fun <T : ViewModel> create(modelClass: Class<T>): T =
                PlayerViewModel(container, request) as T
        }
    }
}
