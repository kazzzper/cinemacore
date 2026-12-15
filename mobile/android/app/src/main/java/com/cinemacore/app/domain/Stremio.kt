package com.cinemacore.app.domain

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** T-069: Stremio addon models and protocol helpers (device-side only). */
@Serializable
data class StremioCatalogDef(
    val type: String,
    val id: String,
    val name: String? = null,
) {
    val stableId: String get() = "$type:$id"
}

data class StremioManifest(
    val id: String? = null,
    val version: String? = null,
    val name: String? = null,
    val resources: List<String> = emptyList(),
    val types: List<String> = emptyList(),
    val catalogs: List<StremioCatalogDef> = emptyList(),
    val baseUrl: String = "",
) {
    val displayName: String get() = name?.takeIf { it.isNotEmpty() } ?: id ?: "Add-on"
    val stableId: String get() = id?.takeIf { it.isNotEmpty() } ?: baseUrl
}

@Serializable
data class StremioMeta(
    val id: String = "",
    val type: String? = null,
    val name: String = "",
    val poster: String? = null,
    val releaseInfo: String? = null,
    val imdbRating: String? = null,
)

data class StremioStream(
    val name: String? = null,
    val title: String? = null,
    val url: String,
    val label: String,
) {
    val id: String get() = url
}

@Serializable
private data class StremioCatalogPage(val metas: List<StremioMeta> = emptyList())

@Serializable
private data class StremioStreamPage(val streams: List<StremioRawStream> = emptyList())

@Serializable
private data class StremioRawStream(val name: String? = null, val title: String? = null, val url: String? = null)

/** Mirrors `core/addons/stremio`; addon traffic stays on the device. */
object StremioProtocol {
    val defaultAddons: List<String> = listOf("https://v3-cinemeta.strem.io")

    private val parser = Json { ignoreUnknownKeys = true; isLenient = true; coerceInputValues = true; explicitNulls = false }
    private val qualityRegex = Regex("(?i)\\b(2160p|4k|1080p|720p|480p|360p)\\b")

    fun normalizeManifestUrl(raw: String): String? {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return null
        if (!trimmed.startsWith("http://", ignoreCase = true) && !trimmed.startsWith("https://", ignoreCase = true)) return null
        val stripped = trimmed.trimEnd('/')
        if (stripped.isEmpty()) return null
        return if (stripped.endsWith("/manifest.json", ignoreCase = true)) stripped else "$stripped/manifest.json"
    }

    fun parseManifest(manifestUrl: String, body: String): StremioManifest? {
        val canonical = normalizeManifestUrl(manifestUrl) ?: return null
        val obj = runCatching { parser.parseToJsonElement(body) as? JsonObject }.getOrNull() ?: return null
        val id = obj.str("id")?.takeIf { it.isNotEmpty() }
        val name = obj.str("name")?.takeIf { it.isNotEmpty() }
        if (id == null && name == null) return null
        val version = obj.str("version")
        val resources = (obj["resources"] as? JsonArray).orEmpty().mapNotNull { element ->
            when (element) {
                is JsonPrimitive -> element.contentOrNull
                is JsonObject -> element.str("name")
                else -> null
            }
        }
        val types = (obj["types"] as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
        val catalogs = (obj["catalogs"] as? JsonArray).orEmpty().mapNotNull { element ->
            runCatching { parser.decodeFromJsonElement(StremioCatalogDef.serializer(), element) }.getOrNull()
        }
        val baseUrl = canonical.removeSuffix("/manifest.json")
        return StremioManifest(
            id = id, version = version, name = name, resources = resources,
            types = types, catalogs = catalogs, baseUrl = baseUrl,
        )
    }

    fun parseCatalog(body: String, contentType: String): List<StremioMeta> {
        val page = runCatching { parser.decodeFromString(StremioCatalogPage.serializer(), body) }.getOrNull()
            ?: return emptyList()
        return page.metas.mapNotNull { meta ->
            if (meta.id.isEmpty() || meta.name.isEmpty()) return@mapNotNull null
            if (!meta.type.isNullOrEmpty()) meta else meta.copy(type = contentType)
        }
    }

    fun parseStreams(body: String): List<StremioStream> {
        val page = runCatching { parser.decodeFromString(StremioStreamPage.serializer(), body) }.getOrNull()
            ?: return emptyList()
        return page.streams.mapNotNull { raw ->
            val url = raw.url ?: return@mapNotNull null
            if (!url.startsWith("http://", ignoreCase = true) && !url.startsWith("https://", ignoreCase = true)) {
                return@mapNotNull null
            }
            StremioStream(
                name = raw.name,
                title = raw.title,
                url = url,
                label = qualityLabel(raw.title, raw.name),
            )
        }
    }

    fun qualityLabel(title: String?, name: String?): String {
        for (candidate in listOf(title.orEmpty(), name.orEmpty())) {
            qualityRegex.find(candidate)?.let { return it.value.uppercase() }
        }
        return name?.trim()?.takeIf { it.isNotEmpty() } ?: "Stream"
    }

    private fun JsonObject.str(key: String): String? =
        (this[key] as? JsonPrimitive)?.contentOrNull
}
