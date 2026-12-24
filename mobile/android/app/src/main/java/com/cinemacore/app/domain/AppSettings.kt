package com.cinemacore.app.domain

import kotlinx.serialization.Serializable

@Serializable
enum class SourceMode {
    /** Direct to MovieBox in Kotlin. Default; needs no server. */
    BUILT_IN,

    STREAM_HYPE,

    GATEWAY,
    ;

    val label: String
        get() = when (this) {
            BUILT_IN -> "MovieBox (direct)"
            STREAM_HYPE -> "StreamHype (web)"
            GATEWAY -> "Gateway server"
        }
}

@Serializable
enum class VideoQualityPreference {
    /** The provider's own ordering, which leads with its adaptive manifest. */
    AUTO,

    /** A viewer whose device stutters on HEVC asked for the AVC copy. */
    H264_FIRST,

    RES_2160,
    RES_1080,
    RES_720,
    RES_480,
    ;

    val label: String
        get() = when (this) {
            AUTO -> "Auto"
            H264_FIRST -> "H.264 first"
            RES_2160 -> "2160p"
            RES_1080 -> "1080p"
            RES_720 -> "720p"
            RES_480 -> "480p"
        }

    /** The rung the viewer named, when they named one. */
    val resolution: Int?
        get() = when (this) {
            AUTO, H264_FIRST -> null
            RES_2160 -> 2160
            RES_1080 -> 1080
            RES_720 -> 720
            RES_480 -> 480
        }
}

@Serializable
enum class WatchlistSortKey {
    CUSTOM,
    DATE_ADDED,
    TITLE,
    YEAR,
    RATING,
    ;

    val label: String
        get() = when (this) {
            CUSTOM -> "Custom order"
            DATE_ADDED -> "Date added"
            TITLE -> "Title"
            YEAR -> "Year"
            RATING -> "Rating"
        }
}

@Serializable
enum class DownloadSortKey {
    ADDED,
    TITLE,
    STATUS,
    ;

    val label: String
        get() = when (this) {
            ADDED -> "Date added"
            TITLE -> "Title"
            STATUS -> "Status"
        }
}

@Serializable
enum class DownloadGrouping {
    NONE,
    TITLE,
    STATUS,

    /** One section per show, with its episodes in transmission order. */
    EPISODE,
    ;

    val label: String
        get() = when (this) {
            NONE -> "Ungrouped"
            TITLE -> "Group by title"
            STATUS -> "Group by status"
            EPISODE -> "Group by episode"
        }
}

@Serializable
data class AppSettings(
    val sourceMode: SourceMode = SourceMode.BUILT_IN,
    /** Empty means "use BuildConfig.DEFAULT_GATEWAY". */
    val gatewayUrl: String = "",
    val tmdbKey: String = "",
    val preferredLanguage: String = "",
    /**
     * Whether a fresh playback must start on [preferredLanguage], falling back
     * to no captions rather than to a language the viewer does not read.
     */
    val lockSubtitleLanguage: Boolean = false,
    /** Corrections keyed by title, language and source. */
    val subtitleTiming: Map<String, SubtitleTiming> = emptyMap(),
    val hiddenRails: List<String> = emptyList(),
    val railOrder: List<String> = emptyList(),
    val playbackSpeed: Float = 1f,
    val autoPlayNext: Boolean = true,
    /** Which rendition a fresh playback should start on. */
    val videoQuality: VideoQualityPreference = VideoQualityPreference.AUTO,
    val playerFillScreen: Boolean = false,
    val playerAvoidNotch: Boolean = false,
    val watchlistSortKey: WatchlistSortKey = WatchlistSortKey.DATE_ADDED,
    val watchlistSortAscending: Boolean = false,
    val downloadSortKey: DownloadSortKey = DownloadSortKey.ADDED,
    val downloadSortAscending: Boolean = false,
    val downloadGrouping: DownloadGrouping = DownloadGrouping.NONE,
    /** Items allowed to download at once (1-10, default 3). */
    val maxConcurrentDownloads: Int = DownloadTuning.DEFAULT_CONCURRENT,
    /** Parallel HTTP Range connections per file (1-32, default 10). */
    val connectionsPerFile: Int = DownloadTuning.DEFAULT_CONNECTIONS,
    /** Provider identity region (ISO-3166 alpha-2); one value feeds header, client info and timezone. */
    val providerRegion: String = ProviderRegion.DEFAULT_CODE,
    /** T-070 add-on flag, default off. Off means no tab and zero Live TV requests. */
    val liveTvEnabled: Boolean = true,
    val ottHubEnabled: Boolean = true,
    /** Opt-in resource detectors (download files from third-party sites), default off. */
    val resourceDetectorsEnabled: Boolean = false,
    val watchlistCategories: List<String> = listOf("Favorites", "Watch Tonight", "Weekend"),
    /** T-069 Stremio addon URLs installed on the device; Cinemeta is preinstalled. */
    val stremioAddonUrls: List<String> = listOf("https://v3-cinemeta.strem.io"),
    /**
     * Whether the old ungrouped default has already been replaced by the show
     * browser. Existing documents stored NONE because that was the default, not
     * because the viewer chose it.
     */
    val downloadGroupingMigrated: Boolean = false,
    /**
     * Whether the first-run walkthrough has been seen through (or skipped).
     *
     * Stored rather than inferred from an empty library: a viewer can clear
     * their watchlist without wanting the tour again.
     */
    val hasCompletedOnboarding: Boolean = false,
) {
    val effectiveGatewayUrl: String
        get() = gatewayUrl.trim().ifEmpty { DEFAULT_GATEWAY }

    val providerRegionCode: String
        get() = ProviderRegion.code(providerRegion)

    val downloadTuning: DownloadTuning
        get() = DownloadTuning(
            maxConcurrent = maxConcurrentDownloads,
            connectionsPerFile = connectionsPerFile,
        ).clamped()

    companion object {
        // Replaced by AppContainer with BuildConfig.DEFAULT_GATEWAY. Keeping a
        // constant here lets pure tests construct settings without Android.
        const val DEFAULT_GATEWAY: String = "http://10.0.2.2:8080"
    }
}

@Serializable
data class LibraryEntry(
    val subject: Subject,
    val addedAt: Long,
    val category: String? = null,
    val orderIndex: Int? = null,
)

@Serializable
data class ResumePoint(
    val subjectId: String,
    val title: String,
    val poster: String? = null,
    val season: Int? = null,
    val episode: Int? = null,
    val episodeTitle: String? = null,
    val positionMs: Long = 0,
    val durationMs: Long = 0,
    val updatedAt: Long,
) {
    val key: String
        get() = "$subjectId:${season ?: 0}:${episode ?: 0}"

    val progress: Float
        get() = if (durationMs > 0) {
            (positionMs.toDouble() / durationMs.toDouble()).toFloat().coerceIn(0f, 1f)
        } else {
            0f
        }

    /**
     * A point worth putting on Home: moved past the opening credit, and not
     * effectively finished. Mirrors the iOS `ResumePoint.isResumable`.
     */
    val isResumable: Boolean
        get() = durationMs > 0 && progress < 0.98f && positionMs > 5_000L

    val episodeLabel: String?
        get() = when {
            season != null && episode != null -> "S${season}E${episode}"
            else -> null
        }
}

@Serializable
data class LibraryData(
    val watchlist: List<LibraryEntry> = emptyList(),
    val history: List<ResumePoint> = emptyList(),
)
