package com.cinemacore.app.data

import com.cinemacore.app.domain.StremioCatalogDef
import com.cinemacore.app.domain.StremioManifest
import com.cinemacore.app.domain.StremioMeta
import com.cinemacore.app.domain.StremioProtocol
import com.cinemacore.app.domain.StremioStream
import java.net.URLEncoder
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request

/**
 * T-069: plain HTTP client for one Stremio addon.
 *
 * Addon URLs are public HTTP endpoints, so this client is separate from the
 * signed MovieBox session and never sends provider headers. Each call returns
 * null on failure so the caller can skip a broken addon.
 */
class StremioClient(
    private val http: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .build(),
) {
    suspend fun fetchManifest(url: String): StremioManifest? {
        val canonical = StremioProtocol.normalizeManifestUrl(url) ?: return null
        val body = get(canonical) ?: return null
        return StremioProtocol.parseManifest(canonical, body)
    }

    suspend fun catalog(manifest: StremioManifest, catalog: StremioCatalogDef): List<StremioMeta>? {
        val body = get("${manifest.baseUrl}/catalog/${encode(catalog.type)}/${encode(catalog.id)}.json")
            ?: return null
        return StremioProtocol.parseCatalog(body, catalog.type)
    }

    suspend fun streams(manifest: StremioManifest, type: String, id: String): List<StremioStream>? {
        val body = get("${manifest.baseUrl}/stream/${encode(type)}/${encode(id)}.json") ?: return null
        return StremioProtocol.parseStreams(body)
    }

    private suspend fun get(url: String): String? = withContext(Dispatchers.IO) {
        try {
            val request = Request.Builder().url(url).header("Accept", "application/json").get().build()
            http.newCall(request).execute().use { response ->
                if (!response.isSuccessful) return@use null
                response.body?.string()
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun encode(value: String): String = URLEncoder.encode(value, "UTF-8").replace("+", "%20")
}
