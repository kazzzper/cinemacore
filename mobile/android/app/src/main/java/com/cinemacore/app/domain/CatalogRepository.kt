package com.cinemacore.app.domain

/**
 * The catalog boundary every screen talks to.
 *
 * Implementations: the gateway, direct MovieBox, direct StreamHype/TMDB, and
 * the unavailable catalog used when offline. Screen code does not know which
 * one it has.
 */
interface CatalogRepository {
    val sourceName: String

    suspend fun home(): Page
    suspend fun search(query: String): List<Subject>
    suspend fun detail(id: String): Subject
    suspend fun seasons(subjectId: String): List<Season>
    suspend fun play(subjectId: String, season: Int?, episode: Int?): PlayInfo
    suspend fun suggestions(query: String): List<String>

    /**
     * Titles the source groups with one. Empty is a real answer that hides the
     * rail, so a source without relations needs no special case.
     */
    suspend fun related(subjectId: String): List<Subject> = emptyList()

    /**
     * One page of the source's ranked list. An empty category asks for the
     * source's default one.
     *
     * Sources that publish no ranked list answer with an empty page, so no
     * screen has to special-case a feature the source lacks.
     */
    suspend fun rankings(category: String, page: Int = 1): Ranking = Ranking(category)

    /** Words the source is trending now. An empty list hides the block. */
    suspend fun hotSearches(): List<String> = emptyList()

    /** Curated discovery list. An empty list hides the home rail. */
    suspend fun discovery(): List<Subject> = emptyList()

    /** Provider caption search by free text. Empty hides the picker field. */
    suspend fun searchSubtitles(query: String): List<CaptionHit> = emptyList()

    /** The provider's filter chip schema. */
    suspend fun filters(subjectType: Int): List<FilterGroup> = emptyList()

    /** Narrow the loaded catalogue by a genre/year pair. */
    suspend fun browse(selection: FilterSelection): List<Subject> {
        val page = home()
        val seen = HashSet<String>()
        return page.sections.flatMap { it.items }
            .filter { it.id.isNotEmpty() && seen.add(it.id) && FilterMatcher.matches(it, selection) }
            .sortedBy { it.title }
    }

    /** One cast member with their credited titles. */
    suspend fun person(name: String): Person = Person(name = name)

    /** T-070: Live TV add-on routes; empty when the add-on flag is off. */
    suspend fun liveCountries(): List<LiveCountry> = emptyList()

    suspend fun liveChannels(countryCode: String, page: Int): LiveChannelPage =
        LiveChannelPage(page = page)

    /** T-068: one row per streaming service the catalogue exposes; empty rows hidden. */
    suspend fun ott(): List<Section> = emptyList()

    /**
     * Opt-in resource detectors: download gate pages for a title. Empty hides
     * the downloads block; the gate is resolved on the device at download time.
     */
    val supportsResourceDetectors: Boolean
        get() = false

    suspend fun resourceDetectors(
        title: String,
        year: Int?,
        season: Int?,
        episode: Int?,
    ): List<ResourceDetector> = emptyList()
}
