package com.cinemacore.app.domain

/**
 * The catalog boundary every screen talks to.
 *
 * Implementations: the gateway, direct StreamHype/TMDB, and the bundled demo
 * catalog. Screen code does not know which one it has.
 */
interface CatalogRepository {
    val sourceName: String
    val isLive: Boolean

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
}
