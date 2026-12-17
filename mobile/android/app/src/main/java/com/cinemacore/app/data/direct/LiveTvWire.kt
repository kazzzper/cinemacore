package com.cinemacore.app.data.direct

import com.cinemacore.app.domain.LiveChannel
import com.cinemacore.app.domain.LiveChannelPage
import com.cinemacore.app.domain.LiveCountry
import com.cinemacore.app.domain.LiveStream
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull

/**
 * T-070 Live TV wire decoding for the built-in provider path.
 *
 * Mirrors `core/addons/livetv/livetv.go` and the shared fixtures. The app talks
 * to the provider directly when it is in built-in mode, so the same tolerant
 * mapping is needed on the device; the gateway path already returns domain
 * models. A malformed channel is skipped, not fatal.
 */
internal object LiveTvWire {
    private val parser = Json {
        ignoreUnknownKeys = true
        isLenient = true
        coerceInputValues = true
        explicitNulls = false
    }

    private fun dataObject(body: String): JsonObject? =
        runCatching {
            parser.parseToJsonElement(body).objOrNull()?.get("data")?.objOrNull()
        }.getOrNull()

    fun countries(body: String): List<LiveCountry> {
        val items = dataObject(body)?.get("items") as? JsonArray ?: return emptyList()
        return items.mapNotNull { element ->
            val item = element.objOrNull() ?: return@mapNotNull null
            val code = item.str("countryCode")?.trim()?.uppercase().orEmpty()
            if (code.isEmpty()) return@mapNotNull null
            LiveCountry(code = code, name = item.str("countryName").orEmpty(), flag = item.str("countryFlag"))
        }
    }

    fun channels(body: String, requestedPage: Int): LiveChannelPage {
        val root = dataObject(body)
        if (root == null) {
            return LiveChannelPage(items = emptyList(), page = requestedPage, hasMore = false)
        }
        val pager = root["pager"]?.objOrNull()
        val hasMore = pager?.get("hasMore")?.primitiveOrNull()?.booleanOrNull ?: false
        val total = pager?.get("totalCount")?.primitiveOrNull()?.contentOrNull?.toIntOrNull()
        val items = (root["items"] as? JsonArray).orEmpty().mapNotNull { it.objOrNull()?.channel() }
        return LiveChannelPage(items = items, page = requestedPage, hasMore = hasMore, total = total)
    }

    fun channel(body: String): LiveChannel? = dataObject(body)?.channel()

    private fun JsonObject.channel(): LiveChannel? {
        val id = str("channelId")?.trim().orEmpty()
        if (id.isEmpty()) return null
        val logo = this["image"]?.objOrNull()?.str("url")
            ?: this["countryFlagImage"]?.objOrNull()?.str("url")
        val streams = (this["streams"] as? JsonArray).orEmpty().mapNotNull { element ->
            val stream = element.objOrNull() ?: return@mapNotNull null
            val url = stream.str("url")?.trim().orEmpty()
            if (url.isEmpty()) return@mapNotNull null
            LiveStream(
                url = url,
                type = stream.str("urlType")?.trim()?.lowercase(),
                name = stream.str("name"),
            )
        }
        return LiveChannel(
            id = id,
            title = str("title")?.trim().orEmpty(),
            country = str("countryCode")?.trim()?.uppercase(),
            logo = logo,
            streams = streams,
        )
    }

    private fun JsonElement.objOrNull(): JsonObject? = this as? JsonObject

    private fun JsonElement.primitiveOrNull(): JsonPrimitive? = this as? JsonPrimitive

    private fun JsonObject.str(key: String): String? {
        val value = this[key] ?: return null
        if (value is JsonPrimitive && value.isString) return value.content
        return value.primitiveOrNull()?.contentOrNull
    }
}
