package com.cinemacore.app.data

import com.cinemacore.app.domain.CinemacoreError
import com.cinemacore.app.domain.ResourceDetector
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request

/**
 * On-device Thenkiri resource detector: searches WordPress posts and extracts
 * DownloadWella gate page URLs. Matches the Go detector contract so direct mode
 * (without a gateway running `CINEMACORE_RESOURCES=thenkiri`) works out of the box.
 */
class ThenkiriDetector(
    baseClient: OkHttpClient,
    private val baseUrl: String = DEFAULT_BASE,
) {
    private val http: OkHttpClient = baseClient.newBuilder()
        .callTimeout(8, TimeUnit.SECONDS)
        .readTimeout(8, TimeUnit.SECONDS)
        .connectTimeout(8, TimeUnit.SECONDS)
        .build()

    private val json = Json { ignoreUnknownKeys = true }
    private val cacheMutex = Mutex()
    private val cache = LinkedHashMap<String, CacheEntry>()

    @Serializable
    private data class WPPost(
        val id: Int = 0,
        val link: String = "",
        val title: WPTitle = WPTitle(),
    )

    @Serializable
    private data class WPTitle(val rendered: String = "")

    private data class CacheEntry(
        val items: List<ResourceDetector>,
        val expiresAtMs: Long,
    )

    suspend fun find(
        title: String,
        year: Int? = null,
        season: Int? = null,
        episode: Int? = null,
    ): List<ResourceDetector> = withContext(Dispatchers.IO) {
        val trimmed = title.trim()
        if (trimmed.isEmpty()) return@withContext emptyList()

        val yearVal = year ?: 0
        val seasonVal = season ?: 0
        val episodeVal = episode ?: 0
        val key = "${normalize(trimmed)}|$yearVal|$seasonVal|$episodeVal"
        cacheMutex.withLock {
            val entry = cache[key]
            if (entry != null && System.currentTimeMillis() < entry.expiresAtMs) {
                return@withContext entry.items
            }
            cache.remove(key)
        }

        val posts = if (seasonVal > 0) {
            search("$trimmed Season $seasonVal").ifEmpty { search(trimmed) }
        } else {
            search(trimmed)
        }
        val out = mutableListOf<ResourceDetector>()
        val seen = HashSet<String>()
        var postChecked = 0
        var postFailures = 0
        var firstError: Throwable? = null

        for (post in posts) {
            if (out.size >= MAX_RESULTS) break
            val (name, postYear) = splitPostTitle(post.title.rendered)
            if (!titleMatches(name, trimmed)) continue
            if (seasonVal == 0 && episodeVal == 0 && yearVal > 0 && postYear > 0 && yearVal != postYear) continue
            if (post.link.isBlank()) continue

            postChecked++
            val page = try {
                fetchText(post.link)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Throwable) {
                postFailures++
                if (firstError == null) firstError = error
                continue
            }

            for (gate in gateLinks(page)) {
                if (out.size >= MAX_RESULTS) break
                val item = toResource(gate, seasonVal, episodeVal) ?: continue
                if (seen.add(item.resourceId)) {
                    out += item
                }
            }
        }

        if (out.isEmpty() && postFailures > 0) {
            if (postFailures == postChecked && firstError != null) {
                throw firstError
            }
            // Partial failure: return empty without poisoning the cache.
            return@withContext emptyList()
        }

        cacheMutex.withLock {
            if (cache.size >= CACHE_MAX) {
                cache.entries.iterator().let { if (it.hasNext()) { it.next(); it.remove() } }
            }
            cache[key] = CacheEntry(out.toList(), System.currentTimeMillis() + CACHE_TTL_MS)
        }
        out
    }

    private suspend fun search(title: String): List<WPPost> {
        val url = (baseUrl.trimEnd('/') + "/wp-json/wp/v2/posts").toHttpUrlOrNull()
            ?.newBuilder()
            ?.addQueryParameter("search", title)
            ?.addQueryParameter("per_page", MAX_POSTS.toString())
            ?.addQueryParameter("_fields", "id,link,title,date")
            ?.build()
            ?: throw CinemacoreError.BadURL("Invalid resource search URL.")
        val raw = fetchText(url.toString())
        return try {
            json.decodeFromString<List<WPPost>>(raw)
        } catch (_: Throwable) {
            throw CinemacoreError.Decoding("Could not read download search results.")
        }
    }

    private suspend fun fetchText(url: String): String {
        for (attempt in 0..1) {
            val request = Request.Builder()
                .url(url)
                .header("User-Agent", USER_AGENT)
                .build()
            val response = try {
                http.newCall(request).execute()
            } catch (_: IOException) {
                throw CinemacoreError.Upstream("Could not reach the download source.")
            }
            response.use { res ->
                if ((res.code == 429 || res.code == 403) && attempt == 0) {
                    delay(1_000L)
                    return@use
                }
                if (!res.isSuccessful) {
                    throw CinemacoreError.Http(res.code, null, "Download source returned ${res.code}.")
                }
                val bytes = res.body?.byteStream()?.use { input ->
                    val buf = ByteArray(PAGE_LIMIT)
                    var total = 0
                    while (total < PAGE_LIMIT) {
                        val read = input.read(buf, total, PAGE_LIMIT - total)
                        if (read <= 0) break
                        total += read
                    }
                    buf.copyOf(total)
                } ?: ByteArray(0)
                return String(bytes, Charsets.UTF_8)
            }
        }
        throw CinemacoreError.Upstream("Download source refused the request.")
    }

    companion object {
        const val PROVIDER_ID = "thenkiri"
        private const val DEFAULT_BASE = "https://thenkiri.com"
        private const val USER_AGENT = "Mozilla/5.0"
        private const val MAX_POSTS = 10
        private const val MAX_RESULTS = 20
        private const val PAGE_LIMIT = 300_000
        private const val CACHE_TTL_MS = 10 * 60 * 1000L
        private const val CACHE_MAX = 64

        private val anchorRe = Regex("""(?is)<a\b[^>]*\bhref\s*=\s*"([^"]+)"""")
        private val titleYearRe = Regex("""\((\d{4})\)""")
        private val qualityRe = Regex("""(?i)\b(2160p|1080p|720p|480p|360p)\b""")
        private val episodeRe = Regex("""(?i)(?:^|[^a-z0-9])s(\d{1,2})[ ._-]?e(\d{1,3})(?:[^0-9]|$)""")
        private val nonAlnumRe = Regex("""[^a-z0-9 ]+""")
        private val spaceRe = Regex("""\s+""")
        private val noiseRe = Regex(
            """(?i)\b(?:season\s+\d+(?:\s*[-–]\s*\d+)?|s\d{1,2}(?:\s*e\d{1,3})?|episode\s+\d+|ep\s*\d+|complete(?:\s+series|\s+season)?|full\s+movie|series|movie|hindi\s+dubbed|dual\s+audio|web\s*-?rip|web\s*-?dl|blu\s*-?ray|hdrip|hdcam)\b.*$""",
        )

        fun splitPostTitle(rendered: String): Pair<String, Int> {
            var text = unescape(rendered)
            val pipe = text.indexOf('|')
            if (pipe >= 0) text = text.substring(0, pipe)
            text = text.trim()
            val match = titleYearRe.find(text)
            val year = match?.groupValues?.get(1)?.toIntOrNull() ?: 0
            if (match != null) {
                text = titleYearRe.replace(text, "").trim()
            }
            return text to year
        }

        fun titleMatches(postName: String, reqTitle: String): Boolean {
            val p = normalize(postName)
            val q = normalize(reqTitle)
            if (p.isEmpty() || q.isEmpty() || p == q) return true
            val pClean = noiseRe.replace(p, "").trim()
            val qClean = noiseRe.replace(q, "").trim()
            return pClean == qClean
        }

        fun normalize(value: String): String =
            spaceRe.replace(nonAlnumRe.replace(value.lowercase(), " "), " ").trim()

        fun gateLinks(page: String): List<String> {
            val seen = LinkedHashSet<String>()
            for (match in anchorRe.findAll(page)) {
                val raw = unescape(match.groupValues[1]).trim()
                val parsed = raw.toHttpUrlOrNull() ?: continue
                val host = parsed.host.lowercase()
                if (host != "downloadwella.com" && !host.endsWith(".downloadwella.com")) continue
                if (!parsed.encodedPath.lowercase().endsWith(".html")) continue
                val clean = parsed.newBuilder().query(null).fragment(null).build().toString()
                seen.add(clean)
            }
            return seen.toList()
        }

        fun parseEpisode(file: String): Triple<Int, Int, Boolean> {
            val match = episodeRe.find(file) ?: return Triple(0, 0, false)
            val s = match.groupValues[1].toIntOrNull() ?: return Triple(0, 0, false)
            val e = match.groupValues[2].toIntOrNull() ?: return Triple(0, 0, false)
            return Triple(s, e, true)
        }

        private fun toResource(gate: String, reqSeason: Int, reqEpisode: Int): ResourceDetector? {
            val url = gate.toHttpUrlOrNull() ?: return null
            val path = url.encodedPath
            val file = path.substringAfterLast('/').removeSuffix(".html")
            if (file.isEmpty()) return null
            val (season, episode, hasEp) = parseEpisode(file)
            if (reqSeason > 0 && (!hasEp || season != reqSeason)) return null
            if (reqEpisode > 0 && (!hasEp || episode != reqEpisode)) return null
            val quality = qualityRe.find(file)?.groupValues?.get(1)?.lowercase()
            return ResourceDetector(
                resourceId = "$PROVIDER_ID:${path.trimStart('/')}",
                name = file,
                provider = PROVIDER_ID,
                kind = "download",
                url = gate,
                quality = quality,
                size = null,
                season = if (hasEp) season else null,
                episode = if (hasEp) episode else null,
            )
        }

        private fun unescape(text: String): String = text
            .replace("&amp;", "&")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace("&#038;", "&")
            .replace("&#8211;", "-")
            .replace("&#8217;", "'")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
    }
}
