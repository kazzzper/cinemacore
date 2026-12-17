package com.cinemacore.app.domain

/** One byte range a segmented download asks for. Both ends are inclusive. */
data class ByteSegment(val start: Long, val endInclusive: Long) {
    val length: Long
        get() = endInclusive - start + 1
}

/**
 * Splits a known-length file into at most [connections] contiguous ranges.
 *
 * A small file is never split below [MIN_SEGMENT_BYTES] per range: extra
 * connections on a tiny file only add requests and handshake cost.
 */
object SegmentPlanner {
    const val MIN_SEGMENT_BYTES: Long = 1L shl 20

    fun plan(totalBytes: Long, connections: Int): List<ByteSegment> {
        if (totalBytes <= 0) return emptyList()
        val wanted = connections.coerceIn(1, 64)
        val maxBySize = (totalBytes / MIN_SEGMENT_BYTES).coerceAtLeast(1).toInt()
        val count = wanted.coerceAtMost(maxBySize)
        if (count <= 1) return listOf(ByteSegment(0, totalBytes - 1))
        val base = totalBytes / count
        val remainder = totalBytes % count
        var start = 0L
        return (0 until count).map { index ->
            val length = base + if (index < remainder) 1 else 0
            val segment = ByteSegment(start, start + length - 1)
            start += length
            segment
        }
    }
}
