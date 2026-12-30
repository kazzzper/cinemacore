package com.cinemacore.app.domain

/**
 * Pure playback decisions. No Android imports, so the rules are covered by JVM
 * tests instead of a device.
 */
object PlaybackPolicy {
    /** `null` when the stream is not native media (a web embed). */
    fun orderedDirect(
        streams: List<StreamRendition>,
        preference: VideoQualityPreference = VideoQualityPreference.AUTO,
    ): List<StreamRendition> =
        streams
            .filter { !it.isWeb && it.url.isNotBlank() }
            .sortedWith(comparator(preference))

    fun defaultRendition(
        streams: List<StreamRendition>,
        preference: VideoQualityPreference = VideoQualityPreference.AUTO,
    ): StreamRendition? = orderedDirect(streams, preference).firstOrNull()

    /**
     * Order for the *first* attempt. Auto keeps the provider order except that a
     * rung above 1080 moves behind everything at or below it: opening a 2160p
     * copy is what costs a blank screen and then a visible downgrade. Rank 0 is
     * an unlabelled or adaptive entry, which is not a heavy rung, so it stays.
     */
    fun opening(
        streams: List<StreamRendition>,
        preference: VideoQualityPreference = VideoQualityPreference.AUTO,
    ): List<StreamRendition> {
        val ordered = orderedDirect(streams, preference)
        if (preference != VideoQualityPreference.AUTO) return ordered
        val (trusted, heavy) = ordered.partition { qualityScore(it.quality) <= 1080 }
        return trusted + heavy
    }

    fun openingRendition(
        streams: List<StreamRendition>,
        preference: VideoQualityPreference = VideoQualityPreference.AUTO,
    ): StreamRendition? = opening(streams, preference).firstOrNull()

    /**
     * Explicit preferences override the Auto-first rule on purpose: the provider's
     * adaptive manifest can be HEVC-only while a plain H.264 file sits on the same
     * ladder, and a viewer who named a rung has said which copy they want.
     */
    private fun comparator(preference: VideoQualityPreference): Comparator<StreamRendition> =
        when (preference) {
            VideoQualityPreference.AUTO ->
                compareByDescending<StreamRendition> { qualityScore(it.quality) }
                    .thenBy { it.quality }

            VideoQualityPreference.H264_FIRST ->
                compareBy<StreamRendition> { codecScore(it.codec) }
                    .thenByDescending { qualityScore(it.quality) }
                    .thenBy { it.quality }

            VideoQualityPreference.RES_2160,
            VideoQualityPreference.RES_1080,
            VideoQualityPreference.RES_720,
            VideoQualityPreference.RES_480,
            -> {
                val target = preference.resolution ?: 0
                compareBy<StreamRendition> { distance(it.quality, target) }
                    .thenByDescending { qualityScore(it.quality) }
                    .thenBy { it.quality }
            }
        }

    private fun codecScore(codec: String?): Int {
        val value = codec.orEmpty().trim().lowercase().filter(Char::isLetterOrDigit)
        return when {
            value.isEmpty() -> 2
            value in setOf("h264", "avc", "avc1", "avc3") -> 0
            value == "hevc" || value == "h265" || value == "hvc1" || value == "hev1" -> 3
            else -> 1
        }
    }

    /**
     * Distance from the wanted rung, with every rung above it ranked after every
     * rung below: asking for 720p must not be answered with a 4K stream the device
     * may not draw. A label with no readable resolution is only used when nothing
     * else fits.
     */
    private fun distance(quality: String, target: Int): Int {
        val rank = qualityScore(quality)
        if (rank == Int.MAX_VALUE || rank <= 0) return 10_000
        return if (rank <= target) target - rank else 10_000 + (rank - target)
    }

    fun webRendition(streams: List<StreamRendition>): StreamRendition? =
        streams.firstOrNull { it.isWeb && it.url.isNotBlank() }

    fun qualityScore(label: String): Int {
        val normalized = label.trim().lowercase()
        return when {
            normalized == "auto" -> Int.MAX_VALUE
            normalized.contains("4k") || normalized.contains("2160") -> 2160
            normalized.contains("1440") -> 1440
            normalized.contains("1080") -> 1080
            normalized.contains("720") -> 720
            normalized.contains("480") -> 480
            normalized.contains("360") -> 360
            normalized.contains("240") -> 240
            else -> normalized.filter(Char::isDigit).toIntOrNull() ?: 0
        }
    }

    /**
     * Why a stream cannot enter the Android download queue, or `null` when it
     * can. The message is user-facing and matches the current iOS limitation.
     */
    fun downloadRejection(
        stream: StreamRendition,
        isStreamHype: Boolean,
    ): String? = when {
        isStreamHype || stream.isWeb ->
            "StreamHype titles play in the web player and cannot be downloaded."
        stream.container.isManifest ->
            "The ${stream.container.displayName} downloader is not enabled in this build."
        else -> null
    }

    /**
     * Parses a human size label such as `"120.0 MB"` (or a raw byte count)
     * into bytes on the same base-1024 scale as [formatSize]. Returns 0 when
     * the input is absent or not a size.
     */
    fun parseSizeBytes(label: String?): Long {
        val raw = label?.trim()?.takeIf { it.isNotEmpty() } ?: return 0L
        raw.toLongOrNull()?.let { return it.coerceAtLeast(0L) }
        val match = Regex("""(?i)^([0-9]+(?:\.[0-9]+)?)\s*(B|KB|MB|GB|TB)$""")
            .matchEntire(raw) ?: return 0L
        val value = match.groupValues[1].toDoubleOrNull()?.takeIf { it > 0 } ?: return 0L
        val power = listOf("B", "KB", "MB", "GB", "TB")
            .indexOf(match.groupValues[2].uppercase())
        if (power < 0) return 0L
        var bytes = value
        repeat(power) { bytes *= 1024 }
        return bytes.toLong().takeIf { it > 0 } ?: 0L
    }

    fun formatSize(bytes: Long?): String? {
        val value = bytes?.takeIf { it > 0 } ?: return null
        val units = listOf("B", "KB", "MB", "GB", "TB")
        var amount = value.toDouble()
        var index = 0
        while (amount >= 1024 && index < units.lastIndex) {
            amount /= 1024
            index++
        }
        return if (index == 0) {
            "${amount.toLong()} ${units[index]}"
        } else {
            String.format(java.util.Locale.US, "%.1f %s", amount, units[index])
        }
    }
}
