package com.cinemacore.app.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class DownloadTuningTest {
    @Test
    fun `defaults match AnyFilm and clamp out-of-range values`() {
        assertEquals(3, DownloadTuning.DEFAULT_CONCURRENT)
        assertEquals(10, DownloadTuning.DEFAULT_CONNECTIONS)
        assertEquals(1, DownloadTuning(0, 0).clamped().maxConcurrent)
        assertEquals(10, DownloadTuning(99, 0).clamped().maxConcurrent)
        assertEquals(32, DownloadTuning(99, 99).clamped().connectionsPerFile)
        assertEquals(1, DownloadTuning(3, -4).clamped().connectionsPerFile)
        assertEquals(DownloadTuning(7, 16), DownloadTuning(7, 16).clamped())
    }

    @Test
    fun `segment planner covers the file exactly once`() {
        val total = 10L * 1024 * 1024 + 17
        val segments = SegmentPlanner.plan(total, 10)
        assertEquals(10, segments.size)
        assertEquals(0L, segments.first().start)
        assertEquals(total - 1, segments.last().endInclusive)
        segments.zipWithNext().forEach { (a, b) -> assertEquals(a.endInclusive + 1, b.start) }
        assertEquals(total, segments.sumOf { it.length })
    }

    @Test
    fun `small files and one connection stay a single range`() {
        assertEquals(1, SegmentPlanner.plan(512 * 1024, 10).size)
        assertEquals(1, SegmentPlanner.plan(32L * 1024 * 1024, 1).size)
        assertTrue(SegmentPlanner.plan(0, 10).isEmpty())
    }
}
