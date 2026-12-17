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

    private val stateLock = Any()
    private val loginLock = Mutex()

    private var token = ""
    private var webToken = ""
    private val webDeviceId: String = deviceId
    private var hostIndex = 0
    private val cache = LinkedHashMap<String, CacheEntry>()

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
     * Resolves streams through the web H5 play endpoint.
     *
     * The native `play-info` endpoint answers every guest identity with the
     * 23-second update decoy, and the UGC/resource rungs are empty too. The
     * web domains still return the real signed MP4s with the current
     * `mbox.in` identity, a bearer token from the bootstrap endpoint and the
     * detail page slug. Returns null when the rung produced nothing, so the
     * repository keeps its native ladder as the fallback.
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
        val token = webToken() ?: return null
        for (domain in WEB_PLAY_DOMAINS) {
            val url = "$domain/wefeed-h5api-bff/subject/play?subjectId=$subjectId&se=$se&ep=$ep" +
                "&detailPath=$encodedPath&streamSignType=1&supportCodecs%5Bhevc%5D=1&supportCodecs%5Bh264%5D=1"
            val request = try {
                Request.Builder()
                    .url(url)
                    .header("User-Agent", WEB_USER_AGENT)
                    .header("Referer", "$domain/movies/$detailPath?id=$subjectId&type=/movie/detail&detailSe=&detailEp=&lang=en")
                    .header("Accept", "application/json")
                    .header("X-Client-Info", "{\"timezone\":\"Asia/Calcutta\"}")
                    .header("X-Request-Lang", "en")
                    .header("X-Vip-Restrict", "0")
                    .header("X-No-High-Risk-Restrict", "0")
                    .header("X-Source", "moviebox")
                    .header("Authorization", "Bearer $token")
                    .get()
                    .build()
            } catch (_: IllegalArgumentException) {
                continue
            }
            val response = try {
                execute(request)
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                continue
            }
            if (response.status != 200) continue
            val streams = parseWebStreams(response.data, "$domain/")
            if (streams.isNotEmpty()) return streams
        }
        return null
    }

    private suspend fun webToken(): String? {
        synchronized(stateLock) { webToken }.takeIf { it.isNotEmpty() }?.let { return it }
        val url = "https://apig.inmoviebox.com/wefeed-mobile-bff/tab/ranking-list" +
            "?categoryType=4516404531735022304&host=apig.inmoviebox.com&page=1&perPage=1&tabId=0"
        val ts = now()
        val signed = MovieBoxSigning.headers(method = "GET", url = url, body = "", tsMillis = ts)
        val stamp = "${ts / 1000}${(ts % 1000).toString().padStart(3, '0')}000${(0..999).random()}"
        val buildTag = stamp + "." + MovieBoxSigning.md5Hex(WEB_BUILD_CERT + "oneroom" + stamp)
        val info = "{\"package_name\":\"com.community.mbox.in\",\"version_name\":\"4.0.03.0920.03\"," +
            "\"version_code\":50020130,\"os\":\"android\",\"os_version\":\"14\"," +
            "\"device_id\":\"$webDeviceId\",\"install_store\":\"official\"," +
            "\"gaid\":\"1b2212c1-dadf-43c3-a0c8-bd6ce48ae22d\",\"brand\":\"Google\",\"model\":\"Pixel 8\"," +
            "\"system_language\":\"en\",\"net\":\"NETWORK_WIFI\",\"region\":\"IN\"," +
            "\"timezone\":\"Asia/Calcutta\",\"sp_code\":\"\",\"X-Client-Build\":\"$buildTag\"}"
        val request = try {
            Request.Builder()
                .url(url)
                .header("user-agent", WEB_NATIVE_USER_AGENT)
                .header("accept", signed.accept)
                .header("content-type", signed.contentType)
                .header("connection", "keep-alive")
                .header("x-client-token", signed.clientToken)
                .header("x-tr-signature", signed.trSignature)
                .header("x-client-info", info)
                .header("x-client-status", "0")
                .header("x-client-build", buildTag)
                .header("x-timestamp", ts.toString())
                .header("x-m-version", "4.0.03.0920.03")
                .header("x-sign-version", "2.0")
                .header("x-play-mode", "2")
                .header("appid", "4U01pxRu278GqCZKY9")
                .header("region", "IN")
                .header("lang", "en")
                .header("os", "android")
                .header("referer", "https://apig.inmoviebox.com/")
                .get()
                .build()
        } catch (_: IllegalArgumentException) {
            return null
        }
        val response = try {
            execute(request)
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            return null
        }
        if (response.status != 200) return null
        val token = response.userHeader?.let { raw ->
            try {
                Json.parseToJsonElement(raw).jsonObject["token"]?.jsonPrimitive?.contentOrNull
            } catch (_: Exception) {
                null
            }
        }?.takeIf { it.isNotEmpty() } ?: return null
        synchronized(stateLock) { webToken = token }
        return token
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
            val height = Regex("\\d+").findAll(resolutions).mapNotNull { it.value.toIntOrNull() }.maxOrNull() ?: 0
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
            "https://123moviesfree.club",
            "https://movie-box.co",
            "https://movieboxonline.net",
            "https://sflix.film",
            "https://h5-api.aoneroom.com",
            "https://netnaija.film",
            "https://movieboxhd.net",
        )
        private const val WEB_NATIVE_USER_AGENT =
            "com.community.mbox.in/50020130 (Linux; U; Android 14; en_IN; Pixel 8; Build/UD1A.230803.041; Cronet/145.0.7582.0)"
        private const val WEB_USER_AGENT =
            "Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/154.0.0.0 Mobile Safari/537.36"
        private const val WEB_BUILD_CERT =
            "03d4b741632d136bc23e2de4c6adcdb7712f1980b619c183221801730bbd0410"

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
