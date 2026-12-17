package com.cinemacore.app.domain

import kotlinx.serialization.Serializable

/** One provider caption from a free-text search (T-063). */
@Serializable
data class CaptionHit(
    val title: String? = null,
    val lang: String = "",
    val name: String? = null,
    val url: String,
    val format: String? = null,
    val release: String? = null,
) {
    val displayName: String
        get() = listOfNotNull(name, title, release).filter { it.isNotBlank() }.joinToString(" · ")

    val subtitleTrack: SubtitleTrack
        get() = SubtitleTrack(
            language = name?.takeIf { it.isNotBlank() } ?: lang,
            url = url,
            format = format ?: "vtt",
            source = release ?: title,
            provider = SubtitleProvider.PROVIDER,
        )
}

/** One chip group from the provider's filter schema (T-067). */
@Serializable
data class FilterGroup(
    val key: String,
    val title: String,
    val values: List<String> = emptyList(),
)

/** The genre/year pair a browse request narrows by. */
data class FilterSelection(
    val genre: String = "",
    val year: String = "",
)

/** One cast member with the titles in the loaded catalogue that credit them. */
@Serializable
data class Person(
    val name: String,
    val role: String? = null,
    val avatar: String? = null,
    val titles: List<Subject> = emptyList(),
)

/** Shared chip matching for browse: unknown values match nothing, decades span ten years. */
object FilterMatcher {
    fun matches(subject: Subject, selection: FilterSelection): Boolean {
        val genre = selection.genre.trim().lowercase()
        if (genre.isNotEmpty() && genre != "all") {
            if (subject.genres.none { it.trim().lowercase() == genre }) return false
        }
        val year = selection.year.trim()
        if (year.isNotEmpty() && !year.equals("all", ignoreCase = true)) {
            val subjectYear = subject.year ?: return false
            if (year.endsWith("s")) {
                val start = year.dropLast(1).toIntOrNull() ?: return false
                if (subjectYear < start || subjectYear >= start + 10) return false
            } else {
                val wanted = year.toIntOrNull() ?: return false
                if (subjectYear != wanted) return false
            }
        }
        return true
    }
}

// MARK: - Live TV add-on

@Serializable
data class LiveCountry(
    val code: String,
    val name: String,
    val flag: String? = null,
)

@Serializable
data class LiveStream(
    val url: String,
    val type: String? = null,
    val name: String? = null,
)

@Serializable
data class LiveChannel(
    val id: String,
    val title: String,
    val country: String? = null,
    val logo: String? = null,
    val streams: List<LiveStream> = emptyList(),
) {
    /** First HLS URL; played with no MovieBox headers on third-party CDN hosts. */
    val hlsUrl: String?
        get() = streams.firstOrNull {
            it.type.equals("hls", ignoreCase = true) || it.url.lowercase().contains(".m3u8")
        }?.url
}

@Serializable
data class LiveChannelPage(
    val items: List<LiveChannel> = emptyList(),
    val page: Int = 1,
    val hasMore: Boolean = false,
    val total: Int? = null,
) {
    /** Empty page is the designed "Not available in this region" state. */
    val isEmptyRegion: Boolean
        get() = items.isEmpty() && !hasMore
}
