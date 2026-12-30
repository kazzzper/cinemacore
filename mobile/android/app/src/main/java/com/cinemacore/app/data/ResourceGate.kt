package com.cinemacore.app.data

import com.cinemacore.app.domain.PlaybackPolicy
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.FormBody
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request

/** A resolved direct file URL and the referer its host expects. */
data class ResolvedResource(
    val url: String,
    val referer: String,
    /** Exact file size advertised by the gate page, or 0 when absent. */
    val totalBytes: Long = 0L,
)

/** Why a download gate could not be resolved, in user-facing words. */
class ResourceGateException(message: String) : Exception(message)

/**
 * Resolves a DownloadWella gate page on the device: GET the page, read its
 * download form, POST it, and read the direct link from the answer. No web
 * view and no ad script is involved; the direct link stays on the device
 * because the host binds it to this IP for about 15 hours.
 */
class ResourceGateResolver(private val http: OkHttpClient) {
    /**
     * Fetches just the gate page and returns the size it advertises for the
     * file, without submitting the form. Used to label picker rows before a
     * download is queued. Returns null when the page is unreachable or has no
     * recognizable size; it never throws because a missing size must not hide
     * an otherwise downloadable file.
     */
    suspend fun sizeLabel(gateUrl: String): String? = withContext(Dispatchers.IO) {
        val gate = gateUrl.toHttpUrlOrNull() ?: return@withContext null
        val request = Request.Builder()
            .url(gate)
            .header("User-Agent", USER_AGENT)
            .header("Referer", gate.origin() + "/")
            .build()
        try {
            http.newCall(request).execute().use { response ->
                if (!response.isSuccessful) return@withContext null
                parseSizeText(response.body?.string().orEmpty())
            }
        } catch (_: IOException) {
            null
        }
    }

    suspend fun resolve(gateUrl: String): ResolvedResource = withContext(Dispatchers.IO) {
        val gate = gateUrl.toHttpUrlOrNull() ?: throw ResourceGateException("That download page link is not valid.")
        val (cookie, html) = try {
            val request = Request.Builder()
                .url(gate)
                .header("User-Agent", USER_AGENT)
                .header("Referer", gate.origin() + "/")
                .build()
            http.newCall(request).execute().use { response ->
                if (!response.isSuccessful) {
                    throw ResourceGateException("The download page refused the request.")
                }
                val cookies = response.headers("Set-Cookie")
                    .mapNotNull { it.substringBefore(';').takeIf { pair -> pair.contains('=') } }
                    .joinToString("; ")
                cookies to response.body?.string().orEmpty()
            }
        } catch (error: ResourceGateException) {
            throw error
        } catch (error: IOException) {
            throw ResourceGateException("The download page is not reachable right now.")
        }
        val gateBytes = parseFileSize(html)
        val fields = parseGateForm(html)
            ?: throw ResourceGateException("The download page has changed. Try again later.")
        val referer = fields["referer"]?.takeIf { it.isNotBlank() } ?: (gate.origin() + "/")
        val body = try {
            val form = FormBody.Builder()
            fields.forEach { (key, value) -> form.add(key, value) }
            val request = Request.Builder()
                .url(gate)
                .post(form.build())
                .header("User-Agent", USER_AGENT)
                .header("Referer", referer)
                .apply { if (cookie.isNotEmpty()) header("Cookie", cookie) }
                .build()
            http.newCall(request).execute().use { response ->
                if (!response.isSuccessful) {
                    throw ResourceGateException("The download page refused the request.")
                }
                response.body?.string().orEmpty()
            }
        } catch (error: ResourceGateException) {
            throw error
        } catch (error: IOException) {
            throw ResourceGateException("The download page did not answer. Try again.")
        }
        val direct = parseDirectLink(body)
            ?: throw ResourceGateException("The direct download link is not available. Try again later.")
        ResolvedResource(
            url = direct,
            referer = gateUrl,
            totalBytes = if (gateBytes > 0) gateBytes else parseFileSize(body),
        )
    }

    companion object {
        private const val USER_AGENT = "Mozilla/5.0"

        /** Reads the download form fields from a gate page. */
        fun parseGateForm(html: String): Map<String, String>? {
            val form = Regex("(?is)<form\\b[^>]*\\bname\\s*=\\s*[\"']F1[\"'][^>]*>").find(html)
                ?: return null
            val rest = html.substring(form.range.last + 1)
            val end = rest.indexOf("</form>", ignoreCase = true)
            val body = if (end >= 0) rest.substring(0, end) else rest
            val fields = mutableMapOf<String, String>()
            for (input in Regex("(?is)<input\\b[^>]*>").findAll(body)) {
                val tag = input.value
                val name = attribute(tag, "name")
                if (name.isEmpty()) continue
                fields[name] = unescape(attribute(tag, "value"))
            }
            if (fields["op"].isNullOrEmpty() || fields["id"].isNullOrEmpty()) return null
            return fields
        }

        /** Reads the direct file URL from the answer page; only `*.downloadwella.com/d/…`. */
        fun parseDirectLink(html: String): String? {
            for (match in Regex("(?is)<a\\b[^>]*\\bhref\\s*=\\s*\"([^\"]+)\"").findAll(html)) {
                val raw = unescape(match.groupValues[1])
                val url = raw.toHttpUrlOrNull() ?: continue
                if (url.scheme != "https") continue
                val host = url.host.lowercase()
                if (!host.endsWith(".downloadwella.com") && !host.endsWith(".wetafiles.com")) continue
                if (!url.encodedPath.startsWith("/d/")) continue
                return raw
            }
            return null
        }

        /** Reads the human-readable size beside the gate form, e.g. `"120.0 MB"`. */
        fun parseSizeLabel(html: String): String? {
            val pattern = Regex(
                """(?is)<span\b[^>]*\bclass\s*=\s*["'][^"']*\bstatd\b[^"']*["'][^>]*>\s*size\s*</span>\s*<span\b[^>]*>([^<]+)</span>""",
            )
            val label = pattern.find(html)?.groupValues?.get(1)?.let(::unescape)?.trim()
            return label?.takeIf { it.isNotEmpty() }
        }

        /**
         * Human-readable file size for a picker row: the gate's own label when
         * present, otherwise the exact byte count formatted for display.
         */
        fun parseSizeText(html: String): String? {
            parseSizeLabel(html)?.let { return it }
            val bytes = parseFileSize(html)
            return PlaybackPolicy.formatSize(bytes.takeIf { it > 0 })
        }

        /** Exact bytes from the forum-code block, falling back to the size label. */
        fun parseFileSize(html: String): Long {
            Regex("""(?i)-\s*(\d+)\s*\[/URL]""").find(html)?.groupValues?.get(1)
                ?.toLongOrNull()?.takeIf { it > 0 }?.let { return it }
            val label = parseSizeLabel(html) ?: return 0L
            return parseHumanBytes(label)
        }

        fun parseHumanBytes(label: String): Long = PlaybackPolicy.parseSizeBytes(label)

        private fun attribute(tag: String, name: String): String {
            val pattern = Regex("(?i)\\b$name\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')")
            val match = pattern.find(tag) ?: return ""
            return match.groups[1]?.value ?: match.groups[2]?.value ?: ""
        }

        private fun unescape(text: String): String = text
            .replace("&amp;", "&")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
    }
}

private fun HttpUrl.origin(): String = "$scheme://$host"
