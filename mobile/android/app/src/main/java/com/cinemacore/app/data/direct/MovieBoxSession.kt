package com.cinemacore.app.data.direct

import java.io.IOException
import java.io.InterruptedIOException
import com.cinemacore.app.domain.ProviderRegion
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.Call
import okhttp3.Callback
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okio.Buffer

/** Typed failures at the session boundary; the repository maps these to `CinemacoreError`. */
sealed class MovieBoxSessionException(
    message: String,
    cause: Throwable? = null,
) : Exception(message, cause) {

    class NoHosts : MovieBoxSessionException("No gateway hosts configured.")

    class Http(
        val status: Int,
        val body: String? = null,
    ) : MovieBoxSessionException("The gateway answered $status.")

    class Transport(
        val timedOut: Boolean = false,
        val detail: String? = null,
        cause: Throwable? = null,
    ) : MovieBoxSessionException(detail ?: "The gateway could not be reached.", cause)

    class BadResponse : MovieBoxSessionException("The gateway response could not be read.")
}

/**
 * The signed HTTP client for the MovieBox gateway: host failover, request
 * signing, the guest token, and a small GET cache.
 *
 * A Kotlin port of the Swift actor
 * `mobile/ios/CinemacoreCore/Sources/CinemacoreCore/MovieBoxSession.swift`,
 * which mirrors `core/session/session.go`. Identity headers mirror the
 * MovieBox/4.0.02 Android client the gateway filters on; they are not cosmetic.
 *
 * @param hosts gateway host pool; schemes are optional.
 * @param http the shared OkHttp client. A derived client applies [timeoutMillis].
 * @param timeoutMillis whole-call timeout, matching the Go/Swift 20 s default.
 * @param cacheTtlMillis GET cache lifetime; 0 disables cache hits.
 * @param now milliseconds since the epoch, injectable for cache tests.
 */
