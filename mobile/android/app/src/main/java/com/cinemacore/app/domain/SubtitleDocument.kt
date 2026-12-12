package com.cinemacore.app.domain

import kotlin.math.max

/** One WebVTT cue, in seconds from the start of the media. */
data class SubtitleCue(val start: Double, val end: Double, val text: String)

/**
 * A parsed WebVTT document, asked once per cue tick by the player overlay.
 *
 * Media3 renders a mounted subtitle track itself, but it decides when a cue is
 * on screen and offers no way to move that moment. Drawing the cue here — the
 * way the iOS player already does — is what makes a delay, and a drift
 * correction, a function of the playhead instead of a media re-prepare.
 *
 * Parsing is the part with the edge cases, so it lives in `domain` where a JVM
 * test can cover it without a device.
 */
class SubtitleDocument(webVTT: String) {
    private val cues: List<SubtitleCue>
    private val maxEnd: DoubleArray

    init {
        val parsed = parse(webVTT)
        cues = parsed.first
        maxEnd = parsed.second
    }

    val cueCount: Int get() = cues.size

    /** The cue covering [time], or null in a gap. */
    fun activeCue(time: Double): SubtitleCue? {
        if (cues.isEmpty()) return null

        var low = 0
        var high = cues.lastIndex
        var candidate = -1
        while (low <= high) {
            val middle = low + (high - low) / 2
            if (cues[middle].start <= time) {
                candidate = middle
                low = middle + 1
            } else {
                high = middle - 1
            }
        }
        if (candidate < 0 || maxEnd[candidate] <= time) return null

        // The earliest index that could still be running. `maxEnd` is
        // non-decreasing, so one binary search bounds the walk below.
        var floorLow = 0
        var floorHigh = candidate
        var floor = candidate
        while (floorLow <= floorHigh) {
            val middle = floorLow + (floorHigh - floorLow) / 2
            if (maxEnd[middle] > time) {
                floor = middle
                floorHigh = middle - 1
            } else {
                floorLow = middle + 1
            }
        }

        var index = candidate
        while (index >= floor) {
            if (time < cues[index].end) return cues[index]
            index--
        }
        return null
    }

    private companion object {
        fun parse(text: String): Pair<List<SubtitleCue>, DoubleArray> {
            val normalised = text
                .replace("\r\n", "\n")
                .replace('\r', '\n')
                .removePrefix("\uFEFF")

            val blocks = normalised.split(Regex("\n[ \t]*\n+"))
                .map { block ->
                    block.split('\n').filter { it.isNotBlank() }
                }
                .filter { it.isNotEmpty() }

            val cues = mutableListOf<SubtitleCue>()
            blocks.forEachIndexed { index, raw ->
                var lines = raw
                if (index == 0 && lines.isNotEmpty() && isKeyword(lines.first(), "WEBVTT")) {
                    lines = lines.drop(1)
                }
                if (lines.isEmpty()) return@forEachIndexed
                val head = lines.first()
                if (isKeyword(head, "NOTE") || isKeyword(head, "STYLE") || isKeyword(head, "REGION")) {
                    return@forEachIndexed
                }
                val timelineIndex = lines.indexOfFirst { it.contains("-->") }
                if (timelineIndex < 0) return@forEachIndexed
                val cue = cue(
                    timeline = lines[timelineIndex],
                    text = lines.drop(timelineIndex + 1).joinToString("\n"),
                ) ?: return@forEachIndexed
                cues += cue
            }

            val sorted = cues.sortedWith(compareBy({ it.start }, { it.end }))
            val running = DoubleArray(sorted.size)
            var current = Double.NEGATIVE_INFINITY
            sorted.forEachIndexed { index, cue ->
                current = max(current, cue.end)
                running[index] = current
            }
            return sorted to running
        }

        /** True for the keyword or the keyword plus arguments, so `NOTES` is a cue id. */
        fun isKeyword(line: String, keyword: String): Boolean =
            line == keyword || line.startsWith("$keyword ") || line.startsWith("$keyword\t")

        fun cue(timeline: String, text: String): SubtitleCue? {
            val halves = timeline.split("-->")
            if (halves.size != 2) return null
            val start = timestamp(halves[0]) ?: return null
            val end = timestamp(halves[1]) ?: return null
            if (end <= start) return null
            val body = text.trim()
            if (body.isEmpty()) return null
            return SubtitleCue(start = start, end = end, text = body)
        }

        /** The leading timestamp, ignoring trailing cue settings. */
        fun timestamp(raw: String): Double? =
            raw.trim().split(Regex("\\s+"), limit = 2).firstOrNull()?.let(::seconds)

        /** `HH:MM:SS.mmm` or the short `MM:SS.mmm`; a comma is accepted. */
        fun seconds(stamp: String): Double? {
            val fields = stamp.replace(',', '.').split(':')
            if (fields.size != 2 && fields.size != 3) return null

            val fraction = fields.last().split('.')
            if (fraction.size != 2) return null
            val whole = fraction[0]
            val millis = fraction[1]
            if (whole.length != 2 || millis.length != 3) return null
            if (!whole.all(Char::isDigit) || !millis.all(Char::isDigit)) return null

            val minuteField = fields[fields.size - 2]
            if (minuteField.length != 2 || !minuteField.all(Char::isDigit)) return null

            val minutes = minuteField.toDouble()
            val seconds = whole.toDouble()
            if (seconds >= 60 || minutes >= 60) return null

            var hours = 0.0
            if (fields.size == 3) {
                val hourField = fields[0]
                if (hourField.isEmpty() || !hourField.all(Char::isDigit)) return null
                hours = hourField.toDouble()
            }
            return hours * 3600 + minutes * 60 + seconds + millis.toDouble() / 1000
        }
    }
}
