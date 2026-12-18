package com.cinemacore.app.data

import com.cinemacore.app.domain.CatalogRepository
import com.cinemacore.app.domain.CinemacoreError
import com.cinemacore.app.domain.Season
import com.cinemacore.app.domain.Page
import com.cinemacore.app.domain.PlayInfo
import com.cinemacore.app.domain.Subject

/**
 * The catalog shown when no source can answer.
 *
 * Every read fails with the same error, so screens show the offline state and
 * a way to reach Downloads instead of sample data.
 */
class UnavailableCatalogRepository(
    private val error: CinemacoreError = CinemacoreError.Offline,
) : CatalogRepository {
    override val sourceName: String = "Unavailable"

    override suspend fun home(): Page = throw error
    override suspend fun search(query: String): List<Subject> = throw error
    override suspend fun detail(id: String): Subject = throw error
    override suspend fun seasons(subjectId: String): List<Season> = throw error
    override suspend fun play(subjectId: String, season: Int?, episode: Int?): PlayInfo = throw error
    override suspend fun suggestions(query: String): List<String> = throw error
}
