package com.cinemacore.app.data

import com.cinemacore.app.data.api.apis.BrowseApi
import com.cinemacore.app.data.api.apis.SystemApi
import com.cinemacore.app.data.api.apis.TitleApi
import com.cinemacore.app.data.api.models.Page as WirePage
import com.cinemacore.app.data.api.models.PlayInfo as WirePlayInfo
import com.cinemacore.app.data.api.models.Seasons200Response
import com.cinemacore.app.data.api.models.Subject as WireSubject
import com.cinemacore.app.domain.CatalogRepository
import com.cinemacore.app.domain.CinemacoreError
import com.cinemacore.app.domain.Page
import com.cinemacore.app.domain.PlayInfo
import com.cinemacore.app.domain.Ranking
import com.cinemacore.app.domain.RankingCategory
import com.cinemacore.app.domain.Season
import com.cinemacore.app.domain.Subject
import java.io.IOException
import java.net.SocketTimeoutException
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.SerializationException
import kotlinx.serialization.Serializable
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import retrofit2.Response
import retrofit2.Retrofit
import retrofit2.converter.kotlinx.serialization.asConverterFactory

/**
 * The gateway client. All MovieBox traffic on Android goes through the Go
 * gateway; the direct iOS signing/session path is deliberately not ported.
 */