class MovieBoxSession(
    private val hosts: List<String> = defaultHosts,
    http: OkHttpClient,
    timeoutMillis: Long = 20_000,
    private val cacheTtlMillis: Long = 300_000,
    private val deviceId: String = DeviceId.generate(),
    region: String = ProviderRegion.DEFAULT_CODE,
    private val now: () -> Long = { System.currentTimeMillis() },
    private val webDomains: List<String> = WEB_PLAY_DOMAINS,
    private val rawHttp: RawHttpClient = RawHttpClient(),
) {

    private data class Identity(
        val userAgent: String = "MovieBox/4.0.02 (Android 14; Pixel 6)",
        val appId: String = "4U01pxRu278GqCZKY9",
        val region: String,
        val timezone: String,
        val lang: String = "en",
        val os: String = "android",
        val appVersion: String = "4.0.02",
        val signVersion: String = "2.0",
        // `device_id` must be a 32-hex Android id: the gateway answers 406
        // "find no content" on content endpoints for IMEI-shaped 15-digit ids.
        val clientInfo: String,
    ) {
        companion object {
            fun clientInfo(deviceId: String, region: String, timezone: String): String =
                """{"device_id":"$deviceId","device_type":"android","device_brand":"google","device_model":"Pixel 6","os_version":"14","app_version":"4.0.02","lang":"en","region":"$region","timezone":"$timezone"}"""
        }
    }

    private data class Outcome(val status: Int, val data: ByteArray) {
        val bodyText: String?
            get() = if (status in 200..299) {
                null
            } else {
                String(data, 0, minOf(512, data.size), Charsets.UTF_8)
            }
    }

    private data class WireResponse(val status: Int, val data: ByteArray, val userHeader: String?)

    private data class CacheEntry(val expiresAt: Long, val data: ByteArray)

    private val identity = (ProviderRegion.resolve(region) ?: ProviderRegion.resolve(ProviderRegion.DEFAULT_CODE)!!)
        .let { resolved ->
            Identity(
                region = resolved.code,
                timezone = resolved.timezone,
                clientInfo = Identity.clientInfo(deviceId, resolved.code, resolved.timezone),
            )
        }
    private val client = http.newBuilder()
        .callTimeout(timeoutMillis, TimeUnit.MILLISECONDS)
        .build()

    // A custom host pool (tests or a loopback gateway) serves the TV routes
    // too; production uses the TV host pool from Genga-World.
    private val tvHosts: List<String> = if (hosts == defaultHosts) defaultTVHosts else hosts
    private val tvClientInfo: String = run {
        val resolved = (ProviderRegion.resolve(region) ?: ProviderRegion.resolve(ProviderRegion.DEFAULT_CODE)!!)
        """{"package_name":"com.community.mbox.tv",""" +
            """"version_name":"1.2.3.1113","version_code":50040022,"os":"android",""" +
            """"os_version":"14","install_ch":"ps","device_id":"$deviceId",""" +
            """"install_store":"ps","gaid":"","brand":"Google","model":"TV",""" +
            """"system_language":"en","net":"wifi","region":"${resolved.code}",""" +
            """"timezone":"${resolved.timezone}","sp_code":"404"}"""
    }

    private val stateLock = Any()
    private val loginLock = Mutex()

    private var token = ""
    private var hostIndex = 0
    private val cache = LinkedHashMap<String, CacheEntry>()

    // TV BFF session state: separate identity, host pool, and visitor token.
    private val tvLoginLock = Mutex()
    private var tvToken = ""
    private var tvHostIndex = 0

    /** The validated region this session stamps on the header and client info. */
    val regionCode: String get() = identity.region

    /** The current bearer token, or `""` before a guest login. */
    fun currentToken(): String = synchronized(stateLock) { token }

    /**
     * Signs and sends one request, failing over across hosts on 403/429/5xx and
     * transport failures, then re-bootstrapping the guest session once on a
     * missing/expired token (441/401). GET responses are cached for the TTL.
     */
    suspend fun call(method: String, path: String, body: String? = null): ByteArray {
        val isGet = method.equals("GET", ignoreCase = true)
        val cacheKey = "$method $path"
        if (isGet) cached(cacheKey)?.let { return it }
        if (hosts.isEmpty()) throw MovieBoxSessionException.NoHosts()

        var outcome = attempt(method, path, body)
        if (outcome.status == 441 || outcome.status == 401) {
            // Content endpoints answer 441 until a guest bearer is presented:
            // drop any stale token, mint a fresh one, and replay once.
            setToken("")
            val loggedIn = try {
                guestLogin()
                true
            } catch (error: CancellationException) {
                throw error
            } catch (_: MovieBoxSessionException) {
                false
            }
            if (loggedIn) outcome = attempt(method, path, body)
        }
        if (outcome.status !in 200..299) {
            throw MovieBoxSessionException.Http(outcome.status, outcome.bodyText)
        }
        if (isGet) store(cacheKey, outcome.data)
        return outcome.data
    }

    /** Acquires an anonymous token (visitor-login). Idempotent. */
    suspend fun guestLogin(): String {
        currentToken().takeIf { it.isNotEmpty() }?.let { return it }
        return loginLock.withLock {
            currentToken().takeIf { it.isNotEmpty() }?.let { return@withLock it }
            val outcome = attempt("POST", GUEST_LOGIN_PATH, "{}")
            if (outcome.status !in 200..299) {
                throw MovieBoxSessionException.Http(outcome.status, outcome.bodyText)
            }
            val fresh = parseGuestToken(outcome.data) ?: throw MovieBoxSessionException.BadResponse()
            setToken(fresh)
            fresh
        }
    }

    /**
     * Resolves full-length streams through the TV BFF play-info/v2 endpoint.
     *
     * The mobile play-info answers many titles with the 23-second update
     * decoy while the TV app still lists the real media resources. The TV
     * client has its own identity, host pool and visitor-login token
     * (Genga-World LocalMovieBoxServer.kt:1745-1800). Returns null when the
     * rung produced nothing, so the repository keeps its ladder as fallback.
     */
    suspend fun tvPlayStreams(
        subjectId: String,
        season: Int?,
        episode: Int?,
    ): List<com.cinemacore.app.domain.StreamRendition>? {
        if (tvHosts.isEmpty()) return null
        val se = (season ?: 0).coerceAtLeast(0)
        val ep = (episode ?: 0).coerceAtLeast(0)
        val path = "/wefeed-tv-bff/subject/play-info/v2?subjectId=$subjectId" +
            "&se=$se&ep=$ep&vipLevel=1&isVip=true"
        return try {
            if (tvToken.isEmpty()) tvGuestLogin()
            var outcome = tvAttempt("GET", path, null)
            if (outcome.status == 441 || outcome.status == 401) {
                setTvToken("")
                try {
                    tvGuestLogin()
                    outcome = tvAttempt("GET", path, null)
                } catch (_: MovieBoxSessionException) {
                    // fall through with the failed outcome
                }
            }
            if (outcome.status !in 200..299) return null
            val streams = parseTVStreams(outcome.data, season, episode)
            streams.ifEmpty { null }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: MovieBoxSessionException) {
            null
        }
    }

    private suspend fun tvGuestLogin() {
        if (tvToken.isNotEmpty()) return
        tvLoginLock.withLock {
            if (tvToken.isNotEmpty()) return@withLock
            val outcome = tvAttempt("POST", TV_GUEST_LOGIN_PATH, "{}")
            if (outcome.status !in 200..299) {
                throw MovieBoxSessionException.Http(outcome.status, outcome.bodyText)
            }
            val fresh = parseGuestToken(outcome.data) ?: throw MovieBoxSessionException.BadResponse()
            setTvToken(fresh)
        }
    }

    private suspend fun tvAttempt(method: String, path: String, body: String?): Outcome {
        var lastError: MovieBoxSessionException? = null
        for (attempt in tvHosts.indices) {
            val base = currentTVBase()
            val rawURL = base + withHost(path, hostOf(base))
            val ts = now()
            val signed = MovieBoxSigning.headers(
                method = method,
                url = rawURL,
                body = body ?: "",
                tsMillis = ts,
            )
            val request = try {
                buildTVRequest(method, rawURL, body, ts, signed, base)
            } catch (_: IllegalArgumentException) {
                throw MovieBoxSessionException.BadResponse()
            }
            val response = try {
                execute(request)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: IOException) {
                rotateTV()
                lastError = MovieBoxSessionException.Transport(
                    timedOut = error is InterruptedIOException,
                    detail = error.message,
                    cause = error,
                )
                continue
            } catch (error: Exception) {
                rotateTV()
                lastError = MovieBoxSessionException.Transport(
                    detail = error.message,
                    cause = error,
                )
                continue
            }
            response.userHeader?.let { raw -> tokenFromXUser(raw)?.let(::setTvToken) }
            if (response.status in 200..299) return Outcome(response.status, response.data)
            if (retryable(response.status) || response.status == 404) {
                // TV BFF hosts that do not serve the TV routes answer 404; the
                // next host is the answer to that.
                rotateTV()
                lastError = MovieBoxSessionException.Http(
                    response.status,
                    String(response.data, 0, minOf(512, response.data.size), Charsets.UTF_8),
                )
                continue
            }
            return Outcome(response.status, response.data)
        }
        throw lastError ?: MovieBoxSessionException.NoHosts()
    }

    private fun buildTVRequest(
        method: String,
        rawURL: String,
        body: String?,
        ts: Long,
        signed: MovieBoxSigning.SignedHeaders,
        base: String,
    ): Request {
        val url = rawURL.toHttpUrlOrNull()
            ?: throw IllegalArgumentException("session: invalid URL")
        val builder = Request.Builder()
            .url(url)
            .header("User-Agent", TV_USER_AGENT)
            .header("Accept", signed.accept)
            .header("Content-Type", signed.contentType)
            .header("X-Client-Token", signed.clientToken)
            .header("x-tr-signature", signed.trSignature)
            .header("X-M-Version", TV_APP_VERSION)
            .header("X-Sign-Version", identity.signVersion)
            .header("X-Play-Mode", "2")
            .header("X-Timestamp", ts.toString())
            .header("X-Client-Status", "0")
            .header("appid", identity.appId)
            .header("region", identity.region)
            .header("lang", identity.lang)
            .header("os", identity.os)
            .header("Referer", base + "/")
            .header("X-Client-Info", tvClientInfo)

        val current = synchronized(stateLock) { tvToken }
        if (current.isNotEmpty()) builder.header("Authorization", "Bearer $current")

        val upperMethod = method.uppercase()
        val mediaType = signed.contentType.toMediaType()
        val requestBody = if (upperMethod == "GET" || upperMethod == "HEAD") {
            null
        } else {
            (body ?: "").toByteArray(Charsets.UTF_8).toRequestBody(mediaType)
        }
        builder.method(upperMethod, requestBody)
        return builder.build()
    }

    /** Parses TV play-info v2 resources/streams, dropping decoys and foreign episodes. */
    internal fun parseTVStreams(
        data: ByteArray,
        season: Int?,
        episode: Int?,
    ): List<com.cinemacore.app.domain.StreamRendition> {
        val root = try {
            Json.parseToJsonElement(data.decodeToString()).jsonObject
        } catch (_: Exception) {
            return emptyList()
        }
        val payload = try {
            root["data"]?.jsonObject
        } catch (_: Exception) {
            null
        } ?: return emptyList()
        val requestedSeason = (season ?: 0).coerceAtLeast(0)
        val requestedEpisode = (episode ?: 0).coerceAtLeast(0)
        val out = mutableListOf<com.cinemacore.app.domain.StreamRendition>()
        val seen = mutableSetOf<String>()

        fun add(rawUrl: String, cookie: String?, label: String, size: String?, codec: String?) {
            val manifest = try {
                MovieBoxRecovery.manifestFromSignCookie(cookie.orEmpty())
            } catch (_: Exception) {
                null
            }
            val target = manifest ?: rawUrl.takeIf { MovieBoxRecovery.isUsable(it) } ?: return
            val quality = if (label.isBlank()) "Auto" else tvQuality(label)
            if (!seen.add("$quality\u0000$target")) return
            out += com.cinemacore.app.domain.StreamRendition(
                quality = quality,
                url = target,
                size = size,
                cookie = cookie,
                codec = codec,
                referer = null,
            )
        }

        // resources[]: real direct MP4s, resolution as "480p"
        val resources = try {
            payload["resources"]?.jsonArray
        } catch (_: Exception) {
            null
        }
        if (resources != null) {
            for (element in resources) {
                val item = try { element.jsonObject } catch (_: Exception) { continue }
                val se = jsonInt(item, "se")
                val ep = jsonInt(item, "ep")
                if (requestedSeason > 0 && se != null && se > 0 && se != requestedSeason) continue
                if (requestedEpisode > 0 && ep != null && ep > 0 && ep != requestedEpisode) continue
                val raw = jsonText(item, "url") ?: jsonText(item, "resourceLink") ?: continue
                val codec = jsonText(item, "codec") ?: jsonText(item, "codecName")
                if (codec != null && isAudioCodec(codec)) continue
                val size = jsonText(item, "size") ?: jsonText(item, "fileSize")
                add(raw, jsonText(item, "signCookie"), jsonText(item, "resolution") ?: "", size, codec)
            }
        }

        // streams[]: mirrors the mobile shape on some hosts
        val streams = try {
            payload["streams"]?.jsonArray
        } catch (_: Exception) {
            null
        }
        if (streams != null) {
            for (element in streams) {
                val item = try { element.jsonObject } catch (_: Exception) { continue }
                val raw = jsonText(item, "url") ?: continue
                val codec = jsonText(item, "codecName")
                if (codec != null && isAudioCodec(codec)) continue
                val labels = MovieBoxRecovery.splitList(jsonText(item, "resolutions").orEmpty())
                    .ifEmpty { listOf("Auto") }
                for (label in labels) {
                    add(raw, jsonText(item, "signCookie"), label, jsonText(item, "size"), codec)
                }
            }
        }

        return out.sortedByDescending { MovieBoxRecovery.resolutionRank(it.quality) }
    }

    /** `480` and `480p` both mean 480p; anything else passes through. */
    internal fun tvQuality(raw: String): String {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return "Auto"
        if (trimmed.all { it.isDigit() }) return "${trimmed}p"
        return trimmed
    }

    /** True for audio-only codecs that would play sound over a black surface. */
    internal fun isAudioCodec(codec: String): Boolean = when (codec.trim().lowercase()) {
        "aac", "mp3", "mp4a", "opus", "vorbis", "flac", "ac3", "ec3", "eac3", "m4a" -> true
        else -> false
    }

    private fun jsonText(item: JsonObject, key: String): String? = try {
        item[key]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotEmpty() }
    } catch (_: Exception) {
        null
    }

    private fun jsonInt(item: JsonObject, key: String): Int? = try {
        item[key]?.jsonPrimitive?.contentOrNull?.toIntOrNull()
    } catch (_: Exception) {
        null
    }

    private fun currentTVBase(): String {
        val host = synchronized(stateLock) { tvHosts[tvHostIndex] }
        return if (host.contains("://")) host else "https://$host"
    }

    private fun rotateTV() {
        synchronized(stateLock) {
            if (tvHosts.isNotEmpty()) tvHostIndex = (tvHostIndex + 1) % tvHosts.size
        }
    }

    private fun setTvToken(value: String) {
        synchronized(stateLock) { tvToken = value }
    }

    /**
     * Resolves the title's web detail page slug for the H5 play endpoint.
     *
     * The native `/subject-api/get` payload now carries an empty `detailUrl`,
     * so the H5 BFF detail endpoint is the authoritative lookup. The request
     * uses [RawHttpClient] because the H5 identity headers end in raw byte
     * `0xA0`, which OkHttp strips/re-encodes. Returns null when every domain
     * misses.
     */
    suspend fun webDetailPath(subjectId: String): String? {
        val encodedId = java.net.URLEncoder.encode(subjectId, Charsets.UTF_8.name())
        for (domain in webDomains) {
            val base = domain.trimEnd('/')
            val response = try {
                rawHttp.get(
                    "$base/wefeed-h5api-bff/detail?subjectId=$encodedId",
                    webHeaders("$WEB_REFERER_ORIGIN/"),
                )
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                continue
            }
            if (response.status != 200) continue
            val path = parseWebDetailPath(response.body)?.takeIf { it.isNotBlank() } ?: continue
            return path
        }
        return null
    }

    /**
     * Resolves streams through the web H5 play endpoint.
     *
     * The native `play-info` endpoint answers every guest identity with the
     * 23-second update decoy, and the UGC/resource rungs are empty too. The
     * web domains still return the real signed MP4s when asked with the H5
     * `x-fetc-url` and `x-fetch-thief` headers and a detail-page referer
     * carrying the slug; no bearer token is required. Returns null when the
     * rung produced nothing, so the repository keeps its native ladder as the
     * fallback.
     */
    suspend fun webPlayStreams(
        subjectId: String,
        season: Int?,
        episode: Int?,
        detailPath: String,
    ): List<com.cinemacore.app.domain.StreamRendition>? {
        if (detailPath.isEmpty()) return null
        val se = (season ?: 0).coerceAtLeast(0)
        val ep = (episode ?: 0).coerceAtLeast(0)
        val encodedPath = java.net.URLEncoder.encode(detailPath, Charsets.UTF_8.name())
        val referer = "$WEB_REFERER_ORIGIN/detail/$detailPath"
        for (domain in webDomains) {
            val base = domain.trimEnd('/')
            val url = "$base/wefeed-h5api-bff/subject/play?subjectId=$subjectId&se=$se&ep=$ep" +
                "&detailPath=$encodedPath&streamSignType=1&supportCodecs%5Bhevc%5D=1&supportCodecs%5Bh264%5D=1"
            val response = try {
                rawHttp.get(url, webHeaders(referer))
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                continue
            }
            if (response.status != 200) continue
            val streams = parseWebStreams(response.body, "$base/")
            if (streams.isNotEmpty()) return streams
        }
        return null
    }

    private fun webHeaders(referer: String): List<RawHeader> = listOf(
        RawHeader.text("User-Agent", WEB_USER_AGENT),
        RawHeader.text("Accept", "application/json"),
        RawHeader.text("Accept-Encoding", "identity"),
        RawHeader.text("Connection", "close"),
        RawHeader.text("Referer", referer),
        RawHeader.text("X-Client-Info", """{"timezone":"Asia/Calcutta"}"""),
        RawHeader.text("X-Request-Lang", "en"),
        RawHeader("x-fetc-url", FETC_URL_VALUE),
        RawHeader("x-fetch-thief", FETCH_THIEF_VALUE),
    )

    /** Reads the height from `1080` or `1920x1080`; the web API sends the former. */
    internal fun webHeight(resolutions: String): Int {
        val tail = resolutions.split('x', 'X').lastOrNull() ?: resolutions
        return Regex("\\d+").find(tail)?.value?.toIntOrNull() ?: 0
    }

    internal fun parseWebDetailPath(data: ByteArray): String? = try {
        Json.parseToJsonElement(data.decodeToString())
            .jsonObject["data"]?.jsonObject
            ?.get("subject")?.jsonObject
            ?.get("detailPath")?.jsonPrimitive?.contentOrNull
    } catch (_: Exception) {
        null
    }

    private fun parseWebStreams(
        data: ByteArray,
        referer: String,
    ): List<com.cinemacore.app.domain.StreamRendition> {
        val root = try {
            Json.parseToJsonElement(data.decodeToString()).jsonObject
        } catch (_: Exception) {
            return emptyList()
        }
        val raw = try {
            root["data"]?.jsonObject?.get("streams")?.jsonArray
        } catch (_: Exception) {
            null
        } ?: return emptyList()
        val out = mutableListOf<com.cinemacore.app.domain.StreamRendition>()
        val seen = mutableSetOf<String>()
        for (element in raw) {
            val item = try { element.jsonObject } catch (_: Exception) { continue }
            val url = item["url"]?.jsonPrimitive?.contentOrNull?.takeIf { MovieBoxRecovery.isUsable(it) } ?: continue
            val duration = item["duration"]?.jsonPrimitive?.contentOrNull?.toIntOrNull()
            if (duration != null && duration in 1..89) continue
            val resolutions = item["resolutions"]?.jsonPrimitive?.contentOrNull.orEmpty()
            val height = webHeight(resolutions)
            val quality = if (height > 0) "${height}p" else "Auto"
            if (!seen.add("$quality\u0000$url")) continue
            out += com.cinemacore.app.domain.StreamRendition(
                quality = quality,
                url = url,
                size = item["size"]?.jsonPrimitive?.contentOrNull,
                cookie = item["signCookie"]?.jsonPrimitive?.contentOrNull,
                codec = item["codecName"]?.jsonPrimitive?.contentOrNull,
                referer = referer,
            )
        }
        return out.sortedByDescending { MovieBoxRecovery.resolutionRank(it.quality) }
    }

    private suspend fun attempt(method: String, path: String, body: String?): Outcome {
        var lastError: MovieBoxSessionException? = null

        for (attempt in hosts.indices) {
            val base = currentBase()
            val rawURL = base + withHost(path, hostOf(base))
            val ts = now()
            val signed = MovieBoxSigning.headers(
                method = method,
                url = rawURL,
                body = body ?: "",
                tsMillis = ts,
            )
            val request = try {
                buildRequest(method, rawURL, body, ts, signed, base)
            } catch (_: IllegalArgumentException) {
                throw MovieBoxSessionException.BadResponse()
            }

            val response = try {
                execute(request)
            } catch (error: CancellationException) {
                // The caller went away; asking the next host the same question
                // would keep a dismissed screen's request alive.
                throw error
            } catch (error: IOException) {
                rotate()
                lastError = MovieBoxSessionException.Transport(
                    timedOut = error is InterruptedIOException,
                    detail = error.message,
                    cause = error,
                )
                continue
            } catch (error: Exception) {
                rotate()
                lastError = MovieBoxSessionException.Transport(
                    detail = error.message,
                    cause = error,
                )
                continue
            }

            // The gateway rotates the guest token via the x-user header.
            response.userHeader?.let { raw -> tokenFromXUser(raw)?.let(::setToken) }

            if (response.status in 200..299) {
                return Outcome(response.status, response.data)
            }
            if (retryable(response.status)) {
                rotate()
                lastError = MovieBoxSessionException.Http(
                    response.status,
                    String(response.data, 0, minOf(512, response.data.size), Charsets.UTF_8),
                )
                continue
            }
            // 401/441 are returned so call() can re-login once; other statuses are
            // rejected by call() with the same typed error.
            return Outcome(response.status, response.data)
        }

        throw lastError ?: MovieBoxSessionException.NoHosts()
    }

    private fun buildRequest(
        method: String,
        rawURL: String,
        body: String?,
        ts: Long,
        signed: MovieBoxSigning.SignedHeaders,
        base: String,
    ): Request {
        val url = rawURL.toHttpUrlOrNull()
            ?: throw IllegalArgumentException("session: invalid URL")

        val builder = Request.Builder()
            .url(url)
            .header("User-Agent", identity.userAgent)
            .header("Accept", signed.accept)
            .header("Content-Type", signed.contentType)
            .header("X-Client-Token", signed.clientToken)
            .header("x-tr-signature", signed.trSignature)
            .header("X-M-Version", identity.appVersion)
            .header("X-Sign-Version", identity.signVersion)
            .header("X-Play-Mode", "2")
            .header("X-Timestamp", ts.toString())
            .header("X-Client-Status", "0")
            .header("appid", identity.appId)
            .header("region", identity.region)
            .header("lang", identity.lang)
            .header("os", identity.os)
            .header("Referer", base + "/")
            .header("X-Client-Info", identity.clientInfo)

        val current = currentToken()
        if (current.isNotEmpty()) builder.header("Authorization", "Bearer $current")

        val upperMethod = method.uppercase()
        val mediaType = signed.contentType.toMediaType()
        val requestBody = if (upperMethod == "GET" || upperMethod == "HEAD") {
            null
        } else {
            (body ?: "").toByteArray(Charsets.UTF_8).toRequestBody(mediaType)
        }
        builder.method(upperMethod, requestBody)

        return builder.build()
    }

    private suspend fun execute(request: Request): WireResponse = suspendCancellableCoroutine { continuation ->
        val call = client.newCall(request)
        continuation.invokeOnCancellation { call.cancel() }
        call.enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) {
                if (continuation.isActive) continuation.resumeWithException(e)
            }

            override fun onResponse(call: Call, response: Response) {
                try {
                    response.use {
                        val body = response.body
                        val data = if (body == null) ByteArray(0) else readCapped(body)
                        if (continuation.isActive) {
                            continuation.resume(
                                WireResponse(
                                    status = response.code,
                                    data = data,
                                    userHeader = response.header("x-user"),
                                ),
                            )
                        }
                    }
                } catch (error: Exception) {
                    if (continuation.isActive) continuation.resumeWithException(error)
                }
            }
        })
    }

    /** Reads at most 8 MiB, matching Go's `io.LimitReader` rather than rejecting. */
    private fun readCapped(body: okhttp3.ResponseBody): ByteArray {
        val source = body.source()
        val buffer = Buffer()
        val cap = MAX_RESPONSE_BYTES.toLong()
        var total = 0L
        while (total < cap) {
            val read = source.read(buffer, minOf(8192L, cap - total))
            if (read == -1L) break
            total += read
        }
        return buffer.readByteArray()
    }

    private fun currentBase(): String {
        val host = synchronized(stateLock) { hosts[hostIndex] }
        return if (host.contains("://")) host else "https://$host"
    }

    private fun rotate() {
        synchronized(stateLock) {
            if (hosts.isNotEmpty()) hostIndex = (hostIndex + 1) % hosts.size
        }
    }

    private fun setToken(value: String) {
        synchronized(stateLock) { token = value }
    }

    private fun cached(key: String): ByteArray? = synchronized(stateLock) {
        val entry = cache[key] ?: return null
        if (entry.expiresAt > now()) {
            entry.data
        } else {
            cache.remove(key)
            null
        }
    }

    private fun store(key: String, data: ByteArray) {
        val expiresAt = now() + cacheTtlMillis
        synchronized(stateLock) {
            if (cache.size >= CACHE_CAPACITY) {
                cache.remove(cache.keys.first())
            }
            cache[key] = CacheEntry(expiresAt, data)
        }
    }

    private fun parseGuestToken(data: ByteArray): String? = try {
        Json.parseToJsonElement(data.decodeToString())
            .jsonObject["data"]
            ?.jsonObject
            ?.get("token")
            ?.jsonPrimitive
            ?.contentOrNull
            ?.takeIf { it.isNotEmpty() }
    } catch (_: Exception) {
        null
    }

    companion object {
        val defaultHosts: List<String> = listOf(
            "api6.aoneroom.com",
            "api6sg.aoneroom.com",
            "api5.aoneroom.com",
            "api4.aoneroom.com",
            "api4sg.aoneroom.com",
            "api.aoneroom.com",
            "api.inmoviebox.com",
            "apig.inmoviebox.com",
        )

        private val WEB_PLAY_DOMAINS = listOf(
            "https://h5-api.aoneroom.com",
            "https://movieboxhd.net",
            "https://movie-box.co",
            "https://movieboxonline.net",
            "https://netnaija.film",
            "https://123moviesfree.club",
        )
        /** Referer/Origin the live H5 edge expects; other referers answer 404. */
        private const val WEB_REFERER_ORIGIN = "https://movieboxhd.net"

        /** The TV BFF host pool; tv.aoneroom.com is primary. */
        val defaultTVHosts: List<String> = listOf(
            "tv.aoneroom.com",
            "api6.aoneroom.com",
            "api4sg.aoneroom.com",
            "api.inmoviebox.com",
        )
        private const val TV_GUEST_LOGIN_PATH = "/wefeed-tv-bff/user/visitor-login"
        private const val TV_APP_VERSION = "1.2.3.1113"
        private const val TV_USER_AGENT =
            "com.community.mbox.tv/50040022 (Linux; U; Android 14; en_US; TV; Build/UP1A.231005.007; Cronet/135.0.7012.3)"
        private const val WEB_USER_AGENT =
            "Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/154.0.0.0 Mobile Safari/537.36"
        private val FETC_URL_VALUE =
            "h5sec".toByteArray(Charsets.US_ASCII) + byteArrayOf(0xA0.toByte())
        /** Required alongside x-fetc-url; without it play returns the 23 s decoy. */
        private val FETCH_THIEF_VALUE =
            "everyday".toByteArray(Charsets.US_ASCII) + byteArrayOf(0xA0.toByte())

        private const val GUEST_LOGIN_PATH = "/wefeed-mobile-bff/user-api/visitor-login"
        private const val MAX_RESPONSE_BYTES = 8 shl 20
        private const val CACHE_CAPACITY = 256

        /**
         * The gateway's mandatory `host` query parameter, which is covered by
         * the request signature. Appends rather than replacing, matching the
         * Swift client; a host value is always a DNS name or `host:port`.
         */
        internal fun withHost(path: String, host: String): String {
            if (host.isEmpty()) return path

            val fragmentIndex = path.indexOf('#')
            val head = if (fragmentIndex >= 0) path.substring(0, fragmentIndex) else path
            val fragment = if (fragmentIndex >= 0) path.substring(fragmentIndex) else ""
            val queryIndex = head.indexOf('?')
            val base = if (queryIndex >= 0) head.substring(0, queryIndex) else head
            val query = if (queryIndex >= 0) head.substring(queryIndex + 1) else ""

            val pair = "host=" + escapeQueryValue(host)
            val merged = if (query.isEmpty()) pair else "$query&$pair"
            return "$base?$merged$fragment"
        }

        /** `host[:port]` of a base URL, preserving an explicit port. */
        internal fun hostOf(base: String): String {
            if (base.isEmpty()) return base
            val schemeIndex = base.indexOf("://")
            val authority = when {
                schemeIndex >= 0 -> base.substring(schemeIndex + 3)
                base.startsWith("//") -> base.substring(2)
                else -> return base
            }
            val end = authority.indexOfFirst { it == '/' || it == '?' || it == '#' }
            var hostPort = if (end >= 0) authority.substring(0, end) else authority
            val userInfo = hostPort.lastIndexOf('@')
            if (userInfo >= 0) hostPort = hostPort.substring(userInfo + 1)
            return hostPort.ifEmpty { base }
        }

        // 406/407 belong here: one deployment answers 406 for an identity its
        // siblings accept, and the next host is the answer to that.
        internal fun retryable(status: Int): Boolean =
            status == 403 || status == 406 || status == 407 || status == 429 || status >= 500

        /**
         * Extracts a rotated guest token from `x-user`. The live gateway may
         * send either the raw token or `{"token":"..."}`.
         */
        internal fun tokenFromXUser(raw: String): String? {
            val value = raw.trim()
            if (value.isEmpty()) return null
            if (value.startsWith("{")) {
                return try {
                    Json.parseToJsonElement(value)
                        .jsonObject["token"]
                        ?.jsonPrimitive
                        ?.contentOrNull
                        ?.takeIf { it.isNotEmpty() }
                } catch (_: Exception) {
                    null
                }
            }
            // A raw token is a single opaque value; headers carrying prose or a
            // stray brace are noise rather than credentials.
            if (value.any { it.isWhitespace() || it == '{' || it == '}' }) return null
            return value
        }

        private fun escapeQueryValue(value: String): String {
            val builder = StringBuilder()
            for (raw in value.toByteArray(Charsets.UTF_8)) {
                val byte = raw.toInt() and 0xFF
                when (byte) {
                    in 'a'.code..'z'.code,
                    in 'A'.code..'Z'.code,
                    in '0'.code..'9'.code,
                    '-'.code, '_'.code, '.'.code, '~'.code,
                    ':'.code, '['.code, ']'.code,
                    -> builder.append(byte.toChar())
                    else -> builder.append('%').append(HEX[byte shr 4]).append(HEX[byte and 0x0F])
                }
            }
            return builder.toString()
        }

        private const val HEX = "0123456789ABCDEF"
    }
}