class GatewayCatalogRepository(
    baseUrl: String,
    okHttpClient: OkHttpClient,
) : CatalogRepository {
    private val normalizedBase = normalizeBaseUrl(baseUrl)
    private val json = Json {
        ignoreUnknownKeys = true
        isLenient = true
        explicitNulls = false
        coerceInputValues = true
    }
    private val retrofit = Retrofit.Builder()
        .baseUrl(normalizedBase)
        .client(okHttpClient)
        .addConverterFactory(json.asConverterFactory("application/json".toMediaType()))
        .build()

    private val http = okHttpClient
    private val browse: BrowseApi = retrofit.create(BrowseApi::class.java)
    private val title: TitleApi = retrofit.create(TitleApi::class.java)
    private val system: SystemApi = retrofit.create(SystemApi::class.java)

    override val sourceName: String
        get() = runCatching { java.net.URI(normalizedBase).host }.getOrNull() ?: normalizedBase

    override suspend fun home(): Page = call { browse.home() }.let(ApiMappers::page)

    override suspend fun search(query: String): List<Subject> {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return emptyList()
        return call { browse.search(trimmed) }.items.map(ApiMappers::subject)
    }

    override suspend fun detail(id: String): Subject =
        call { title.detail(id) }.let(ApiMappers::subject)

    override suspend fun seasons(subjectId: String): List<Season> =
        call { title.seasons(subjectId) }.seasons.let(ApiMappers::seasons)

    override suspend fun related(subjectId: String): List<Subject> =
        call { title.related(subjectId) }.items.map(ApiMappers::subject)

    override suspend fun rankings(category: String, page: Int): Ranking {
        val response = call {
            browse.rankings(category = category.ifEmpty { null }, page = page)
        }
        return Ranking(
            category = response.category,
            categories = response.categories.map { RankingCategory(it.id, it.title) },
            items = response.items.map(ApiMappers::subject),
        )
    }

    override suspend fun hotSearches(): List<String> =
        call { browse.trendingSearches() }.items

    override suspend fun discovery(): List<Subject> = rawGet<SubjectItems>("/v1/discovery").items

    override val supportsResourceDetectors: Boolean = true

    override suspend fun resourceDetectors(
        title: String,
        year: Int?,
        season: Int?,
        episode: Int?,
    ): List<com.cinemacore.app.domain.ResourceDetector> {
        val trimmed = title.trim()
        if (trimmed.isEmpty()) return emptyList()
        val parts = mutableListOf("title=" + java.net.URLEncoder.encode(trimmed, "UTF-8"))
        year?.takeIf { it > 0 }?.let { parts += "year=$it" }
        season?.takeIf { it > 0 }?.let { parts += "season=$it" }
        episode?.takeIf { it > 0 }?.let { parts += "episode=$it" }
        return rawGet<ResourceItems>("/v1/resources?" + parts.joinToString("&")).items
    }

    @Serializable
    private data class ResourceItems(
        val items: List<com.cinemacore.app.domain.ResourceDetector> = emptyList(),
    )

    override suspend fun searchSubtitles(query: String): List<com.cinemacore.app.domain.CaptionHit> {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return emptyList()
        val encoded = java.net.URLEncoder.encode(trimmed, "UTF-8")
        return rawGet<CaptionItems>("/v1/subtitles/search?q=$encoded").items
    }

    override suspend fun filters(subjectType: Int): List<com.cinemacore.app.domain.FilterGroup> =
        rawGet<FilterGroups>("/v1/filters?subjectType=$subjectType").groups

    override suspend fun browse(selection: com.cinemacore.app.domain.FilterSelection): List<Subject> {
        val parts = buildList {
            if (selection.genre.isNotEmpty()) add("genre=" + java.net.URLEncoder.encode(selection.genre, "UTF-8"))
            if (selection.year.isNotEmpty()) add("year=" + java.net.URLEncoder.encode(selection.year, "UTF-8"))
        }
        val query = if (parts.isEmpty()) "" else "?" + parts.joinToString("&")
        return rawGet<SubjectItems>("/v1/browse$query").items
    }

    override suspend fun person(name: String): com.cinemacore.app.domain.Person {
        val trimmed = name.trim()
        if (trimmed.isEmpty()) return com.cinemacore.app.domain.Person(name = name)
        val encoded = java.net.URLEncoder.encode(trimmed, "UTF-8")
        return rawGet("/v1/person?name=$encoded")
    }

    @Serializable
    private data class SubjectItems(val items: List<Subject> = emptyList())

    @Serializable
    private data class CaptionItems(val items: List<com.cinemacore.app.domain.CaptionHit> = emptyList())

    @Serializable
    private data class FilterGroups(val groups: List<com.cinemacore.app.domain.FilterGroup> = emptyList())

    override suspend fun liveCountries(): List<com.cinemacore.app.domain.LiveCountry> =
        rawGet<LiveCountries>("/v1/addons/live/countries").items

    override suspend fun liveChannels(
        countryCode: String,
        page: Int,
    ): com.cinemacore.app.domain.LiveChannelPage {
        val encoded = java.net.URLEncoder.encode(countryCode.trim().uppercase(), "UTF-8")
        return rawGet("/v1/addons/live/channels?country=$encoded&page=$page")
    }

    @Serializable
    private data class LiveCountries(val items: List<com.cinemacore.app.domain.LiveCountry> = emptyList())

    private suspend inline fun <reified T> rawGet(path: String): T = withContext(kotlinx.coroutines.Dispatchers.IO) {
        val request = okhttp3.Request.Builder().url(normalizedBase.trimEnd('/') + path).build()
        try {
            http.newCall(request).execute().use { response ->
                val body = response.body?.string().orEmpty()
                if (!response.isSuccessful) {
                    val message = runCatching { json.parseToJsonElement(body).jsonObject }
                        .getOrNull()?.get("message")?.jsonPrimitive?.contentOrNull
                    if (response.code == 403 || response.code == 451) {
                        throw CinemacoreError.Locked(message ?: "Not available in this region")
                    }
                    throw CinemacoreError.Http(response.code, null, message)
                }
                json.decodeFromString<T>(body)
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: CinemacoreError) {
            throw error
        } catch (error: SocketTimeoutException) {
            throw CinemacoreError.TimedOut
        } catch (error: IOException) {
            throw CinemacoreError.Offline
        } catch (error: Exception) {
            throw CinemacoreError.Decoding(error.message)
        }
    }

    override suspend fun play(
        subjectId: String,
        season: Int?,
        episode: Int?,
    ): PlayInfo = call { title.play(subjectId, season, episode) }.let(ApiMappers::playInfo)

    override suspend fun suggestions(query: String): List<String> {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return emptyList()
        return call { browse.searchSuggestions(trimmed) }.items
    }

    suspend fun version(): String = call { system.version() }.version

    private suspend fun <T> call(block: suspend () -> Response<T>): T {
        try {
            val response = block()
            if (!response.isSuccessful) throw errorFor(response)
            return response.body() ?: throw CinemacoreError.Decoding("Empty response body.")
        } catch (error: CinemacoreError) {
            throw error
        } catch (error: CancellationException) {
            throw error
        } catch (error: SocketTimeoutException) {
            throw CinemacoreError.TimedOut
        } catch (error: SerializationException) {
            throw CinemacoreError.Decoding(error.message)
        } catch (error: IOException) {
            throw CinemacoreError.Offline
        } catch (error: Exception) {
            throw CinemacoreError.Unknown(error.message)
        }
    }

    private fun errorFor(response: Response<*>): CinemacoreError {
        val raw = runCatching { response.errorBody()?.string() }.getOrNull()
        val body = raw?.let {
            runCatching { json.parseToJsonElement(it).jsonObject }.getOrNull()
        }
        val code = body?.get("code")?.jsonPrimitive?.contentOrNull
        val message = body?.get("message")?.jsonPrimitive?.contentOrNull
        return when (response.code()) {
            404 -> CinemacoreError.NotFound
            else -> CinemacoreError.Http(response.code(), code, message)
        }
    }

    companion object {
        fun normalizeBaseUrl(raw: String): String {
            val withScheme = raw.trim().ifEmpty { "http://10.0.2.2:8080" }
                .let { if (it.startsWith("http://") || it.startsWith("https://")) it else "http://$it" }
            return withScheme.trimEnd('/') + "/"
        }

        fun defaultClient(): OkHttpClient = OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(30, TimeUnit.SECONDS)
            .writeTimeout(30, TimeUnit.SECONDS)
            .build()
    }
}

private val kotlinx.serialization.json.JsonPrimitive.contentOrNull: String?
    get() = runCatching { content }.getOrNull()
